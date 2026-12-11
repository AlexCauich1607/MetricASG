from datetime import datetime, timedelta

from fastapi import HTTPException, Response, Request
from sqlalchemy.orm import Session
from passlib.context import CryptContext
from uuid import uuid4
from jose import jwt
from passlib.hash import argon2

from app.core.config import settings
from app.core.password_policy import ensure_valid_new_password
from app.models.user_model import User

from app.models.refresh_session_model import RefreshSession

from app.core.roles import UserRole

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
        audit_login: bool = False,
    ):
        to_encode = data.copy()

        token_expire = datetime.utcnow() + timedelta(
            days=settings.refresh_token_expire_days
        )

        jti = str(uuid4())

        to_encode["exp"] = token_expire
        to_encode["jti"] = jti
        to_encode["token_use"] = "refresh"

        refresh_session = RefreshSession(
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

            if refresh_session.expires_at <= datetime.utcnow():
                raise HTTPException(401, "Refresh session expired")

            if user is None or not user.active:
                raise HTTPException(401, "The account is not active")

        except HTTPException:
            # Read-only rejection: request session teardown releases the lock.
            # Do not discard unrelated caller-owned state on validation failure.
            raise
        except Exception:
            db.rollback()
            raise

        try:
            refresh_session.revoked_at = datetime.utcnow()
            data = {"id": str(user.id), "role": user.role}
            new_access = self.create_token(data)
            new_refresh = self.create_refresh_token(data, db)
            result = {"token": new_access, "refresh_token": new_refresh}
            db.commit()
            return result
        except Exception:
            db.rollback()
            raise

    def login(self, email: str, password: str, db: Session):
        try:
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

            user.last_login = datetime.utcnow()
            data = {"id": str(user.id), "role": user.role}
            token = self.create_token(data)
            refresh_token = self.create_refresh_token(data, db, audit_login=True)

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

            refresh_session.revoked_at = datetime.utcnow()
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