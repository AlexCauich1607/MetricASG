"""Backend CSRF protection and credential cache-control helpers (DEC-R02-02)."""

from __future__ import annotations

import hmac
import secrets
from urllib.parse import urlparse

from fastapi import HTTPException, Request, Response, status

from app.core.config import settings

CSRF_COOKIE_NAME = "csrf_token"
CSRF_HEADER_NAME = "X-CSRF-Token"
_ALLOWED_SEC_FETCH_SITES = frozenset({"same-origin", "same-site", "none"})


def generate_csrf_token() -> str:
    return secrets.token_urlsafe(32)


def set_csrf_cookie(response: Response, token: str) -> None:
    response.set_cookie(
        key=CSRF_COOKIE_NAME,
        value=token,
        httponly=False,
        secure=settings.effective_cookie_secure,
        samesite=settings.cookie_samesite,
        max_age=settings.refresh_token_expire_days * 24 * 60 * 60,
    )


def clear_csrf_cookie(response: Response) -> None:
    response.delete_cookie(
        key=CSRF_COOKIE_NAME,
        httponly=False,
        secure=settings.effective_cookie_secure,
        samesite=settings.cookie_samesite,
    )


def apply_no_store_headers(response: Response) -> None:
    response.headers["Cache-Control"] = "no-store, no-cache, must-revalidate, private"
    response.headers["Pragma"] = "no-cache"


def _extract_origin(raw_url: str) -> str | None:
    parsed = urlparse(raw_url.strip())
    if parsed.scheme not in {"http", "https"} or not parsed.netloc:
        return None
    return f"{parsed.scheme}://{parsed.netloc}".lower()


def _is_browser_initiated(request: Request) -> bool:
    if any(
        request.headers.get(h)
        for h in ("origin", "referer", "sec-fetch-site", "sec-fetch-mode", "sec-fetch-dest")
    ):
        return True
    user_agent = (request.headers.get("user-agent") or "").lower()
    return "mozilla/" in user_agent or "applewebkit/" in user_agent or "gecko/" in user_agent


def validate_cookie_csrf(request: Request) -> None:
    """Validate origin and explicit double-submit CSRF token for cookie-authenticated endpoints."""
    allowed_origins = {origin.lower() for origin in settings.cors_origins_list}

    origin = request.headers.get("origin")
    referer = request.headers.get("referer")
    sec_fetch_site = request.headers.get("sec-fetch-site")

    if origin is not None:
        normalized_origin = _extract_origin(origin)
        if normalized_origin is None or normalized_origin not in allowed_origins:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Cross-origin request rejected",
            )
    elif referer is not None:
        normalized_referer = _extract_origin(referer)
        if normalized_referer is None or normalized_referer not in allowed_origins:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Cross-origin referer rejected",
            )

    if sec_fetch_site is not None:
        if sec_fetch_site.strip().lower() not in _ALLOWED_SEC_FETCH_SITES:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Cross-site request rejected",
            )

    csrf_cookie = request.cookies.get(CSRF_COOKIE_NAME)
    csrf_header = request.headers.get(CSRF_HEADER_NAME)

    if csrf_cookie is not None:
        if not csrf_header or not hmac.compare_digest(csrf_cookie, csrf_header):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Invalid or missing CSRF token",
            )
    elif _is_browser_initiated(request) and origin is None:
        if not csrf_header:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Missing origin or CSRF token for browser request",
            )
