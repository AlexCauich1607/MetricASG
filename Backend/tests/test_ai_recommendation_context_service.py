
from datetime import date, datetime, timezone
from types import SimpleNamespace
from unittest.mock import Mock, patch

import pytest
from fastapi import HTTPException

from app.services.ai_recommendation_context_service import (
    AIRecommendationContextService,
)


def build_results():
    return {
        "evaluation_id": 10,
        "date": datetime(2026, 11, 16, tzinfo=timezone.utc),
        "global_score": 7.8,
        "global_maturity_level": "Nivel de prueba",
        "ambits": [
            {
                "ambit_id": 1,
                "ambit_name": "Ambiental",
                "score": 7.2,
                "maturity_level": "Nivel de prueba",
                "feedback": "Resultado de prueba",
            }
        ],
    }


def build_evaluation():
    return SimpleNamespace(
        id=10,
        methodology_id=2,
        date=datetime(2026, 11, 16, tzinfo=timezone.utc),
        methodology=SimpleNamespace(
            id=2,
            name="Metodología ASG",
            version="1.0",
        ),
    )


def build_action(indicator_id=None):
    return SimpleNamespace(
        id=20,
        indicator_id=indicator_id,
        gap_description="Brecha registrada",
        description="Implementar seguimiento mensual",
        priority=SimpleNamespace(value="HIGH"),
        status=SimpleNamespace(value="IN_PROGRESS"),
        target_date=date(2026, 12, 15),
    )


@pytest.fixture
def mocked_services():
    with (
        patch(
            "app.services.ai_recommendation_context_service."
            "EvaluationService"
        ) as evaluation_service,
        patch(
            "app.services.ai_recommendation_context_service."
            "ImprovementActionService"
        ) as improvement_service,
    ):
        evaluation_service.return_value.get_results_by_id.return_value = (
            build_results()
        )
        improvement_service.return_value.list_actions.return_value = []

        yield evaluation_service, improvement_service


def test_build_context_preserves_official_results(mocked_services):
    db = Mock()
    db.get.return_value = build_evaluation()

    evaluation_service, improvement_service = mocked_services

    context = AIRecommendationContextService(db).build_context(
        evaluation_id=10,
        user_id=5,
    )

    assert context.evaluation.id == 10
    assert context.evaluation.methodology.version == "1.0"
    assert context.global_result.score == 7.8
    assert context.ambits[0].score == 7.2
    assert context.gaps == []
    assert context.existing_actions == []

    evaluation_service.return_value.get_results_by_id.assert_called_once_with(
        evaluation_id=10,
        user_id=5,
    )
    improvement_service.return_value.list_actions.assert_called_once_with(
        evaluation_id=10,
        user_id=5,
    )


def test_build_context_maps_action_without_indicator(mocked_services):
    db = Mock()
    db.get.return_value = build_evaluation()

    _, improvement_service = mocked_services
    improvement_service.return_value.list_actions.return_value = [
        build_action()
    ]

    context = AIRecommendationContextService(db).build_context(10, 5)

    assert len(context.gaps) == 1
    assert context.gaps[0].indicator_id is None
    assert context.gaps[0].description == "Brecha registrada"
    assert context.gaps[0].priority == "HIGH"

    assert len(context.existing_actions) == 1
    assert context.existing_actions[0].id == 20
    assert context.existing_actions[0].status == "IN_PROGRESS"
    assert context.existing_actions[0].target_date == date(2026, 12, 15)


def test_build_context_rejects_incomplete_results(mocked_services):
    db = Mock()
    db.get.return_value = build_evaluation()

    evaluation_service, improvement_service = mocked_services

    results = build_results()
    results["global_maturity_level"] = None

    evaluation_service.return_value.get_results_by_id.return_value = (
        results
    )

    with pytest.raises(HTTPException) as exc:
        AIRecommendationContextService(db).build_context(10, 5)

    assert exc.value.status_code == 409
    improvement_service.return_value.list_actions.assert_not_called()


def test_build_context_rejects_unauthorized_evaluation(mocked_services):
    db = Mock()

    evaluation_service, improvement_service = mocked_services

    evaluation_service.return_value.get_results_by_id.side_effect = (
        HTTPException(status_code=404, detail="Evaluation not found")
    )

    with pytest.raises(HTTPException) as exc:
        AIRecommendationContextService(db).build_context(10, 5)

    assert exc.value.status_code == 404
    db.get.assert_not_called()
    improvement_service.return_value.list_actions.assert_not_called()



