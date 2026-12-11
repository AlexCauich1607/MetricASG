from collections.abc import Mapping
from datetime import date, datetime
from enum import Enum
import re
from typing import Any

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.models.audit_log_model import AuditLog

REDACTED_VALUE = "[REDACTED]"

_CAMEL_CASE_BOUNDARY = re.compile(r"([a-z0-9])([A-Z])")
_KEY_SEPARATOR = re.compile(r"[\s.\-]+")
_EMBEDDED_JWT_PATTERN = re.compile(
    r"\beyJ[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]{4,}\b"
)
_EMBEDDED_BEARER_PATTERN = re.compile(
    r"\bBearer\s+[A-Za-z0-9._~+/=-]{6,}",
    re.IGNORECASE,
)
_EMBEDDED_HASH_PATTERN = re.compile(
    r"\$(?:2[aby]|argon2(?:id|i|d)?)\$[^\s,;\"']+"
)
_EMBEDDED_KV_SECRET_PATTERN = re.compile(
    r"(\b(?:password|passwd|pwd|passphrase|access_token|refresh_token|"
    r"id_token|invitation_token|auth_token|api_key|secret_key|"
    r"client_secret|session_secret|authorization)\b\s*[:=]\s*)"
    r"(?!Bearer\b)([^\s,;\"']+)",
    re.IGNORECASE,
)

_SAFE_METADATA_KEYS = frozenset(
    {
        "token_type",
        "password_changed",
        "has_password",
        "changed_fields",
    }
)

_SENSITIVE_EXACT_KEYS = frozenset(
    {
        "password",
        "passwd",
        "pwd",
        "passphrase",
        "bf_password",
        "old_password",
        "new_password",
        "current_password",
        "confirm_password",
        "password_confirmation",
        "password_hash",
        "hashed_password",
        "pwd_hash",
        "token",
        "access_token",
        "refresh_token",
        "id_token",
        "auth_token",
        "bearer_token",
        "invitation_token",
        "invite_token",
        "reset_token",
        "verification_token",
        "csrf_token",
        "xsrf_token",
        "session_token",
        "api_token",
        "token_hash",
        "jwt",
        "bearer",
        "authorization",
        "proxy_authorization",
        "cookie",
        "cookies",
        "set_cookie",
        "session_id",
        "session_secret",
        "session_key",
        "secret",
        "secret_key",
        "jwt_secret",
        "jwt_secret_key",
        "client_secret",
        "api_key",
        "apikey",
        "x_api_key",
        "private_key",
        "signing_key",
        "encryption_key",
        "credential",
        "credentials",
        "otp",
        "totp",
        "pin",
        "smtp_password",
        "db_password",
        "database_url",
        "connection_string",
    }
)

_SENSITIVE_KEY_TOKENS = frozenset(
    {
        "password",
        "passwd",
        "passphrase",
        "pwd",
        "secret",
        "cookie",
        "cookies",
        "credential",
        "credentials",
        "authorization",
        "jwt",
        "bearer",
        "apikey",
    }
)


def _normalize_key(key: Any) -> str:
    text = str(key).strip()
    text = _CAMEL_CASE_BOUNDARY.sub(r"\1_\2", text)
    text = _KEY_SEPARATOR.sub("_", text)
    return text.lower().strip("_")


def _is_sensitive_key(key: Any) -> bool:
    normalized = _normalize_key(key)
    if not normalized or normalized in _SAFE_METADATA_KEYS:
        return False
    if normalized in _SENSITIVE_EXACT_KEYS:
        return True
    tokens = set(normalized.split("_"))
    if tokens & _SENSITIVE_KEY_TOKENS:
        return True
    if normalized.endswith(("_token", "_secret", "_password", "_apikey")):
        return True
    if normalized.endswith("_hash") and (
        "password" in tokens or "token" in tokens or "secret" in tokens or "key" in tokens
    ):
        return True
    if ("api" in tokens and "key" in tokens) or (
        "private" in tokens and "key" in tokens
    ) or ("signing" in tokens and "key" in tokens) or (
        "encryption" in tokens and "key" in tokens
    ):
        return True
    return False


