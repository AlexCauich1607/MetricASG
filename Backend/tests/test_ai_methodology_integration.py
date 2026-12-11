from datetime import date
from unittest.mock import Mock, patch
import json

from sqlalchemy import text, select

from app.models.maturity_level_model import MaturityLevel

from app.core.config import settings
from app.main import app

from app.models.ai_recommendation_model import (
    AIRecommendation,
    AIRecommendationStatus,
)
from app.models.ai_recommendation_request import (
    AIRecommendationRequest,
)
from app.models.ai_explanation_request import (
    AIExplanationRequest,
)
from app.models.ai_recommendation_acceptance_request import (
    AIRecommendationAcceptanceRequest,
)
from app.models.improvement_action_model import (
    ImprovementAction,
)
from app.models.improvement_action_request import (
    ImprovementActionCreate,
)

from app.services.ai_explanation_context_service import (
    AIExplanationContextService,
)
from app.services.ai_recommendation_context_service import (
    AIRecommendationContextService,
)
from app.services.ai_recommendation_review_service import (
    AIRecommendationReviewService,
)
from app.services.improvement_action_service import (
    ImprovementActionService,
)
from app.services.token_service import get_current_user

from tests.test_evaluation_component_analysis import (
    enriched,
    get_result,
)


from tests.postgres_test_guard import assert_authorized_test_database


def assert_test_database(db):
    assert_authorized_test_database(db)


def create_registered_gap(db, data, indicator_id):
    assert_test_database(db)

    return ImprovementActionService(db).create_action(
        evaluation_id=data["evaluation_id"],
        user_id=data["user"].id,
        payload=ImprovementActionCreate(
            title="Resource monitoring",
            indicator_id=indicator_id,
            gap_description="Insufficient resource monitoring",
            description="Establish monthly monitoring",
            priority="HIGH",
            responsible="Operations",
            target_date=date(2026, 12, 15),
        ),
    )


def test_real_enriched_explanation_context(
    db_session,
    enriched,
):
    assert_test_database(db_session)

    official = get_result(enriched)

    context = AIExplanationContextService(
        db_session
    ).build_context(
        evaluation_id=enriched["evaluation_id"],
        user_id=enriched["user"].id,
    )

    assert context.global_result.score == official["global_score"]

    assert context.evaluation.methodology.id == (
        enriched["methodology"].id
    )

    ambit = next(
        item for item in context.ambits
        if item.id == enriched["ambits"][0].id
    )

    assert ambit.score == 8

    groups = {
        component.name: component
        for component in ambit.components
    }

    assert groups["Water"].score == 9
    assert groups["Energy"].score == 6
    assert groups["Empty"].score is None

    assert groups["Water"].indicator_count == 2
    assert groups["Water"].answered_count == 2

    assert groups["Empty"].indicator_count == 0

    assert groups["Empty"].indicators == []

    assert context.gaps == []

    assert get_result(enriched) == official


def find_registered_gap(context, indicator_id):
    matches = [
        gap
        for gap in context.gaps
        if (
            gap.indicator_id == indicator_id
            and gap.description == "Insufficient resource monitoring"
            and gap.priority == "HIGH"
        )
    ]

    assert len(matches) == 1

    return matches[0]


def expected_analytical_gaps(db, enriched, official):
    levels = db.execute(
        select(MaturityLevel).where(
            MaturityLevel.methodology_id
            == enriched["methodology"].id
        )
    ).scalars().all()

    values = {level.value for level in levels}

    assert values

    minimum = min(values)
    maximum = max(values)

    names = {
        level.value: level.name
        for level in levels
    }

    indicators = {}

    for ambit in official["ambits"]:
        for component in ambit.get("components") or []:
            for indicator in component["indicators"]:
                indicators[indicator["indicator_id"]] = indicator

        for indicator in ambit.get("unassigned_indicators") or []:
            indicators[indicator["indicator_id"]] = indicator

    assert indicators

    expected = {}

    for indicator_id, indicator in indicators.items():
        score = indicator["score"]

        assert score in values

        if score == maximum:
            continue

        relative_distance = (
            (maximum - score) / (maximum - minimum)
        )

        if relative_distance >= 2 / 3:
            priority = "HIGH"
        elif relative_distance >= 1 / 3:
            priority = "MEDIUM"
        else:
            priority = "LOW"

        description = (
            f"El indicador presenta un nivel de madurez "
            f"{names[score]} ({int(score)}), inferior "
            f"al valor maximo metodologico ({maximum})."
        )

        expected[indicator_id] = (
            description,
            priority,
        )

    return expected, indicators