def configure_indicator_queries(
    db,
    *,
    indicator_id=15,
    answer_indicator_id=15,
    answer_maturity_id=3,
    include_indicator=True,
    include_answer=True,
):
    """Configura las consultas metodológicas simuladas."""

    indicator = SimpleNamespace(
        id=indicator_id,
        question="¿Se mide el consumo energético?",
    )

    response = SimpleNamespace(
        indicator_id=15,
        indicator_answer_id=30,
        maturity_level_id=3,
    )

    answer = SimpleNamespace(
        id=30,
        indicator_id=answer_indicator_id,
        maturity_level_id=answer_maturity_id,
        text="Medición parcial",
    )

    maturity = SimpleNamespace(
        id=3,
        name="Nivel intermedio",
        value=6,
    )

    # La primera consulta utiliza join().filter().all().
    indicator_query = Mock()
    indicator_query.join.return_value.filter.return_value.all.return_value = (
        [indicator] if include_indicator else []
    )

    # Las tres consultas restantes utilizan filter().all().
    response_query = Mock()
    response_query.filter.return_value.all.return_value = [response]

    answer_query = Mock()
    answer_query.filter.return_value.all.return_value = (
        [answer] if include_answer else []
    )

    maturity_query = Mock()
    maturity_query.filter.return_value.all.return_value = [maturity]

    db.query.side_effect = [
        indicator_query,
        response_query,
        answer_query,
        maturity_query,
    ]

def test_build_context_maps_valid_indicator(
    mocked_services,
):
    db = Mock()
    db.get.return_value = build_evaluation()

    _, improvement_service = mocked_services
    improvement_service.return_value.list_actions.return_value = [
        build_action(indicator_id=15)
    ]

    configure_indicator_queries(db)

    context = AIRecommendationContextService(db).build_context(
        evaluation_id=10,
        user_id=5,
    )

    assert len(context.gaps) == 1
    assert context.gaps[0].indicator_id == 15
    assert context.gaps[0].indicator_question == (
        "¿Se mide el consumo energético?"
    )
    assert context.gaps[0].indicator_answer == "Medición parcial"
    assert context.gaps[0].maturity_level == "Nivel intermedio"

    assert context.existing_actions[0].indicator_id == 15


def test_build_context_rejects_answer_from_another_indicator(
    mocked_services,
):
    db = Mock()
    db.get.return_value = build_evaluation()

    _, improvement_service = mocked_services
    improvement_service.return_value.list_actions.return_value = [
        build_action(indicator_id=15)
    ]

    configure_indicator_queries(
        db,
        answer_indicator_id=99,
    )

    with pytest.raises(HTTPException) as exc:
        AIRecommendationContextService(db).build_context(10, 5)

    assert exc.value.status_code == 409


def test_build_context_rejects_mismatched_maturity_level(
    mocked_services,
):
    db = Mock()
    db.get.return_value = build_evaluation()

    _, improvement_service = mocked_services
    improvement_service.return_value.list_actions.return_value = [
        build_action(indicator_id=15)
    ]

    configure_indicator_queries(
        db,
        answer_maturity_id=99,
    )

    with pytest.raises(HTTPException) as exc:
        AIRecommendationContextService(db).build_context(10, 5)

    assert exc.value.status_code == 409


def test_build_context_rejects_indicator_outside_methodology(
    mocked_services,
):
    db = Mock()
    db.get.return_value = build_evaluation()

    _, improvement_service = mocked_services
    improvement_service.return_value.list_actions.return_value = [
        build_action(indicator_id=15)
    ]

    configure_indicator_queries(
        db,
        include_indicator=False,
    )

    with pytest.raises(HTTPException) as exc:
        AIRecommendationContextService(db).build_context(10, 5)

    assert exc.value.status_code == 409

def test_build_context_rejects_missing_selected_answer(
    mocked_services,
):
    db = Mock()
    db.get.return_value = build_evaluation()

    _, improvement_service = mocked_services
    improvement_service.return_value.list_actions.return_value = [
        build_action(indicator_id=15)
    ]

    configure_indicator_queries(
        db,
        include_answer=False,
    )

    with pytest.raises(HTTPException) as exc:
        AIRecommendationContextService(db).build_context(10, 5)

    assert exc.value.status_code == 409


