from app.models.ai_recommendation_response import (
    AIRecommendationProposal,
    AIRecommendationResponse,
)

from app.services.ai_recommendation_generation_schema import (
    build_recommendation_generation_schema,
)


def proposal_schema():
    schema = build_recommendation_generation_schema()

    return schema["properties"]["recommendations"]["items"]


def test_generation_schema_has_expected_root():
    schema = build_recommendation_generation_schema()

    assert schema["type"] == "object"

    assert schema["required"] == ["recommendations"]

    assert set(schema["properties"]) == {
        "recommendations",
    }

    recommendations = schema["properties"]["recommendations"]

    assert recommendations["type"] == "array"
    assert recommendations["items"]["type"] == "object"


def test_generation_schema_matches_pydantic_fields():
    generated = proposal_schema()

    assert set(generated["properties"]) == set(
        AIRecommendationProposal.model_fields
    )

    assert set(
        build_recommendation_generation_schema()["properties"]
    ) == set(
        AIRecommendationResponse.model_fields
    )


def test_generation_schema_requires_all_proposal_fields():
    generated = proposal_schema()

    assert set(generated["required"]) == {
        "indicator_id",
        "gap_description",
        "title",
        "description",
        "justification",
        "priority",
    }


def test_generation_schema_supports_nullable_indicator():
    indicator = proposal_schema()["properties"]["indicator_id"]

    assert set(indicator["type"]) == {
        "integer",
        "null",
    }

    assert indicator["minimum"] == 1


def test_generation_schema_preserves_allowed_priorities():
    priority = proposal_schema()["properties"]["priority"]

    assert priority["type"] == "string"

    assert set(priority["enum"]) == {
        "LOW",
        "MEDIUM",
        "HIGH",
    }


def test_generation_schema_forbids_additional_properties():
    schema = build_recommendation_generation_schema()

    assert schema["additionalProperties"] is False

    assert proposal_schema()["additionalProperties"] is False

    assert (
        AIRecommendationProposal.model_config["extra"]
        == "forbid"
    )

    assert (
        AIRecommendationResponse.model_config["extra"]
        == "forbid"
    )


def test_generation_schema_returns_independent_instances():
    first = build_recommendation_generation_schema()

    second = build_recommendation_generation_schema()

    first["required"].clear()

    first["properties"]["recommendations"]["items"][
        "properties"
    ]["priority"]["enum"].append("CRITICAL")

    assert second["required"] == ["recommendations"]

    priorities = second["properties"]["recommendations"][
        "items"
    ]["properties"]["priority"]["enum"]

    assert "CRITICAL" not in priorities

    assert second == build_recommendation_generation_schema()


def test_generation_schema_allows_empty_recommendations():
    schema = build_recommendation_generation_schema()

    recommendations = schema["properties"]["recommendations"]

    assert recommendations.get("minItems", 0) == 0

    result = AIRecommendationResponse.model_validate({
        "recommendations": [],
    })

    assert result.recommendations == []


def test_generation_schema_accepts_pydantic_proposal_fields():
    payload = {
        "recommendations": [
            {
                "indicator_id": None,
                "gap_description": "Registered gap",
                "title": "Energy monitoring",
                "description": "Record monthly consumption",
                "justification": "Improves monitoring",
                "priority": "MEDIUM",
            },
            {
                "indicator_id": 15,
                "gap_description": "Registered indicator gap",
                "title": "Efficiency review",
                "description": "Review consumption trends",
                "justification": "Supports energy management",
                "priority": "HIGH",
            },
        ],
    }

    required = set(proposal_schema()["required"])

    for proposal in payload["recommendations"]:
        assert set(proposal) == required

    result = AIRecommendationResponse.model_validate(
        payload
    )

    assert len(result.recommendations) == 2

    assert result.recommendations[0].indicator_id is None
    assert result.recommendations[1].indicator_id == 15

    assert result.model_dump() == payload
