from datetime import datetime, timezone

import pytest
from pydantic import ValidationError
from sqlalchemy import event, inspect, select, text
from sqlalchemy.orm import configure_mappers

from app.core.roles import CompanyRole
from app.main import app
from app.models.ai_recommendation_model import (
    AIRecommendation,
    AIRecommendationStatus,
)
from app.models.evaluation_model import (
    Evaluation,
    EvaluationStatus,
)
from app.models.improvement_action_model import (
    ImprovementAction,
    ImprovementPriority,
)
from app.models.improvement_action_request import (
    ImprovementActionCreate,
    ImprovementActionResponse,
    ImprovementActionUpdate,
)
from app.services.token_service import get_current_user
from tests.test_evaluation_evidence import create_evidence_data


def manual_payload():
    return {
        "title": "Manual improvement action",
        "gap_description": "Energy monitoring gap",
        "description": "Register monthly consumption",
        "priority": "MEDIUM",
        "responsible": "Operations",
        "target_date": "2027-03-31",
    }


from tests.postgres_test_guard import assert_authorized_test_database


def assert_test_database(db):
    assert_authorized_test_database(db)


@pytest.fixture
def origin_context(client, db_session):
    assert_test_database(db_session)

    data = create_evidence_data(db_session)

    evaluation = data["evaluation"]
    evaluation.status = EvaluationStatus.COMPLETED

    data["membership"].role = CompanyRole.COMPANY_ADMIN

    db_session.flush()

    evaluation_id = evaluation.id
    user_id = data["user"].id

    previous = app.dependency_overrides.get(get_current_user)

    app.dependency_overrides[get_current_user] = (
        lambda: data["user"]
    )

    try:
        yield {
            "evaluation_id": evaluation_id,
            "user_id": user_id,
            "base": (
                f"/api/evaluations/{evaluation_id}"
                "/improvement-actions"
            ),
            "review_url": (
                f"/api/evaluations/{evaluation_id}"
                "/ai-recommendations/review"
            ),
        }
    finally:
        if previous is None:
            app.dependency_overrides.pop(
                get_current_user,
                None,
            )
        else:
            app.dependency_overrides[
                get_current_user
            ] = previous


def create_manual_action(client, context):
    response = client.post(
        context["base"],
        json=manual_payload(),
    )

    assert response.status_code == 201, response.text

    body = response.json()

    assert body["ai_recommendation_id"] is None

    return body


def create_recommendation(
    db,
    evaluation_id,
    *,
    status=AIRecommendationStatus.PENDING,
    action_id=None,
    reviewer_id=None,
):
    recommendation = AIRecommendation(
        evaluation_id=evaluation_id,
        indicator_id=None,
        gap_description="Energy monitoring gap",
        title="AI energy monitoring proposal",
        description="Register energy consumption",
        justification="Addresses an environmental gap",
        priority=ImprovementPriority.MEDIUM,
        status=status,
        improvement_action_id=action_id,
        reviewed_by=reviewer_id,
        reviewed_at=(
            datetime.now(timezone.utc)
            if reviewer_id is not None
            else None
        ),
    )

    db.add(recommendation)
    db.flush()

    return recommendation.id


def accept_recommendation(client, db, context):
    recommendation_id = create_recommendation(
        db,
        context["evaluation_id"],
    )

    response = client.post(
        context["review_url"],
        json={
            "decision": "ACCEPT",
            "recommendation_id": recommendation_id,
            "description": "Implement weekly monitoring",
            "priority": "HIGH",
            "responsible": "ASG department",
            "target_date": "2027-03-31",
        },
    )

    assert response.status_code == 200, response.text

    recommendation = response.json()["recommendation"]

    assert recommendation["status"] == "ACCEPTED"
    assert recommendation["id"] == recommendation_id
    assert recommendation["improvement_action_id"] is not None

    return (
        recommendation_id,
        recommendation["improvement_action_id"],
    )


@pytest.fixture
def linked_action(client, db_session, origin_context):
    return accept_recommendation(
        client,
        db_session,
        origin_context,
    )


def test_ai_origin_is_calculated_orm_property():
    configure_mappers()

    mapper = inspect(ImprovementAction)

    assert "ai_recommendation_id" in mapper.attrs

    assert (
        "ai_recommendation_id"
        not in ImprovementAction.__table__.columns
    )


def test_ai_origin_is_response_only():
    field = ImprovementActionResponse.model_fields[
        "ai_recommendation_id"
    ]

    assert field.default is None

    assert (
        "ai_recommendation_id"
        not in ImprovementActionCreate.model_fields
    )

    assert (
        "ai_recommendation_id"
        not in ImprovementActionUpdate.model_fields
    )


