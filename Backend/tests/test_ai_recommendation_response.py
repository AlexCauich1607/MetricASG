
import pytest
from pydantic import ValidationError

from app.models.ai_recommendation_response import (
    AIRecommendationResponse,
)


@pytest.fixture
def valid_payload():
    return {
        "recommendations": [
            {
                "indicator_id": 15,
                "gap_description": "Falta seguimiento periódico",
                "title": "Implementar seguimiento energético",
                "description": "Establecer revisiones mensuales",
                "justification": "Atiende la brecha registrada",
                "priority": "HIGH",
            }
        ]
    }


def test_accepts_valid_recommendations(valid_payload):
    response = AIRecommendationResponse.model_validate(valid_payload)

    assert len(response.recommendations) == 1
    assert response.recommendations[0].indicator_id == 15
    assert response.recommendations[0].priority == "HIGH"


def test_accepts_empty_recommendations():
    response = AIRecommendationResponse.model_validate(
        {"recommendations": []}
    )

    assert response.recommendations == []


def test_accepts_recommendation_without_indicator(valid_payload):
    valid_payload["recommendations"][0]["indicator_id"] = None

    response = AIRecommendationResponse.model_validate(valid_payload)

    assert response.recommendations[0].indicator_id is None


@pytest.mark.parametrize("indicator_id", [0, -1])
def test_rejects_invalid_indicator_id(valid_payload, indicator_id):
    valid_payload["recommendations"][0]["indicator_id"] = indicator_id

    with pytest.raises(ValidationError):
        AIRecommendationResponse.model_validate(valid_payload)


@pytest.mark.parametrize(
    "field",
    ["gap_description", "title", "description", "justification"],
)
def test_rejects_empty_required_text(valid_payload, field):
    valid_payload["recommendations"][0][field] = ""

    with pytest.raises(ValidationError):
        AIRecommendationResponse.model_validate(valid_payload)


def test_rejects_invalid_priority(valid_payload):
    valid_payload["recommendations"][0]["priority"] = "CRITICAL"

    with pytest.raises(ValidationError):
        AIRecommendationResponse.model_validate(valid_payload)


@pytest.mark.parametrize(
    "field",
    ["global_score", "new_score", "maturity_level"],
)
def test_rejects_unexpected_score_fields(valid_payload, field):
    valid_payload["recommendations"][0][field] = 100

    with pytest.raises(ValidationError):
        AIRecommendationResponse.model_validate(valid_payload)


def test_rejects_unexpected_root_fields(valid_payload):
    valid_payload["evaluation_score"] = 9.5

    with pytest.raises(ValidationError):
        AIRecommendationResponse.model_validate(valid_payload)


def test_rejects_missing_required_fields(valid_payload):
    del valid_payload["recommendations"][0]["justification"]

    with pytest.raises(ValidationError):
        AIRecommendationResponse.model_validate(valid_payload)


@pytest.mark.parametrize(
    "field",
    [
        "gap_description",
        "title",
        "description",
        "justification",
    ],
)
@pytest.mark.parametrize(
    "blank_value",
    [
        " ",
        "\t\n",
        "\u00a0",
    ],
)
def test_rejects_whitespace_only_proposal_fields(
    valid_payload,
    field,
    blank_value,
):
    valid_payload["recommendations"][0][field] = blank_value

    with pytest.raises(ValidationError):
        AIRecommendationResponse.model_validate(
            valid_payload
        )


def test_accepts_title_at_maximum_length(valid_payload):
    title = "A" * 255

    valid_payload["recommendations"][0]["title"] = title

    response = AIRecommendationResponse.model_validate(
        valid_payload
    )

    assert response.recommendations[0].title == title


def test_rejects_title_above_maximum_length(valid_payload):
    valid_payload["recommendations"][0]["title"] = (
        "A" * 256
    )

    with pytest.raises(ValidationError):
        AIRecommendationResponse.model_validate(
            valid_payload
        )


def test_accepts_description_at_maximum_length(
    valid_payload,
):
    description = "A" * 2000

    valid_payload["recommendations"][0]["description"] = (
        description
    )

    response = AIRecommendationResponse.model_validate(
        valid_payload
    )

    assert (
        response.recommendations[0].description
        == description
    )


def test_rejects_description_above_maximum_length(
    valid_payload,
):
    valid_payload["recommendations"][0]["description"] = (
        "A" * 2001
    )

    with pytest.raises(ValidationError):
        AIRecommendationResponse.model_validate(
            valid_payload
        )


def test_preserves_exact_source_gap_description(
    valid_payload,
):
    original = "  Brecha registrada\ncon detalle  "

    valid_payload["recommendations"][0]["gap_description"] = (
        original
    )

    response = AIRecommendationResponse.model_validate(
        valid_payload
    )

    assert (
        response.recommendations[0].gap_description
        == original
    )


def test_preserves_valid_proposal_text_without_normalizing(
    valid_payload,
):
    proposal = valid_payload["recommendations"][0]

    proposal["title"] = "  Gestion energetica  "

    proposal["description"] = (
        "Registrar  consumos\nmensualmente"
    )

    proposal["justification"] = (
        "  Atiende la brecha identificada  "
    )

    response = AIRecommendationResponse.model_validate(
        valid_payload
    )

    result = response.recommendations[0]

    assert result.title == proposal["title"]
    assert result.description == proposal["description"]
    assert result.justification == proposal["justification"]


def test_title_limit_counts_unicode_characters(valid_payload):
    title = "\u00e9" * 255

    valid_payload["recommendations"][0]["title"] = title

    response = AIRecommendationResponse.model_validate(
        valid_payload
    )

    assert response.recommendations[0].title == title
    assert len(response.recommendations[0].title) == 255


def test_description_limit_counts_unicode_characters(
    valid_payload,
):
    description = "\u00f1" * 2000

    valid_payload["recommendations"][0]["description"] = (
        description
    )

    response = AIRecommendationResponse.model_validate(
        valid_payload
    )

    assert (
        response.recommendations[0].description
        == description
    )

    assert (
        len(response.recommendations[0].description)
        == 2000
    )
