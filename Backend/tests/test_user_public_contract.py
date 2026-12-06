"""HU-067-T01C: contrato publico de usuario (SEC-01/02/03).

Pruebas de contrato con API y PostgreSQL reales (fixtures `client` y
`db_session`) y autenticacion real mediante /api/auth/login.

Reglas de seguridad de estas pruebas:
- Nunca se imprime el cuerpo de la respuesta ni valores sensibles.
- Los mensajes de aserciones solo contienen NOMBRES de claves.

Estado esperado en T01: las pruebas de exclusion de credenciales y de
conjunto exacto de claves para register, POST /api/users/ y PUT
/api/users/{id} FALLAN (defecto SEC-01/02/03). Las de status HTTP,
preservacion de campos publicos y el control create-admin PASAN.
"""

from uuid import uuid4

import pytest

from app.core.roles import UserRole
from app.models.user_model import User
from app.services.auth_service import AuthService

ADMIN_PASSWORD = "Synthetic-Admin-Pass-1!"
NEW_USER_PASSWORD = "Synthetic-User-Pass-1!"

# Contrato publico validado: campos de app.models.user_response_model.UserResponse
PUBLIC_USER_KEYS = frozenset({
    "id", "name", "lastname", "position", "email", "phone",
    "profile_photo", "role", "joined", "last_login", "active",
})

CREDENTIAL_MARKERS = ("password", "passwd", "hash", "secret", "token", "credential")


def _keys(response):
    body = response.json()
    assert isinstance(body, dict), "response body is not a JSON object"
    return set(body.keys())


def _credential_keys(keys):
    return sorted(k for k in keys if any(m in k.lower() for m in CREDENTIAL_MARKERS))


def _assert_no_credentials(keys):
    leaked = _credential_keys(keys)
    assert not leaked, f"credential attribute names exposed in response: {leaked}"


def _assert_exact_public_keys(keys):
    extra = sorted(keys - PUBLIC_USER_KEYS)
    missing = sorted(PUBLIC_USER_KEYS - keys)
    assert not extra and not missing, (
        f"response keys differ from public contract; extra={extra} missing={missing}"
    )


def _assert_public_fields_preserved(keys):
    missing = sorted(PUBLIC_USER_KEYS - keys)
    assert not missing, f"legitimate public fields missing: {missing}"


@pytest.fixture
def admin_headers(client, db_session):
    suffix = uuid4().hex
    email = f"contract-admin-{suffix}@test.local"
    admin = User(
        name="Contract Admin",
        email=email,
        password=AuthService().hash_password(ADMIN_PASSWORD),
        role=UserRole.ADMIN,
        active=True,
    )
    db_session.add(admin)
    db_session.flush()

    login = client.post(
        "/api/auth/login",
        json={"email": email, "password": ADMIN_PASSWORD},
    )
    assert login.status_code == 200, f"admin login failed (env/auth): {login.status_code}"
    token = login.json()["access_token"]
    return {"Authorization": f"Bearer {token}"}


@pytest.fixture
def target_user(db_session):
    user = User(
        name="Contract Target",
        email=f"contract-target-{uuid4().hex}@test.local",
        password=AuthService().hash_password(NEW_USER_PASSWORD),
        role=UserRole.USER,
        active=True,
    )
    db_session.add(user)
    db_session.flush()
    return user


def _register(client):
    return client.post(
        "/api/auth/register",
        json={
            "name": "Contract",
            "lastname": "Register",
            "position": "Tester",
            "email": f"contract-register-{uuid4().hex}@test.local",
            "phone": "5550000000",
            "password": NEW_USER_PASSWORD,
        },
    )


def _admin_create_user(client, headers):
    return client.post(
        "/api/users/",
        headers=headers,
        json={
            "name": "Contract Created",
            "lastname": "ByAdmin",
            "email": f"contract-created-{uuid4().hex}@test.local",
            "password": NEW_USER_PASSWORD,
            "role": UserRole.USER.value,
            "active": True,
        },
    )


def _admin_update_user(client, headers, user_id):
    return client.put(
        f"/api/users/{user_id}",
        headers=headers,
        json={"name": "Contract Updated", "lastname": "ByAdmin"},
    )


def _admin_create_admin(client, headers):
    return client.post(
        "/api/auth/create-admin",
        headers=headers,
        json={
            "name": "Contract",
            "lastname": "NewAdmin",
            "email": f"contract-newadmin-{uuid4().hex}@test.local",
            "password": NEW_USER_PASSWORD,
        },
    )


# ---------------------------------------------------------------- SEC-01
def test_sec01_register_status_ok(client):
    assert _register(client).status_code == 200


def test_sec01_register_preserves_public_fields(client):
    response = _register(client)
    assert response.status_code == 200
    _assert_public_fields_preserved(_keys(response))


def test_sec01_register_response_excludes_credentials(client):
    response = _register(client)
    assert response.status_code == 200
    _assert_no_credentials(_keys(response))


def test_sec01_register_response_exact_public_keys(client):
    response = _register(client)
    assert response.status_code == 200
    _assert_exact_public_keys(_keys(response))


# ---------------------------------------------------------------- SEC-02
def test_sec02_admin_create_user_status_ok(client, admin_headers):
    assert _admin_create_user(client, admin_headers).status_code == 200


def test_sec02_admin_create_user_preserves_public_fields(client, admin_headers):
    response = _admin_create_user(client, admin_headers)
    assert response.status_code == 200
    _assert_public_fields_preserved(_keys(response))


def test_sec02_admin_create_user_response_excludes_credentials(client, admin_headers):
    response = _admin_create_user(client, admin_headers)
    assert response.status_code == 200
    _assert_no_credentials(_keys(response))


def test_sec02_admin_create_user_response_exact_public_keys(client, admin_headers):
    response = _admin_create_user(client, admin_headers)
    assert response.status_code == 200
    _assert_exact_public_keys(_keys(response))


# ---------------------------------------------------------------- SEC-03
def test_sec03_admin_update_user_status_ok(client, admin_headers, target_user):
    assert _admin_update_user(client, admin_headers, target_user.id).status_code == 200


def test_sec03_admin_update_user_preserves_public_fields(client, admin_headers, target_user):
    response = _admin_update_user(client, admin_headers, target_user.id)
    assert response.status_code == 200
    _assert_public_fields_preserved(_keys(response))


def test_sec03_admin_update_user_response_excludes_credentials(client, admin_headers, target_user):
    response = _admin_update_user(client, admin_headers, target_user.id)
    assert response.status_code == 200
    _assert_no_credentials(_keys(response))


def test_sec03_admin_update_user_response_exact_public_keys(client, admin_headers, target_user):
    response = _admin_update_user(client, admin_headers, target_user.id)
    assert response.status_code == 200
    _assert_exact_public_keys(_keys(response))


# ------------------------------------------------- control: create-admin
def test_control_create_admin_response_matches_public_contract(client, admin_headers):
    response = _admin_create_admin(client, admin_headers)
    assert response.status_code == 200
    keys = _keys(response)
    _assert_no_credentials(keys)
    _assert_exact_public_keys(keys)
