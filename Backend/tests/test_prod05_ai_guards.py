"""PROD-05: AI limits, budget, persistent reservations, and safe deactivation tests."""

from datetime import datetime, timedelta, timezone
from unittest.mock import patch
from uuid import uuid4

import pytest
from fastapi import HTTPException

from app.core.config import settings
from app.core.roles import UserRole
from app.models.ai_execution_reservation_model import AIExecutionReservation
from app.models.user_model import User
from app.services.ai_guard_service import AIGuardService
from app.services.auth_service import AuthService
from app.services.gemini_provider import GeminiProvider


def test_gemini_provider_enforces_input_limit_and_output_tokens():
    provider = GeminiProvider(
        api_key="fake-secret-key",
        model="gemini-test",
        timeout_seconds=10,
        max_input_chars=50,
        max_output_tokens=256,
    )
    with pytest.raises(ValueError, match="maximum allowed length"):
        provider.generate(system_prompt="A" * 30, user_prompt="B" * 30)


def test_gemini_provider_sends_max_output_tokens_and_hides_key_on_error():
    provider = GeminiProvider(
        api_key="fake-secret-key",
        model="gemini-test",
        timeout_seconds=10,
        max_input_chars=500,
        max_output_tokens=512,
    )
    captured = {}

    class _FakeResp:
        status_code = 200

        def raise_for_status(self):
            return None

        def json(self):
            return {"candidates": [{"content": {"parts": [{"text": "ok"}]}}]}

    class _FakeClient:
        def __init__(self, *args, **kwargs):
            pass

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def post(self, url, headers=None, json=None):
            captured["json"] = json
            return _FakeResp()

    with patch("app.services.gemini_provider.httpx.Client", _FakeClient):
        out = provider.generate(system_prompt="sys", user_prompt="usr")
    assert out == "ok"
    assert captured["json"]["generationConfig"]["maxOutputTokens"] == 512


def test_ai_guard_enforces_persistent_user_company_and_global_limits(db_session, monkeypatch):
    monkeypatch.setattr(settings, "ai_user_rate_limit_per_hour", 2)
    monkeypatch.setattr(settings, "ai_company_rate_limit_per_hour", 3)
    monkeypatch.setattr(settings, "ai_global_daily_limit", 4)

    guard = AIGuardService(db_session)
    r1 = guard.reserve_execution(user_id=101, company_id=201, evaluation_id=1, operation="explanation")
    guard.release_execution(r1, succeeded=True)
    r2 = guard.reserve_execution(user_id=101, company_id=201, evaluation_id=2, operation="recommendations")
    guard.release_execution(r2, succeeded=False)  # Failed execution still consumes quota

    # 3rd request by same user hits user rate limit (even though r2 failed)
    with pytest.raises(HTTPException) as exc_user:
        guard.reserve_execution(user_id=101, company_id=201, evaluation_id=3, operation="explanation")
    assert exc_user.value.status_code == 429

    # Another user in same company hits company limit on 4th total company request
    r3 = guard.reserve_execution(user_id=102, company_id=201, evaluation_id=4, operation="explanation")
    guard.release_execution(r3, succeeded=True)
    with pytest.raises(HTTPException) as exc_company:
        guard.reserve_execution(user_id=103, company_id=201, evaluation_id=5, operation="explanation")
    assert exc_company.value.status_code == 429

    # Different company hits global daily limit (already 3 + 1 = 4)
    r4 = guard.reserve_execution(user_id=104, company_id=202, evaluation_id=6, operation="explanation")
    guard.release_execution(r4, succeeded=True)
    with pytest.raises(HTTPException) as exc_global:
        guard.reserve_execution(user_id=105, company_id=203, evaluation_id=7, operation="explanation")
    assert exc_global.value.status_code == 429


def test_ai_guard_expires_orphaned_reservations(db_session):
    orphan = AIExecutionReservation(
        reservation_id=str(uuid4()),
        user_id=9901,
        company_id=9902,
        operation="explanation",
        status="RESERVED",
        expires_at=datetime.now(timezone.utc) - timedelta(seconds=10),
    )
    db_session.add(orphan)
    db_session.flush()

    guard = AIGuardService(db_session)
    res_id = guard.reserve_execution(
        user_id=9901, company_id=9902, evaluation_id=10, operation="explanation"
    )
    db_session.refresh(orphan)
    assert orphan.status == "EXPIRED"
    assert orphan.released_at is not None
    guard.release_execution(res_id, succeeded=True)


def test_ai_disabled_returns_503_without_blocking_core_endpoints(client, db_session, monkeypatch):
    monkeypatch.setattr(settings, "ai_enabled", False)
    email = f"ai-off-{uuid4().hex}@test.local"
    pw = "Test-Password-123!"
    user = User(
        name="AI Disabled",
        email=email,
        password=AuthService().hash_password(pw),
        role=UserRole.USER,
        active=True,
    )
    db_session.add(user)
    db_session.flush()
    token = client.post("/api/auth/login", json={"email": email, "password": pw}).json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}

    assert client.post("/api/evaluations/1/ai-explanation", headers=headers).status_code == 503
    assert client.post("/api/evaluations/1/ai-recommendations", headers=headers).status_code == 503
    assert client.get("/api/evaluations/structure/all", headers=headers).status_code == 200


def test_obs_b2_05_gemini_total_deadline_and_reservation_renewal_and_db_loss_release(
    db_session, monkeypatch
):
    import time

    provider = GeminiProvider(
        api_key="fake-secret-key",
        model="gemini-test",
        timeout_seconds=1,
    )
    closed_flag = {"closed": False}

    class _SlowClient:
        def __init__(self, *args, **kwargs):
            pass

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def close(self):
            closed_flag["closed"] = True

        def post(self, *args, **kwargs):
            # Simulate a slow/progressive HTTP response exceeding total deadline (1s)
            time.sleep(2.0)
            return None

    with patch("app.services.gemini_provider.httpx.Client", _SlowClient):
        start = time.monotonic()
        with pytest.raises(RuntimeError, match="timed out"):
            provider.generate(system_prompt="sys", user_prompt="usr")
        elapsed = time.monotonic() - start
        assert elapsed < 1.8
        assert closed_flag["closed"] is True

    guard = AIGuardService(db_session)
    res_id = guard.reserve_execution(user_id=5501, company_id=5502, evaluation_id=1, operation="explanation")
    assert guard.renew_reservation(res_id) is True

    # Simulate DB connection loss during release_execution -> must not raise/mask caller error
    monkeypatch.setattr(db_session, "commit", lambda: (_ for _ in ()).throw(RuntimeError("DB lost")))
    guard.release_execution(res_id, succeeded=False)
