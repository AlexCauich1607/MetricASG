"""Focused unit tests for PyJWT migration compatibility and JWT security (DEC-R04-12).

Runs cleanly with `pytest --noconftest` using synthetic keys and vectors only.
"""

from __future__ import annotations

import base64
import json
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path
from uuid import uuid4

import jwt
import pytest
from fastapi import HTTPException

BACKEND_ROOT = Path(__file__).resolve().parents[1]
if str(BACKEND_ROOT) not in sys.path:
    sys.path.insert(0, str(BACKEND_ROOT))

from app.core.config import settings  # noqa: E402
from app.services.auth_service import AuthService  # noqa: E402
from app.services.token_service import decode_token_for_use  # noqa: E402

SYNTHETIC_JWT_KEY = "synthetic_jwt_key_for_b22_compat_only_123456"

# Synthetic tokens generated with python-jose==3.5.0 in backend-api:latest
JOSE_SYNTHETIC_ACCESS_TOKEN = (
    "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9."
    "eyJpZCI6NDIsInNpZCI6IjExMTExMTExLTExMTEtNDExMS04MTExLTExMTExMTExMTExMSIs"
    "InRva2VuX3VzZSI6ImFjY2VzcyIsImV4cCI6MTc5NzM4NzkzMX0."
    "KmdukuPXhkvMvwq3Jh_SO2-T15ZlsPdNM_AXBMstxXU"
)
JOSE_SYNTHETIC_REFRESH_TOKEN = (
    "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9."
    "eyJpZCI6NDIsImp0aSI6IjIyMjIyMjIyLTIyMjItNDIyMi04MjIyLTIyMjIyMjIyMjIyMiIs"
    "InRva2VuX3VzZSI6InJlZnJlc2giLCJleHAiOjE3OTc5OTA5MzF9."
    "s55x_HbdinQKMAtmnAsfscFc6B6pPzY54-GTcSofEXI"
)
JOSE_SYNTHETIC_EXPIRED_TOKEN = (
    "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9."
    "eyJpZCI6NDIsInNpZCI6IjExMTExMTExLTExMTEtNDExMS04MTExLTExMTExMTExMTExMSIs"
    "InRva2VuX3VzZSI6ImFjY2VzcyIsImV4cCI6MTc5NzM4NTgzMX0."
    "lC45C2M2XVK-ew3Y4q6zG5cQPUSLWogE0fI02Vup7Sk"
)


def _b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _with_jwt_settings(monkeypatch) -> None:
    monkeypatch.setattr(settings, "jwt_secret_key", SYNTHETIC_JWT_KEY)
    monkeypatch.setattr(settings, "jwt_algorithm", "HS256")


def _freeze_jose_vector_clock(monkeypatch) -> None:
    # Keep historical signed vectors deterministic without disabling
    # signature, expiration or other claim validation.
    class FrozenDateTime(datetime):
        @classmethod
        def now(cls, tz=None):
            fixed = datetime.fromtimestamp(1797386000, timezone.utc)
            if tz is None:
                return fixed.replace(tzinfo=None)
            return fixed.astimezone(tz)

    monkeypatch.setattr(jwt.api_jwt, "datetime", FrozenDateTime)


def test_python_jose_synthetic_access_and_refresh_vectors_validate(monkeypatch):
    _with_jwt_settings(monkeypatch)
    _freeze_jose_vector_clock(monkeypatch)

    access_payload = decode_token_for_use(JOSE_SYNTHETIC_ACCESS_TOKEN, "access")
    assert access_payload["id"] == 42
    assert access_payload["sid"] == "11111111-1111-4111-8111-111111111111"
    assert access_payload["token_use"] == "access"

    refresh_payload = decode_token_for_use(JOSE_SYNTHETIC_REFRESH_TOKEN, "refresh")
    assert refresh_payload["id"] == 42
    assert refresh_payload["jti"] == "22222222-2222-4222-8222-222222222222"
    assert refresh_payload["token_use"] == "refresh"


def test_python_jose_expired_vector_rejected(monkeypatch):
    _with_jwt_settings(monkeypatch)
    _freeze_jose_vector_clock(monkeypatch)

    with pytest.raises(HTTPException) as exc_info:
        decode_token_for_use(JOSE_SYNTHETIC_EXPIRED_TOKEN, "access")
    assert exc_info.value.status_code == 401
    assert exc_info.value.detail == "Invalid or expired token"


def test_pyjwt_auth_service_create_token_roundtrip(monkeypatch):
    _with_jwt_settings(monkeypatch)
    sid = str(uuid4())
    token = AuthService().create_token({"id": 7, "sid": sid})
    payload = decode_token_for_use(token, "access")
    assert payload["id"] == 7
    assert payload["sid"] == sid
    assert payload["token_use"] == "access"
    assert isinstance(payload["exp"], int)