def assert_analytical_gap_coverage(
    db,
    enriched,
    official,
    context,
    registered_keys=(),
):
    expected, indicators = expected_analytical_gaps(
        db,
        enriched,
        official,
    )

    expected_keys = {
        (indicator_id, description, priority)
        for indicator_id, (description, priority)
        in expected.items()
    }

    expected_keys.update(registered_keys)

    actual_keys = [
        (
            gap.indicator_id,
            gap.description,
            gap.priority,
        )
        for gap in context.gaps
    ]

    # Require complete coverage, without unexpected
    # indicators, missing gaps or duplicate entries.
    assert set(actual_keys) == expected_keys

    assert len(actual_keys) == len(set(actual_keys))

    for gap in context.gaps:
        assert gap.indicator_id in indicators

        assert gap.indicator_score == (
            indicators[gap.indicator_id]["score"]
        )

    return expected


def test_real_enriched_recommendation_context(
    db_session,
    enriched,
):
    assert_test_database(db_session)

    indicator_id = enriched["water_indicator_ids"][0]

    create_registered_gap(
        db_session,
        enriched,
        indicator_id,
    )

    official = get_result(enriched)

    context = AIRecommendationContextService(
        db_session
    ).build_context(
        evaluation_id=enriched["evaluation_id"],
        user_id=enriched["user"].id,
    )

    expected = assert_analytical_gap_coverage(
        db_session,
        enriched,
        official,
        context,
        registered_keys={
            (
                indicator_id,
                "Insufficient resource monitoring",
                "HIGH",
            ),
        },
    )

    # The manually registered gap and the analytical
    # maturity gap must coexist for this indicator.
    assert indicator_id in expected
    assert expected[indicator_id][1] == "MEDIUM"

    assert enriched["water_indicator_ids"][1] not in expected

    assert (
        expected[enriched["energy_indicator_id"]][1]
        == "HIGH"
    )

    gap = find_registered_gap(
        context,
        indicator_id,
    )

    assert gap.indicator_id == indicator_id
    assert gap.indicator_title == "Water efficiency"
    assert gap.indicator_score == 8
    assert gap.component_id == enriched["water_id"]
    assert gap.component_name == "Water"
    assert gap.component_description == "Water management"
    assert gap.ambit_id == enriched["ambits"][0].id
    assert gap.indicator_question is not None
    assert gap.maturity_level is not None

    assert context.global_result.score == (
        official["global_score"]
    )

    assert get_result(enriched) == official


def test_real_unassigned_indicator_context(
    db_session,
    enriched,
):
    indicator_id = enriched["unassigned_id"]

    create_registered_gap(
        db_session,
        enriched,
        indicator_id,
    )

    context = AIRecommendationContextService(
        db_session
    ).build_context(
        evaluation_id=enriched["evaluation_id"],
        user_id=enriched["user"].id,
    )

    gap = find_registered_gap(
        context,
        indicator_id,
    )

    assert gap.indicator_id == indicator_id
    assert gap.indicator_title is None
    assert gap.component_id is None
    assert gap.component_name is None
    assert gap.indicator_question == "Unassigned question"
    assert gap.indicator_score == 8
    assert gap.indicator_answer == "Selected test answer"


