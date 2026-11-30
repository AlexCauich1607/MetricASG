from types import SimpleNamespace as NS

import pytest

from app.services.evaluations_service import EvaluationService
from app.services.methodology_service import MethodologyService
from app.models.ambit_model import Ambit
from app.models.maturity_level_model import MaturityLevel


class Query:

    def __init__(self, rows):
        self.rows = rows

    def options(self, *args):
        return self

    def filter(self, *args):
        return self

    def order_by(self, *args):
        return self

    def all(self):
        return self.rows


class Database:

    def __init__(self, ambits, levels):
        self.rows = {
            Ambit: ambits,
            MaturityLevel: levels,
        }
        self.queries = []

    def query(self, model):
        self.queries.append(model)
        return Query(self.rows[model])


def component(id, order, name="Component"):
    return NS(
        id=id,
        ambit_id=10,
        name=name,
        description=None,
        display_order=order,
    )


def answer(id, level, text="Answer"):
    return NS(
        id=id,
        maturity_level_id=level,
        text=text,
    )


def indicator(id, component_id=None, title=None, answers=None):
    return NS(
        id=id,
        title=title,
        question=f"Question {id}",
        component_id=component_id,
        answers=answers if answers is not None else [],
    )


@pytest.fixture
def catalog(monkeypatch):

    monkeypatch.setattr(
        MethodologyService,
        "get_active",
        lambda self: NS(id=20, version="2.0.0"),
    )

    ambit = NS(
        id=10,
        name="Environmental",
        letter="A",
        color="#5D9732",
        components=[],
        indicators=[],
    )

    levels = [
        NS(id=1, name="Initial", value=0),
        NS(id=2, name="Advanced", value=2),
    ]

    database = Database([ambit], levels)

    return ambit, database, EvaluationService(database)


def test_structure_includes_methodology_identity(catalog):

    _, _, service = catalog

    result = service.get_structure()

    assert result["methodology_id"] == 20
    assert result["methodology_version"] == "2.0.0"


def test_legacy_indicators_are_preserved(catalog):

    ambit, _, service = catalog

    ambit.indicators = [
        indicator(3),
        indicator(1),
        indicator(2),
    ]

    result = service.get_structure()["ambits"][0]

    assert result["components"] == []
    assert [item["id"] for item in result["indicators"]] == [
        1, 2, 3
    ]

    assert all(
        item["title"] is None
        and item["component_id"] is None
        for item in result["indicators"]
    )


def test_components_follow_configured_order(catalog):

    ambit, _, service = catalog

    ambit.components = [
        component(20, 2),
        component(30, 1),
        component(10, 1),
    ]

    result = service.get_structure()["ambits"][0]

    assert [item["id"] for item in result["components"]] == [
        10, 30, 20
    ]


def test_indicators_are_grouped_by_component(catalog):

    ambit, _, service = catalog

    ambit.components = [
        component(100, 2),
        component(200, 1),
    ]

    ambit.indicators = [
        indicator(1, 100),
        indicator(2, None),
        indicator(4, 200),
        indicator(3, 200),
        indicator(5, 100),
    ]

    result = service.get_structure()["ambits"][0]

    assert [item["id"] for item in result["indicators"]] == [
        3, 4, 1, 5, 2
    ]


def test_empty_components_do_not_create_questions(catalog):

    ambit, _, service = catalog

    ambit.components = [
        component(100, 1),
        component(200, 2),
    ]

    ambit.indicators = [indicator(1, 100)]

    result = service.get_structure()["ambits"][0]

    assert len(result["components"]) == 2
    assert len(result["indicators"]) == 1


def test_indicator_titles_and_questions_are_preserved(catalog):

    ambit, _, service = catalog

    ambit.indicators = [
        indicator(1, title="Water management")
    ]

    result = service.get_structure()["ambits"][0]["indicators"][0]

    assert result["title"] == "Water management"
    assert result["question"] == "Question 1"


def test_answer_identity_and_values_are_preserved(catalog):

    ambit, _, service = catalog

    ambit.indicators = [
        indicator(
            1,
            answers=[
                answer(20, 2, "Advanced answer"),
                answer(10, 1, "Initial answer"),
            ],
        ),
    ]

    result = service.get_structure()["ambits"][0]
    answers = result["indicators"][0]["answers"]

    assert [item["id"] for item in answers] == [10, 20]
    assert [item["value"] for item in answers] == [0, 2]
    assert [item["maturity_level_id"] for item in answers] == [1, 2]
    assert answers[0]["text"] == "Initial answer"
    assert answers[1]["maturity_name"] == "Advanced"


def test_answer_sorting_is_deterministic(catalog):

    ambit, _, service = catalog

    ambit.indicators = [
        indicator(
            1,
            answers=[
                answer(20, 1),
                answer(10, 1),
            ],
        )
    ]

    result = service.get_structure()["ambits"][0]

    assert [
        item["id"]
        for item in result["indicators"][0]["answers"]
    ] == [10, 20]


def test_unknown_maturity_level_does_not_break_serialization(catalog):

    ambit, _, service = catalog

    ambit.indicators = [
        indicator(
            1,
            answers=[
                answer(20, 999),
                answer(10, 1),
            ],
        )
    ]

    result = service.get_structure()["ambits"][0]
    answers = result["indicators"][0]["answers"]

    assert [item["id"] for item in answers] == [10, 20]
    assert answers[1]["value"] is None
    assert answers[1]["maturity_name"] is None


def test_empty_ambits_are_preserved(catalog):

    _, _, service = catalog

    result = service.get_structure()["ambits"][0]

    assert result["indicators"] == []
    assert result["components"] == []


def test_service_uses_eager_loaded_relationships(catalog):

    ambit, database, service = catalog

    ambit.indicators = [
        indicator(
            id,
            answers=[answer(id, 1)],
        )
        for id in range(1, 31)
    ]

    result = service.get_structure()

    assert len(result["ambits"][0]["indicators"]) == 30

    assert database.queries == [
        Ambit,
        MaturityLevel,
    ]