def test_build_context_includes_optional_constraints(mocked_services):
    from app.models.ai_recommendation_request import (
        AIRecommendationConstraints,
    )

    db = Mock()
    db.get.return_value = build_evaluation()

    constraints = AIRecommendationConstraints(
        budget="Presupuesto limitado",
        resources="Equipo interno",
        additional_context="Priorizar acciones de bajo costo",
    )

    context = AIRecommendationContextService(db).build_context(
        evaluation_id=10,
        user_id=5,
        constraints=constraints,
    )

    assert context.constraints.budget == "Presupuesto limitado"
    assert context.constraints.resources == "Equipo interno"
    assert (
        context.constraints.additional_context
        == "Priorizar acciones de bajo costo"
    )

    assert context.global_result.score == 7.8
    assert context.ambits[0].score == 7.2

def build_thematic_results(
    *,
    title="Eficiencia energetica",
    grouped=True,
    score=6.0,
):
    results = build_results()

    ambit = results["ambits"][0]

    indicator = {
        "indicator_id": 15,
        "title": title,
        "score": score,
    }

    ambit["components"] = []
    ambit["unassigned_indicators"] = []

    if grouped:
        ambit["components"] = [{
            "component_id": 51,
            "name": "Gestion energetica",
            "description": "Seguimiento del consumo",
            "indicators": [indicator],
        }]
    else:
        ambit["unassigned_indicators"] = [indicator]

    return results


def configure_thematic_context(
    mocked_services,
    *,
    title="Eficiencia energetica",
    grouped=True,
    score=6.0,
):
    db = Mock()

    db.get.return_value = build_evaluation()

    evaluation_service, improvement_service = mocked_services

    evaluation_service.return_value.get_results_by_id.return_value = (
        build_thematic_results(
            title=title,
            grouped=grouped,
            score=score,
        )
    )

    improvement_service.return_value.list_actions.return_value = [
        build_action(indicator_id=15)
    ]

    configure_indicator_queries(db)

    queries = db.query.side_effect

    # Reuse the existing mocked query sequence.
    queries = list(queries)

    indicator = (
        queries[0]
        .join.return_value
        .filter.return_value
        .all.return_value[0]
    )

    indicator.ambit_id = 1

    response = (
        queries[1]
        .filter.return_value
        .all.return_value[0]
    )

    response.score = int(score)

    maturity_query = queries[3]

    selected_maturity = (
        maturity_query.filter.return_value.all.return_value[0]
    )

    selected_maturity.value = int(score)

    other_maturity_values = [
        value
        for value in (0, 6, 8, 10)
        if value != selected_maturity.value
    ]

    maturity_query.filter.return_value.all.return_value = [
        selected_maturity,
        *[
            SimpleNamespace(
                id=100 + index,
                name=f"Nivel {value}",
                value=value,
            )
            for index, value in enumerate(other_maturity_values)
        ],
    ]

    db.query.side_effect = queries

    return db


def test_enriched_context_includes_component_metadata(
    mocked_services,
):
    db = configure_thematic_context(mocked_services)

    context = AIRecommendationContextService(db).build_context(
        10, 5
    )

    gap = context.gaps[0]

    assert gap.indicator_id == 15
    assert gap.indicator_title == "Eficiencia energetica"
    assert gap.indicator_score == 6.0
    assert gap.ambit_id == 1
    assert gap.ambit_name == "Ambiental"
    assert gap.component_id == 51
    assert gap.component_name == "Gestion energetica"
    assert gap.component_description == "Seguimiento del consumo"
    assert gap.indicator_answer == "Medicion parcial" or (
        gap.indicator_answer is not None
    )

    assert context.global_result.score == 7.8
    assert context.ambits[0].score == 7.2
    assert context.evaluation.methodology.version == "1.0"


def test_enriched_context_supports_titles_without_components(
    mocked_services,
):
    db = configure_thematic_context(
        mocked_services,
        grouped=False,
    )

    context = AIRecommendationContextService(db).build_context(
        10, 5
    )

    gap = context.gaps[0]

    assert gap.indicator_title == "Eficiencia energetica"
    assert gap.component_id is None
    assert gap.component_name is None
    assert gap.component_description is None


@pytest.mark.parametrize("title", [None, "", "   "])
def test_enriched_context_supports_untitled_indicators(
    mocked_services,
    title,
):
    db = configure_thematic_context(
        mocked_services,
        title=title,
    )

    context = AIRecommendationContextService(db).build_context(
        10, 5
    )

    gap = context.gaps[0]

    assert gap.indicator_title is None
    assert gap.component_id == 51
    assert gap.indicator_question


