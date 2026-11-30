"""Structured generation schema for AI improvement recommendations."""


def build_recommendation_generation_schema() -> dict:
    """Return a fresh JSON schema for structured LLM generation.

    This schema controls the generated structure. Pydantic and
    methodological validation remain authoritative in the backend.
    """

    properties = {
        "indicator_id": {
            "type": ["integer", "null"],
            "minimum": 1,
            "description": (
                "Exact indicator identifier from the authorized "
                "gap, or null when the gap has no indicator."
            ),
        },
        "gap_description": {
            "type": "string",
            "description": (
                "Exact description of the authorized evaluation "
                "gap. Do not translate or reformulate."
            ),
        },
        "title": {
            "type": "string",
            "description": (
                "Non-blank recommendation title. "
                "Between 1 and 255 characters."
            ),
        },
        "description": {
            "type": "string",
            "description": (
                "Non-blank, concrete improvement proposal. "
                "Between 1 and 2000 characters."
            ),
        },
        "justification": {
            "type": "string",
            "description": (
                "Non-blank justification grounded in the "
                "authorized evaluation context."
            ),
        },
        "priority": {
            "type": "string",
            "enum": ["LOW", "MEDIUM", "HIGH"],
            "description": (
                "Exact priority of the authorized gap."
            ),
        },
    }

    return {
        "type": "object",
        "additionalProperties": False,
        "properties": {
            "recommendations": {
                "type": "array",
                "items": {
                    "type": "object",
                    "additionalProperties": False,
                    "properties": properties,
                    "required": list(properties),
                },
            },
        },
        "required": ["recommendations"],
    }
