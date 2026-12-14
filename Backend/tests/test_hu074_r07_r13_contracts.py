import ast
from datetime import datetime, timezone
import importlib
from pathlib import Path
import subprocess
import sys
from unittest.mock import MagicMock, patch

import pytest
from fastapi import HTTPException
from pydantic import ValidationError

from app.methodology_component_schemas import (
    AmbitComponentCreate,
    AmbitComponentUpdate,
    CatalogWriteSchema,
    IndicatorCreate,
    IndicatorUpdate,
)
from app.models.ambit_model import Ambit
from app.models.evaluation_ambit_score_model import EvaluationAmbitScore
from app.models.evaluation_model import Evaluation
from app.models.indicator_answer_model import IndicatorAnswer
from app.models.methodology_model import Methodology
from app.models.user_model import User
from app.services.evaluations_service import EvaluationService


BACKEND_ROOT = Path(__file__).resolve().parents[1]


def test_r07_company_relationship_modules_and_user_relations_removed():
    with pytest.raises(ModuleNotFoundError):
        importlib.import_module("app.models.company_relationship_model")

    with pytest.raises(ModuleNotFoundError):
        importlib.import_module("app.controllers.company_relationship_controller")

    assert not hasattr(User, "relations")
    assert not hasattr(User, "related_to")


def test_r07_and_improvement_action_mappers_clean_in_fresh_python_process():
    script = """
import warnings
from sqlalchemy import inspect
from sqlalchemy.orm import configure_mappers

with warnings.catch_warnings(record=True) as captured:
    warnings.simplefilter("always")
    import app.models  # noqa: F401
    from app.models.improvement_action_model import ImprovementAction
    configure_mappers()

overlap_warnings = [
    str(w.message)
    for w in captured
    if "overlaps" in str(w.message).lower()
    or "companyrelationship" in str(w.message).lower()
]
assert overlap_warnings == [], f"Unexpected overlap warnings: {overlap_warnings}"

redef_warnings = [
    str(w.message)
    for w in captured
    if "ai_recommendation_id" in str(w.message).lower()
    or "redefin" in str(w.message).lower()
]
assert redef_warnings == [], f"Unexpected redefinition warnings: {redef_warnings}"

assert hasattr(ImprovementAction, "ai_recommendation_id")
mapper = inspect(ImprovementAction)
assert "ai_recommendation_id" in mapper.attrs
"""
    proc = subprocess.run(
        [sys.executable, "-c", script],
        cwd=str(BACKEND_ROOT),
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc.returncode == 0, f"stdout={proc.stdout}\nstderr={proc.stderr}"


def test_r13_evaluations_service_uses_session_get_instead_of_query_get():
    source_path = BACKEND_ROOT / "app" / "services" / "evaluations_service.py"
    tree = ast.parse(source_path.read_text(encoding="utf-8"))

    query_get_calls = []
    for node in ast.walk(tree):
        if (
            isinstance(node, ast.Call)
            and isinstance(node.func, ast.Attribute)
            and node.func.attr == "get"
            and isinstance(node.func.value, ast.Call)
            and isinstance(node.func.value.func, ast.Attribute)
            and node.func.value.func.attr == "query"
        ):
            query_get_calls.append(node.lineno)

    assert query_get_calls == []

    db = MagicMock()
    expected_answer = IndicatorAnswer(id=42, indicator_id=1)
    db.get.return_value = expected_answer

    service = EvaluationService(db)
    result = service.get_indicator_answer_or_error(42)

    assert result is expected_answer
    db.get.assert_called_once_with(IndicatorAnswer, 42)
    db.query.assert_not_called()

    db.get.reset_mock()
    db.get.return_value = None
    with pytest.raises(HTTPException) as exc_info:
        service.get_indicator_answer_or_error(999)

    assert exc_info.value.status_code == 422
    db.get.assert_called_once_with(IndicatorAnswer, 999)


def test_r13_build_evaluation_results_uses_session_get_for_ambit():
    db = MagicMock()
    ambit_score = EvaluationAmbitScore(
        evaluation_id=10,
        ambit_id=7,
        score=80.0,
        maturity_level_id=None,
    )
    ambit = Ambit(
        id=7,
        name="Ambiental",
        letter="A",
        color="#00AA00",
        methodology_id=1,
    )

    def query_side_effect(model):
        q = MagicMock()
        if model is EvaluationAmbitScore:
            q.filter.return_value.all.return_value = [ambit_score]
        else:
            q.filter.return_value.first.return_value = None
        return q

    db.query.side_effect = query_side_effect
    db.get.return_value = ambit

    evaluation = Evaluation(
        id=10,
        methodology_id=1,
        global_score=80.0,
        global_maturity_level_id=None,
        date=datetime(2026, 12, 14, tzinfo=timezone.utc),
    )
    evaluation.methodology = Methodology(id=1, name="MetricASG", version="1.0.0")

    with patch(
        "app.services.evaluations_service.EvaluationComponentAnalysisService"
    ) as mock_comp_cls:
        mock_comp_cls.return_value.build.return_value = {}
        result = EvaluationService(db)._build_evaluation_results(evaluation)

    db.get.assert_called_once_with(Ambit, 7)
    assert len(result["ambits"]) == 1
    assert result["ambits"][0]["ambit_id"] == 7
    assert result["ambits"][0]["ambit_name"] == "Ambiental"


@pytest.mark.parametrize(
    "schema_cls, valid_payload",
    [
        (
            AmbitComponentCreate,
            {"ambit_id": 1, "name": "Gobernanza", "display_order": 0},
        ),
        (
            AmbitComponentUpdate,
            {"name": "Actualizado"},
        ),
        (
            IndicatorCreate,
            {"ambit_id": 1, "question": "Pregunta", "title": "Titulo"},
        ),
        (
            IndicatorUpdate,
            {"title": "Nuevo titulo"},
        ),
    ],
)
def test_r13_catalog_write_schemas_use_config_dict_and_forbid_extra(
    schema_cls,
    valid_payload,
):
    assert CatalogWriteSchema.model_config.get("extra") == "forbid"
    instance = schema_cls(**valid_payload)
    assert instance is not None

    with pytest.raises(ValidationError):
        schema_cls(**valid_payload, unexpected_field="nope")


def test_r13_catalog_write_schemas_preserve_strict_constraints():
    with pytest.raises(ValidationError):
        AmbitComponentCreate(ambit_id=0, name="Invalid")

    with pytest.raises(ValidationError):
        AmbitComponentCreate(ambit_id="1", name="Invalid")

    with pytest.raises(ValidationError):
        AmbitComponentCreate(ambit_id=1, name="Invalid", display_order=-1)


def test_r13_auth_controller_uses_model_dump_without_dict_calls():
    source_path = BACKEND_ROOT / "app" / "controllers" / "auth_controller.py"
    tree = ast.parse(source_path.read_text(encoding="utf-8"))

    dict_calls = [
        node.lineno
        for node in ast.walk(tree)
        if isinstance(node, ast.Call)
        and isinstance(node.func, ast.Attribute)
        and node.func.attr == "dict"
    ]
    model_dump_calls = [
        node.lineno
        for node in ast.walk(tree)
        if isinstance(node, ast.Call)
        and isinstance(node.func, ast.Attribute)
        and node.func.attr == "model_dump"
    ]

    assert dict_calls == []
    assert len(model_dump_calls) == 2
