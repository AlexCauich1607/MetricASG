from datetime import datetime
from typing import Optional
from uuid import UUID

from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
import jwt
from jwt import PyJWTError
from sqlalchemy.orm import Session

from ..core.config import settings
from ..core.roles import UserRole
from ..database.database import get_db
from ..models.auth_session_model import AuthSession
from ..models.user_model import User


security = HTTPBearer(auto_error=False)


def decode_token_for_use(token: str, expected_use: str) -> dict:
    if expected_use not in ("access", "refresh"):
        raise ValueError("Unsupported token use")

    try:
        payload = jwt.decode(
            token,
            settings.jwt_secret_key,
            algorithms=[settings.jwt_algorithm],
            options={"require": ["exp"]},
        )

        if payload.get("token_use") != expected_use:
            raise PyJWTError("Invalid token purpose")

        exp = payload.get("exp")

        if type(exp) is not int:
            raise PyJWTError("Invalid expiration")

        raw_id = payload.get("id")

        if type(raw_id) is int:
            user_id = raw_id
        elif (
            type(raw_id) is str
            and raw_id.isascii()
            and raw_id.isdecimal()
            and len(raw_id) <= 10
        ):
            user_id = int(raw_id)
        else:
            raise PyJWTError("Invalid user identity")

        if not 0 < user_id <= 2147483647:
            raise PyJWTError("Invalid user identity")

        if expected_use == "access":
            sid = payload.get("sid")

            if type(sid) is not str or len(sid) != 36:
                raise PyJWTError("Invalid session identifier")

            if str(UUID(sid)) != sid:
                raise PyJWTError("Invalid session identifier")

        if expected_use == "refresh":
            jti = payload.get("jti")

            if type(jti) is not str or len(jti) != 36:
                raise PyJWTError("Invalid refresh identifier")

            if str(UUID(jti)) != jti:
                raise PyJWTError("Invalid refresh identifier")

        payload["id"] = user_id
        return payload

    except (PyJWTError, ValueError, TypeError, OverflowError):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired token",
        ) from None


def get_current_user(
    credentials: Optional[HTTPAuthorizationCredentials] = Depends(security),
    db: Session = Depends(get_db)
):
    if credentials is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication required"
        )

    token = credentials.credentials

    payload = decode_token_for_use(token, "access")
    user_id = payload["id"]
    sid = payload["sid"]

    user = db.query(User).filter(User.id == user_id).first()

    if not user:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="User not found"
        )

    if not user.active:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="The account is not active",
        )

    auth_session = (
        db.query(AuthSession)
        .filter(
            AuthSession.sid == sid,
            AuthSession.user_id == user.id,
        )
        .first()
    )

    if not auth_session:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired session",
        )

    if auth_session.revoked_at is not None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Session revoked",
        )

    if auth_session.expires_at <= datetime.utcnow():
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired session",
        )

    return user


def require_role(*allowed_roles: UserRole):
    if not allowed_roles:
        raise ValueError("At least one role must be provided")

    allowed_values = {role.value for role in allowed_roles}

    def role_dependency(
        current_user: User = Depends(get_current_user)
    ):
        if current_user.role not in allowed_values:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Insufficient permissions"
            )

        return current_user

    return role_dependency


require_admin = require_role(UserRole.ADMIN)