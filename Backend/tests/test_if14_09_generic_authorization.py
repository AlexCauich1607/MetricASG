"""IF14-09 / DEC-R02-04: explicit deny-by-default authorization on BaseController."""

from uuid import uuid4

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.controllers.base_controller import AccessPolicy, BaseController
from app.core.roles import UserRole
from app.models.company_sector_model import CompanySector
from app.models.user_model import User
from app.services.auth_service import AuthService

PASSWORD = "Test-Password-123!"

CATALOG_PREFIXES = [
    "/api/ambits",
    "/api/ambit-components",
    "/api/company-sectors",
    "/api/company-sizes",
    "/api/feedback-ambit",
    "/api/indicators",
    "/api/indicator-answers",
    "/api/maturity-levels",
    "/api/maturity-levels-score-range",
]

EVALUATION_GENERIC_PREFIXES = [
    "/api/evaluations",
    "/api/evaluation-ambit-scores",
    "/api/evaluation-indicator-response",
]


def _create_user_and_token(client, db_session, role: UserRole) -> str:
    email = f"if1409-{role.value}-{uuid4().hex}@test.local"
    account = User(
        name=f"IF1409 {role.value}",
        email=email,
        password=AuthService().hash_password(PASSWORD),
        role=role,
        active=True,
    )
    db_session.add(account)
    db_session.flush()
    res = client.post("/api/auth/login", json={"email": email, "password": PASSWORD})
    assert res.status_code == 200
    return res.json()["access_token"]


def test_base_controller_denies_all_operations_by_default(db_session):
    class UnconfiguredController(BaseController):
        model = CompanySector
        prefix = "unconfigured-sectors"

    ctrl = UnconfiguredController()
    assert ctrl.read_policy is AccessPolicy.DENY
    assert ctrl.read_all_policy is AccessPolicy.DENY
    assert ctrl.create_policy is AccessPolicy.DENY
    assert ctrl.update_policy is AccessPolicy.DENY
    assert ctrl.delete_policy is AccessPolicy.DENY

    mini_app = FastAPI()
    mini_app.include_router(ctrl.router)
    from app.database.database import get_db
    from app.services.token_service import get_current_user, require_admin

    fake_admin = User(id=999999, name="Admin", email="a@test.local", password="x", role=UserRole.ADMIN, active=True)
    mini_app.dependency_overrides[get_db] = lambda: db_session
    mini_app.dependency_overrides[get_current_user] = lambda: fake_admin
    mini_app.dependency_overrides[require_admin] = lambda: fake_admin

    tc = TestClient(mini_app)
    assert tc.get("/api/unconfigured-sectors/").status_code == 403
    assert tc.get("/api/unconfigured-sectors/1").status_code == 403
    assert tc.post("/api/unconfigured-sectors/", json={"name": "Test"}).status_code == 403
    assert tc.put("/api/unconfigured-sectors/1", json={"name": "Test"}).status_code == 403
    assert tc.delete("/api/unconfigured-sectors/1").status_code == 403


@pytest.mark.parametrize("prefix", CATALOG_PREFIXES)
def test_global_catalog_read_authenticated_and_write_admin_only(client, db_session, prefix):
    user_token = _create_user_and_token(client, db_session, UserRole.USER)
    user_headers = {"Authorization": f"Bearer {user_token}"}

    # Unauthenticated rejected
    assert client.get(f"{prefix}/").status_code == 401
    assert client.post(f"{prefix}/", json={}).status_code == 401

    # Authenticated user can read list
    assert client.get(f"{prefix}/", headers=user_headers).status_code == 200

    # Authenticated non-admin cannot write
    assert client.post(f"{prefix}/", headers=user_headers, json={}).status_code == 403
    assert client.put(f"{prefix}/1", headers=user_headers, json={}).status_code == 403
    assert client.delete(f"{prefix}/1", headers=user_headers).status_code == 403


def test_global_catalog_admin_can_create_and_delete(client, db_session):
    admin_token = _create_user_and_token(client, db_session, UserRole.ADMIN)
    admin_headers = {"Authorization": f"Bearer {admin_token}"}

    created = client.post(
        "/api/company-sectors/",
        headers=admin_headers,
        json={"name": f"Sector-{uuid4().hex[:8]}"},
    )
    assert created.status_code == 200
    sector_id = created.json()["id"]

    assert client.get(f"/api/company-sectors/{sector_id}", headers=admin_headers).status_code == 200
    assert client.delete(f"/api/company-sectors/{sector_id}", headers=admin_headers).status_code == 200


@pytest.mark.parametrize("prefix", EVALUATION_GENERIC_PREFIXES)
def test_evaluation_generic_routes_deny_writes_even_for_admin_and_deny_reads_for_user(
    client, db_session, prefix
):
    user_token = _create_user_and_token(client, db_session, UserRole.USER)
    admin_token = _create_user_and_token(client, db_session, UserRole.ADMIN)
    user_headers = {"Authorization": f"Bearer {user_token}"}
    admin_headers = {"Authorization": f"Bearer {admin_token}"}

    # Non-admin denied on generic read_all and read
    assert client.get(f"{prefix}/", headers=user_headers).status_code == 403
    assert client.get(f"{prefix}/1", headers=user_headers).status_code == 403

    # Admin allowed on generic read_all (needed for admin oversight / R-06 filters)
    assert client.get(f"{prefix}/", headers=admin_headers).status_code == 200

    # Generic POST/PUT/DELETE denied even for admin to protect evaluation integrity
    for headers in (user_headers, admin_headers):
        assert client.post(f"{prefix}/", headers=headers, json={}).status_code == 403
        assert client.put(f"{prefix}/1", headers=headers, json={}).status_code == 403
        assert client.delete(f"{prefix}/1", headers=headers).status_code == 403
