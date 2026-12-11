import pytest

from uuid import uuid4
from sqlalchemy import text

from app.main import app
from app.services.token_service import get_current_user

from app.models.ambit_model import Ambit
from app.models.ambit_component_model import AmbitComponent
from app.models.evaluation_model import Evaluation
from app.models.evaluation_ambit_score_model import (
    EvaluationAmbitScore,
)
from app.models.evaluation_indicator_response_model import (
    EvaluationIndicatorResponse,
)
from app.models.indicator_model import Indicator
from app.models.indicator_answer_model import IndicatorAnswer
from app.models.methodology_model import (
    Methodology,
    MethodologyStatus,
)

from app.services.evaluations_service import EvaluationService
from app.services.evaluation_component_analysis_service import (
    EvaluationComponentAnalysisService,
)

from tests.test_evaluation import (
    create_evaluation_data,
    build_responses,
)


@pytest.fixture
def enriched(db_session):

    from tests.postgres_test_guard import assert_authorized_test_database

    db = db_session

    assert_authorized_test_database(db)

    data = create_evaluation_data(db)

    ambit = data["ambits"][0]

    energy = AmbitComponent(
        ambit_id=ambit.id,
        name="Energy",
        display_order=2,
    )

    water = AmbitComponent(
        ambit_id=ambit.id,
        name="Water",
        description="Water management",
        display_order=1,
    )

    empty = AmbitComponent(
        ambit_id=ambit.id,
        name="Empty",
        display_order=3,
    )

    db.add_all([energy, water, empty])
    db.flush()

    first = data["indicators"][0]
    first.component_id = water.id
    first.title = "Water efficiency"

    additions = [
        Indicator(
            ambit_id=ambit.id,
            component_id=water.id,
            title="Water consumption",
            question="Second water question",
        ),
        Indicator(
            ambit_id=ambit.id,
            component_id=energy.id,
            title="Energy efficiency",
            question="Energy question",
        ),
        Indicator(
            ambit_id=ambit.id,
            question="Unassigned question",
        ),
    ]

    for indicator in additions:
        db.add(indicator)
        db.flush()

    levels = data["maturity_levels"]

    responses = build_responses(data)

    for indicator, level in zip(
        additions,
        [levels[2], levels[0], levels[1]],
    ):

        answer = (
            db.query(IndicatorAnswer)
            .filter(
                IndicatorAnswer.indicator_id == indicator.id,
                IndicatorAnswer.maturity_level_id == level.id,
            )
            .first()
        )

        assert answer is not None

        answer.text = "Selected test answer"

        responses.append({
            "indicator_id": indicator.id,
            "indicator_answer_id": answer.id,
        })

    db.flush()

    service = EvaluationService(db)

    submitted = service.submit_evaluation(
        {"responses": responses},
        data["user"].id,
    )

    return {
        **data,
        "service": service,
        "evaluation_id": submitted["evaluation_id"],
        "water_id": water.id,
        "energy_id": energy.id,
        "empty_id": empty.id,
        "water_indicator_ids": [
            first.id,
            additions[0].id,
        ],
        "energy_indicator_id": additions[1].id,
        "unassigned_id": additions[2].id,
    }


def get_result(data):

    return data["service"].get_results_by_id(
        data["evaluation_id"],
        data["user"].id,
    )


def get_ambit(data, result):

    return next(
        ambit for ambit in result["ambits"]
        if ambit["ambit_id"] == data["ambits"][0].id
    )


def test_legacy_results_remain_compatible(db_session):

    data = create_evaluation_data(db_session)

    service = EvaluationService(db_session)

    submitted = service.submit_evaluation(
        {"responses": build_responses(data)},
        data["user"].id,
    )

    result = service.get_results_by_id(
        submitted["evaluation_id"],
        data["user"].id,
    )

    assert result["global_score"] == 8
    assert result["methodology_id"] == data["methodology"].id
    assert result["methodology_version"] == data["methodology"].version

    for ambit in result["ambits"]:

        assert ambit["score"] == 8
        assert ambit["components"] == []
        assert len(ambit["unassigned_indicators"]) == 1

        indicator = ambit["unassigned_indicators"][0]

        assert indicator["title"] is None
        assert indicator["score"] == 8


