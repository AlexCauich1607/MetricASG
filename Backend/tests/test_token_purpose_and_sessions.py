"""HU-068-T01D: reproduccion automatizada de SEC-04 / SEC-05 / SEC-06.

Las pruebas codifican la POLITICA OBJETIVO propuesta (no el comportamiento
actual). En T01D se espera que fallen (RED) donde exista el defecto y que
pasen los controles que documentan comportamiento ya correcto.

Politica objetivo usada como oraculo:
- Claim obligatorio token_use = "access" | "refresh".
- exp e id obligatorios; jti obligatorio en refresh.
- JWT sin finalidad (anteriores): rechazo (401).
- Refresh invalido/malformado/expirado: HTTP 401 controlado, sin crear ni
  modificar sesiones.
- Cambio de contrasena correcto: revoca TODAS las sesiones de renovacion del
  usuario. Contrasena anterior incorrecta: no revoca nada.
- Access tokens ya emitidos conservan su expiracion (siguen validos).
- Logout idempotente.

Seguridad de las pruebas: nunca se imprimen tokens, cookies, hashes ni
contrasenas; los mensajes de aserciones solo contienen codigos HTTP y nombres
de claims. Se usa un TestClient con raise_server_exceptions=False para que un
error 500 se observe como HTTP 500 y no como excepcion de la prueba.
"""

from datetime import datetime, timedelta
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
import jwt

from app.core.config import settings
from app.core.roles import UserRole
from app.main import app
from app.models.auth_session_model import AuthSession
from app.models.refresh_session_model import RefreshSession
from app.models.user_model import User
from app.services.auth_service import AuthService

PASSWORD = "Synthetic-Pass-1!"
NEW_PASSWORD = "Synthetic-NewPass-2!"
ME = "/api/users/profile/me"  # endpoint protegido por access token
REFRESH = "/api/auth/refresh-token"


# ------------------------------------------------------------------ helpers
@pytest.fixture
def api(client):
    """Cliente que no propaga excepciones del servidor (500 observable)."""
    with TestClient(app, raise_server_exceptions=False) as c:
        yield c


@pytest.fixture
def user(db_session):
    u = User(
        name="Token Test",
        email=f"tok-{uuid4().hex}@test.local",
        password=AuthService().hash_password(PASSWORD),
        role=UserRole.USER,
        active=True,
    )
    db_session.add(u)
    db_session.flush()
    return u


def _login(api, user, password=PASSWORD):
    api.cookies.clear()
    r = api.post("/api/auth/login", json={"email": user.email, "password": password})
    assert r.status_code == 200, f"login failed (env/auth): {r.status_code}"
    access = r.json()["access_token"]
    refresh = r.cookies.get("refresh_token")
    assert refresh, "login did not set refresh cookie"
    api.cookies.clear()
    return access, refresh


def _bearer(token):
    return {"Authorization": f"Bearer {token}"}


def _refresh(api, refresh_token):
    api.cookies.clear()
    return api.post(REFRESH, headers={"Cookie": f"refresh_token={refresh_token}"})


def _craft(claims, key=None, algorithm=None, expires_in=600, include_exp=True):
    payload = dict(claims)
    if include_exp and "exp" not in payload:
        payload["exp"] = datetime.utcnow() + timedelta(seconds=expires_in)
    return jwt.encode(
        payload,
        key or settings.jwt_secret_key,
        algorithm=algorithm or settings.jwt_algorithm,
    )


def _sessions(db, user_id):
    rows = (
        db.query(RefreshSession)
        .filter(RefreshSession.user_id == user_id)
        .order_by(RefreshSession.id)
        .all()
    )
    return [(r.id, r.jti, r.revoked_at) for r in rows]


def _snapshot(db):
    db.expire_all()
    return sorted(
        (r.id, r.user_id, r.revoked_at, r.expires_at)
        for r in db.query(RefreshSession).all()
    )


def _db_refresh_session(db, user, *, revoked=False, expired=False):
    jti = str(uuid4())
    expires_at = datetime.utcnow() + (timedelta(days=-1) if expired else timedelta(days=1))
    revoked_at = datetime.utcnow() if revoked else None
    auth_session = AuthSession(
        sid=str(uuid4()),
        user_id=user.id,
        expires_at=expires_at,
        revoked_at=revoked_at,
    )
    db.add(auth_session)
    db.flush()
    db.add(
        RefreshSession(
            auth_session_id=auth_session.id,
            user_id=user.id,
            jti=jti,
            expires_at=expires_at,
            revoked_at=revoked_at,
        )
    )
    db.flush()
    return jti


