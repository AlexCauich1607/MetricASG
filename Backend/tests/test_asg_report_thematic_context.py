from copy import deepcopy

import pytest

from app.reports.presentation import build_context
from app.reports.thematic_presentation import (
    bar_width,
    build_thematic_context,
)

from tests.test_asg_report_content import sample


def raw_indicator(indicator_id=1, score=8):
    return {
        "indicator_id": indicator_id,
        "title": "Water efficiency",
        "question": "Water management question",
        "score": score,
        "maturity_level": (
            "Intermedio" if score is not None else None
        ),
        "maturity_color": "#315D91",
        "answer_text": (
            "Selected answer" if score is not None else None
        ),
    }


def component(
    component_id,
    order,
    indicators,
    score,
    name="Water",
):
    return {
        "component_id": component_id,
        "name": name,
        "description": "Component description",
        "display_order": order,
        "score": score,
        "indicator_count": len(indicators),
        "answered_count": sum(
            i["score"] is not None for i in indicators
        ),
        "indicators": indicators,
    }


def enriched_sample():
    data = sample()

    ambit = data["ambits"][0]

    catalog = data["indicator_catalog"]

    catalog[4] = dict(
        catalog[1],
        code="A02",
        title="Second indicator",
        score=10,
    )

    catalog[5] = dict(
        catalog[1],
        code="A03",
        title=None,
        score=6,
    )

    catalog[6] = dict(
        catalog[1],
        code="A04",
        title="Missing indicator",
        score=None,
        maturity=None,
        maturity_color=None,
    )

    ambit["components"] = [
        component(12, 2, [], None, "Empty"),
        component(
            11, 1,
            [raw_indicator(1, 8), raw_indicator(4, 10)],
            9,
        ),
        component(
            13, 3,
            [raw_indicator(6, None)],
            None,
            "Missing",
        ),
    ]

    ambit["unassigned_indicators"] = [
        dict(raw_indicator(5, 6), title=None)
    ]

    return data


def thematic(data):
    return build_context(data)["ambit_details"][0]


def test_legacy_context_has_no_thematic_section():
    context = thematic(sample())

    assert context["has_components"] is False
    assert context["thematic_components"] == []
    assert context["thematic_indicators"] == []
    assert context["unassigned_indicators"] == []
    assert context["groups"] == []
    assert len(context["indicators"]) == 1


def test_components_preserve_catalog_order():
    context = thematic(enriched_sample())

    assert context["has_components"] is True

    assert [
        c["component_id"]
        for c in context["thematic_components"]
    ] == [11, 12, 13]


def test_component_score_is_not_recalculated():
    data = enriched_sample()

    # Presentation must consume the supplied analytical result.
    data["ambits"][0]["components"][1]["score"] = 8.75

    context = thematic(data)

    assert context["thematic_components"][0]["score"] == 8.75


def test_component_bar_uses_methodology_maximum():
    context = thematic(enriched_sample())

    assert context["thematic_components"][0]["bar_width"] == 180

    assert bar_width(7.5, 15) == 100


def test_empty_component_has_no_bar():
    context = thematic(enriched_sample())

    empty = context["thematic_components"][1]

    assert empty["score"] is None
    assert empty["bar_width"] is None
    assert empty["indicator_count"] == 0
    assert empty["answered_count"] == 0


def test_missing_indicator_is_not_zero():
    context = thematic(enriched_sample())

    missing = context["thematic_components"][2]

    assert missing["score"] is None
    assert missing["answered_count"] == 0
    assert missing["indicator_count"] == 1

    assert missing["indicators"][0]["score"] is None
    assert missing["indicators"][0]["bar_width"] is None


def test_zero_score_is_preserved():
    data = enriched_sample()

    data["indicator_catalog"][6]["score"] = 0

    missing = data["ambits"][0]["components"][2]

    missing["indicators"][0]["score"] = 0
    missing["score"] = 0
    missing["answered_count"] = 1

    context = thematic(data)

    zero = context["thematic_components"][2]

    assert zero["score"] == 0
    assert zero["bar_width"] == 0
    assert zero["answered_count"] == 1


def test_original_indicator_codes_are_preserved():
    context = thematic(enriched_sample())

    indicators = context["thematic_indicators"]

    assert [i["code"] for i in indicators] == [
        "A01", "A02", "A04", "A03"
    ]


def test_indicator_answer_and_identity_are_preserved():
    context = thematic(enriched_sample())

    indicator = context["thematic_indicators"][0]

    assert indicator["indicator_id"] == 1
    assert indicator["title"] == "Water efficiency"
    assert indicator["question"] == "Water management question"
    assert indicator["answer_text"] == "Selected answer"
    assert indicator["maturity"] == "Intermedio"


def test_unassigned_indicators_are_separate():
    context = thematic(enriched_sample())

    unassigned = context["unassigned_indicators"]

    assert len(unassigned) == 1
    assert unassigned[0]["indicator_id"] == 5
    assert unassigned[0]["title"] is None


