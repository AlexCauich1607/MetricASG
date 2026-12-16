"""IF12-38 / GATE-R02-B2-A.1: persistent logical sessions (AuthSession) and access JWT revocation."""

from datetime import datetime, timedelta
from uuid import UUID, uuid4

import pytest
import jwt

from app.core.roles import UserRole
from app.models.auth_session_model import AuthSession
from app.models.refresh_session_model import RefreshSession
from app.models.user_model import User
from app.services.admin_service import AdminService
from app.services.auth_service import AuthService

from tests.test_token_purpose_and_sessions import (
    ME,
    NEW_PASSWORD,
    PASSWORD,
    _bearer,
    _change_password,
    _craft,
    _login,
    _logout,
    _refresh,
    api,
    user,
)


@pytest.fixture
def other_user(db_session):
    account = User(
        name="Other IF12-38",
        email=f"if12-38-other-{uuid4().hex}@test.local",
        password=AuthService().hash_password(PASSWORD),
        role=UserRole.USER,
        active=True,
    )
    db_session.add(account)
    db_session.flush()
    return account


@pytest.fixture
def admin_user(db_session):
    account = User(
        name="Admin IF12-38",
        email=f"if12-38-admin-{uuid4().hex}@test.local",
        password=AuthService().hash_password(PASSWORD),
        role=UserRole.ADMIN,
        active=True,
    )
    db_session.add(account)
    db_session.flush()
    return account


# ============================================================ A. Login y SID
def test_login_issues_valid_sid_and_links_refresh_session(api, db_session, user):
    access, refresh = _login(api, user)
    access_claims = jwt.decode(access, options={"verify_signature": False})
    refresh_claims = jwt.decode(refresh, options={"verify_signature": False})

    sid = access_claims.get("sid")
    assert isinstance(sid, str) and len(sid) == 36
    assert str(UUID(sid)) == sid

    auth_session = db_session.query(AuthSession).filter_by(sid=sid).first()
    assert auth_session is not None
    assert auth_session.user_id == user.id
    assert auth_session.revoked_at is None

    refresh_session = (
        db_session.query(RefreshSession)
        .filter_by(jti=refresh_claims["jti"])
        .first()
    )
    assert refresh_session is not None
    assert refresh_session.auth_session_id == auth_session.id


def test_two_logins_create_independent_sids(api, db_session, user):
    access_1, _ = _login(api, user)
    access_2, _ = _login(api, user)

    sid_1 = jwt.decode(access_1, options={"verify_signature": False})["sid"]
    sid_2 = jwt.decode(access_2, options={"verify_signature": False})["sid"]

    assert sid_1 != sid_2
    assert (
        db_session.query(AuthSession)
        .filter(AuthSession.user_id == user.id, AuthSession.revoked_at.is_(None))
        .count()
        == 2
    )


# ============================================================ B. Refresh
def test_refresh_preserves_sid_rotates_jti_and_keeps_prior_access_valid(api, user):
    access_1, refresh_1 = _login(api, user)
    sid_1 = jwt.decode(access_1, options={"verify_signature": False})["sid"]
    jti_1 = jwt.decode(refresh_1, options={"verify_signature": False})["jti"]

    res = _refresh(api, refresh_1)
    assert res.status_code == 200

    access_2 = res.json()["token"]
    refresh_2 = res.cookies.get("refresh_token")
    assert refresh_2

    sid_2 = jwt.decode(access_2, options={"verify_signature": False})["sid"]
    jti_2 = jwt.decode(refresh_2, options={"verify_signature": False})["jti"]

    assert sid_2 == sid_1
    assert jti_2 != jti_1
    assert _refresh(api, refresh_1).status_code == 401
    assert api.get(ME, headers=_bearer(access_1)).status_code == 200
    assert api.get(ME, headers=_bearer(access_2)).status_code == 200


def test_refresh_rejects_revoked_logical_session_without_reactivation(
    api, db_session, user
):
    _, refresh = _login(api, user)
    jti = jwt.decode(refresh, options={"verify_signature": False})["jti"]
    rs = db_session.query(RefreshSession).filter_by(jti=jti).first()
    auth_session = db_session.get(AuthSession, rs.auth_session_id)
    auth_session.revoked_at = datetime.utcnow()
    db_session.flush()

    assert _refresh(api, refresh).status_code == 401
    db_session.refresh(auth_session)
    assert auth_session.revoked_at is not None


# ============================================================ C. Autorizacion
def test_access_jwt_without_sid_rejected(api, user):
    tok = _craft({"id": str(user.id), "role": user.role, "token_use": "access"})
    assert api.get(ME, headers=_bearer(tok)).status_code == 401


def test_access_jwt_with_nonexistent_sid_rejected(api, user):
    tok = _craft({
        "id": str(user.id),
        "role": user.role,
        "token_use": "access",
        "sid": str(uuid4()),
    })
    assert api.get(ME, headers=_bearer(tok)).status_code == 401


def test_access_jwt_with_revoked_sid_rejected(api, db_session, user):
    access, _ = _login(api, user)
    sid = jwt.decode(access, options={"verify_signature": False})["sid"]
    auth_session = db_session.query(AuthSession).filter_by(sid=sid).first()
    auth_session.revoked_at = datetime.utcnow()
    db_session.flush()

    assert api.get(ME, headers=_bearer(access)).status_code == 401


def test_access_jwt_with_other_users_sid_rejected(api, user, other_user):
    other_access, _ = _login(api, other_user)
    other_sid = jwt.decode(other_access, options={"verify_signature": False})["sid"]

    forged = _craft({
        "id": str(user.id),
        "role": user.role,
        "token_use": "access",
        "sid": other_sid,
    })
    assert api.get(ME, headers=_bearer(forged)).status_code == 401