# ============================================================ SEC-04 (finalidad)
def test_sec04_login_access_token_carries_token_use_access(api, user):
    access, _ = _login(api, user)
    claims = jwt.decode(access, options={"verify_signature": False})
    assert claims.get("token_use") == "access", f"claims present: {sorted(claims)}"


def test_sec04_login_refresh_token_carries_token_use_refresh_and_jti(api, user):
    _, refresh = _login(api, user)
    claims = jwt.decode(refresh, options={"verify_signature": False})
    assert claims.get("token_use") == "refresh", f"claims present: {sorted(claims)}"
    assert claims.get("jti"), "refresh token without jti"


def test_sec04_control_login_access_token_is_accepted(api, user):
    access, _ = _login(api, user)
    assert api.get(ME, headers=_bearer(access)).status_code == 200


def test_sec04_refresh_token_rejected_as_bearer(api, user):
    _, refresh = _login(api, user)
    status = api.get(ME, headers=_bearer(refresh)).status_code
    assert status == 401, f"refresh token used as access credential -> HTTP {status}"


def test_sec04_token_use_refresh_rejected_as_bearer_even_if_crafted(api, user):
    tok = _craft({"id": str(user.id), "role": user.role, "token_use": "refresh", "jti": str(uuid4())})
    status = api.get(ME, headers=_bearer(tok)).status_code
    assert status == 401, f"HTTP {status}"


def test_sec04_legacy_access_token_without_token_use_rejected(api, user):
    tok = _craft({"id": str(user.id), "role": user.role})
    status = api.get(ME, headers=_bearer(tok)).status_code
    assert status == 401, f"access JWT without token_use -> HTTP {status}"


def test_sec04_access_token_without_exp_rejected(api, user):
    tok = _craft({"id": str(user.id), "role": user.role, "token_use": "access"}, include_exp=False)
    status = api.get(ME, headers=_bearer(tok)).status_code
    assert status == 401, f"access JWT without exp -> HTTP {status}"


def test_sec04_access_token_without_id_rejected(api, user):
    tok = _craft({"role": user.role, "token_use": "access"})
    assert api.get(ME, headers=_bearer(tok)).status_code == 401


def test_sec04_access_token_with_non_numeric_id_rejected(api, user):
    tok = _craft({"id": "not-a-number", "role": user.role, "token_use": "access"})
    status = api.get(ME, headers=_bearer(tok)).status_code
    assert status == 401, f"non numeric id -> HTTP {status}"


def test_sec04_access_token_with_invalid_token_use_rejected(api, user):
    tok = _craft({"id": str(user.id), "role": user.role, "token_use": "other"})
    status = api.get(ME, headers=_bearer(tok)).status_code
    assert status == 401, f"HTTP {status}"


def test_sec04_control_access_token_rejected_as_refresh_cookie(api, user):
    access, _ = _login(api, user)
    assert _refresh(api, access).status_code == 401


def test_sec04_refresh_endpoint_rejects_token_use_access_with_valid_session(api, db_session, user):
    jti = _db_refresh_session(db_session, user)
    tok = _craft({"id": str(user.id), "role": user.role, "token_use": "access", "jti": jti})
    status = _refresh(api, tok).status_code
    assert status == 401, f"access-purposed JWT accepted at refresh -> HTTP {status}"


def test_sec04_refresh_endpoint_rejects_legacy_refresh_without_token_use(api, db_session, user):
    jti = _db_refresh_session(db_session, user)
    tok = _craft({"id": str(user.id), "role": user.role, "jti": jti})
    status = _refresh(api, tok).status_code
    assert status == 401, f"refresh JWT without token_use -> HTTP {status}"


def test_sec04_refresh_endpoint_rejects_refresh_without_jti(api, user):
    tok = _craft({"id": str(user.id), "role": user.role, "token_use": "refresh"})
    assert _refresh(api, tok).status_code == 401


def test_sec04_refresh_endpoint_rejects_refresh_without_exp(api, db_session, user):
    jti = _db_refresh_session(db_session, user)
    tok = _craft({"id": str(user.id), "role": user.role, "token_use": "refresh", "jti": jti}, include_exp=False)
    status = _refresh(api, tok).status_code
    assert status == 401, f"refresh JWT without exp -> HTTP {status}"


