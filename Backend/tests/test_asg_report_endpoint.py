"""HU-060A T07: corporate PDF HTTP contract and company isolation."""
from datetime import datetime, timedelta, timezone
from uuid import uuid4
from unittest.mock import Mock

import pytest
from jose import jwt
from sqlalchemy import event

from app.core.config import settings
from app.core.roles import CompanyRole
from app.models.ai_recommendation_model import AIRecommendation, AIRecommendationStatus
from app.models.auth_session_model import AuthSession
from app.models.company_model import Company
from app.models.company_membership_model import CompanyMembershipStatus
from app.models.evaluation_model import Evaluation
from app.models.improvement_action_model import ImprovementPriority
from app.services.asg_pdf_service import AsgPdfService, AsgPdfRenderError
from app.services.auth_service import AuthService
from app.services.evaluations_service import EvaluationService
from tests.test_evaluation import build_responses
from tests.test_evaluation_company_access import create_member, shared_evaluation_data


def url(evaluation_id):
    return f"/api/evaluations/{evaluation_id}/report/pdf"


def auth(user, db_session):
    """Issue a valid access token backed by a persistent AuthSession (OBS-R02-A1-03)."""
    sid = str(uuid4())
    db_session.add(
        AuthSession(
            sid=sid,
            user_id=user.id,
            expires_at=datetime.utcnow() + timedelta(days=1),
        )
    )
    db_session.flush()
    token = AuthService().create_token(
        data={"id": user.id, "sid": sid},
    )
    return {"Authorization": f"Bearer {token}"}


@pytest.fixture
def forbidden_renderer(monkeypatch):
    renderer = Mock(side_effect=AssertionError("Unauthorized request reached PDF renderer"))
    monkeypatch.setattr(AsgPdfService, "render_full_report_pdf", renderer)
    return renderer


@pytest.mark.parametrize("headers", [{}, {"Authorization": "Bearer invalid-token"}])
def test_report_requires_valid_token(client, forbidden_renderer, headers):
    response = client.get(url(1), headers=headers)
    assert response.status_code == 401, response.text
    forbidden_renderer.assert_not_called()


@pytest.mark.parametrize("role", list(CompanyRole))
def test_report_download_by_company_role(
    client, db_session, shared_evaluation_data, monkeypatch, role
):
    data = shared_evaluation_data
    evaluation = data["second"]
    reader, _ = create_member(db_session, data["company"].id, role)
    assert reader.id != evaluation.user_id
    evaluation_id = evaluation.id
    marker = "Restricted recommendation " + uuid4().hex
    recommendation = AIRecommendation(
        evaluation_id=evaluation_id,
        indicator_id=evaluation.indicator_responses[0].indicator_id,
        title=marker,
        description="Test recommendation description",
        gap_description="Test gap",
        justification="Test justification",
        priority=ImprovementPriority.HIGH,
        status=AIRecommendationStatus.PENDING,
    )
    db_session.add(recommendation)
    db_session.flush()
    headers = auth(reader, db_session)
    original = AsgPdfService.render_full_report_pdf
    contexts = []

    def capture_render(self, context):
        contexts.append(context)
        return original(self, context)

    monkeypatch.setattr(AsgPdfService, "render_full_report_pdf", capture_render)
    connection = db_session.connection()
    writes = []

    def inspect_statement(conn, cursor, statement, parameters, context, executemany):
        compiled = getattr(context, "compiled", None)
        if any(getattr(compiled, attr, False) for attr in ("isinsert", "isupdate", "isdelete")):
            writes.append(statement)
        elif statement.lstrip().split(None, 1)[0].upper() in {
            "INSERT", "UPDATE", "DELETE", "TRUNCATE", "ALTER", "DROP", "CREATE", "MERGE"
        }:
            writes.append(statement)

    event.listen(connection, "before_cursor_execute", inspect_statement)
    try:
        response = client.get(url(evaluation_id), headers=headers)
    finally:
        event.remove(connection, "before_cursor_execute", inspect_statement)

    assert response.status_code == 200, response.text[:1000]
    assert response.headers["content-type"] == "application/pdf"
    assert response.headers["content-disposition"] == (
        f'attachment; filename="reporte-asg-{evaluation_id}.pdf"'
    )
    assert response.headers["cache-control"] == "private, no-store"
    assert response.headers["x-content-type-options"] == "nosniff"
    assert response.content.startswith(b"%PDF-")
    assert response.content.rstrip().endswith(b"%%EOF")
    assert int(response.headers["content-length"]) == len(response.content)
    assert writes == []
    assert len(contexts) == 1
    recommendations = contexts[0]["findings"]["recommendations"]
    if role in (CompanyRole.COMPANY_ADMIN, CompanyRole.ASG_MANAGER):
        assert marker in str(recommendations)
    else:
        assert not recommendations
        assert marker not in str(contexts[0])


@pytest.mark.parametrize("restriction,expected", [
    ("outsider", 404),
    ("inactive_membership", 404),
    ("inactive_company", 404),
    ("inactive_user", 401),
    ("missing_evaluation", 404),
])
def test_report_denied_before_render(
    client, db_session, shared_evaluation_data, forbidden_renderer, restriction, expected
):
    data = shared_evaluation_data
    company = data["company"]
    evaluation_id = data["second"].id
    if restriction == "outsider":
        company = Company(name=f"Other PDF company {uuid4().hex}", active=True)
        db_session.add(company)
        db_session.flush()
    reader, membership = create_member(db_session, company.id, CompanyRole.AUDITOR)
    if restriction == "inactive_membership":
        membership.status = CompanyMembershipStatus.INACTIVE
    elif restriction == "inactive_company":
        company.active = False
    elif restriction == "inactive_user":
        reader.active = False
    elif restriction == "missing_evaluation":
        evaluation_id = -1
        assert db_session.get(Evaluation, evaluation_id) is None
    db_session.flush()
    response = client.get(url(evaluation_id), headers=auth(reader, db_session))
    assert response.status_code == expected, response.text
    if expected == 404:
        assert response.json()["detail"] == "Evaluation not found"
    forbidden_renderer.assert_not_called()


def test_report_rejects_draft(client, db_session, shared_evaluation_data, forbidden_renderer):
    data = shared_evaluation_data
    company = data["company"]
    company.biannual_evaluation = False
    company.next_evaluation = None
    db_session.flush()
    draft = EvaluationService(db_session).save_draft(
        {"company_id": company.id, "responses": build_responses(data)[:1]},
        data["first_author"].id,
    )
    response = client.get(url(draft["evaluation_id"]), headers=auth(data["first_author"], db_session))
    assert response.status_code == 409, response.text
    forbidden_renderer.assert_not_called()


def test_report_render_failure_is_controlled(client, db_session, shared_evaluation_data, monkeypatch):
    data = shared_evaluation_data
    renderer = Mock(side_effect=AsgPdfRenderError("private renderer diagnostic"))
    monkeypatch.setattr(AsgPdfService, "render_full_report_pdf", renderer)
    response = client.get(url(data["second"].id), headers=auth(data["first_author"], db_session))
    assert response.status_code == 500, response.text
    assert response.json() == {"detail": "Unable to generate corporate report"}
    assert "private renderer diagnostic" not in response.text
    renderer.assert_called_once()
