from copy import deepcopy
from datetime import datetime, timezone
from unittest.mock import MagicMock, Mock, patch

import pytest

from app.database import seed as seed_module
from app.models.audit_log_model import AuditLog
from app.models.methodology_model import MethodologyStatus
from app.services.audit_service import (
    REDACTED_VALUE,
    AuditService,
    sanitize_audit_context,
)
from app.services.methodology_service import MethodologyService


def test_audit_sanitization_preserves_non_sensitive_data_and_metadata():
    db = Mock()
    created_at = datetime(2026, 12, 11, 12, 0, tzinfo=timezone.utc)
    payload = {
        "version": "1.0.0",
        "status": "PUBLISHED",
        "changed_fields": ["name", "version"],
        "token_type": "bearer",
        "password_changed": True,
        "has_password": True,
        "evaluation_id": 42,
        "summary": "Evaluation completed for methodology v1.0.0",
        "timestamp": created_at,
    }

    audit_log = AuditService.record(
        db=db,
        action="methodology.published",
        resource_type="methodology",
        resource_id=10,
        actor_id=7,
        company_id=3,
        context=payload,
    )

    assert isinstance(audit_log, AuditLog)
    assert audit_log.actor_id == 7
    assert audit_log.company_id == 3
    assert audit_log.action == "methodology.published"
    assert audit_log.resource_type == "methodology"
    assert audit_log.resource_id == 10
    assert audit_log.context == {
        "version": "1.0.0",
        "status": "PUBLISHED",
        "changed_fields": ["name", "version"],
        "token_type": "bearer",
        "password_changed": True,
        "has_password": True,
        "evaluation_id": 42,
        "summary": "Evaluation completed for methodology v1.0.0",
        "timestamp": created_at.isoformat(),
    }


@pytest.mark.parametrize(
    "field_name",
    [
        "password",
        "passwd",
        "pwd",
        "bf_password",
        "old_password",
        "new_password",
        "current_password",
        "confirm_password",
        "password_hash",
        "hashed_password",
        "token",
        "access_token",
        "refresh_token",
        "id_token",
        "invitation_token",
        "token_hash",
        "jwt",
        "authorization",
        "cookie",
        "cookies",
        "set_cookie",
        "set-cookie",
        "session_secret",
        "secret_key",
        "client_secret",
        "api_key",
        "x-api-key",
        "private_key",
        "credential",
        "credentials",
        "accessToken",
        "refreshToken",
        "passwordHash",
        "AUTHORIZATION",
    ],
)
def test_audit_sanitization_redacts_top_level_sensitive_variants(field_name):
    db = Mock()
    audit_log = AuditService.record(
        db=db,
        action="user.updated",
        resource_type="user",
        resource_id=1,
        actor_id=1,
        context={
            field_name: "super-secret-value",
            "safe_field": "visible",
        },
    )

    assert audit_log.context[field_name] == REDACTED_VALUE
    assert audit_log.context["safe_field"] == "visible"


def test_audit_sanitization_redacts_nested_and_mixed_structures():
    original = {
        "user_id": 15,
        "headers": {
            "Authorization": "Bearer secret-jwt-value",
            "Cookie": "refresh_token=abc123",
            "X-Request-Id": "req-001",
        },
        "attempts": [
            {"reason": "invalid_credentials", "password": "plain-password"},
            ("safe-item", {"refresh_token": "rt-999"}),
        ],
        "nested": {
            "metadata": {
                "invitation_token": "inv-123",
                "role": "COMPANY_ADMIN",
            },
            "raw_bearer": "Bearer eyJhbGciOiJIUzI1NiJ9.eyJpZCI6MX0.sig",
            "raw_hash": "$2b$12$abcdefghijklmnopqrstuuABCDEFGHIJKLMNOPQRSTUVWXYZ012",
        },
    }
    snapshot = deepcopy(original)

    sanitized = sanitize_audit_context(original)

    assert original == snapshot
    assert sanitized["user_id"] == 15
    assert REDACTED_VALUE in sanitized["headers"]["Authorization"]
    assert "secret-jwt-value" not in sanitized["headers"]["Authorization"]
    assert sanitized["headers"]["Cookie"] == REDACTED_VALUE
    assert sanitized["headers"]["X-Request-Id"] == "req-001"
    assert sanitized["attempts"][0] == {
        "reason": "invalid_credentials",
        "password": REDACTED_VALUE,
    }
    assert sanitized["attempts"][1] == [
        "safe-item",
        {"refresh_token": REDACTED_VALUE},
    ]
    assert sanitized["nested"]["metadata"] == {
        "invitation_token": REDACTED_VALUE,
        "role": "COMPANY_ADMIN",
    }
    assert "eyJhbGciOiJIUzI1NiJ9" not in sanitized["nested"]["raw_bearer"]
    assert REDACTED_VALUE in sanitized["nested"]["raw_bearer"]
    assert sanitized["nested"]["raw_hash"] == REDACTED_VALUE