def test_sec04_control_login_refresh_rotation_still_works(api, user):
    _, refresh = _login(api, user)
    r = _refresh(api, refresh)
    assert r.status_code == 200
    assert r.json().get("token"), "no access token in refresh response body"
    assert "refresh_token" not in r.json()


def test_sec04_refreshed_access_token_carries_token_use_access(api, user):
    _, refresh = _login(api, user)
    r = _refresh(api, refresh)
    assert r.status_code == 200
    assert jwt.decode(r.json()["token"], options={"verify_signature": False}).get("token_use") == "access"


# ============================================================ SEC-05 (password)
def _two_sessions(api, db_session, user):
    access_a, refresh_a = _login(api, user)
    access_b, refresh_b = _login(api, user)
    active = [s for s in _sessions(db_session, user.id) if s[2] is None]
    assert len(active) == 2, f"expected 2 active sessions, got {len(active)}"
    return access_a, refresh_a, refresh_b


def _change_password(api, access, old, new):
    api.cookies.clear()
    return api.post(
        "/api/auth/change-password",
        headers=_bearer(access),
        json={"bf_password": old, "new_password": new},
    )


def test_sec05_password_change_revokes_all_prior_sessions_in_db(api, db_session, user):
    access, _, _ = _two_sessions(api, db_session, user)
    assert _change_password(api, access, PASSWORD, NEW_PASSWORD).status_code == 200
    db_session.expire_all()
    still_active = [s for s in _sessions(db_session, user.id) if s[2] is None]
    assert not still_active, f"{len(still_active)} refresh session(s) still active after password change"


def test_sec05_prior_session_a_cannot_refresh_after_password_change(api, db_session, user):
    access, refresh_a, _ = _two_sessions(api, db_session, user)
    assert _change_password(api, access, PASSWORD, NEW_PASSWORD).status_code == 200
    status = _refresh(api, refresh_a).status_code
    assert status == 401, f"session A refresh after password change -> HTTP {status}"


def test_sec05_prior_session_b_cannot_refresh_after_password_change(api, db_session, user):
    access, _, refresh_b = _two_sessions(api, db_session, user)
    assert _change_password(api, access, PASSWORD, NEW_PASSWORD).status_code == 200
    status = _refresh(api, refresh_b).status_code
    assert status == 401, f"session B refresh after password change -> HTTP {status}"


def test_sec05_control_existing_access_token_survives_password_change(api, db_session, user):
    """Historical SEC-05 expected 200; superseded by DEC-R02-01 / IF12-38 (must return 401)."""
    access, _, _ = _two_sessions(api, db_session, user)
    assert _change_password(api, access, PASSWORD, NEW_PASSWORD).status_code == 200
    assert api.get(ME, headers=_bearer(access)).status_code == 401


def test_sec05_control_new_login_and_refresh_work_after_password_change(api, db_session, user):
    access, _, _ = _two_sessions(api, db_session, user)
    assert _change_password(api, access, PASSWORD, NEW_PASSWORD).status_code == 200
    _, new_refresh = _login(api, user, password=NEW_PASSWORD)
    assert _refresh(api, new_refresh).status_code == 200


def test_sec05_control_wrong_old_password_does_not_revoke_sessions(api, db_session, user):
    access, refresh_a, refresh_b = _two_sessions(api, db_session, user)
    before = _snapshot(db_session)
    r = _change_password(api, access, "Wrong-Old-Pass-9!", NEW_PASSWORD)
    assert r.status_code == 401
    assert _snapshot(db_session) == before, "sessions modified by a failed password change"
    assert _refresh(api, refresh_a).status_code == 200
    assert _refresh(api, refresh_b).status_code == 200


def test_sec05_control_wrong_old_password_keeps_old_password_valid(api, db_session, user):
    access, _, _ = _two_sessions(api, db_session, user)
    assert _change_password(api, access, "Wrong-Old-Pass-9!", NEW_PASSWORD).status_code == 401
    _login(api, user)  # la contrasena original sigue siendo valida


# ============================================================ SEC-06 (refresh invalido)
def _assert_controlled_401_without_session_changes(api, db_session, token):
    before = _snapshot(db_session)
    status = _refresh(api, token).status_code
    after = _snapshot(db_session)
    assert status == 401, f"HTTP {status} (expected controlled 401)"
    assert after == before, "refresh_sessions changed by an invalid refresh request"


