"""HTTP integration test for the notification center flow (HU-077)."""

from datetime import date, timedelta
from uuid import uuid4

from app.core.roles import CompanyRole, UserRole
from app.main import app
from app.models.company_membership_model import CompanyMembershipStatus
from app.models.improvement_action_model import (
    ImprovementAction,
    ImprovementStatus,
)
from app.models.notification_model import Notification
from app.models.user_model import User
from app.services.improvement_action_notification_service import (
    ImprovementActionNotificationService,
)
from app.services.token_service import get_current_user
from tests.test_evaluation_evidence import create_evidence_data

TODAY = date(2026, 11, 13)


def test_http_integration_notification_center_real_producer_and_idempotency(
    client,
    db_session,
):
    data = create_evidence_data(db_session)
    recipient = data["user"]
    membership = data["membership"]
    evaluation = data["evaluation"]

    recipient.active = True
    membership.status = CompanyMembershipStatus.ACTIVE
    membership.role = CompanyRole.ASG_MANAGER

    action = ImprovementAction(
        title="Acción de mejora integración",
        evaluation_id=evaluation.id,
        gap_description="Brecha energética detectada",
        description="Instalar luminarias eficientes",
        responsible="Operaciones",
        target_date=TODAY + timedelta(days=3),
        status=ImprovementStatus.PENDING,
    )
    db_session.add(action)

    other_user = User(
        name="Otro",
        lastname="Usuario",
        email=f"other-{uuid4().hex}@test.local",
        password="hash",
        role=UserRole.USER,
        active=True,
    )
    db_session.add(other_user)
    db_session.flush()

    # 1. Generate a real event using the production service.
    created_count = ImprovementActionNotificationService(db_session).generate(
        today=TODAY
    )
    assert created_count == 1

    persisted = (
        db_session.query(Notification)
        .filter(
            Notification.user_id == recipient.id,
            Notification.resource_type == "improvement_action",
            Notification.resource_id == action.id,
        )
        .one()
    )
    assert persisted.event_type == "IMPROVEMENT_ACTION_DUE"
    assert persisted.read_at is None

    # 2. Negative access: another user sees 0 unread, no item, and 404 on PATCH.
    app.dependency_overrides[get_current_user] = lambda: other_user
    other_count = client.get("/api/notifications/me/unread-count")
    assert other_count.status_code == 200
    assert other_count.json()["unread_count"] == 0

    other_center = client.get(
        "/api/notifications/me/center",
        params={"limit": 10, "offset": 0},
    )
    assert other_center.status_code == 200
    assert all(item["id"] != persisted.id for item in other_center.json())

    other_patch = client.patch(f"/api/notifications/me/{persisted.id}/read")
    assert other_patch.status_code == 404

    # 3. Authorized recipient sees unread_count == 1 and the persisted notification.
    app.dependency_overrides[get_current_user] = lambda: recipient
    unread_before = client.get("/api/notifications/me/unread-count")
    assert unread_before.status_code == 200
    assert unread_before.json()["unread_count"] == 1

    center_resp = client.get(
        "/api/notifications/me/center",
        params={"limit": 10, "offset": 0},
    )
    assert center_resp.status_code == 200
    items = center_resp.json()
    assert len(items) == 1
    assert items[0]["id"] == persisted.id
    assert items[0]["resource_type"] == "improvement_action"
    assert items[0]["resource_id"] == action.id
    assert items[0]["read_at"] is None

    # 4. Mark as read via PATCH and verify unread count drops to 0.
    patch_first = client.patch(f"/api/notifications/me/{persisted.id}/read")
    assert patch_first.status_code == 200
    first_read_at = patch_first.json()["read_at"]
    assert first_read_at is not None

    unread_after = client.get("/api/notifications/me/unread-count")
    assert unread_after.status_code == 200
    assert unread_after.json()["unread_count"] == 0

    # 5. Idempotency: second PATCH preserves read_at and keeps unread_count == 0.
    patch_second = client.patch(f"/api/notifications/me/{persisted.id}/read")
    assert patch_second.status_code == 200
    assert patch_second.json()["read_at"] == first_read_at

    unread_final = client.get("/api/notifications/me/unread-count")
    assert unread_final.status_code == 200
    assert unread_final.json()["unread_count"] == 0
