from types import SimpleNamespace
from unittest.mock import patch

import pytest
from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError

from app.core.roles import CompanyRole
from app.main import app
from app.models.ai_recommendation_model import (
    AIRecommendation,
    AIRecommendationStatus,
)
from app.models.audit_log_model import AuditLog
from app.models.company_membership_model import (
    CompanyMembership,
)
from app.models.evaluation_model import (
    Evaluation,
    EvaluationStatus,
)
from app.models.improvement_action_model import (
    ImprovementAction,
    ImprovementStatus,
)
from app.services.improvement_action_service import (
    ImprovementActionService,
)
from app.services.token_service import get_current_user
from tests.test_improvement_action_ai_origin import (
    origin_context,
    linked_action,
    create_manual_action,
    create_recommendation,
)


CONFLICT_DETAIL = (
    "Improvement action linked to an "
    "AI recommendation cannot be deleted"
)

FK_NAME = (
    "ai_recommendations_improvement_action_id_fkey"
)


def action_url(context, action_id):
    return f"{context['base']}/{action_id}"


def deletion_events(db, action_id):
    return db.execute(
        select(AuditLog).where(
            AuditLog.action == "improvement_action.deleted",
            AuditLog.resource_type == "improvement_action",
            AuditLog.resource_id == action_id,
        )
    ).scalars().all()


def assert_link_preserved(
    db,
    recommendation_id,
    action_id,
):
    db.expire_all()

    action = db.get(ImprovementAction, action_id)

    recommendation = db.get(
        AIRecommendation,
        recommendation_id,
    )

    assert action is not None
    assert recommendation is not None

    assert recommendation.status == (
        AIRecommendationStatus.ACCEPTED
    )

    assert recommendation.improvement_action_id == action_id

    assert action.ai_recommendation_id == recommendation_id

    return action, recommendation


def change_role(db, context, role):
    evaluation = db.get(
        Evaluation,
        context["evaluation_id"],
    )

    membership = db.execute(
        select(CompanyMembership).where(
            CompanyMembership.company_id
            == evaluation.company_id,
            CompanyMembership.user_id
            == context["user_id"],
        )
    ).scalar_one()

    membership.role = role

    db.commit()


def test_manual_action_can_be_deleted_and_audited(
    client,
    db_session,
    origin_context,
):
    manual = create_manual_action(
        client,
        origin_context,
    )

    action_id = manual["id"]

    response = client.delete(
        action_url(origin_context, action_id)
    )

    assert response.status_code == 204, response.text
    assert response.content == b""

    db_session.expire_all()

    assert db_session.get(
        ImprovementAction,
        action_id,
    ) is None

    events = deletion_events(
        db_session,
        action_id,
    )

    assert len(events) == 1

    assert events[0].actor_id == (
        origin_context["user_id"]
    )

    assert events[0].context["evaluation_id"] == (
        origin_context["evaluation_id"]
    )


def test_linked_action_returns_conflict(
    client,
    db_session,
    origin_context,
    linked_action,
):
    recommendation_id, action_id = linked_action

    response = client.delete(
        action_url(origin_context, action_id)
    )

    assert response.status_code == 409, response.text

    assert response.json() == {
        "detail": CONFLICT_DETAIL,
    }

    assert_link_preserved(
        db_session,
        recommendation_id,
        action_id,
    )


def test_failed_deletion_creates_no_audit_event(
    client,
    db_session,
    origin_context,
    linked_action,
):
    recommendation_id, action_id = linked_action

    assert deletion_events(
        db_session,
        action_id,
    ) == []

    response = client.delete(
        action_url(origin_context, action_id)
    )

    assert response.status_code == 409

    assert deletion_events(
        db_session,
        action_id,
    ) == []

    assert_link_preserved(
        db_session,
        recommendation_id,
        action_id,
    )


def test_repeated_deletion_preserves_link_and_data(
    client,
    db_session,
    origin_context,
    linked_action,
):
    recommendation_id, action_id = linked_action

    url = action_url(origin_context, action_id)

    initial = client.get(url)

    assert initial.status_code == 200

    for _ in range(2):
        response = client.delete(url)

        assert response.status_code == 409

        assert response.json()["detail"] == (
            CONFLICT_DETAIL
        )

    final = client.get(url)

    assert final.status_code == 200

    assert final.json() == initial.json()

    assert deletion_events(
        db_session,
        action_id,
    ) == []

    assert_link_preserved(
        db_session,
        recommendation_id,
        action_id,
    )