def test_component_order_and_scores(enriched):

    result = get_result(enriched)

    ambit = get_ambit(enriched, result)

    water, energy, empty = ambit["components"]

    assert [item["component_id"] for item in ambit["components"]] == [
        enriched["water_id"],
        enriched["energy_id"],
        enriched["empty_id"],
    ]

    assert water["score"] == 9
    assert water["indicator_count"] == 2
    assert water["answered_count"] == 2

    assert energy["score"] == 6

    assert empty["score"] is None
    assert empty["indicator_count"] == 0
    assert empty["answered_count"] == 0
    assert empty["indicators"] == []


def test_indicator_identity_and_selected_answer(enriched):

    ambit = get_ambit(enriched, get_result(enriched))

    water = ambit["components"][0]

    first, second = water["indicators"]

    assert first["indicator_id"] == enriched["water_indicator_ids"][0]
    assert first["title"] == "Water efficiency"
    assert first["score"] == 8
    assert first["maturity_level"] == "Intermedio"

    assert second["indicator_id"] == enriched["water_indicator_ids"][1]
    assert second["score"] == 10
    assert second["answer_text"] == "Selected test answer"
    assert second["indicator_answer_id"] is not None


def test_unassigned_indicators_are_not_lost(enriched):

    ambit = get_ambit(enriched, get_result(enriched))

    indicators = ambit["unassigned_indicators"]

    assert len(indicators) == 1
    assert indicators[0]["indicator_id"] == enriched["unassigned_id"]
    assert indicators[0]["score"] == 8

    assigned_ids = {
        item["indicator_id"]
        for component in ambit["components"]
        for item in component["indicators"]
    }

    assert enriched["unassigned_id"] not in assigned_ids


def test_official_scores_are_preserved(db_session, enriched):

    evaluation = db_session.get(
        Evaluation,
        enriched["evaluation_id"],
    )

    before = (
        evaluation.global_score,
        evaluation.global_maturity_level_id,
    )

    scores = (
        db_session.query(EvaluationAmbitScore)
        .filter(
            EvaluationAmbitScore.evaluation_id == evaluation.id
        )
        .all()
    )

    original_scores = {
        item.ambit_id: item.score
        for item in scores
    }

    result = get_result(enriched)

    assert result["global_score"] == before[0]

    assert {
        item["ambit_id"]: item["score"]
        for item in result["ambits"]
    } == original_scores

    ambit = get_ambit(enriched, result)

    assert ambit["score"] == 8

    db_session.refresh(evaluation)

    assert (
        evaluation.global_score,
        evaluation.global_maturity_level_id,
    ) == before


def test_component_scores_use_persisted_response_scores(
    db_session,
    enriched,
):

    response = (
        db_session.query(EvaluationIndicatorResponse)
        .filter(
            EvaluationIndicatorResponse.evaluation_id
            == enriched["evaluation_id"],
            EvaluationIndicatorResponse.indicator_id
            == enriched["water_indicator_ids"][0],
        )
        .one()
    )

    # Test historical data independently of the current level value.
    response.score = 4

    db_session.flush()

    ambit = get_ambit(enriched, get_result(enriched))

    assert ambit["components"][0]["score"] == 7
    assert ambit["score"] == 8


def test_zero_is_not_missing(db_session, enriched):

    response = (
        db_session.query(EvaluationIndicatorResponse)
        .filter(
            EvaluationIndicatorResponse.evaluation_id
            == enriched["evaluation_id"],
            EvaluationIndicatorResponse.indicator_id
            == enriched["energy_indicator_id"],
        )
        .one()
    )

    response.score = 0

    db_session.flush()

    ambit = get_ambit(enriched, get_result(enriched))

    energy = ambit["components"][1]

    assert energy["score"] == 0
    assert energy["answered_count"] == 1
    assert energy["indicators"][0]["score"] == 0


def test_partial_component_coverage(db_session, enriched):

    db_session.query(EvaluationIndicatorResponse).filter(
        EvaluationIndicatorResponse.evaluation_id
        == enriched["evaluation_id"],
        EvaluationIndicatorResponse.indicator_id
        == enriched["water_indicator_ids"][0],
    ).delete(synchronize_session=False)

    db_session.flush()

    ambit = get_ambit(enriched, get_result(enriched))

    water = ambit["components"][0]

    assert water["indicator_count"] == 2
    assert water["answered_count"] == 1
    assert water["score"] == 10

    missing = water["indicators"][0]

    assert missing["score"] is None
    assert missing["indicator_answer_id"] is None
    assert missing["answer_text"] is None