def test_deactivated_user_revokes_sessions_and_prevents_resurrection(
    api, db_session, user, admin_user
):
    access, refresh = _login(api, user)
    assert api.get(ME, headers=_bearer(access)).status_code == 200

    AdminService().change_user_state(
        user.id, db_session, actor_id=admin_user.id, desired_active=False
    )
    assert api.get(ME, headers=_bearer(access)).status_code == 401
    assert _refresh(api, refresh).status_code == 401

    AdminService().change_user_state(
        user.id, db_session, actor_id=admin_user.id, desired_active=True
    )
    assert api.get(ME, headers=_bearer(access)).status_code == 401
    assert _refresh(api, refresh).status_code == 401


def test_expired_or_wrong_purpose_access_jwt_rejected(api, user):
    access, _ = _login(api, user)
    sid = jwt.decode(access, options={"verify_signature": False})["sid"]

    expired = _craft({
        "id": str(user.id),
        "role": user.role,
        "token_use": "access",
        "sid": sid,
        "exp": datetime.utcnow() - timedelta(minutes=5),
    })
    wrong_use = _craft({
        "id": str(user.id),
        "role": user.role,
        "token_use": "refresh",
        "jti": str(uuid4()),
        "sid": sid,
    })

    assert api.get(ME, headers=_bearer(expired)).status_code == 401
    assert api.get(ME, headers=_bearer(wrong_use)).status_code == 401


# ============================================================ D. Logout
def test_logout_revokes_only_target_logical_session_and_is_idempotent(api, user):
    access_1, refresh_1 = _login(api, user)
    access_2, refresh_2 = _login(api, user)

    assert api.get(ME, headers=_bearer(access_1)).status_code == 200
    assert _logout(api, refresh_1).status_code == 200

    assert api.get(ME, headers=_bearer(access_1)).status_code == 401
    assert _refresh(api, refresh_1).status_code == 401

    assert api.get(ME, headers=_bearer(access_2)).status_code == 200
    assert _logout(api, refresh_1).status_code == 200
    assert api.get(ME, headers=_bearer(access_2)).status_code == 200
    assert _refresh(api, refresh_2).status_code == 200


# ============================================================ E. Cambio de contrasena
def test_password_change_revokes_all_access_and_refresh_sessions(api, user):
    access_1, refresh_1 = _login(api, user)
    access_2, refresh_2 = _login(api, user)

    assert _change_password(api, access_1, PASSWORD, NEW_PASSWORD).status_code == 200

    assert api.get(ME, headers=_bearer(access_1)).status_code == 401
    assert api.get(ME, headers=_bearer(access_2)).status_code == 401
    assert _refresh(api, refresh_1).status_code == 401
    assert _refresh(api, refresh_2).status_code == 401

    new_access, new_refresh = _login(api, user, password=NEW_PASSWORD)
    assert api.get(ME, headers=_bearer(new_access)).status_code == 200
    assert _refresh(api, new_refresh).status_code == 200


# ============================================================ F. OBS-R02-A1-01 y A1-03
def test_create_token_requires_explicit_valid_sid():
    service = AuthService()
    with pytest.raises(ValueError):
        service.create_token({"id": "1", "role": UserRole.USER.value})
    with pytest.raises(ValueError):
        service.create_token({"id": "1", "role": UserRole.USER.value, "sid": "not-a-uuid"})


def test_logout_with_valid_access_revokes_rotated_refresh_and_sid(api, user):
    access_1, refresh_1 = _login(api, user)
    access_2, refresh_2 = _login(api, user)

    # Refresh wins the race and rotates refresh_1 -> refresh_1b
    res_refresh = _refresh(api, refresh_1)
    assert res_refresh.status_code == 200
    refresh_1b = res_refresh.cookies.get("refresh_token")

    # Logout presents valid access_1 (sid_1) and stale refresh_1
    api.cookies.clear()
    api.cookies.set("refresh_token", refresh_1)
    res_logout = api.post("/api/auth/logout", headers=_bearer(access_1), json={})
    assert res_logout.status_code == 200

    # Both access_1 and rotated refresh_1b are now revoked
    assert api.get(ME, headers=_bearer(access_1)).status_code == 401
    assert _refresh(api, refresh_1b).status_code == 401

    # Session 2 remains completely unaffected
    assert api.get(ME, headers=_bearer(access_2)).status_code == 200
    assert _refresh(api, refresh_2).status_code == 200


def test_logout_with_expired_access_is_idempotent_and_does_not_revoke_other_sessions(api, user):
    access_1, _ = _login(api, user)
    access_2, refresh_2 = _login(api, user)
    sid_1 = jwt.decode(access_1, options={"verify_signature": False})["sid"]

    expired = _craft({
        "id": str(user.id),
        "role": user.role,
        "token_use": "access",
        "sid": sid_1,
        "exp": datetime.utcnow() - timedelta(minutes=5),
    })
    api.cookies.clear()
    assert api.post("/api/auth/logout", headers=_bearer(expired), json={}).status_code == 200
    assert api.get(ME, headers=_bearer(access_2)).status_code == 200
    assert _refresh(api, refresh_2).status_code == 200


def test_logout_with_other_users_sid_cannot_revoke_victim_session(api, user, other_user):
    victim_access, victim_refresh = _login(api, user)
    victim_sid = jwt.decode(victim_access, options={"verify_signature": False})["sid"]

    forged_other = _craft({
        "id": str(other_user.id),
        "role": other_user.role,
        "token_use": "access",
        "sid": victim_sid,
    })
    api.cookies.clear()
    assert api.post("/api/auth/logout", headers=_bearer(forged_other), json={}).status_code == 200
    assert api.get(ME, headers=_bearer(victim_access)).status_code == 200
    assert _refresh(api, victim_refresh).status_code == 200