def test_linked_conflict_does_not_prevent_manual_deletion(
    client,
    db_session,
    origin_context,
    linked_action,
):
    recommendation_id, linked_id = linked_action

    manual = create_manual_action(
        client,
        origin_context,
    )

    linked_response = client.delete(
        action_url(origin_context, linked_id)
    )

    assert linked_response.status_code == 409

    manual_response = client.delete(
        action_url(origin_context, manual["id"])
    )

    assert manual_response.status_code == 204

    assert_link_preserved(
        db_session,
        recommendation_id,
        linked_id,
    )

    assert db_session.get(
        ImprovementAction,
        manual["id"],
    ) is None

    assert len(deletion_events(
        db_session,
        manual["id"],
    )) == 1


@pytest.mark.parametrize(
    "role",
    [
        CompanyRole.ASG_MANAGER,
        CompanyRole.COLLABORATOR,
        CompanyRole.AUDITOR,
    ],
)
def test_linked_deletion_enforces_company_permissions(
    client,
    db_session,
    origin_context,
    linked_action,
    role,
):
    recommendation_id, action_id = linked_action

    change_role(
        db_session,
        origin_context,
        role,
    )

    response = client.delete(
        action_url(origin_context, action_id)
    )

    assert response.status_code == 403, response.text

    assert response.json()["detail"] == (
        "Insufficient company permissions"
    )

    assert_link_preserved(
        db_session,
        recommendation_id,
        action_id,
    )

    assert deletion_events(
        db_session,
        action_id,
    ) == []


def test_unauthorized_user_cannot_discover_link(
    client,
    db_session,
    origin_context,
    linked_action,
):
    recommendation_id, action_id = linked_action

    previous = app.dependency_overrides[
        get_current_user
    ]

    app.dependency_overrides[get_current_user] = (
        lambda: SimpleNamespace(
            id=origin_context["user_id"] + 99999
        )
    )

    try:
        response = client.delete(
            action_url(origin_context, action_id)
        )

        assert response.status_code == 404

        assert response.json()["detail"] == (
            "Evaluation not found"
        )

    finally:
        app.dependency_overrides[
            get_current_user
        ] = previous

    assert_link_preserved(
        db_session,
        recommendation_id,
        action_id,
    )


def test_missing_action_returns_not_found(
    client,
    db_session,
    origin_context,
    linked_action,
):
    recommendation_id, action_id = linked_action

    missing_id = -1

    response = client.delete(
        action_url(origin_context, missing_id)
    )

    assert response.status_code == 404, response.text

    assert response.json()["detail"] == (
        "Improvement action not found"
    )

    assert_link_preserved(
        db_session,
        recommendation_id,
        action_id,
    )


def test_draft_evaluation_is_rejected_before_deletion(
    client,
    db_session,
    origin_context,
    linked_action,
):
    recommendation_id, action_id = linked_action

    evaluation = db_session.get(
        Evaluation,
        origin_context["evaluation_id"],
    )

    evaluation.status = EvaluationStatus.DRAFT

    db_session.commit()

    response = client.delete(
        action_url(origin_context, action_id)
    )

    assert response.status_code == 409

    assert response.json()["detail"] == (
        "Improvement actions require a completed evaluation"
    )

    assert_link_preserved(
        db_session,
        recommendation_id,
        action_id,
    )

    assert deletion_events(
        db_session,
        action_id,
    ) == []


@pytest.mark.parametrize(
    "recommendation_status",
    [
        AIRecommendationStatus.PENDING,
        AIRecommendationStatus.REJECTED,
    ],
)
def test_inconsistent_nonaccepted_link_is_protected(
    client,
    db_session,
    origin_context,
    recommendation_status,
):
    manual = create_manual_action(
        client,
        origin_context,
    )

    action_id = manual["id"]

    recommendation_id = create_recommendation(
        db_session,
        origin_context["evaluation_id"],
        status=recommendation_status,
        action_id=action_id,
        reviewer_id=(
            origin_context["user_id"]
            if recommendation_status
            == AIRecommendationStatus.REJECTED
            else None
        ),
    )

    # Preserve setup across service rollback.
    db_session.commit()

    db_session.expire_all()

    action = db_session.get(
        ImprovementAction,
        action_id,
    )

    assert action.ai_recommendation_id is None

    response = client.delete(
        action_url(origin_context, action_id)
    )

    assert response.status_code == 409

    assert response.json()["detail"] == (
        CONFLICT_DETAIL
    )

    db_session.expire_all()

    assert db_session.get(
        ImprovementAction,
        action_id,
    ) is not None

    recommendation = db_session.get(
        AIRecommendation,
        recommendation_id,
    )

    assert recommendation.status == (
        recommendation_status
    )

    assert recommendation.improvement_action_id == action_id

    assert deletion_events(
        db_session,
        action_id,
    ) == []