def _sanitize_value(value: Any) -> Any:
    if isinstance(value, Enum):
        return _sanitize_value(value.value)
    if isinstance(value, Mapping):
        sanitized: dict[str, Any] = {}
        for k, v in value.items():
            key_str = str(k)
            if _is_sensitive_key(key_str):
                sanitized[key_str] = REDACTED_VALUE
            else:
                sanitized[key_str] = _sanitize_value(v)
        return sanitized
    if isinstance(value, (list, tuple)):
        return [_sanitize_value(item) for item in value]
    if isinstance(value, (set, frozenset)):
        sanitized_items = [_sanitize_value(item) for item in value]
        return sorted(sanitized_items, key=str)
    if isinstance(value, (datetime, date)):
        return value.isoformat()
    if isinstance(value, (bytes, bytearray)):
        decoded = bytes(value).decode("utf-8", errors="replace")
        return _sanitize_value(decoded)
    if isinstance(value, str):
        return _sanitize_string(value)
    return value


def _sanitize_string(value: str) -> str:
    sanitized = _EMBEDDED_BEARER_PATTERN.sub(
        f"Bearer {REDACTED_VALUE}",
        value,
    )
    sanitized = _EMBEDDED_JWT_PATTERN.sub(REDACTED_VALUE, sanitized)
    sanitized = _EMBEDDED_HASH_PATTERN.sub(REDACTED_VALUE, sanitized)
    sanitized = _EMBEDDED_KV_SECRET_PATTERN.sub(
        rf"\1{REDACTED_VALUE}",
        sanitized,
    )
    return sanitized


def sanitize_audit_context(context: Mapping[str, Any] | None) -> dict[str, Any]:
    """Return a deep-copied, secret-redacted audit context dictionary."""
    if context is None:
        return {}
    if not isinstance(context, Mapping):
        return {"value": _sanitize_value(context)}
    return _sanitize_value(context)


class AuditService:
    @staticmethod
    def record(
        db: Session,
        *,
        action: str,
        resource_type: str,
        resource_id: int | None = None,
        actor_id: int | None = None,
        company_id: int | None = None,
        context: dict[str, Any] | None = None,
    ) -> AuditLog:
        audit_log = AuditLog(
            actor_id=actor_id,
            company_id=company_id,
            action=action,
            resource_type=resource_type,
            resource_id=resource_id,
            context=sanitize_audit_context(context),
        )

        db.add(audit_log)

        return audit_log


    @staticmethod
    def list_logs(
        db: Session,
        *,
        actor_id: int | None = None,
        company_id: int | None = None,
        action: str | None = None,
        resource_type: str | None = None,
        resource_id: int | None = None,
        start_date: datetime | None = None,
        end_date: datetime | None = None,
        limit: int = 20,
        offset: int = 0,
    ) -> dict[str, Any]:
        filters = []

        if actor_id is not None:
            filters.append(AuditLog.actor_id == actor_id)

        if company_id is not None:
            filters.append(AuditLog.company_id == company_id)

        if action is not None:
            filters.append(AuditLog.action == action)

        if resource_type is not None:
            filters.append(
                AuditLog.resource_type == resource_type
            )

        if resource_id is not None:
            filters.append(AuditLog.resource_id == resource_id)

        if start_date is not None:
            filters.append(AuditLog.created_at >= start_date)

        if end_date is not None:
            filters.append(AuditLog.created_at <= end_date)

        total = db.scalar(
            select(func.count(AuditLog.id)).where(*filters)
        )

        statement = (
            select(AuditLog)
            .where(*filters)
            .order_by(
                AuditLog.created_at.desc(),
                AuditLog.id.desc(),
            )
            .limit(limit)
            .offset(offset)
        )

        items = db.scalars(statement).all()

        return {
            "total": total,
            "limit": limit,
            "offset": offset,
            "items": items,
        }