def test_enriched_explanation_endpoint(
    client,
    db_session,
    enriched,
    monkeypatch,
):
    assert_test_database(db_session)

    monkeypatch.setattr(settings, "ai_enabled", True)

    official = get_result(enriched)

    provider = Mock()

    provider.generate.return_value = (
        "Complementary methodological interpretation."
    )

    evaluation_id = enriched["evaluation_id"]

    previous = app.dependency_overrides.get(
        get_current_user
    )

    app.dependency_overrides[get_current_user] = (
        lambda: enriched["user"]
    )

    try:
        with patch(
            "app.controllers.evaluation_controller."
            "create_llm_provider",
            return_value=provider,
        ):
            response = client.post(
                f"/api/evaluations/{evaluation_id}/ai-explanation"
            )

        assert response.status_code == 200, response.text

        provider.generate.assert_called_once()

        context = AIExplanationRequest.model_validate_json(
            provider.generate.call_args.kwargs["user_prompt"]
        )

        assert context.global_result.score == (
            official["global_score"]
        )

        components = [
            component
            for ambit in context.ambits
            for component in ambit.components
        ]

        assert any(
            component.name == "Water"
            and component.score == 9
            for component in components
        )

        assert any(
            component.name == "Empty"
            and component.score is None
            for component in components
        )

        assert get_result(enriched) == official

    finally:
        if previous is None:
            app.dependency_overrides.pop(
                get_current_user, None
            )
        else:
            app.dependency_overrides[
                get_current_user
            ] = previous


def test_enriched_recommendation_acceptance_flow(
    client,
    db_session,
    enriched,
    monkeypatch,
):
    assert_test_database(db_session)

    monkeypatch.setattr(settings, "ai_enabled", True)

    indicator_id = enriched["water_indicator_ids"][0]

    original_action = create_registered_gap(
        db_session,
        enriched,
        indicator_id,
    )

    official = get_result(enriched)

    evaluation_id = enriched["evaluation_id"]

    provider = Mock()

    provider.generate.return_value = json.dumps({
        "recommendations": [{
            "indicator_id": indicator_id,
            "gap_description": (
                original_action.gap_description
            ),
            "title": "Improve water monitoring",
            "description": (
                "Document monthly water consumption"
            ),
            "justification": (
                "Addresses the registered water gap"
            ),
            "priority": "HIGH",
        }]
    })

    previous = app.dependency_overrides.get(
        get_current_user
    )

    app.dependency_overrides[get_current_user] = (
        lambda: enriched["user"]
    )

    try:
        with patch(
            "app.controllers.evaluation_controller."
            "create_llm_provider",
            return_value=provider,
        ):
            response = client.post(
                f"/api/evaluations/{evaluation_id}/"
                "ai-recommendations"
            )

        assert response.status_code == 200, response.text

        provider.generate.assert_called_once()

        sent_context = (
            AIRecommendationRequest.model_validate_json(
                provider.generate.call_args.kwargs[
                    "user_prompt"
                ]
            )
        )

        registered_gap = find_registered_gap(
            sent_context,
            indicator_id,
        )

        assert registered_gap.component_id == (
            enriched["water_id"]
        )

        assert registered_gap.indicator_title == (
            "Water efficiency"
        )

        assert_analytical_gap_coverage(
            db_session,
            enriched,
            official,
            sent_context,
            registered_keys={
                (
                    indicator_id,
                    original_action.gap_description,
                    "HIGH",
                ),
            },
        )

        recommendations = db_session.execute(
            select(AIRecommendation).where(
                AIRecommendation.evaluation_id
                == evaluation_id
            )
        ).scalars().all()

        assert len(recommendations) == 1

        recommendation = recommendations[0]

        assert recommendation.status == (
            AIRecommendationStatus.PENDING
        )

        assert recommendation.indicator_id == indicator_id

        assert recommendation.improvement_action_id is None

        actions_before = db_session.execute(
            select(ImprovementAction).where(
                ImprovementAction.evaluation_id
                == evaluation_id
            )
        ).scalars().all()

        assert len(actions_before) == 1

        reviewed = AIRecommendationReviewService(
            db_session
        ).review(
            evaluation_id=evaluation_id,
            user_id=enriched["user"].id,
            payload=AIRecommendationAcceptanceRequest(
                decision="ACCEPT",
                recommendation_id=recommendation.id,
                responsible="Operations",
                target_date=date(2026, 12, 15),
            ),
        )

        assert reviewed.status == (
            AIRecommendationStatus.ACCEPTED
        )

        assert reviewed.improvement_action_id is not None

        accepted = db_session.get(
            ImprovementAction,
            reviewed.improvement_action_id,
        )

        assert accepted.indicator_id == indicator_id
        assert accepted.title == "Improve water monitoring"

        actions_after = db_session.execute(
            select(ImprovementAction).where(
                ImprovementAction.evaluation_id
                == evaluation_id
            )
        ).scalars().all()

        assert len(actions_after) == 2

        assert get_result(enriched) == official

    finally:
        if previous is None:
            app.dependency_overrides.pop(
                get_current_user, None
            )
        else:
            app.dependency_overrides[
                get_current_user
            ] = previous