def test_cross_evaluation_reference_is_protected(
    client,
    db_session,
    origin_context,
):
    manual = create_manual_action(
        client,
        origin_context,
    )

    action_id = manual["id"]

    original = db_session.get(
        Evaluation,
        origin_context["evaluation_id"],
    )

    other = Evaluation(
        user_id=original.user_id,
        company_id=original.company_id,
        methodology_id=original.methodology_id,
        status=EvaluationStatus.COMPLETED,
    )

    db_session.add(other)
    db_session.flush()

    other_id = other.id

    assert other_id != original.id

    recommendation_id = create_recommendation(
        db_session,
        other_id,
        status=AIRecommendationStatus.ACCEPTED,
        action_id=action_id,
        reviewer_id=origin_context["user_id"],
    )

    db_session.commit()
    db_session.expire_all()

    action = db_session.get(
        ImprovementAction,
        action_id,
    )

    assert action.ai_recommendation_id is None

    response = client.delete(
        action_url(origin_context, action_id)
    )

    assert response.status_code == 409

    assert response.json()["detail"] == (
        CONFLICT_DETAIL
    )

    db_session.expire_all()

    assert db_session.get(
        ImprovementAction,
        action_id,
    ) is not None

    recommendation = db_session.get(
        AIRecommendation,
        recommendation_id,
    )

    assert recommendation.evaluation_id == other_id

    assert recommendation.improvement_action_id == action_id

    assert deletion_events(
        db_session,
        action_id,
    ) == []


def test_linked_action_can_be_cancelled(
    client,
    db_session,
    origin_context,
    linked_action,
):
    recommendation_id, action_id = linked_action

    response = client.patch(
        action_url(origin_context, action_id),
        json={"status": "CANCELLED"},
    )

    assert response.status_code == 200, response.text

    assert response.json()["status"] == "CANCELLED"

    assert response.json()["ai_recommendation_id"] == (
        recommendation_id
    )

    action, recommendation = assert_link_preserved(
        db_session,
        recommendation_id,
        action_id,
    )

    assert action.status == ImprovementStatus.CANCELLED

    assert recommendation.status == (
        AIRecommendationStatus.ACCEPTED
    )

    # Cancellation does not remove historical protection.
    deletion = client.delete(
        action_url(origin_context, action_id)
    )

    assert deletion.status_code == 409

    assert deletion.json()["detail"] == (
        CONFLICT_DETAIL
    )

    assert deletion_events(
        db_session,
        action_id,
    ) == []


@pytest.mark.parametrize(
    "pgcode,constraint_name,expected_conflict",
    [
        ("23503", FK_NAME, True),
        ("23503", "another_foreign_key", False),
        ("23505", FK_NAME, False),
        (None, None, False),
    ],
)
def test_delete_integrity_error_handling(
    client,
    db_session,
    origin_context,
    pgcode,
    constraint_name,
    expected_conflict,
):
    manual = create_manual_action(
        client,
        origin_context,
    )

    action_id = manual["id"]

    original_error = Exception(
        "Simulated database integrity error"
    )

    original_error.pgcode = pgcode

    original_error.diag = SimpleNamespace(
        constraint_name=constraint_name
    )

    error = IntegrityError(
        "DELETE FROM improvement_actions",
        {},
        original_error,
    )

    service = ImprovementActionService(
        db_session
    )

    # Simulate a database failure after the functional
    # reference check and before transaction completion.
    with patch.object(
        db_session,
        "commit",
        side_effect=error,
    ) as commit_mock:
        with patch.object(
            db_session,
            "rollback",
            wraps=db_session.rollback,
        ) as rollback_mock:
            if expected_conflict:
                with pytest.raises(HTTPException) as exc:
                    service.delete_action(
                        evaluation_id=origin_context[
                            "evaluation_id"
                        ],
                        action_id=action_id,
                        user_id=origin_context["user_id"],
                    )

                assert exc.value.status_code == 409

                assert exc.value.detail == (
                    CONFLICT_DETAIL
                )

            else:
                with pytest.raises(IntegrityError) as exc:
                    service.delete_action(
                        evaluation_id=origin_context[
                            "evaluation_id"
                        ],
                        action_id=action_id,
                        user_id=origin_context["user_id"],
                    )

                assert exc.value is error

            commit_mock.assert_called_once()

            rollback_mock.assert_called_once()

    db_session.expire_all()

    assert db_session.get(
        ImprovementAction,
        action_id,
    ) is not None

    assert deletion_events(
        db_session,
        action_id,
    ) == []