def test_component_without_responses_has_null_score(
    db_session,
    enriched,
):

    db_session.query(EvaluationIndicatorResponse).filter(
        EvaluationIndicatorResponse.evaluation_id
        == enriched["evaluation_id"],
        EvaluationIndicatorResponse.indicator_id
        == enriched["energy_indicator_id"],
    ).delete(synchronize_session=False)

    db_session.flush()

    ambit = get_ambit(enriched, get_result(enriched))

    energy = ambit["components"][1]

    assert energy["score"] is None
    assert energy["indicator_count"] == 1
    assert energy["answered_count"] == 0


def test_archived_methodology_uses_original_catalog(
    db_session,
    enriched,
):

    original = enriched["methodology"]

    original.is_active = False
    original.status = MethodologyStatus.ARCHIVED

    db_session.flush()

    replacement = Methodology(
        name="Replacement methodology",
        version=uuid4().hex,
        status=MethodologyStatus.PUBLISHED,
        is_active=True,
    )

    db_session.add(replacement)
    db_session.flush()

    foreign_ambit = Ambit(
        methodology_id=replacement.id,
        name="Replacement environmental",
    )

    db_session.add(foreign_ambit)
    db_session.flush()

    db_session.add(
        AmbitComponent(
            ambit_id=foreign_ambit.id,
            name="Foreign component",
        )
    )

    db_session.flush()

    result = get_result(enriched)

    assert result["methodology_id"] == original.id
    assert result["methodology_version"] == original.version

    ambit = get_ambit(enriched, result)

    assert [
        component["name"]
        for component in ambit["components"]
    ] == ["Water", "Energy", "Empty"]


def test_cross_methodology_response_is_excluded(
    db_session,
    enriched,
):

    other = Methodology(
        name="Foreign methodology",
        version=uuid4().hex,
        status=MethodologyStatus.DRAFT,
        is_active=False,
    )

    db_session.add(other)
    db_session.flush()

    ambit = Ambit(
        methodology_id=other.id,
        name="Foreign ambit",
    )

    db_session.add(ambit)
    db_session.flush()

    indicator = Indicator(
        ambit_id=ambit.id,
        question="Foreign question",
    )

    db_session.add(indicator)
    db_session.flush()

    db_session.add(
        EvaluationIndicatorResponse(
            evaluation_id=enriched["evaluation_id"],
            indicator_id=indicator.id,
            indicator_answer_id=None,
            maturity_level_id=enriched["maturity_levels"][0].id,
            score=10,
        )
    )

    db_session.flush()

    evaluation = db_session.get(
        Evaluation,
        enriched["evaluation_id"],
    )

    analysis = EvaluationComponentAnalysisService(
        db_session
    ).build(evaluation)

    assert ambit.id not in analysis

    ids = {
        item["indicator_id"]
        for detail in analysis.values()
        for item in detail["unassigned_indicators"]
    }

    ids.update(
        item["indicator_id"]
        for detail in analysis.values()
        for component in detail["components"]
        for item in component["indicators"]
    )

    assert indicator.id not in ids


def test_latest_results_include_component_analysis(enriched):

    latest = enriched["service"].get_latest_results(
        user_id=enriched["user"].id,
        company_id=enriched["company"].id,
    )

    assert latest == get_result(enriched)


@pytest.mark.parametrize("latest", [False, True])
def test_authenticated_results_endpoints(
    client,
    enriched,
    latest,
):

    app.dependency_overrides[get_current_user] = (
        lambda: enriched["user"]
    )

    try:

        if latest:

            response = client.get(
                "/api/evaluations/results/me",
                params={
                    "company_id": enriched["company"].id,
                },
            )

        else:

            response = client.get(
                f"/api/evaluations/{enriched['evaluation_id']}/results"
            )

        assert response.status_code == 200

        result = response.json()

        ambit = get_ambit(enriched, result)

        assert ambit["components"][0]["score"] == 9
        assert result["global_score"] == 8

    finally:

        app.dependency_overrides.pop(
            get_current_user,
            None,
        )