def test_audit_sanitization_redacts_embedded_secrets_without_over_redacting():
    payload = {
        "note_1": "Header Authorization: Bearer tok_secret_123456 failed",
        "note_2": "Token eyJhbGciOiJIUzI1NiJ9.eyJpZCI6OTl9.sig12345 expired",
        "note_3": "Failed with password=MySecretPass99 and refresh_token=rt_abc_123",
        "note_4": "Found hash=$2b$12$abcdefghijklmnopqrstuuABCDEFGHIJKLMNOPQRSTUVWXYZ012 in log",
        "legitimate_note": "User updated methodology name and version cleanly",
        "token_type": "bearer",
    }

    sanitized = sanitize_audit_context(payload)

    assert sanitized["note_1"] == f"Header Authorization: Bearer {REDACTED_VALUE} failed"
    assert sanitized["note_2"] == f"Token {REDACTED_VALUE} expired"
    assert sanitized["note_3"] == (
        f"Failed with password={REDACTED_VALUE} and refresh_token={REDACTED_VALUE}"
    )
    assert sanitized["note_4"] == f"Found hash={REDACTED_VALUE} in log"
    assert sanitized["legitimate_note"] == "User updated methodology name and version cleanly"
    assert sanitized["token_type"] == "bearer"


def test_audit_sanitization_does_not_share_nested_references():
    nested_list = ["a", "b"]
    original = {"nested": {"items": nested_list}}

    sanitized = sanitize_audit_context(original)
    sanitized["nested"]["items"].append("c")

    assert original["nested"]["items"] == ["a", "b"]


def test_methodology_service_rolls_back_on_pre_commit_audit_failure():
    db = MagicMock()
    existing_methodology = MagicMock(
        id=1,
        name="ASG",
        version="1.0.0",
        status=MethodologyStatus.PUBLISHED,
        is_active=False,
    )
    db.query.return_value.filter.return_value.first.return_value = (
        existing_methodology
    )

    service = MethodologyService(db)

    with patch.object(service, "_validate_structural_readiness"):
        with patch(
            "app.services.methodology_service.AuditService.record",
            side_effect=RuntimeError("audit failure"),
        ):
            with pytest.raises(RuntimeError, match="audit failure"):
                service.activate(1, actor_id=10)

    db.rollback.assert_called_once()
    db.commit.assert_not_called()
    db.refresh.assert_not_called()


def test_methodology_service_rolls_back_on_commit_failure():
    db = MagicMock()
    existing_methodology = MagicMock(
        id=1,
        name="ASG",
        version="1.0.0",
        status=MethodologyStatus.DRAFT,
        is_active=False,
    )
    db.query.return_value.filter.return_value.first.return_value = (
        existing_methodology
    )
    db.commit.side_effect = RuntimeError("commit failure")

    service = MethodologyService(db)

    with patch.object(service, "_validate_structural_readiness"):
        with pytest.raises(RuntimeError, match="commit failure"):
            service.publish(1, actor_id=10)

    db.rollback.assert_called_once()
    db.refresh.assert_not_called()


def test_methodology_service_does_not_rollback_on_post_commit_refresh_failure():
    db = MagicMock()
    existing_methodology = MagicMock(
        id=1,
        name="ASG",
        version="1.0.0",
        status=MethodologyStatus.DRAFT,
        is_active=False,
    )
    db.query.return_value.filter.return_value.first.return_value = (
        existing_methodology
    )
    db.refresh.side_effect = RuntimeError("post-commit refresh failure")

    service = MethodologyService(db)

    with patch.object(service, "_validate_structural_readiness"):
        with pytest.raises(RuntimeError, match="post-commit refresh failure"):
            service.publish(1, actor_id=10)

    db.commit.assert_called_once()
    db.rollback.assert_not_called()


def test_methodology_publish_rejects_empty_methodology_without_mutation_or_audit():
    from fastapi import HTTPException

    db = MagicMock()
    draft_methodology = MagicMock(
        id=1,
        name="Empty Draft",
        version="1.0.0-empty",
        status=MethodologyStatus.DRAFT,
        is_active=False,
    )
    db.query.return_value.filter.return_value.first.return_value = (
        draft_methodology
    )
    db.query.return_value.filter.return_value.all.return_value = []

    service = MethodologyService(db)

    with patch("app.services.methodology_service.AuditService.record") as audit_mock:
        with pytest.raises(HTTPException) as exc_info:
            service.publish(1, actor_id=10)

    assert exc_info.value.status_code == 409
    assert draft_methodology.status == MethodologyStatus.DRAFT
    db.commit.assert_not_called()
    audit_mock.assert_not_called()


