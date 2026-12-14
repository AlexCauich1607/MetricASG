from datetime import datetime, timezone
from uuid import uuid4

from fastapi.encoders import jsonable_encoder
import pytest

from app.core.roles import UserRole
from app.main import app
from app.models.audit_log_model import AuditLog
from app.models.audit_log_response import AuditLogsResponse
from app.models.user_model import User
from app.services.token_service import get_current_user


@pytest.mark.parametrize(
    "context_value",
    [
        {"nested": {"attempts": 3, "locked": False}, "tags": ["a", "b"], "n": None},
        ["item1", 2, {"k": "v"}],
        "scalar-string",
        42,
        True,
        None,
    ],
)
def test_audit_logs_schema_preserves_pre_schema_json_contract(context_value):
    created_at = datetime(2026, 12, 14, 15, 30, 45, 123456, tzinfo=timezone.utc)
    log_row = AuditLog(
        id=101,
        actor_id=None,
        company_id=None,
        action="auth.login_failed",
        resource_type="user",
        resource_id=None,
        context=context_value,
        created_at=created_at,
    )

    legacy_payload = jsonable_encoder(
        {
            "total": 1,
            "limit": 20,
            "offset": 0,
            "items": [log_row],
        }
    )

    validated = AuditLogsResponse.model_validate(
        {
            "total": 1,
            "limit": 20,
            "offset": 0,
            "items": [log_row],
        }
    )
    new_payload = validated.model_dump(mode="json")

    assert new_payload == legacy_payload
    assert new_payload["items"][0]["created_at"] == "2026-12-14T15:30:45.123456+00:00"
    assert new_payload["items"][0]["actor_id"] is None
    assert new_payload["items"][0]["company_id"] is None
    assert new_payload["items"][0]["resource_id"] is None
    assert new_payload["items"][0]["context"] == context_value


def test_get_audit_logs_http_contract_empty_and_populated(client, db_session):
    unique_id = uuid4().hex
    admin = User(
        name="Audit Contract Admin",
        email=f"audit-contract-admin-{unique_id}@test.local",
        password="test-password",
        role=UserRole.ADMIN,
        active=True,
    )
    non_admin = User(
        name="Audit Contract User",
        email=f"audit-contract-user-{unique_id}@test.local",
        password="test-password",
        role=UserRole.USER,
        active=True,
    )
    db_session.add_all([admin, non_admin])
    db_session.flush()

    try:
        app.dependency_overrides[get_current_user] = lambda: non_admin
        forbidden = client.get("/api/admin/audit-logs")
        assert forbidden.status_code == 403

        app.dependency_overrides[get_current_user] = lambda: admin
        empty_resp = client.get(
            "/api/admin/audit-logs",
            params={"action": f"nonexistent.{unique_id}"},
        )
        assert empty_resp.status_code == 200
        assert empty_resp.json() == {
            "total": 0,
            "limit": 20,
            "offset": 0,
            "items": [],
        }

        utc_ts = datetime(2026, 12, 14, 12, 0, 0, tzinfo=timezone.utc)
        action_name = f"contract.event.{unique_id}"
        row = AuditLog(
            actor_id=None,
            company_id=None,
            action=action_name,
            resource_type="company",
            resource_id=None,
            context={"nested": {"flag": True, "items": [1, 2]}, "note": None},
            created_at=utc_ts,
        )
        db_session.add(row)
        db_session.flush()

        resp = client.get(
            "/api/admin/audit-logs",
            params={"action": action_name, "limit": 10, "offset": 0},
        )
        assert resp.status_code == 200
        body = resp.json()
        assert body["total"] == 1
        assert body["limit"] == 10
        assert body["offset"] == 0
        assert len(body["items"]) == 1

        item = body["items"][0]
        assert set(item.keys()) == {
            "id",
            "actor_id",
            "company_id",
            "action",
            "resource_type",
            "resource_id",
            "context",
            "created_at",
        }
        assert item["id"] == row.id
        assert item["actor_id"] is None
        assert item["company_id"] is None
        assert item["action"] == action_name
        assert item["resource_type"] == "company"
        assert item["resource_id"] is None
        assert item["context"] == {
            "nested": {"flag": True, "items": [1, 2]},
            "note": None,
        }
        assert item["created_at"] == utc_ts.isoformat()
    finally:
        app.dependency_overrides.pop(get_current_user, None)


def test_audit_logs_openapi_exposes_explicit_response_schema(client):
    response = client.get("/openapi.json")
    assert response.status_code == 200
    spec = response.json()

    op_spec = spec["paths"]["/api/admin/audit-logs"]["get"]
    schema_ref = op_spec["responses"]["200"]["content"]["application/json"]["schema"]
    assert schema_ref == {"$ref": "#/components/schemas/AuditLogsResponse"}

    audit_logs_schema = spec["components"]["schemas"]["AuditLogsResponse"]
    assert set(audit_logs_schema["properties"].keys()) == {
        "total",
        "limit",
        "offset",
        "items",
    }

    item_schema = spec["components"]["schemas"]["AuditLogItemResponse"]
    assert set(item_schema["properties"].keys()) == {
        "id",
        "actor_id",
        "company_id",
        "action",
        "resource_type",
        "resource_id",
        "context",
        "created_at",
    }
    assert item_schema["properties"]["created_at"]["format"] == "date-time"