def test_sec06_control_missing_cookie_returns_401(api):
    api.cookies.clear()
    assert api.post(REFRESH).status_code == 401


@pytest.mark.parametrize("garbage", ["not-a-jwt", "a.b.c", "x" * 40, "eyJhbGciOiJIUzI1NiJ9.e30.invalid"])
def test_sec06_malformed_refresh_returns_controlled_401(api, db_session, user, garbage):
    _assert_controlled_401_without_session_changes(api, db_session, garbage)


def test_sec06_refresh_signed_with_wrong_key_returns_401(api, db_session, user):
    jti = _db_refresh_session(db_session, user)
    tok = _craft({"id": str(user.id), "role": user.role, "token_use": "refresh", "jti": jti},
                 key="a-different-synthetic-signing-key-0123456789")
    _assert_controlled_401_without_session_changes(api, db_session, tok)


def test_sec06_expired_refresh_jwt_returns_controlled_401(api, db_session, user):
    jti = _db_refresh_session(db_session, user)
    tok = _craft({"id": str(user.id), "role": user.role, "token_use": "refresh", "jti": jti,
                  "exp": datetime.utcnow() - timedelta(minutes=5)})
    _assert_controlled_401_without_session_changes(api, db_session, tok)


def test_sec06_refresh_with_non_numeric_id_returns_controlled_401(api, db_session, user):
    jti = _db_refresh_session(db_session, user)
    tok = _craft({"id": "abc", "role": user.role, "token_use": "refresh", "jti": jti})
    _assert_controlled_401_without_session_changes(api, db_session, tok)


def test_sec06_refresh_without_id_returns_controlled_401(api, db_session, user):
    jti = _db_refresh_session(db_session, user)
    tok = _craft({"role": user.role, "token_use": "refresh", "jti": jti})
    _assert_controlled_401_without_session_changes(api, db_session, tok)


def test_sec06_unsigned_alg_none_refresh_returns_controlled_401(api, db_session, user):
    import base64, json
    def b64(d):
        return base64.urlsafe_b64encode(json.dumps(d).encode()).rstrip(b"=").decode()
    tok = f"{b64({'alg': 'none', 'typ': 'JWT'})}.{b64({'id': str(user.id), 'token_use': 'refresh', 'jti': str(uuid4())})}."
    _assert_controlled_401_without_session_changes(api, db_session, tok)


def test_sec06_control_unknown_jti_returns_401(api, db_session, user):
    tok = _craft({"id": str(user.id), "role": user.role, "token_use": "refresh", "jti": str(uuid4())})
    _assert_controlled_401_without_session_changes(api, db_session, tok)


def test_sec06_control_revoked_session_returns_401(api, db_session, user):
    jti = _db_refresh_session(db_session, user, revoked=True)
    tok = _craft({"id": str(user.id), "role": user.role, "token_use": "refresh", "jti": jti})
    _assert_controlled_401_without_session_changes(api, db_session, tok)


def test_sec06_control_expired_db_session_returns_401(api, db_session, user):
    jti = _db_refresh_session(db_session, user, expired=True)
    tok = _craft({"id": str(user.id), "role": user.role, "token_use": "refresh", "jti": jti})
    _assert_controlled_401_without_session_changes(api, db_session, tok)


# ============================================================ logout idempotente
def _logout(api, refresh_token=None):
    api.cookies.clear()
    headers = {"Cookie": f"refresh_token={refresh_token}"} if refresh_token else {}
    return api.post("/api/auth/logout", headers=headers)


def test_logout_is_idempotent_for_same_session(api, db_session, user):
    _, refresh = _login(api, user)
    assert _logout(api, refresh).status_code == 200
    assert _logout(api, refresh).status_code == 200
    db_session.expire_all()
    assert all(s[2] is not None for s in _sessions(db_session, user.id))


def test_logout_without_cookie_or_with_garbage_returns_200(api):
    assert _logout(api).status_code == 200
    assert _logout(api, "not-a-jwt").status_code == 200


def test_logout_revokes_session_so_refresh_fails(api, user):
    _, refresh = _login(api, user)
    assert _logout(api, refresh).status_code == 200
    assert _refresh(api, refresh).status_code == 401