def test_input_models_reject_ai_origin_assignment():
    with pytest.raises(ValidationError) as create_error:
        ImprovementActionCreate.model_validate({
            **manual_payload(),
            "ai_recommendation_id": 1,
        })

    with pytest.raises(ValidationError) as update_error:
        ImprovementActionUpdate.model_validate({
            "description": "Updated description",
            "ai_recommendation_id": 1,
        })

    for error in (create_error, update_error):
        assert any(
            item["loc"] == ("ai_recommendation_id",)
            and item["type"] == "extra_forbidden"
            for item in error.value.errors()
        )


def test_manual_creation_returns_null_origin(
    client,
    origin_context,
):
    action = create_manual_action(
        client,
        origin_context,
    )

    assert action["evaluation_id"] == (
        origin_context["evaluation_id"]
    )

    assert action["ai_recommendation_id"] is None


def test_manual_detail_and_update_preserve_null_origin(
    client,
    origin_context,
):
    action = create_manual_action(
        client,
        origin_context,
    )

    url = f"{origin_context['base']}/{action['id']}"

    detail = client.get(url)

    assert detail.status_code == 200, detail.text
    assert detail.json()["ai_recommendation_id"] is None

    updated = client.patch(
        url,
        json={"description": "Updated manual action"},
    )

    assert updated.status_code == 200, updated.text
    assert updated.json()["ai_recommendation_id"] is None


def test_accepted_recommendation_detail_exposes_origin(
    client,
    origin_context,
    linked_action,
):
    recommendation_id, action_id = linked_action

    response = client.get(
        f"{origin_context['base']}/{action_id}"
    )

    assert response.status_code == 200, response.text

    body = response.json()

    assert body["id"] == action_id
    assert body["ai_recommendation_id"] == recommendation_id
    assert body["description"] == "Implement weekly monitoring"
    assert body["priority"] == "HIGH"


def test_mixed_action_list_distinguishes_origins(
    client,
    origin_context,
    linked_action,
):
    recommendation_id, linked_id = linked_action

    manual = create_manual_action(
        client,
        origin_context,
    )

    response = client.get(origin_context["base"])

    assert response.status_code == 200, response.text

    origins = {
        action["id"]: action["ai_recommendation_id"]
        for action in response.json()
    }

    assert origins == {
        manual["id"]: None,
        linked_id: recommendation_id,
    }


def test_http_create_rejects_ai_origin_assignment(
    client,
    origin_context,
):
    response = client.post(
        origin_context["base"],
        json={
            **manual_payload(),
            "ai_recommendation_id": 1,
        },
    )

    assert response.status_code == 422, response.text

    assert any(
        item["loc"][-1] == "ai_recommendation_id"
        and item["type"] == "extra_forbidden"
        for item in response.json()["detail"]
    )

    listing = client.get(origin_context["base"])

    assert listing.status_code == 200
    assert listing.json() == []


def test_http_update_rejects_ai_origin_assignment(
    client,
    origin_context,
    linked_action,
):
    recommendation_id, action_id = linked_action

    url = f"{origin_context['base']}/{action_id}"

    response = client.patch(
        url,
        json={
            "description": "Unauthorized modification",
            "ai_recommendation_id": None,
        },
    )

    assert response.status_code == 422, response.text

    assert any(
        item["loc"][-1] == "ai_recommendation_id"
        and item["type"] == "extra_forbidden"
        for item in response.json()["detail"]
    )

    detail = client.get(url)

    assert detail.status_code == 200

    assert detail.json()["ai_recommendation_id"] == (
        recommendation_id
    )

    assert detail.json()["description"] == (
        "Implement weekly monitoring"
    )


@pytest.mark.parametrize(
    "recommendation_status",
    [
        AIRecommendationStatus.PENDING,
        AIRecommendationStatus.REJECTED,
    ],
)
def test_nonaccepted_links_are_not_exposed_as_ai_origin(
    client,
    db_session,
    origin_context,
    recommendation_status,
):
    manual = create_manual_action(
        client,
        origin_context,
    )

    # Deliberately inconsistent data, isolated in test DB.
    create_recommendation(
        db_session,
        origin_context["evaluation_id"],
        status=recommendation_status,
        action_id=manual["id"],
        reviewer_id=(
            origin_context["user_id"]
            if recommendation_status
            == AIRecommendationStatus.REJECTED
            else None
        ),
    )

    db_session.expire_all()

    action = db_session.get(
        ImprovementAction,
        manual["id"],
    )

    assert action.ai_recommendation_id is None

    response = client.get(
        f"{origin_context['base']}/{manual['id']}"
    )

    assert response.status_code == 200
    assert response.json()["ai_recommendation_id"] is None