def test_manual_indicator_association_lifecycle(
    db_session,
    enriched,
):
    from app.models.improvement_action_request import (
        ImprovementActionUpdate,
    )

    assert_test_database(db_session)

    official = get_result(enriched)

    evaluation_id = enriched["evaluation_id"]
    user_id = enriched["user"].id

    first_id = enriched["water_indicator_ids"][0]
    second_id = enriched["energy_indicator_id"]
    unassigned_id = enriched["unassigned_id"]

    service = ImprovementActionService(db_session)

    action = create_registered_gap(
        db_session,
        enriched,
        first_id,
    )

    action_id = action.id

    original_title = action.title
    original_description = action.description
    original_gap = action.gap_description

    def verify_persisted(expected_indicator):

        db_session.expire_all()

        stored = db_session.get(
            ImprovementAction,
            action_id,
        )

        assert stored is not None
        assert stored.evaluation_id == evaluation_id
        assert stored.indicator_id == expected_indicator

        assert stored.title == original_title
        assert stored.description == original_description
        assert stored.gap_description == original_gap

        assert get_result(enriched) == official

    # Creation with an associated indicator.

    verify_persisted(first_id)

    # Reassign to an indicator from another component.

    service.update_action(
        evaluation_id=evaluation_id,
        action_id=action_id,
        user_id=user_id,
        payload=ImprovementActionUpdate(
            indicator_id=second_id,
        ),
    )

    verify_persisted(second_id)

    # Reassign to an indicator without a component.

    service.update_action(
        evaluation_id=evaluation_id,
        action_id=action_id,
        user_id=user_id,
        payload=ImprovementActionUpdate(
            indicator_id=unassigned_id,
        ),
    )

    verify_persisted(unassigned_id)

    # Remove the optional association.

    service.update_action(
        evaluation_id=evaluation_id,
        action_id=action_id,
        user_id=user_id,
        payload=ImprovementActionUpdate(
            indicator_id=None,
        ),
    )

    verify_persisted(None)

    # Restore the association.

    service.update_action(
        evaluation_id=evaluation_id,
        action_id=action_id,
        user_id=user_id,
        payload=ImprovementActionUpdate(
            indicator_id=first_id,
        ),
    )

    verify_persisted(first_id)


def test_real_analytical_gaps_without_existing_actions(
    db_session,
    enriched,
):
    assert_test_database(db_session)

    official = get_result(enriched)

    evaluation_id = enriched["evaluation_id"]

    actions = db_session.execute(
        select(ImprovementAction).where(
            ImprovementAction.evaluation_id == evaluation_id
        )
    ).scalars().all()

    assert actions == []

    context = AIRecommendationContextService(
        db_session
    ).build_context(
        evaluation_id=evaluation_id,
        user_id=enriched["user"].id,
    )

    assert context.existing_actions == []
    assert context.previous_recommendations == []

    expected = assert_analytical_gap_coverage(
        db_session,
        enriched,
        official,
        context,
    )

    assert expected

    assert enriched["water_indicator_ids"][0] in expected
    assert enriched["water_indicator_ids"][1] not in expected
    assert enriched["energy_indicator_id"] in expected
    assert enriched["unassigned_id"] in expected

    assert context.global_result.score == (
        official["global_score"]
    )

    assert get_result(enriched) == official

    remaining_actions = db_session.execute(
        select(ImprovementAction).where(
            ImprovementAction.evaluation_id == evaluation_id
        )
    ).scalars().all()

    recommendations = db_session.execute(
        select(AIRecommendation).where(
            AIRecommendation.evaluation_id == evaluation_id
        )
    ).scalars().all()

    assert remaining_actions == []
    assert recommendations == []