def test_official_results_and_findings_are_preserved():
    data = enriched_sample()

    baseline = deepcopy(data)

    baseline["ambits"][0].pop("components")
    baseline["ambits"][0].pop("unassigned_indicators")

    previous = build_context(baseline)
    current = build_context(data)

    for key in (
        "summary",
        "performance",
        "history",
        "benchmark",
        "findings",
        "plan",
        "conclusion",
        "report_layout",
    ):
        assert current[key] == previous[key]

    for key in (
        "score",
        "maturity",
        "indicators",
        "distribution",
        "feedback",
        "groups",
    ):
        assert (
            current["ambit_details"][0][key]
            == previous["ambit_details"][0][key]
        )


def test_context_does_not_mutate_source():
    data = enriched_sample()

    original = deepcopy(data)

    build_context(data)

    assert data == original


def test_foreign_indicator_is_rejected():
    data = enriched_sample()

    data["ambits"][0]["unassigned_indicators"].append(
        raw_indicator(2)
    )

    with pytest.raises(
        ValueError,
        match="Indicator outside report ambit",
    ):
        thematic(data)


def test_duplicate_indicator_is_rejected():
    data = enriched_sample()

    data["ambits"][0]["unassigned_indicators"].append(
        raw_indicator(1)
    )

    with pytest.raises(
        ValueError,
        match="Duplicate thematic indicator",
    ):
        thematic(data)


def test_missing_catalog_indicator_is_rejected():
    data = enriched_sample()

    data["ambits"][0]["unassigned_indicators"] = []

    with pytest.raises(
        ValueError,
        match="Incomplete thematic indicator catalog",
    ):
        thematic(data)


def test_inconsistent_persisted_score_is_rejected():
    data = enriched_sample()

    data["ambits"][0]["unassigned_indicators"][0]["score"] = 7

    with pytest.raises(
        ValueError,
        match="Inconsistent persisted indicator score",
    ):
        thematic(data)


def test_unsafe_color_is_normalized():
    data = enriched_sample()

    data["ambits"][0]["unassigned_indicators"][0][
        "maturity_color"
    ] = "url(file:///restricted)"

    context = thematic(data)

    assert (
        context["unassigned_indicators"][0]["maturity_color"]
        == "#64748B"
    )


@pytest.mark.parametrize(
    "score",
    [-1, 11, float("nan"), float("inf"), True],
)
def test_invalid_bar_scores_are_rejected(score):
    with pytest.raises(ValueError):
        bar_width(score, 10)


def test_invalid_component_coverage_is_rejected():
    data = enriched_sample()

    data["ambits"][0]["components"][1]["answered_count"] = 1

    with pytest.raises(
        ValueError,
        match="Invalid component coverage",
    ):
        thematic(data)


def test_ambits_without_components_remain_unchanged():
    context = build_context(enriched_sample())

    assert [
        detail["has_components"]
        for detail in context["ambit_details"]
    ] == [True, False, False]

def titles_only_sample(title="Water efficiency"):
    data = sample()

    data["ambits"][0]["components"] = []

    data["ambits"][0]["unassigned_indicators"] = [
        dict(raw_indicator(1, 8), title=title)
    ]

    data["indicator_catalog"][1]["title"] = title

    return data


def test_titles_only_activates_detail_without_components():
    result = thematic(titles_only_sample())

    assert result["has_components"] is False
    assert result["has_thematic_detail"] is True
    assert result["thematic_components"] == []

    assert len(result["thematic_indicators"]) == 1

    indicator = result["thematic_indicators"][0]

    assert indicator["code"] == "A01"
    assert indicator["title"] == "Water efficiency"
    assert indicator["answer_text"] == "Selected answer"
    assert indicator["score"] == 8


@pytest.mark.parametrize("title", [None, "", "   "])
def test_missing_title_does_not_activate_detail(title):
    result = thematic(titles_only_sample(title))

    assert result["has_components"] is False
    assert result["has_thematic_detail"] is False
    assert result["thematic_indicators"] == []


def test_titles_only_preserves_official_results():
    data = titles_only_sample()

    baseline = deepcopy(data)
    baseline["ambits"][0].pop("unassigned_indicators")

    before = build_context(baseline)
    after = build_context(data)

    for key in (
        "summary",
        "performance",
        "history",
        "benchmark",
        "findings",
        "plan",
        "conclusion",
        "report_layout",
    ):
        assert before[key] == after[key]


def test_titles_only_preserves_untitled_indicators():
    data = titles_only_sample()

    data["indicator_catalog"][4] = dict(
        data["indicator_catalog"][1],
        code="A02",
        title=None,
        score=8,
    )

    data["ambits"][0]["unassigned_indicators"].append(
        dict(raw_indicator(4, 8), title=None)
    )

    result = thematic(data)

    assert result["has_thematic_detail"] is True

    assert [
        item["code"]
        for item in result["thematic_indicators"]
    ] == ["A01", "A02"]

    assert result["thematic_indicators"][1]["title"] is None


def test_components_without_titles_still_activate_detail():
    data = enriched_sample()

    for group in data["ambits"][0]["components"]:
        for indicator in group["indicators"]:
            indicator["title"] = None

    result = thematic(data)

    assert result["has_components"] is True
    assert result["has_thematic_detail"] is True


def test_titles_only_does_not_mutate_source():
    data = titles_only_sample()

    original = deepcopy(data)

    build_context(data)

    assert data == original
