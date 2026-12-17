"""Isolated unit tests for HU-069-T01 (password policy) and HU-069-T02 (login uniformity).

Designed to run with `pytest --noconftest` without PostgreSQL, Docker, or real .env files.
"""

import os
import sys
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import MagicMock

import pytest
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient
from passlib.hash import argon2
from pydantic import ValidationError

# Deterministically override configuration with synthetic values before importing app.*
_SYNTHETIC_ENV = {
    "APP_ENV": "test",
    "DATABASE_URL": "postgresql://synthetic:synthetic@127.0.0.1:1/synthetic_isolated_unused",
    "JWT_SECRET_KEY": "synthetic-unit-test-secret-key-not-for-prod",
    "JWT_ALGORITHM": "HS256",
    "ACCESS_TOKEN_EXPIRE_MINUTES": "30",
    "REFRESH_TOKEN_EXPIRE_DAYS": "7",
    "CORS_ORIGINS": "http://localhost:4200",
}
_PREVIOUS_ENV = {k: os.environ.get(k) for k in _SYNTHETIC_ENV}
os.environ.update(_SYNTHETIC_ENV)

BACKEND_ROOT = Path(__file__).resolve().parents[1]
if str(BACKEND_ROOT) not in sys.path:
    sys.path.insert(0, str(BACKEND_ROOT))

try:
    from app.core.config import settings as _settings  # noqa: E402, F401
    from app.controllers.auth_controller import (  # noqa: E402
        AdminRequest,
        AuthController,
        ChangePasswordRequest,
        LoginRequest,
        RegisterRequest,
    )
    from app.database.database import get_db  # noqa: E402
    from app.services.auth_service import AuthService  # noqa: E402
    from app.services.user_service import UserService  # noqa: E402
finally:
    for _k, _prev in _PREVIOUS_ENV.items():
        if _prev is None:
            os.environ.pop(_k, None)
        else:
            os.environ[_k] = _prev


# ---------------------------------------------------------------------------
# HU-069-T01: Password policy & elimination of silent truncation
# ---------------------------------------------------------------------------


def test_hash_password_does_not_silently_truncate_at_72_chars():
    service = AuthService()
    pw_72 = "A" * 71 + "1"
    pw_73_diff = "A" * 71 + "1" + "Z"

    hashed = service.hash_password(pw_73_diff)

    # Full password must verify; 72-char prefix must NOT verify.
    assert service.verify_password(pw_73_diff, hashed) is True
    assert service.verify_password(pw_72, hashed) is False


def test_verify_password_does_not_accept_truncated_prefix():
    service = AuthService()
    full_password = "B" * 72 + "-extra-suffix"
    hashed = argon2.hash(full_password)

    assert service.verify_password(full_password, hashed) is True
    assert service.verify_password(full_password[:72], hashed) is False
    assert service.verify_password("WrongPassword123!", hashed) is False


def test_unicode_accents_and_emojis_within_72_codepoints_exceeding_72_utf8_bytes():
    service = AuthService()
    # 20 emojis * 4 bytes = 80 UTF-8 bytes, but only 20 Unicode code points (<= 72)
    emoji_pw = "🔐" * 20
    assert len(emoji_pw) == 20
    assert len(emoji_pw.encode("utf-8")) == 80

    # 40 accented chars * 2 bytes = 80 UTF-8 bytes, 40 Unicode code points
    accent_pw = "áéíóúñüÁ" * 5
    assert len(accent_pw) == 40
    assert len(accent_pw.encode("utf-8")) == 80

    for pw in (emoji_pw, accent_pw):
        req = RegisterRequest(
            name="Test",
            lastname="User",
            position="Analyst",
            email="unicode@test.local",
            phone="9991112233",
            password=pw,
        )
        assert req.password == pw
        hashed = service.hash_password(pw)
        assert service.verify_password(pw, hashed) is True


def test_72_codepoints_exceeding_72_utf8_bytes_accepted_and_73_rejected():
    # 72 accented characters = 72 code points, 144 UTF-8 bytes
    pw_72_unicode = "á" * 72
    assert len(pw_72_unicode) == 72
    assert len(pw_72_unicode.encode("utf-8")) == 144

    req = RegisterRequest(
        name="Test",
        lastname="User",
        position="Analyst",
        email="u72@test.local",
        phone="9991112233",
        password=pw_72_unicode,
    )
    assert req.password == pw_72_unicode

    pw_73_unicode = "á" * 73
    with pytest.raises(ValidationError):
        RegisterRequest(
            name="Test",
            lastname="User",
            position="Analyst",
            email="u73@test.local",
            phone="9991112233",
            password=pw_73_unicode,
        )