def test_cross_evaluation_link_is_not_exposed(
    client,
    db_session,
    origin_context,
):
    manual = create_manual_action(
        client,
        origin_context,
    )

    # Reuse the existing methodology, company and user.
    # The evidence helper creates unique catalog records
    # and must not be called twice in this transaction.
    original_evaluation = db_session.get(
        Evaluation,
        origin_context["evaluation_id"],
    )

    assert original_evaluation is not None
    assert original_evaluation.status == EvaluationStatus.COMPLETED

    other_evaluation = Evaluation(
        user_id=original_evaluation.user_id,
        company_id=original_evaluation.company_id,
        methodology_id=original_evaluation.methodology_id,
        status=EvaluationStatus.COMPLETED,
    )

    db_session.add(other_evaluation)
    db_session.flush()

    assert other_evaluation.id != original_evaluation.id

    assert (
        other_evaluation.company_id
        == original_evaluation.company_id
    )

    assert (
        other_evaluation.methodology_id
        == original_evaluation.methodology_id
    )

    # Deliberately associate an accepted recommendation
    # with an action belonging to a different evaluation.
    recommendation_id = create_recommendation(
        db_session,
        other_evaluation.id,
        status=AIRecommendationStatus.ACCEPTED,
        action_id=manual["id"],
        reviewer_id=origin_context["user_id"],
    )

    stored_recommendation = db_session.get(
        AIRecommendation,
        recommendation_id,
    )

    assert stored_recommendation is not None
    assert stored_recommendation.status == (
        AIRecommendationStatus.ACCEPTED
    )

    assert (
        stored_recommendation.evaluation_id
        == other_evaluation.id
    )

    assert (
        stored_recommendation.improvement_action_id
        == manual["id"]
    )

    db_session.expire_all()

    action = db_session.get(
        ImprovementAction,
        manual["id"],
    )

    assert action.ai_recommendation_id is None

    response = client.get(
        f"{origin_context['base']}/{manual['id']}"
    )

    assert response.status_code == 200
    assert response.json()["ai_recommendation_id"] is None


def test_rejected_recommendation_creates_no_action(
    client,
    db_session,
    origin_context,
):
    recommendation_id = create_recommendation(
        db_session,
        origin_context["evaluation_id"],
    )

    response = client.post(
        origin_context["review_url"],
        json={
            "decision": "REJECT",
            "recommendation_id": recommendation_id,
        },
    )

    assert response.status_code == 200, response.text

    recommendation = response.json()["recommendation"]

    assert recommendation["status"] == "REJECTED"
    assert recommendation["improvement_action_id"] is None

    listing = client.get(origin_context["base"])

    assert listing.status_code == 200
    assert listing.json() == []


@pytest.mark.parametrize(
    "new_status",
    [
        "IN_PROGRESS",
        "COMPLETED",
        "CANCELLED",
    ],
)
def test_linked_action_update_preserves_origin(
    client,
    db_session,
    origin_context,
    linked_action,
    new_status,
):
    recommendation_id, action_id = linked_action

    url = f"{origin_context['base']}/{action_id}"

    response = client.patch(
        url,
        json={
            "title": "Updated improvement action",
            "description": "Updated implementation plan",
            "priority": "LOW",
            "responsible": "Updated department",
            "target_date": "2027-06-30",
            "status": new_status,
        },
    )

    assert response.status_code == 200, response.text

    body = response.json()

    assert body["ai_recommendation_id"] == recommendation_id
    assert body["status"] == new_status
    assert body["title"] == "Updated improvement action"
    assert body["description"] == "Updated implementation plan"
    assert body["priority"] == "LOW"

    db_session.expire_all()

    recommendation = db_session.get(
        AIRecommendation,
        recommendation_id,
    )

    assert recommendation.status == (
        AIRecommendationStatus.ACCEPTED
    )

    assert recommendation.improvement_action_id == action_id
    assert recommendation.title == "AI energy monitoring proposal"
    assert recommendation.description == "Register energy consumption"
    assert recommendation.priority == ImprovementPriority.MEDIUM

    detail = client.get(url)

    assert detail.status_code == 200

    assert detail.json()["ai_recommendation_id"] == (
        recommendation_id
    )


def test_origin_serialization_does_not_issue_extra_sql(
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

    db_session.flush()
    db_session.expire_all()

    evaluation_id = origin_context["evaluation_id"]

    connection = db_session.connection()

    statements = []

    def capture_sql(
        conn,
        cursor,
        statement,
        parameters,
        context,
        executemany,
    ):
        statements.append(statement)

    event.listen(
        connection,
        "before_cursor_execute",
        capture_sql,
    )

    try:
        actions = db_session.execute(
            select(ImprovementAction)
            .where(
                ImprovementAction.evaluation_id
                == evaluation_id
            )
            .order_by(ImprovementAction.id)
        ).scalars().all()

        assert len(actions) == 2
        assert len(statements) == 1

        origins = {
            action.id: (
                ImprovementActionResponse
                .model_validate(action)
                .model_dump(mode="json")
                ["ai_recommendation_id"]
            )
            for action in actions
        }

        assert origins == {
            manual["id"]: None,
            linked_id: recommendation_id,
        }

        assert len(statements) == 1

    finally:
        event.remove(
            connection,
            "before_cursor_execute",
            capture_sql,
        )