def test_rejects_wrong_signature_and_tampered_payload(monkeypatch):
    _with_jwt_settings(monkeypatch)
    sid = str(uuid4())
    valid = AuthService().create_token({"id": 7, "sid": sid})

    wrong_sig = jwt.encode(
        {
            "id": 7,
            "sid": sid,
            "token_use": "access",
            "exp": datetime.now(timezone.utc) + timedelta(minutes=10),
        },
        "wrong_synthetic_key_1234567890_extended",
        algorithm="HS256",
    )
    h, p, s = valid.split(".")
    tampered_payload = _b64url(
        json.dumps(
            {
                "id": 999,
                "sid": sid,
                "token_use": "access",
                "exp": int((datetime.now(timezone.utc) + timedelta(minutes=10)).timestamp()),
            }
        ).encode("utf-8")
    )
    tampered = f"{h}.{tampered_payload}.{s}"

    for bad in (wrong_sig, tampered, "not.a.jwt", ""):
        with pytest.raises(HTTPException) as exc_info:
            decode_token_for_use(bad, "access")
        assert exc_info.value.status_code == 401
        assert exc_info.value.detail == "Invalid or expired token"


def test_rejects_unsigned_alg_none_and_unauthorized_algorithms(monkeypatch):
    _with_jwt_settings(monkeypatch)
    sid = str(uuid4())
    exp = int((datetime.now(timezone.utc) + timedelta(minutes=10)).timestamp())
    header_none = _b64url(b'{"alg":"none","typ":"JWT"}')
    body = _b64url(
        json.dumps({"id": 7, "sid": sid, "token_use": "access", "exp": exp}).encode("utf-8")
    )
    unsigned_token = f"{header_none}.{body}."

    hs384_token = jwt.encode(
        {"id": 7, "sid": sid, "token_use": "access", "exp": exp},
        SYNTHETIC_JWT_KEY + "_hs384_padding",
        algorithm="HS384",
    )

    for bad in (unsigned_token, hs384_token):
        with pytest.raises(HTTPException) as exc_info:
            decode_token_for_use(bad, "access")
        assert exc_info.value.status_code == 401
        assert exc_info.value.detail == "Invalid or expired token"


def test_rejects_future_nbf_and_missing_or_invalid_claims(monkeypatch):
    _with_jwt_settings(monkeypatch)
    sid = str(uuid4())
    future_exp = int((datetime.now(timezone.utc) + timedelta(minutes=20)).timestamp())
    future_nbf = int((datetime.now(timezone.utc) + timedelta(minutes=10)).timestamp())

    nbf_token = jwt.encode(
        {"id": 7, "sid": sid, "token_use": "access", "exp": future_exp, "nbf": future_nbf},
        SYNTHETIC_JWT_KEY,
        algorithm="HS256",
    )
    no_exp = jwt.encode(
        {"id": 7, "sid": sid, "token_use": "access"},
        SYNTHETIC_JWT_KEY,
        algorithm="HS256",
    )
    bool_id = jwt.encode(
        {"id": True, "sid": sid, "token_use": "access", "exp": future_exp},
        SYNTHETIC_JWT_KEY,
        algorithm="HS256",
    )
    bad_sid = jwt.encode(
        {"id": 7, "sid": "not-a-uuid", "token_use": "access", "exp": future_exp},
        SYNTHETIC_JWT_KEY,
        algorithm="HS256",
    )
    float_exp = jwt.encode(
        {"id": 7, "sid": sid, "token_use": "access", "exp": float(future_exp) + 0.5},
        SYNTHETIC_JWT_KEY,
        algorithm="HS256",
    )

    for bad in (nbf_token, no_exp, bool_id, bad_sid, float_exp):
        with pytest.raises(HTTPException) as exc_info:
            decode_token_for_use(bad, "access")
        assert exc_info.value.status_code == 401
        assert exc_info.value.detail == "Invalid or expired token"


def test_rejects_access_as_refresh_and_refresh_as_access(monkeypatch):
    _with_jwt_settings(monkeypatch)
    _freeze_jose_vector_clock(monkeypatch)
    with pytest.raises(HTTPException) as exc_a:
        decode_token_for_use(JOSE_SYNTHETIC_ACCESS_TOKEN, "refresh")
    assert exc_a.value.status_code == 401

    with pytest.raises(HTTPException) as exc_r:
        decode_token_for_use(JOSE_SYNTHETIC_REFRESH_TOKEN, "access")
    assert exc_r.value.status_code == 401