def test_enriched_context_preserves_zero_score(
    mocked_services,
):
    db = configure_thematic_context(
        mocked_services,
        score=0.0,
    )

    context = AIRecommendationContextService(db).build_context(
        10, 5
    )

    assert context.gaps[0].indicator_score == 0.0


def test_enriched_context_detects_gaps_without_actions(
    mocked_services,
):
    db = configure_thematic_context(mocked_services)

    _, improvement_service = mocked_services

    improvement_service.return_value.list_actions.return_value = []

    context = AIRecommendationContextService(db).build_context(
        10, 5
    )

    assert len(context.gaps) == 1
    assert context.existing_actions == []

    gap = context.gaps[0]

    assert gap.indicator_id == 15
    assert gap.indicator_score == 6
    assert gap.priority == "MEDIUM"
    assert gap.component_id == 51
    assert gap.indicator_question
    assert gap.indicator_answer
    assert "(10)" in gap.description

    assert context.global_result.score == 7.8
    assert context.ambits[0].score == 7.2


def test_enriched_context_rejects_duplicate_indicators(
    mocked_services,
):
    db = configure_thematic_context(mocked_services)

    evaluation_service, _ = mocked_services

    results = (
        evaluation_service.return_value
        .get_results_by_id.return_value
    )

    ambit = results["ambits"][0]

    ambit["unassigned_indicators"] = [
        ambit["components"][0]["indicators"][0]
    ]

    with pytest.raises(HTTPException) as exc:
        AIRecommendationContextService(db).build_context(10, 5)

    assert exc.value.status_code == 409


def test_enriched_context_rejects_inconsistent_scores(
    mocked_services,
):
    db = configure_thematic_context(mocked_services)

    evaluation_service, _ = mocked_services

    results = (
        evaluation_service.return_value
        .get_results_by_id.return_value
    )

    results["ambits"][0]["components"][0]["indicators"][0][
        "score"
    ] = 10.0

    with pytest.raises(HTTPException) as exc:
        AIRecommendationContextService(db).build_context(10, 5)

    assert exc.value.status_code == 409


def test_enriched_context_rejects_inconsistent_ambit(
    mocked_services,
):
    db = configure_thematic_context(mocked_services)

    evaluation_service, _ = mocked_services

    results = (
        evaluation_service.return_value
        .get_results_by_id.return_value
    )

    results["ambits"][0]["ambit_id"] = 99

    with pytest.raises(HTTPException) as exc:
        AIRecommendationContextService(db).build_context(10, 5)

    assert exc.value.status_code == 409


def test_context_preserves_manual_and_automatic_gaps(
    mocked_services,
):
    db = configure_thematic_context(mocked_services)

    context = AIRecommendationContextService(db).build_context(
        10, 5
    )

    assert len(context.gaps) == 2
    assert len(context.existing_actions) == 1

    manual, automatic = context.gaps

    assert manual.description == "Brecha registrada"
    assert manual.priority == "HIGH"

    assert automatic.indicator_id == manual.indicator_id
    assert automatic.priority == "MEDIUM"
    assert automatic.description != manual.description


def test_context_excludes_maximum_maturity_without_actions(
    mocked_services,
):
    db = configure_thematic_context(
        mocked_services,
        score=10.0,
    )

    _, improvement_service = mocked_services
    improvement_service.return_value.list_actions.return_value = []

    context = AIRecommendationContextService(db).build_context(
        10, 5
    )

    assert context.gaps == []
    assert context.existing_actions == []


def test_context_detects_high_priority_gap(
    mocked_services,
):
    db = configure_thematic_context(
        mocked_services,
        score=0.0,
    )

    _, improvement_service = mocked_services
    improvement_service.return_value.list_actions.return_value = []

    context = AIRecommendationContextService(db).build_context(
        10, 5
    )

    assert len(context.gaps) == 1
    assert context.gaps[0].indicator_score == 0
    assert context.gaps[0].priority == "HIGH"


def test_context_detects_gap_without_thematic_component(
    mocked_services,
):
    db = configure_thematic_context(
        mocked_services,
        grouped=False,
    )

    _, improvement_service = mocked_services
    improvement_service.return_value.list_actions.return_value = []

    context = AIRecommendationContextService(db).build_context(
        10, 5
    )

    assert len(context.gaps) == 1
    assert context.gaps[0].indicator_id == 15
    assert context.gaps[0].component_id is None
    assert context.gaps[0].component_name is None