def test_methodology_activate_rejects_empty_methodology_without_mutation_or_audit():
    from fastapi import HTTPException

    db = MagicMock()
    published_methodology = MagicMock(
        id=1,
        name="Empty Published",
        version="1.0.0-empty-pub",
        status=MethodologyStatus.PUBLISHED,
        is_active=False,
    )
    db.query.return_value.filter.return_value.first.return_value = (
        published_methodology
    )
    db.query.return_value.filter.return_value.all.return_value = []

    service = MethodologyService(db)

    with patch("app.services.methodology_service.AuditService.record") as audit_mock:
        with pytest.raises(HTTPException) as exc_info:
            service.activate(1, actor_id=10)

    assert exc_info.value.status_code == 409
    assert published_methodology.is_active is False
    db.query.return_value.filter.return_value.update.assert_not_called()
    db.commit.assert_not_called()
    audit_mock.assert_not_called()


def test_methodology_rejects_maturity_level_score_range_gaps():
    from types import SimpleNamespace
    from fastapi import HTTPException

    db = MagicMock()
    draft_methodology = SimpleNamespace(
        id=1,
        name="Gap Methodology",
        version="1.0.0-gap",
        status=MethodologyStatus.DRAFT,
        is_active=False,
    )
    ambit = SimpleNamespace(id=10, methodology_id=1)
    ind1 = SimpleNamespace(id=100, ambit_id=10)
    ind2 = SimpleNamespace(id=101, ambit_id=10)
    lvl1 = SimpleNamespace(id=20, methodology_id=1, value=6, min_score=6.0, max_score=7.0)
    lvl2 = SimpleNamespace(id=21, methodology_id=1, value=10, min_score=9.0, max_score=10.0)

    # Sequence of .all() calls in _validate_structural_readiness:
    # ambits, indicators, maturity_levels, answered_indicator_ids
    db.query.return_value.filter.return_value.all.side_effect = [
        [ambit],
        [ind1, ind2],
        [(100,), (101,)],
    ]
    db.query.return_value.filter.return_value.order_by.return_value.all.return_value = [
        lvl1,
        lvl2,
    ]
    db.query.return_value.filter.return_value.first.return_value = draft_methodology

    service = MethodologyService(db)

    with pytest.raises(HTTPException) as exc_info:
        service.publish(1, actor_id=10)

    assert exc_info.value.status_code == 409
    assert draft_methodology.status == MethodologyStatus.DRAFT
    db.commit.assert_not_called()


def test_seed_skips_mutation_on_existing_initialized_published_methodology():
    db = MagicMock()
    published_methodology = MagicMock(
        id=1,
        version=seed_module.INITIAL_METHODOLOGY_VERSION,
        status=MethodologyStatus.PUBLISHED,
    )
    # First query returns Methodology; subsequent queries return an existing Ambit
    db.query.return_value.filter.return_value.first.side_effect = [
        published_methodology,
        (10,),
        None,
        None,
    ]

    result = seed_module.seed_database(db=db)

    assert result is published_methodology
    db.add.assert_not_called()
    db.commit.assert_not_called()
    db.close.assert_not_called()


def test_seed_skips_mutation_on_existing_archived_methodology():
    db = MagicMock()
    archived_methodology = MagicMock(
        id=1,
        version=seed_module.INITIAL_METHODOLOGY_VERSION,
        status=MethodologyStatus.ARCHIVED,
    )
    db.query.return_value.filter.return_value.first.side_effect = [
        archived_methodology,
        None,
        None,
        None,
    ]

    result = seed_module.seed_database(db=db)

    assert result is archived_methodology
    db.add.assert_not_called()
    db.commit.assert_not_called()
    db.close.assert_not_called()


def test_seed_rolls_back_on_failure_and_closes_owned_session():
    owned_db = MagicMock()
    owned_db.query.return_value.filter.return_value.first.side_effect = (
        RuntimeError("db failure")
    )

    with patch.object(seed_module, "SessionLocal", return_value=owned_db):
        with pytest.raises(RuntimeError, match="db failure"):
            seed_module.seed_database()

    owned_db.rollback.assert_called_once()
    owned_db.close.assert_called_once()
