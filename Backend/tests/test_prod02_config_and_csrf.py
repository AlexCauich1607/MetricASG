"""PROD-02 (productive configuration) and DEC-R02-02 (CSRF + Cache-Control) tests."""

from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.core.config import Settings
from app.core.roles import UserRole
from app.models.user_model import User
from app.services.auth_service import AuthService


def _set_prod_env(monkeypatch, **overrides):
    base = {
        "APP_ENV": "production",
        "DATABASE_URL": "postgresql+psycopg2://app_user:StrongProdPass99!@db.internal:5432/metricasg",
        "JWT_SECRET_KEY": "A" * 40,
        "JWT_ALGORITHM": "HS256",
        "ACCESS_TOKEN_EXPIRE_MINUTES": "15",
        "REFRESH_TOKEN_EXPIRE_DAYS": "7",
        "CORS_ORIGINS": "https://app.example.com",
        "COOKIE_SECURE": "true",
        "COOKIE_SAMESITE": "lax",
        "AI_ENABLED": "false",
    }
    base.update(overrides)
    for k, v in base.items():
        if v is None:
            monkeypatch.delenv(k, raising=False)
        else:
            monkeypatch.setenv(k, v)


def test_prod_valid_configuration_succeeds_and_hides_secrets(monkeypatch):
    _set_prod_env(
        monkeypatch,
        AI_ENABLED="true",
        AI_PROVIDER="gemini",
        AI_MODEL="gemini-2.5-flash",
        AI_API_KEY="super-secret-gemini-key-123",
        SMTP_PASSWORD="super-secret-smtp-password",
    )
    cfg = Settings()
    assert cfg.is_production is True
    assert cfg.effective_cookie_secure is True
    rendered = repr(cfg)
    assert "StrongProdPass99!" not in rendered
    assert "A" * 40 not in rendered
    assert "super-secret-gemini-key-123" not in rendered
    assert "super-secret-smtp-password" not in rendered


@pytest.mark.parametrize(
    "overrides",
    [
        {"APP_ENV": "invalid-env"},
        {"JWT_ALGORITHM": "none"},
        {"JWT_ALGORITHM": "RS256"},
        {"JWT_SECRET_KEY": "short"},
        {"JWT_SECRET_KEY": "changeme"},
        {"CORS_ORIGINS": "http://app.example.com"},
        {"CORS_ORIGINS": "https://localhost:4200"},
        {"CORS_ORIGINS": "https://*.example.com"},
        {"CORS_ORIGINS": "*"},
        {"COOKIE_SECURE": "false"},
        {"ACCESS_TOKEN_EXPIRE_MINUTES": "120"},
        {"ACCESS_TOKEN_EXPIRE_MINUTES": "1440", "REFRESH_TOKEN_EXPIRE_DAYS": "1"},
        {"DATABASE_URL": "sqlite:///./test.db"},
        {"DATABASE_URL": "postgresql://user:postgres@db:5432/app"},
        {"AI_ENABLED": "true", "AI_PROVIDER": "gemini", "AI_MODEL": "", "AI_API_KEY": ""},
    ],
)
def test_prod_rejects_insecure_or_incomplete_settings(monkeypatch, overrides):
    _set_prod_env(monkeypatch, **overrides)
    with pytest.raises(ValidationError) as exc_info:
        Settings()
    # Secrets must not leak in validation error text
    assert "StrongProdPass99!" not in str(exc_info.value)


# ============================================================ CSRF & Cache-Control
def _login_user(client, db_session):
    email = f"csrf-{uuid4().hex}@test.local"
    pw = "Test-Password-123!"
    user = User(
        name="CSRF User",
        email=email,
        password=AuthService().hash_password(pw),
        role=UserRole.USER,
        active=True,
    )
    db_session.add(user)
    db_session.flush()
    res = client.post("/api/auth/login", json={"email": email, "password": pw})
    assert res.status_code == 200
    return res


def test_auth_responses_include_no_store_cache_headers_and_csrf_cookie(client, db_session):
    res = _login_user(client, db_session)
    assert "no-store" in res.headers.get("cache-control", "").lower()
    assert res.headers.get("pragma", "").lower() == "no-cache"
    assert res.cookies.get("refresh_token")
    assert res.cookies.get("csrf_token")


def test_csrf_browser_double_submit_and_origin_validation(client, db_session):
    login_res = _login_user(client, db_session)
    refresh_cookie = login_res.cookies.get("refresh_token")
    csrf_cookie = login_res.cookies.get("csrf_token")

    # 1. Browser request with disallowed Origin -> 403
    client.cookies.clear()
    client.cookies.set("refresh_token", refresh_cookie)
    client.cookies.set("csrf_token", csrf_cookie)
    bad_origin = client.post(
        "/api/auth/refresh-token",
        headers={"Origin": "https://evil.example.com", "X-CSRF-Token": csrf_cookie},
    )
    assert bad_origin.status_code == 403

    # 2. Browser request with Sec-Fetch-Site: cross-site -> 403
    bad_fetch = client.post(
        "/api/auth/refresh-token",
        headers={
            "Origin": "http://localhost:4200",
            "Sec-Fetch-Site": "cross-site",
            "X-CSRF-Token": csrf_cookie,
        },
    )
    assert bad_fetch.status_code == 403

    # 3. Browser request with csrf_token cookie but missing/mismatched X-CSRF-Token -> 403
    missing_header = client.post(
        "/api/auth/refresh-token",
        headers={"Origin": "http://localhost:4200"},
    )
    assert missing_header.status_code == 403

    wrong_header = client.post(
        "/api/auth/logout",
        headers={"Origin": "http://localhost:4200", "X-CSRF-Token": "wrong"},
    )
    assert wrong_header.status_code == 403

    # 4. Browser User-Agent without Origin and without X-CSRF-Token -> 403
    client.cookies.clear()
    client.cookies.set("refresh_token", refresh_cookie)
    ua_no_origin = client.post(
        "/api/auth/refresh-token",
        headers={"User-Agent": "Mozilla/5.0"},
    )
    assert ua_no_origin.status_code == 403

    # 5. Valid browser request with allowed Origin + matching X-CSRF-Token -> 200
    client.cookies.clear()
    client.cookies.set("refresh_token", refresh_cookie)
    client.cookies.set("csrf_token", csrf_cookie)
    ok_refresh = client.post(
        "/api/auth/refresh-token",
        headers={"Origin": "http://localhost:4200", "X-CSRF-Token": csrf_cookie},
    )
    assert ok_refresh.status_code == 200
    assert "no-store" in ok_refresh.headers.get("cache-control", "").lower()

    new_csrf = ok_refresh.cookies.get("csrf_token")
    ok_logout = client.post(
        "/api/auth/logout",
        headers={"Origin": "http://localhost:4200", "X-CSRF-Token": new_csrf},
    )
    assert ok_logout.status_code == 200
    assert "no-store" in ok_logout.headers.get("cache-control", "").lower()


def test_native_flutter_contract_preserved_without_browser_headers(client, db_session):
    login_res = _login_user(client, db_session)
    refresh_cookie = login_res.cookies.get("refresh_token")

    # Native Dio sends only Cookie: refresh_token=... without csrf_token cookie or Origin
    client.cookies.clear()
    client.cookies.set("refresh_token", refresh_cookie)
    res = client.post("/api/auth/refresh-token", json={})
    assert res.status_code == 200