@pytest.mark.parametrize("length,should_pass", [(7, False), (8, True), (71, True), (72, True), (73, False)])
def test_schema_password_length_boundaries_all_write_schemas(length, should_pass):
    pw = "P" * length
    if should_pass:
        r = RegisterRequest(
            name="Test",
            lastname="User",
            position="Analyst",
            email="ok@test.local",
            phone="9991112233",
            password=pw,
        )
        a = AdminRequest(name="Adm", lastname="User", email="adm@test.local", password=pw)
        c = ChangePasswordRequest(new_password=pw, bf_password="OldPassword1!")
        assert r.password == pw
        assert a.password == pw
        assert c.new_password == pw
    else:
        with pytest.raises(ValidationError):
            RegisterRequest(
                name="Test",
                lastname="User",
                position="Analyst",
                email="bad@test.local",
                phone="9991112233",
                password=pw,
            )
        with pytest.raises(ValidationError):
            AdminRequest(name="Adm", lastname="User", email="adm@test.local", password=pw)
        with pytest.raises(ValidationError):
            ChangePasswordRequest(new_password=pw, bf_password="OldPassword1!")


def test_no_silent_trim_or_unicode_normalization():
    # Leading/trailing spaces must not be stripped; NFD vs NFC must not be normalized
    pw_with_spaces = "  Pass123  "
    req = RegisterRequest(
        name="Test",
        lastname="User",
        position="Analyst",
        email="space@test.local",
        phone="9991112233",
        password=pw_with_spaces,
    )
    assert req.password == pw_with_spaces

    service = AuthService()
    nfc = "café1234"
    nfd = "cafe\u03011234"
    hashed_nfc = service.hash_password(nfc)
    assert service.verify_password(nfc, hashed_nfc) is True
    assert service.verify_password(nfd, hashed_nfc) is False


@pytest.mark.parametrize("bad_pw", ["short7", "X" * 73, "lower123!", "UPPER123!", "NoNumber!", "NoSymbol123 "])
def test_service_write_paths_reject_invalid_password_with_422(bad_pw):
    service = AuthService()
    db = MagicMock()
    db.query.return_value.filter.return_value.first.return_value = None

    with pytest.raises(HTTPException) as exc_user:
        service.create_user(
            {
                "name": "Test",
                "lastname": "User",
                "position": "Analyst",
                "email": "u@test.local",
                "phone": "9991112233",
                "password": bad_pw,
            },
            db,
        )
    assert exc_user.value.status_code == 422

    with pytest.raises(HTTPException) as exc_admin:
        service.create_admin(
            {"name": "Adm", "lastname": "User", "email": "a@test.local", "password": bad_pw},
            db,
            actor_id=1,
        )
    assert exc_admin.value.status_code == 422

    with pytest.raises(HTTPException) as exc_change:
        service.chage_password(user_id=1, new_password=bad_pw, bf_password="OldPassword1!", db=db)
    assert exc_change.value.status_code == 422

    user_service = UserService(MagicMock(), db)
    with pytest.raises(HTTPException) as exc_usr_svc:
        user_service.create({"email": "x@test.local", "password": bad_pw}, actor_id=1)
    assert exc_usr_svc.value.status_code == 422


def test_historical_argon2_hashes_and_short_login_passwords_remain_compatible():
    service = AuthService()
    # Historical hash <= 72 chars created under old behavior
    hist_pw = "HistoricPass123!"
    hist_hash = argon2.hash(hist_pw[:72])
    assert service.verify_password(hist_pw, hist_hash) is True

    # Historical short password (< 8 chars) must still be accepted by LoginRequest & verify_password
    short_pw = "abc123"
    short_hash = argon2.hash(short_pw)
    login_req = LoginRequest(email="legacy@test.local", password=short_pw)
    assert login_req.password == short_pw
    assert service.verify_password(short_pw, short_hash) is True


# ---------------------------------------------------------------------------
# HU-069-T02: Uniform login responses & timing mitigation
# ---------------------------------------------------------------------------


def _mock_db_for_login(user_obj):
    db = MagicMock()
    query = db.query.return_value
    filtered = query.filter.return_value
    populated = filtered.populate_existing.return_value
    locked = populated.with_for_update.return_value
    locked.first.return_value = user_obj
    return db


