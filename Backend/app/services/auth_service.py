from datetime import datetime, timedelta

from fastapi import HTTPException, Response, Request
from sqlalchemy.orm import Session
from passlib.context import CryptContext
from uuid import UUID, uuid4
from jose import jwt
from passlib.hash import argon2

from app.core.config import settings
from app.core.password_policy import ensure_valid_new_password
from app.models.user_model import User

from app.models.auth_session_model import AuthSession
from app.models.refresh_session_model import RefreshSession

from app.core.roles import UserRole

from app.services.account_membership_lock import lock_account_membership_changes
from app.services.audit_service import AuditService
from app.services.token_service import decode_token_for_use

pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")

# Precomputed once at module load with standard Argon2id cost parameters
# to avoid timing differences when a login email does not exist.
_DUMMY_PASSWORD_HASH = argon2.hash("metricasg-dummy-timing-mitigation")


class AuthService:

    @staticmethod
    def _lock_user(db: Session, user_id: int):
        return (
            db.query(User)
            .filter(User.id == user_id)
            .populate_existing()
            .with_for_update(of=User)
            .first()
        )


    def hash_password(self, password: str) -> str:
        return argon2.hash(password)

    def verify_password(self, plain: str, hashed: str) -> bool:
        return argon2.verify(plain, hashed)

    def create_token(self, data: dict):
        to_encode = data.copy()

        sid = to_encode.get("sid")
        try:
            if not isinstance(sid, str) or len(sid) != 36 or str(UUID(sid)) != sid:
                raise ValueError("Explicit valid sid is required to issue an access token")
        except (ValueError, TypeError) as exc:
            raise ValueError("Explicit valid sid is required to issue an access token") from exc

        expire = datetime.utcnow() + timedelta(
            minutes=settings.access_token_expire_minutes
        )

        to_encode["exp"] = expire
        to_encode["token_use"] = "access"

        return jwt.encode(
            to_encode,
            settings.jwt_secret_key,
            algorithm=settings.jwt_algorithm
        )

    def create_refresh_token(
        self,
        data: dict,
        db: Session,
        auth_session_id: int,
        expires_at: datetime | None = None,
        audit_login: bool = False,
    ):
        to_encode = data.copy()

        token_expire = expires_at or (
            datetime.utcnow() + timedelta(
                days=settings.refresh_token_expire_days
            )
        )

        jti = str(uuid4())

        to_encode["exp"] = token_expire
        to_encode["jti"] = jti
        to_encode["token_use"] = "refresh"

        refresh_session = RefreshSession(
            auth_session_id=auth_session_id,
            user_id=int(data["id"]),
            jti=jti,
            expires_at=token_expire
        )

        db.add(refresh_session)

        if audit_login:
            AuditService.record(
                db=db,
                action="auth.login_succeeded",
                resource_type="user",
                resource_id=int(data["id"]),
                actor_id=int(data["id"]),
                context={},
            )

        return jwt.encode(
            to_encode,
            settings.jwt_secret_key,
            algorithm=settings.jwt_algorithm
        )

    def refresh(self, request: Request, db: Session):
        refresh_token = request.cookies.get("refresh_token")

        if not refresh_token:
            raise HTTPException(401, "No refresh token")

        payload = decode_token_for_use(refresh_token, "refresh")

        try:
            lock_account_membership_changes(db)
            user = self._lock_user(db, payload["id"])
            # Recheck expiry after a potentially blocking query.
            payload = decode_token_for_use(refresh_token, "refresh")

            refresh_session = (
                db.query(RefreshSession)
                .filter(
                    RefreshSession.jti == payload["jti"],
                    RefreshSession.user_id == payload["id"],
                )
                .populate_existing()
                .first()
            )

            if not refresh_session:
                raise HTTPException(401, "Invalid refresh session")

            if refresh_session.revoked_at is not None:
                raise HTTPException(401, "Refresh session revoked")

            now = datetime.utcnow()
            if refresh_session.expires_at <= now:
                raise HTTPException(401, "Refresh session expired")

            if user is None or not user.active:
                raise HTTPException(401, "The account is not active")

            auth_session = (
                db.query(AuthSession)
                .filter(
                    AuthSession.id == refresh_session.auth_session_id,
                    AuthSession.user_id == user.id,
                )
                .populate_existing()
                .first()
            )

            if not auth_session:
                raise HTTPException(401, "Invalid logical session")

            if auth_session.revoked_at is not None:
                raise HTTPException(401, "Logical session revoked")

            if auth_session.expires_at <= now:
                raise HTTPException(401, "Logical session expired")

        except HTTPException:
            # Read-only rejection: request session teardown releases the lock.
            # Do not discard unrelated caller-owned state on validation failure.
            raise
        except Exception:
            db.rollback()
            raise

        try:
            now = datetime.utcnow()
            refresh_session.revoked_at = now
            new_refresh_expires_at = now + timedelta(
                days=settings.refresh_token_expire_days
            )
            if auth_session.expires_at < new_refresh_expires_at:
                auth_session.expires_at = new_refresh_expires_at

            access_data = {
                "id": str(user.id),
                "role": user.role,
                "sid": auth_session.sid,
            }
            refresh_data = {"id": str(user.id), "role": user.role}
            new_access = self.create_token(access_data)
            new_refresh = self.create_refresh_token(
                refresh_data,
                db,
                auth_session_id=auth_session.id,
                expires_at=new_refresh_expires_at,
            )
            result = {"token": new_access, "refresh_token": new_refresh}
            db.commit()
            return result
        except Exception:
            db.rollback()
            raise

    def login(self, email: str, password: str, db: Session):
        try:
            lock_account_membership_changes(db)
            user = (
                db.query(User)
                .filter(User.email == email)
                .populate_existing()
                .with_for_update(of=User)
                .first()
            )

            if not user:
                self.verify_password(password, _DUMMY_PASSWORD_HASH)
                AuditService.record(
                    db=db,
                    action="auth.login_failed",
                    resource_type="user",
                    context={"reason": "user_not_found"},
                )
                db.commit()
                raise HTTPException(401, "Invalid credentials")

            if not self.verify_password(password, user.password):
                AuditService.record(
                    db=db,
                    action="auth.login_failed",
                    resource_type="user",
                    resource_id=user.id,
                    context={"reason": "invalid_credentials"},
                )
                db.commit()
                raise HTTPException(401, "Invalid credentials")

            if not user.active:
                AuditService.record(
                    db=db,
                    action="auth.login_failed",
                    resource_type="user",
                    resource_id=user.id,
                    context={"reason": "inactive_account"},
                )
                db.commit()
                raise HTTPException(401, "Invalid credentials")

            now = datetime.utcnow()
            user.last_login = now
            refresh_expires_at = now + timedelta(
                days=settings.refresh_token_expire_days
            )
            auth_session = AuthSession(
                sid=str(uuid4()),
                user_id=user.id,
                expires_at=refresh_expires_at,
            )
            db.add(auth_session)
            db.flush()

            access_data = {
                "id": str(user.id),
                "role": user.role,
                "sid": auth_session.sid,
            }
            refresh_data = {"id": str(user.id), "role": user.role}
            token = self.create_token(access_data)
            refresh_token = self.create_refresh_token(
                refresh_data,
                db,
                auth_session_id=auth_session.id,
                expires_at=refresh_expires_at,
                audit_login=True,
            )

            result = {
                "access_token": token,
                "token_type": "bearer",
                "refresh_token": refresh_token,
                "user": {
                    "id": user.id,
                    "name": user.name,
                    "role": user.role,
                    "email": user.email,
                    "profile_photo": user.profile_photo,
                    "last_login": user.last_login,
                },
            }
            db.commit()
            return result
        except Exception:
            db.rollback()
            raise

    def create_user(self, data: dict, db: Session):
        validated_password = ensure_valid_new_password(data.get("password"))
        if db.query(User).filter(User.email == data["email"]).first():
            raise HTTPException(400, "Email already registered")

        user_data = {
            "name": data["name"],
            "lastname": data["lastname"],
            "position": data["position"],
            "email": data["email"],
            "phone": data["phone"],
            "password": self.hash_password(validated_password),
            "role": UserRole.USER.value,
        }

        try:
            user = User(**user_data)

            db.add(user)
            db.flush()

            AuditService.record(
                db=db,
                action="user.created",
                resource_type="user",
                resource_id=user.id,
                actor_id=user.id,
                context={
                    "registration_type": "personal_account",
                },
            )

            db.commit()
            db.refresh(user)

            return user

        except Exception:
            db.rollback()
            raise

    def create_admin(
        self,
        data: dict,
        db: Session,
        actor_id: int,
    ):
        validated_password = ensure_valid_new_password(data.get("password"))
        if db.query(User).filter(User.email == data["email"]).first():
            raise HTTPException(400, "Email already registered")

        admin_data = data.copy()
        admin_data["password"] = self.hash_password(
            validated_password
        )

        admin_data["role"] = UserRole.ADMIN.value

        try:
            admin = User(**admin_data)

            db.add(admin)
            db.flush()

            AuditService.record(
                db=db,
                action="user.created",
                resource_type="user",
                resource_id=admin.id,
                actor_id=actor_id,
                context={
                    "registration_type": "global_admin",
                },
            )

            db.commit()
            db.refresh(admin)

            return admin

        except Exception:
            db.rollback()
            raise

    def chage_password(
        self,
        user_id: int,
        new_password: str,
        bf_password: str,
        db: Session
    ):
        validated_new_password = ensure_valid_new_password(new_password)
        try:
            lock_account_membership_changes(db)
            user = self._lock_user(db, user_id)

            if not user:
                raise HTTPException(404, "User not found")

            if not user.active:
                raise HTTPException(401, "The account is not active")

            if not self.verify_password(bf_password, user.password):
                raise HTTPException(401, "Incorrect password")

            user.password = self.hash_password(validated_new_password)

            revoked_at = datetime.utcnow()

            (
                db.query(AuthSession)
                .filter(
                    AuthSession.user_id == user.id,
                    AuthSession.revoked_at.is_(None),
                )
                .update(
                    {AuthSession.revoked_at: revoked_at},
                    synchronize_session="fetch",
                )
            )

            (
                db.query(RefreshSession)
                .filter(
                    RefreshSession.user_id == user.id,
                    RefreshSession.revoked_at.is_(None),
                )
                .update(
                    {RefreshSession.revoked_at: revoked_at},
                    synchronize_session="fetch",
                )
            )

            AuditService.record(
                db=db,
                action="user.password_changed",
                resource_type="user",
                resource_id=user.id,
                actor_id=user.id,
                context={},
            )

            db.commit()

            return {"success": True}

        except Exception:
            db.rollback()
            raise


    def logout(self, request: Request, db: Session):
        access_payload = None
        auth_header = request.headers.get("authorization")
        if auth_header:
            scheme, _, credentials = auth_header.partition(" ")
            if scheme.lower() == "bearer" and credentials.strip():
                try:
                    access_payload = decode_token_for_use(
                        credentials.strip(), "access"
                    )
                except HTTPException as exc:
                    if exc.status_code != 401:
                        raise
                    access_payload = None

        if access_payload is not None:
            try:
                lock_account_membership_changes(db)
                user = self._lock_user(db, access_payload["id"])
                if user is None:
                    return {"success": True}

                auth_session = (
                    db.query(AuthSession)
                    .filter(
                        AuthSession.sid == access_payload["sid"],
                        AuthSession.user_id == user.id,
                    )
                    .populate_existing()
                    .first()
                )
                if auth_session is None or auth_session.revoked_at is not None:
                    return {"success": True}

                now = datetime.utcnow()
                auth_session.revoked_at = now
                (
                    db.query(RefreshSession)
                    .filter(
                        RefreshSession.auth_session_id == auth_session.id,
                        RefreshSession.user_id == user.id,
                        RefreshSession.revoked_at.is_(None),
                    )
                    .update(
                        {RefreshSession.revoked_at: now},
                        synchronize_session="fetch",
                    )
                )
                AuditService.record(
                    db=db,
                    action="auth.logout_succeeded",
                    resource_type="user",
                    resource_id=user.id,
                    actor_id=user.id,
                    context={"revocation_source": "access_sid"},
                )
                db.commit()
                return {"success": True}
            except Exception:
                db.rollback()
                raise

        refresh_token = request.cookies.get("refresh_token")
        if not refresh_token:
            return {"success": True}

        try:
            payload = decode_token_for_use(refresh_token, "refresh")
        except HTTPException as exc:
            if exc.status_code != 401:
                raise
            return {"success": True}

        try:
            lock_account_membership_changes(db)
            user = self._lock_user(db, payload["id"])
            if user is None:
                return {"success": True}

            refresh_session = (
                db.query(RefreshSession)
                .filter(
                    RefreshSession.jti == payload["jti"],
                    RefreshSession.user_id == payload["id"],
                )
                .populate_existing()
                .first()
            )

            if refresh_session is None or refresh_session.revoked_at is not None:
                # Read-only no-op; request session teardown releases the lock.
                return {"success": True}

            now = datetime.utcnow()
            refresh_session.revoked_at = now

            auth_session = (
                db.query(AuthSession)
                .filter(
                    AuthSession.id == refresh_session.auth_session_id,
                    AuthSession.user_id == refresh_session.user_id,
                )
                .populate_existing()
                .first()
            )
            if auth_session is not None and auth_session.revoked_at is None:
                auth_session.revoked_at = now

            AuditService.record(
                db=db,
                action="auth.logout_succeeded",
                resource_type="user",
                resource_id=refresh_session.user_id,
                actor_id=refresh_session.user_id,
                context={},
            )
            db.commit()
            return {"success": True}
        except Exception:
            db.rollback()
            raise