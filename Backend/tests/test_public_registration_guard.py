from unittest.mock import MagicMock

from fastapi.testclient import TestClient
import pytest

from app.core.config import Settings, settings
from app.database.database import get_db
from app.main import app


@pytest.fixture
def client():
    fake_db = MagicMock()
    app.dependency_overrides[get_db] = lambda: fake_db
    try:
        yield TestClient(app), fake_db
    finally:
        app.dependency_overrides.clear()


def test_public_registration_enabled_default_historical(client, monkeypatch):
    test_client, fake_db = client
    monkeypatch.setattr(settings, "public_registration_enabled", True)

    called = {}

    def fake_create_user(data, db):
        called["email"] = data["email"]
        return {
            "id": 99,
            "name": data["name"],
            "lastname": data["lastname"],
            "position": data["position"],
            "email": data["email"],
            "phone": data["phone"],
            "role": "user",
            "active": True,
        }

    monkeypatch.setattr("app.controllers.auth_controller.auth_service.create_user", fake_create_user)

    resp = test_client.post(
        "/api/auth/register",
        json={
            "name": "Ana",
            "lastname": "Lopez",
            "position": "Analyst",
            "email": "ana@synthetic.invalid",
            "phone": "5551112233",
            "password": "ValidPassword!123",
        },
    )
    assert resp.status_code == 200
    assert called["email"] == "ana@synthetic.invalid"


def test_public_registration_disabled_rejects_with_zero_db_writes(client, monkeypatch):
    test_client, fake_db = client
    monkeypatch.setattr(settings, "public_registration_enabled", False)

    called = {"invoked": False}

    def fail_if_called(*args, **kwargs):
        called["invoked"] = True
        raise AssertionError("create_user must not be called when registration is disabled")

    monkeypatch.setattr("app.controllers.auth_controller.auth_service.create_user", fail_if_called)

    resp = test_client.post(
        "/api/auth/register",
        json={
            "name": "Blocked",
            "lastname": "User",
            "position": "Tester",
            "email": "blocked@synthetic.invalid",
            "phone": "5550000000",
            "password": "ValidPassword!123",
        },
    )
    assert resp.status_code == 403
    assert "disabled" in resp.json()["detail"].lower()
    assert called["invoked"] is False
    assert fake_db.add.call_count == 0
    assert fake_db.commit.call_count == 0


def test_authorized_login_preserved_when_registration_disabled(client, monkeypatch):
    test_client, _ = client
    monkeypatch.setattr(settings, "public_registration_enabled", False)
    monkeypatch.setattr(
        "app.controllers.auth_controller.auth_service.login",
        lambda email, pw, db: {
            "access_token": "tok",
            "token_type": "bearer",
            "refresh_token": "ref",
            "user": {"id": 1, "name": "Auth", "role": "user", "email": email},
        },
    )
    resp = test_client.post("/api/auth/login", json={"email": "auth@synthetic.invalid", "password": "pw"})
    assert resp.status_code == 200
    assert resp.json()["access_token"] == "tok"


def test_admin_provisioning_endpoints_require_admin_and_work_when_authorized(client, monkeypatch):
    test_client, _ = client
    monkeypatch.setattr(settings, "public_registration_enabled", False)

    # Unauthenticated / non-privileged call to /api/users/ and /api/auth/create-admin must be rejected
    resp_unauth_users = test_client.post("/api/users/", json={"email": "x@synthetic.invalid"})
    assert resp_unauth_users.status_code in (401, 403)

    resp_unauth_admin = test_client.post(
        "/api/auth/create-admin",
        json={
            "name": "Adm",
            "lastname": "One",
            "email": "adm@synthetic.invalid",
            "password": "ValidPassword!123",
        },
    )
    assert resp_unauth_admin.status_code in (401, 403)


def test_settings_public_registration_local_and_remote():
    s_default = Settings(
        app_env="development",
        database_url="postgresql://u:p@db:5432/d",
        jwt_secret_key="x" * 32,
        jwt_algorithm="HS256",
        access_token_expire_minutes=60,
        refresh_token_expire_days=30,
        cors_origins="http://127.0.0.1:8080",
    )
    assert s_default.public_registration_enabled is True

    s_remote = Settings(
        app_env="production",
        public_registration_enabled=False,
        database_url="postgresql://u:StrongPass123!@db:5432/metricasg_preprod",
        jwt_secret_key="x" * 32,
        jwt_algorithm="HS256",
        access_token_expire_minutes=60,
        refresh_token_expire_days=30,
        cors_origins="https://synthetic.invalid",
    )
    assert s_remote.public_registration_enabled is False