def test_login_uniform_401_across_not_found_wrong_password_and_inactive(monkeypatch):
    service = AuthService()
    audit_calls = []

    def fake_record(**kwargs):
        audit_calls.append(kwargs)

    monkeypatch.setattr("app.services.auth_service.AuditService.record", fake_record)

    valid_hash = argon2.hash("CorrectPass123!")

    # 1. User not found
    db_missing = _mock_db_for_login(None)
    verify_spy_calls = []
    orig_verify = service.verify_password

    def spy_verify(plain, hashed):
        verify_spy_calls.append((plain, hashed))
        return orig_verify(plain, hashed)

    monkeypatch.setattr(service, "verify_password", spy_verify)

    with pytest.raises(HTTPException) as exc_missing:
        service.login("missing@test.local", "SomePass123!", db_missing)

    assert len(verify_spy_calls) == 1  # Dummy verification executed
    assert exc_missing.value.status_code == 401
    assert exc_missing.value.detail == "Invalid credentials"
    assert exc_missing.value.headers is None

    # 2. Incorrect password
    verify_spy_calls.clear()
    active_user = SimpleNamespace(
        id=10, email="user@test.local", password=valid_hash, active=True, role="user",
        name="U", profile_photo=None, last_login=None,
    )
    db_wrong = _mock_db_for_login(active_user)
    with pytest.raises(HTTPException) as exc_wrong:
        service.login("user@test.local", "WrongPass123!", db_wrong)

    assert len(verify_spy_calls) == 1
    assert verify_spy_calls[0][1] == valid_hash
    assert exc_wrong.value.status_code == 401
    assert exc_wrong.value.detail == "Invalid credentials"
    assert exc_wrong.value.headers == exc_missing.value.headers

    # 3. Inactive account with valid password
    verify_spy_calls.clear()
    inactive_user = SimpleNamespace(
        id=11, email="inactive@test.local", password=valid_hash, active=False, role="user",
        name="I", profile_photo=None, last_login=None,
    )
    db_inactive = _mock_db_for_login(inactive_user)
    with pytest.raises(HTTPException) as exc_inactive:
        service.login("inactive@test.local", "CorrectPass123!", db_inactive)

    assert len(verify_spy_calls) == 1
    assert exc_inactive.value.status_code == 401
    assert exc_inactive.value.detail == "Invalid credentials"
    assert exc_inactive.value.headers == exc_missing.value.headers

    # Audit reasons preserved internally without exposing password/hash/token
    assert [c["context"]["reason"] for c in audit_calls] == [
        "user_not_found",
        "invalid_credentials",
        "inactive_account",
    ]
    assert audit_calls[0].get("resource_id") is None
    assert audit_calls[1]["resource_id"] == 10
    assert audit_calls[2]["resource_id"] == 11
    for call in audit_calls:
        assert "password" not in str(call)
        assert valid_hash not in str(call)


def test_login_success_preserves_contract(monkeypatch):
    service = AuthService()
    valid_hash = argon2.hash("CorrectPass123!")
    active_user = SimpleNamespace(
        id=42,
        email="ok@test.local",
        password=valid_hash,
        active=True,
        role="user",
        name="Alice",
        profile_photo=None,
        last_login=None,
    )
    db = _mock_db_for_login(active_user)
    monkeypatch.setattr("app.services.auth_service.AuditService.record", lambda **kw: None)

    result = service.login("ok@test.local", "CorrectPass123!", db)

    assert result["token_type"] == "bearer"
    assert result["access_token"]
    assert result["refresh_token"]
    assert result["user"]["id"] == 42
    assert result["user"]["email"] == "ok@test.local"
    db.commit.assert_called_once()


def _build_isolated_auth_client(db_stub):
    test_app = FastAPI()
    test_app.include_router(AuthController().router)
    test_app.dependency_overrides[get_db] = lambda: db_stub
    return TestClient(test_app)


def test_http_register_rejects_out_of_policy_passwords_with_422():
    client = _build_isolated_auth_client(MagicMock())

    for bad_pw in ("short7", "Z" * 73):
        resp = client.post(
            "/api/auth/register",
            json={
                "name": "Test",
                "lastname": "User",
                "position": "Analyst",
                "email": "http_reg@test.local",
                "phone": "9991112233",
                "password": bad_pw,
            },
        )
        assert resp.status_code == 422


def test_http_login_uniform_401_body_and_headers(monkeypatch):
    valid_hash = argon2.hash("CorrectPass123!")
    monkeypatch.setattr("app.services.auth_service.AuditService.record", lambda **kw: None)

    scenarios = [
        ("missing@test.local", "SomePass123!", None),
        (
            "active@test.local",
            "WrongPass123!",
            SimpleNamespace(
                id=1, email="active@test.local", password=valid_hash,
                active=True, role="user", name="A", profile_photo=None, last_login=None,
            ),
        ),
        (
            "inactive@test.local",
            "CorrectPass123!",
            SimpleNamespace(
                id=2, email="inactive@test.local", password=valid_hash,
                active=False, role="user", name="I", profile_photo=None, last_login=None,
            ),
        ),
    ]

    responses = []
    for email, pw, user_obj in scenarios:
        client = _build_isolated_auth_client(_mock_db_for_login(user_obj))
        resp = client.post("/api/auth/login", json={"email": email, "password": pw})
        responses.append(resp)

    for resp in responses:
        assert resp.status_code == 401
        assert resp.json() == {"detail": "Invalid credentials"}
        assert "set-cookie" not in resp.headers

    # Public headers (excluding dynamic content-length/date if any) must match
    base_headers = {k.lower(): v for k, v in responses[0].headers.items()}
    for resp in responses[1:]:
        assert {k.lower(): v for k, v in resp.headers.items()} == base_headers
