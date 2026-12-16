"""HU-068-T02.3: JWT claim boundaries and session ownership."""

from datetime import datetime, timedelta
from uuid import uuid4
import base64
import json

import pytest
import jwt

from app.core.roles import UserRole
from app.models.refresh_session_model import RefreshSession
from app.models.user_model import User
from app.services.auth_service import AuthService

from tests.test_token_purpose_and_sessions import (
    api,
    user,
    PASSWORD,
    ME,
    REFRESH,
    _login,
    _bearer,
    _refresh,
    _craft,
    _db_refresh_session,
    _logout,
    _snapshot,
)


@pytest.fixture
def other_user(db_session):
    account = User(
        name="Other synthetic account",
        email=f"other-{uuid4().hex}@test.local",
        password=AuthService().hash_password(PASSWORD),
        role=UserRole.USER,
        active=True,
    )
    db_session.add(account)
    db_session.flush()
    return account


@pytest.mark.parametrize(
    "invalid_id",
    [True, 1.5, -1, 0, 2147483648, {"invalid": 1}],
    ids=[
        "boolean",
        "decimal",
        "negative",
        "zero",
        "overflow",
        "object",
    ],
)
@pytest.mark.parametrize("purpose", ["access", "refresh"])
def test_invalid_identity_rejected(
    api, db_session, user, invalid_id, purpose
):
    claims = {
        "id": invalid_id,
        "role": user.role,
        "token_use": purpose,
    }

    if purpose == "refresh":
        claims["jti"] = _db_refresh_session(db_session, user)

    token = _craft(claims)
    before = _snapshot(db_session)

    if purpose == "access":
        result = api.get(ME, headers=_bearer(token))
    else:
        result = _refresh(api, token)

    assert result.status_code == 401

    unchanged = _snapshot(db_session) == before
    assert unchanged


@pytest.mark.parametrize(
    "invalid_exp",
    [
        "invalid",
        True,
        None,
        {"invalid": 1},
        [],
    ],
    ids=["string", "boolean", "null", "object", "array"],
)
@pytest.mark.parametrize("purpose", ["access", "refresh"])
def test_invalid_expiration_type_rejected(
    api, db_session, user, invalid_exp, purpose
):
    claims = {
        "id": str(user.id),
        "role": user.role,
        "token_use": purpose,
        "exp": invalid_exp,
    }

    if purpose == "refresh":
        claims["jti"] = _db_refresh_session(db_session, user)

    token = _craft(claims)
    before = _snapshot(db_session)

    if purpose == "access":
        result = api.get(ME, headers=_bearer(token))
    else:
        result = _refresh(api, token)

    assert result.status_code == 401

    unchanged = _snapshot(db_session) == before
    assert unchanged


@pytest.mark.parametrize(
    "invalid_jti",
    ["not-a-uuid", "", 123, {"invalid": 1}],
    ids=["malformed", "empty", "numeric", "object"],
)
def test_invalid_refresh_identifier_rejected(
    api, db_session, user, invalid_jti
):
    token = _craft({
        "id": str(user.id),
        "role": user.role,
        "token_use": "refresh",
        "jti": invalid_jti,
    })

    before = _snapshot(db_session)
    result = _refresh(api, token)

    assert result.status_code == 401

    unchanged = _snapshot(db_session) == before
    assert unchanged


def test_refresh_rejects_session_owned_by_another_user(
    api, db_session, user, other_user
):
    jti = _db_refresh_session(db_session, other_user)

    token = _craft({
        "id": str(user.id),
        "role": user.role,
        "token_use": "refresh",
        "jti": jti,
    })

    before = _snapshot(db_session)

    assert _refresh(api, token).status_code == 401

    unchanged = _snapshot(db_session) == before
    assert unchanged


def test_rotated_refresh_preserves_purpose_and_new_identifier(
    api, user
):
    _, original = _login(api, user)

    result = _refresh(api, original)
    assert result.status_code == 200

    replacement = result.cookies.get("refresh_token")
    assert bool(replacement)

    original_claims = jwt.decode(original, options={"verify_signature": False})
    new_claims = jwt.decode(replacement, options={"verify_signature": False})

    correct_purpose = new_claims.get("token_use") == "refresh"
    new_identifier = new_claims["jti"] != original_claims["jti"]

    assert correct_purpose
    assert new_identifier

    assert _refresh(api, original).status_code == 401
    assert _refresh(api, replacement).status_code == 200


def test_refresh_uses_current_database_role(api, db_session, user):
    _, original = _login(api, user)

    user.role = UserRole.ADMIN
    db_session.flush()

    result = _refresh(api, original)
    assert result.status_code == 200

    access = result.json()["token"]
    refresh = result.cookies.get("refresh_token")

    assert bool(refresh)

    access_claims = jwt.decode(access, options={"verify_signature": False})
    refresh_claims = jwt.decode(refresh, options={"verify_signature": False})

    access_role_ok = access_claims.get("role") == user.role
    refresh_role_ok = refresh_claims.get("role") == user.role

    assert access_role_ok
    assert refresh_role_ok


def test_logout_with_access_purpose_cannot_revoke_refresh(
    api, db_session, user
):
    jti = _db_refresh_session(db_session, user)

    token = _craft({
        "id": str(user.id),
        "role": user.role,
        "token_use": "access",
        "jti": jti,
    })

    before = _snapshot(db_session)

    assert _logout(api, token).status_code == 200

    unchanged = _snapshot(db_session) == before
    assert unchanged


def test_logout_cannot_revoke_another_users_session(
    api, db_session, user, other_user
):
    jti = _db_refresh_session(db_session, other_user)

    token = _craft({
        "id": str(user.id),
        "role": user.role,
        "token_use": "refresh",
        "jti": jti,
    })

    before = _snapshot(db_session)

    assert _logout(api, token).status_code == 200

    unchanged = _snapshot(db_session) == before
    assert unchanged


def test_unsigned_refresh_with_other_valid_claims_is_rejected(
    api, db_session, user
):
    jti = _db_refresh_session(db_session, user)

    def encode(data):
        return base64.urlsafe_b64encode(
            json.dumps(data).encode()
        ).rstrip(b"=").decode()

    header = encode({"alg": "none", "typ": "JWT"})

    expiration = int(
        (datetime.utcnow() + timedelta(minutes=5)).timestamp()
    )

    payload = encode({
        "id": str(user.id),
        "role": user.role,
        "token_use": "refresh",
        "jti": jti,
        "exp": expiration,
    })

    token = f"{header}.{payload}."

    before = _snapshot(db_session)

    assert _refresh(api, token).status_code == 401

    unchanged = _snapshot(db_session) == before
    assert unchanged