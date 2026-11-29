from datetime import date

import pytest
from pydantic import ValidationError

from app.main import app
from app.models.evaluation_model import EvaluationStatus
from app.models.improvement_action_model import ImprovementAction
from app.models.improvement_action_request import (
    ImprovementActionCreate,
    ImprovementActionUpdate,
)
from app.services.token_service import get_current_user
from tests.test_evaluation_evidence import create_evidence_data


def build_payload():
    return {
        "title": "Monitoreo energetico",
        "gap_description": "Falta seguimiento energetico",
        "description": "Registrar consumos mensuales",
        "responsible": "Operaciones",
        "target_date": "2026-12-15",
    }


def test_title_is_required_on_create():
    payload = build_payload()
    del payload["title"]

    with pytest.raises(ValidationError):
        ImprovementActionCreate.model_validate(payload)


@pytest.mark.parametrize(
    "title",
    [None, "", "   ", "x" * 256],
)
def test_rejects_invalid_create_title(title):
    payload = build_payload()
    payload["title"] = title

    with pytest.raises(ValidationError):
        ImprovementActionCreate.model_validate(payload)


def test_create_title_trims_whitespace():
    payload = build_payload()
    payload["title"] = "  Monitoreo energetico  "

    result = ImprovementActionCreate.model_validate(payload)

    assert result.title == "Monitoreo energetico"


def test_accepts_maximum_title_length():
    payload = build_payload()
    payload["title"] = "x" * 255

    result = ImprovementActionCreate.model_validate(payload)

    assert len(result.title) == 255


@pytest.mark.parametrize(
    "title",
    ["", "   ", "x" * 256],
)
def test_rejects_invalid_update_title(title):
    with pytest.raises(ValidationError):
        ImprovementActionUpdate.model_validate(
            {"title": title}
        )


def test_update_title_trims_whitespace():
    payload = ImprovementActionUpdate.model_validate(
        {"title": "  Seguimiento mensual  "}
    )

    assert payload.title == "Seguimiento mensual"


def test_partial_update_can_omit_title():
    payload = ImprovementActionUpdate.model_validate(
        {"status": "IN_PROGRESS"}
    )

    assert "title" not in payload.model_dump(
        exclude_unset=True
    )


@pytest.fixture
def action_context(db_session):
    data = create_evidence_data(db_session)

    evaluation = data["evaluation"]
    evaluation.status = EvaluationStatus.COMPLETED

    db_session.flush()

    app.dependency_overrides[get_current_user] = (
        lambda: data["user"]
    )

    try:
        yield evaluation.id
    finally:
        app.dependency_overrides.pop(
            get_current_user,
            None,
        )


def test_title_persists_on_create_and_update(
    client,
    db_session,
    action_context,
):
    base = (
        f"/api/evaluations/{action_context}"
        "/improvement-actions"
    )

    payload = build_payload()

    response = client.post(base, json=payload)

    assert response.status_code == 201, response.text

    body = response.json()
    action_id = body["id"]

    assert body["title"] == payload["title"]

    stored = db_session.get(
        ImprovementAction,
        action_id,
    )

    assert stored.title == payload["title"]

    response = client.patch(
        f"{base}/{action_id}",
        json={"title": "Seguimiento mensual"},
    )

    assert response.status_code == 200, response.text
    assert response.json()["title"] == "Seguimiento mensual"

    db_session.refresh(stored)

    assert stored.title == "Seguimiento mensual"
    assert stored.description == payload["description"]

    response = client.get(f"{base}/{action_id}")

    assert response.status_code == 200
    assert response.json()["title"] == stored.title

    response = client.get(base)

    assert response.status_code == 200
    assert response.json()[0]["title"] == stored.title


def test_rejects_null_title_update(
    client,
    action_context,
):
    base = (
        f"/api/evaluations/{action_context}"
        "/improvement-actions"
    )

    response = client.post(
        base,
        json=build_payload(),
    )

    assert response.status_code == 201

    action_id = response.json()["id"]

    response = client.patch(
        f"{base}/{action_id}",
        json={"title": None},
    )

    assert response.status_code == 422

    response = client.get(f"{base}/{action_id}")

    assert response.status_code == 200
    assert response.json()["title"] == (
        build_payload()["title"]
    )


def test_status_update_preserves_title(
    client,
    action_context,
):
    base = (
        f"/api/evaluations/{action_context}"
        "/improvement-actions"
    )

    response = client.post(
        base,
        json=build_payload(),
    )

    assert response.status_code == 201

    action_id = response.json()["id"]

    response = client.patch(
        f"{base}/{action_id}",
        json={"status": "IN_PROGRESS"},
    )

    assert response.status_code == 200
    assert response.json()["title"] == (
        build_payload()["title"]
    )
    assert response.json()["status"] == "IN_PROGRESS"


def test_http_create_requires_title(
    client,
    action_context,
):
    payload = build_payload()
    del payload["title"]

    response = client.post(
        f"/api/evaluations/{action_context}"
        "/improvement-actions",
        json=payload,
    )

    assert response.status_code == 422