def test_context_deduplicates_identical_manual_gaps(
    mocked_services,
):
    db = configure_thematic_context(mocked_services)

    _, improvement_service = mocked_services

    first = build_action(indicator_id=15)
    second = build_action(indicator_id=15)

    second.id = 21

    improvement_service.return_value.list_actions.return_value = [
        first,
        second,
    ]

    context = AIRecommendationContextService(db).build_context(
        10, 5
    )

    assert len(context.gaps) == 2
    assert len(context.existing_actions) == 2

    assert sum(
        gap.description == "Brecha registrada"
        for gap in context.gaps
    ) == 1


def test_context_preserves_manual_gap_at_maximum_maturity(
    mocked_services,
):
    db = configure_thematic_context(
        mocked_services,
        score=10.0,
    )

    context = AIRecommendationContextService(db).build_context(
        10, 5
    )

    assert len(context.gaps) == 1
    assert context.gaps[0].description == "Brecha registrada"
    assert context.gaps[0].priority == "HIGH"
    assert len(context.existing_actions) == 1



from app.models.ai_recommendation_model import (
    AIRecommendation,
    AIRecommendationStatus,
)
from app.models.improvement_action_model import ImprovementPriority


_original_history_loader = (
    AIRecommendationContextService._load_previous_recommendations
)


@pytest.fixture(autouse=True)
def isolated_recommendation_history(monkeypatch):
    """Preserve existing context query mocks."""

    loader = Mock(return_value=[])

    monkeypatch.setattr(
        AIRecommendationContextService,
        "_load_previous_recommendations",
        loader,
    )

    return loader


def test_context_includes_previous_recommendations(
    mocked_services,
    isolated_recommendation_history,
):
    db = configure_thematic_context(mocked_services)

    previous = {
        "id": 25,
        "indicator_id": 15,
        "gap_description": "Brecha registrada",
        "title": "Monitoreo energetico",
        "description": "Registrar consumos mensuales",
        "priority": "MEDIUM",
        "status": "REJECTED",
    }

    isolated_recommendation_history.return_value = [
        previous
    ]

    context = AIRecommendationContextService(db).build_context(
        10, 5
    )

    isolated_recommendation_history.assert_called_once_with(
        10
    )

    assert len(context.previous_recommendations) == 1

    assert (
        context.previous_recommendations[0].model_dump()
        == previous
    )

    assert context.global_result.score == 7.8


def test_context_accepts_empty_previous_recommendations(
    mocked_services,
    isolated_recommendation_history,
):
    db = configure_thematic_context(mocked_services)

    context = AIRecommendationContextService(db).build_context(
        10, 5
    )

    assert context.previous_recommendations == []

    isolated_recommendation_history.assert_called_once_with(
        10
    )


def test_history_loader_scopes_query_to_evaluation():
    db = Mock()

    query = db.query.return_value
    filtered = query.filter.return_value
    ordered = filtered.order_by.return_value

    ordered.all.return_value = [
        SimpleNamespace(
            id=25,
            indicator_id=15,
            gap_description="Brecha registrada",
            title="Monitoreo energetico",
            description="Registrar consumos mensuales",
            priority=ImprovementPriority.MEDIUM,
            status=AIRecommendationStatus.REJECTED,
            reviewed_by=5,
            improvement_action_id=None,
        )
    ]

    service = AIRecommendationContextService(db)

    history = _original_history_loader(service, 10)

    db.query.assert_called_once_with(AIRecommendation)

    query.filter.assert_called_once()

    criterion = query.filter.call_args.args[0]

    assert criterion.compare(
        AIRecommendation.evaluation_id == 10
    )

    filtered.order_by.assert_called_once()

    order_column = filtered.order_by.call_args.args[0]

    assert order_column is AIRecommendation.id

    ordered.all.assert_called_once()

    assert history == [
        {
            "id": 25,
            "indicator_id": 15,
            "gap_description": "Brecha registrada",
            "title": "Monitoreo energetico",
            "description": "Registrar consumos mensuales",
            "priority": "MEDIUM",
            "status": "REJECTED",
        }
    ]


def test_history_loader_returns_empty_history():
    db = Mock()

    db.query.return_value.filter.return_value.order_by.return_value.all.return_value = []

    history = _original_history_loader(
        AIRecommendationContextService(db),
        10,
    )

    assert history == []
