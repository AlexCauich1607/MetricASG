from math import isfinite
import re


def safe_color(value):
    return (
        value
        if isinstance(value, str)
        and re.fullmatch(r"#[0-9A-Fa-f]{6}", value)
        else "#64748B"
    )


def bar_width(score, maximum):
    if score is None:
        return None

    if (
        isinstance(score, bool)
        or not isinstance(score, (int, float))
        or not isfinite(score)
        or not 0 <= score <= maximum
    ):
        raise ValueError("Invalid thematic score")

    return score / maximum * 200


def build_thematic_context(ambit, catalog, maximum):
    """Prepare report presentation without recalculating scores."""

    if not isfinite(maximum) or maximum <= 0:
        raise ValueError("Invalid thematic scale")

    components = ambit.get("components") or []
    raw_unassigned = ambit.get("unassigned_indicators") or []

    has_components = bool(components)

    has_titles = any(
        isinstance(indicator.get("title"), str)
        and bool(indicator["title"].strip())
        for indicator in raw_unassigned
    )

    has_thematic_detail = has_components or has_titles

    if not has_thematic_detail:
        return {
            "has_components": False,
            "has_thematic_detail": False,
            "thematic_components": [],
            "thematic_indicators": [],
            "unassigned_indicators": [],
        }

    seen = set()

    def prepare_indicator(raw):
        indicator_id = raw["indicator_id"]

        if indicator_id in seen:
            raise ValueError("Duplicate thematic indicator")

        source = catalog.get(indicator_id)

        if (
            source is None
            or source["ambit_id"] != ambit["ambit_id"]
        ):
            raise ValueError("Indicator outside report ambit")

        score = raw["score"]

        if score != source["score"]:
            raise ValueError("Inconsistent persisted indicator score")

        seen.add(indicator_id)

        return {
            "indicator_id": indicator_id,
            "code": source["code"],
            "title": (
                (raw.get("title") or "").strip() or None
            ),
            "question": raw.get("question"),
            "score": score,
            "bar_width": bar_width(score, maximum),
            "maturity": raw.get("maturity_level"),
            "maturity_color": safe_color(
                raw.get("maturity_color")
            ),
            "answer_text": raw.get("answer_text"),
        }

    result = []

    component_ids = set()

    for component in sorted(
        components,
        key=lambda item: (
            item["display_order"],
            item["component_id"],
        ),
    ):
        component_id = component["component_id"]

        if component_id in component_ids:
            raise ValueError("Duplicate report component")

        component_ids.add(component_id)

        indicators = [
            prepare_indicator(indicator)
            for indicator in component["indicators"]
        ]

        answered = sum(
            item["score"] is not None
            for item in indicators
        )

        if component["indicator_count"] != len(indicators):
            raise ValueError("Invalid component indicator count")

        if component["answered_count"] != answered:
            raise ValueError("Invalid component coverage")

        score = component["score"]

        if (score is None) != (answered == 0):
            raise ValueError("Invalid component score availability")

        result.append({
            "component_id": component_id,
            "name": component["name"],
            "description": component.get("description"),
            "display_order": component["display_order"],
            "score": score,
            "bar_width": bar_width(score, maximum),
            "indicator_count": len(indicators),
            "answered_count": answered,
            "indicators": indicators,
        })

    unassigned = [
        prepare_indicator(indicator)
        for indicator in raw_unassigned
    ]

    expected = {
        indicator_id
        for indicator_id, source in catalog.items()
        if source["ambit_id"] == ambit["ambit_id"]
    }

    if seen != expected:
        raise ValueError("Incomplete thematic indicator catalog")

    return {
        "has_components": has_components,
        "has_thematic_detail": has_thematic_detail,
        "thematic_components": result,
        "thematic_indicators": [
            indicator
            for component in result
            for indicator in component["indicators"]
        ] + unassigned,
        "unassigned_indicators": unassigned,
    }
