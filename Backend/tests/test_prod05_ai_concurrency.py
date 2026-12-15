"""PROD-05 committed PostgreSQL concurrency tests (OBS-R02-A2-01 & OBS-R02-A2-02)."""

from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from threading import Event
from uuid import uuid4

import pytest
from fastapi import HTTPException
from sqlalchemy.orm import Session

from app.core.config import settings
from app.models.ai_execution_reservation_model import AIExecutionReservation
from app.models.audit_log_model import AuditLog
from app.services.ai_guard_service import AIGuardService
from tests.test_auth_session_concurrency import _resolve_committed_engine


@pytest.fixture
def committed_ai_db():
    engine, _ = _resolve_committed_engine()
    user_ids = [91001, 91002, 91003]
    try:
        yield engine
    finally:
        with Session(engine, autoflush=False) as db:
            db.query(AIExecutionReservation).filter(
                AIExecutionReservation.user_id.in_(user_ids)
            ).delete(synchronize_session=False)
            db.query(AuditLog).filter(
                AuditLog.actor_id.in_(user_ids)
            ).delete(synchronize_session=False)
            db.commit()
        engine.dispose()


def test_obs_a2_01_concurrent_same_user_blocked_while_first_in_provider_and_released_on_completion_or_error(
    committed_ai_db,
):
    engine = committed_ai_db
    entered_provider = Event()
    release_provider = Event()

    def worker_first():
        with Session(engine, autoflush=False) as db:
            guard = AIGuardService(db)
            res_id = guard.reserve_execution(
                user_id=91001, company_id=81001, evaluation_id=1, operation="explanation"
            )
            try:
                entered_provider.set()
                assert release_provider.wait(10)
            finally:
                guard.release_execution(res_id, succeeded=True)
            return 200

    def worker_second():
        assert entered_provider.wait(10)
        with Session(engine, autoflush=False) as db:
            try:
                AIGuardService(db).reserve_execution(
                    user_id=91001, company_id=81002, evaluation_id=2, operation="explanation"
                )
                return 200
            except HTTPException as exc:
                return exc.status_code

    with ThreadPoolExecutor(max_workers=2) as pool:
        f1 = pool.submit(worker_first)
        f2 = pool.submit(worker_second)
        assert f2.result(timeout=15) == 429
        release_provider.set()
        assert f1.result(timeout=15) == 200

    # After release, same user can reserve again; simulate provider failure -> still releases reservation
    with Session(engine, autoflush=False) as db:
        guard = AIGuardService(db)
        res_fail = guard.reserve_execution(
            user_id=91001, company_id=81001, evaluation_id=3, operation="explanation"
        )
        guard.release_execution(res_fail, succeeded=False)

        res_after_fail = guard.reserve_execution(
            user_id=91001, company_id=81001, evaluation_id=4, operation="explanation"
        )
        guard.release_execution(res_after_fail, succeeded=True)


def test_obs_a2_01_same_company_two_users_blocked_concurrently(committed_ai_db):
    engine = committed_ai_db
    entered_provider = Event()
    release_provider = Event()

    def user_a():
        with Session(engine, autoflush=False) as db:
            guard = AIGuardService(db)
            res_id = guard.reserve_execution(
                user_id=91001, company_id=81003, evaluation_id=1, operation="recommendations"
            )
            try:
                entered_provider.set()
                assert release_provider.wait(10)
            finally:
                guard.release_execution(res_id, succeeded=True)
            return 200

    def user_b():
        assert entered_provider.wait(10)
        with Session(engine, autoflush=False) as db:
            try:
                AIGuardService(db).reserve_execution(
                    user_id=91002, company_id=81003, evaluation_id=2, operation="recommendations"
                )
                return 200
            except HTTPException as exc:
                return exc.status_code

    with ThreadPoolExecutor(max_workers=2) as pool:
        f1 = pool.submit(user_a)
        f2 = pool.submit(user_b)
        assert f2.result(timeout=15) == 429
        release_provider.set()
        assert f1.result(timeout=15) == 200


def test_obs_a2_02_atomic_global_last_unit_race_different_companies(committed_ai_db, monkeypatch):
    engine = committed_ai_db
    with Session(engine, autoflush=False) as db:
        current_global = (
            db.query(AuditLog)
            .filter(
                AuditLog.action.in_(("ai.explanation_requested", "ai.recommendations_requested")),
                AuditLog.created_at >= datetime.now(timezone.utc) - timedelta(days=1),
            )
            .count()
        )
    monkeypatch.setattr(settings, "ai_global_daily_limit", current_global + 1)

    barrier_ready = Event()
    go = Event()

    def race_worker(uid, cid):
        with Session(engine, autoflush=False) as db:
            if uid == 91001:
                barrier_ready.set()
                assert go.wait(10)
            else:
                assert barrier_ready.wait(10)
                go.set()
            try:
                res_id = AIGuardService(db).reserve_execution(
                    user_id=uid, company_id=cid, evaluation_id=1, operation="explanation"
                )
                AIGuardService(db).release_execution(res_id, succeeded=True)
                return 200
            except HTTPException as exc:
                return exc.status_code

    with ThreadPoolExecutor(max_workers=2) as pool:
        f1 = pool.submit(race_worker, 91001, 81004)
        f2 = pool.submit(race_worker, 91002, 81005)
        results = sorted([f1.result(timeout=15), f2.result(timeout=15)])
    assert results == [200, 429]


def test_p04_slow_worker_after_deadline_blocks_second_request_until_worker_finishes(
    committed_ai_db, monkeypatch
):
    """P04: When a local worker continues running past deadline, reservation stays RESERVED until worker exits."""
    import httpx
    from app.services.gemini_provider import GeminiProvider

    engine = committed_ai_db
    worker_started = Event()
    worker_release = Event()

    def slow_unabortable_post(self, *args, **kwargs):
        worker_started.set()
        worker_release.wait(timeout=10)
        raise httpx.TimeoutException("late worker exit")

    monkeypatch.setattr(httpx.Client, "post", slow_unabortable_post)
    monkeypatch.setattr(settings, "ai_timeout_seconds", 4)
    monkeypatch.setattr(settings, "ai_user_rate_limit_per_hour", 10)
    monkeypatch.setattr(settings, "ai_company_rate_limit_per_hour", 20)
    monkeypatch.setattr(settings, "ai_global_daily_limit", 50)

    provider = GeminiProvider(api_key="test-key", model="gemini-test", timeout_seconds=1)

    with Session(engine, autoflush=False) as db1:
        guard1 = AIGuardService(db1)
        res_id = guard1.reserve_execution(
            user_id=91001, company_id=91001, evaluation_id=91001, operation="explanation"
        )
        try:
            with pytest.raises(RuntimeError, match="timed out"):
                provider.generate(system_prompt="sys", user_prompt="usr")
        finally:
            pending_future = provider.pending_local_future
            assert pending_future is not None
            assert worker_started.is_set()
            assert not pending_future.done()
            pending_future.add_done_callback(
                lambda _f: AIGuardService.release_detached(engine, res_id, succeeded=False)
            )

    # While worker thread is STILL running past deadline, second independent request MUST be rejected (429)
    with Session(engine, autoflush=False) as db2:
        with pytest.raises(HTTPException) as exc_info:
            AIGuardService(db2).reserve_execution(
                user_id=91001, company_id=91001, evaluation_id=91001, operation="explanation"
            )
        assert exc_info.value.status_code == 429

    # Release slow worker -> done_callback releases reservation as FAILED (no budget refund)
    worker_release.set()
    with pytest.raises(httpx.TimeoutException):
        pending_future.result(timeout=5)

    # Wait briefly for done_callback DB commit to complete, then verify 3rd request is admitted
    for _ in range(20):
        with Session(engine, autoflush=False) as check_db:
            row = (
                check_db.query(AIExecutionReservation)
                .filter(AIExecutionReservation.reservation_id == res_id)
                .one()
            )
            if row.status == "FAILED":
                break
        import time
        time.sleep(0.05)
    assert row.status == "FAILED"

    with Session(engine, autoflush=False) as db3:
        res_id_3 = AIGuardService(db3).reserve_execution(
            user_id=91001, company_id=91001, evaluation_id=91001, operation="explanation"
        )
        AIGuardService(db3).release_execution(res_id_3, succeeded=True)
        audit_count = db3.query(AuditLog).filter(AuditLog.actor_id == 91001).count()
        assert audit_count == 2


def test_f02_slow_worker_renews_reservation_past_original_expiry_and_blocks_second_request(
    committed_ai_db, monkeypatch
):
    """F02: Active worker renews expires_at past original expiration; 2nd request blocked until exit."""
    import time
    import httpx
    from app.services import ai_guard_service as ai_guard_mod
    from app.services.gemini_provider import GeminiProvider

    engine = committed_ai_db
    worker_started = Event()
    worker_release = Event()

    def slow_unabortable_post(self, *args, **kwargs):
        worker_started.set()
        worker_release.wait(timeout=15)
        raise httpx.TimeoutException("late worker exit")

    monkeypatch.setattr(httpx.Client, "post", slow_unabortable_post)
    monkeypatch.setattr(ai_guard_mod, "_RESERVATION_GRACE_SECONDS", 1)
    monkeypatch.setattr(settings, "ai_timeout_seconds", 1)
    monkeypatch.setattr(settings, "ai_user_rate_limit_per_hour", 10)
    monkeypatch.setattr(settings, "ai_company_rate_limit_per_hour", 20)
    monkeypatch.setattr(settings, "ai_global_daily_limit", 50)

    provider = GeminiProvider(api_key="test-key", model="gemini-test", timeout_seconds=1)

    with Session(engine, autoflush=False) as db1:
        res_id = AIGuardService(db1).reserve_execution(
            user_id=91002, company_id=91002, evaluation_id=91002, operation="explanation"
        )
        orig_expires_at = (
            db1.query(AIExecutionReservation.expires_at)
            .filter(AIExecutionReservation.reservation_id == res_id)
            .scalar()
        )
        try:
            with pytest.raises(RuntimeError, match="timed out"):
                provider.generate(system_prompt="sys", user_prompt="usr")
        finally:
            pending_future = provider.pending_local_future
            assert pending_future is not None and worker_started.is_set()
            AIGuardService.watch_and_release_until_done(
                engine, res_id, pending_future, renew_interval_seconds=0.4
            )

    # Wait past original expires_at (~2s from reserve) while worker stays alive
    time.sleep(2.4)
    assert not pending_future.done()

    with Session(engine, autoflush=False) as db_check:
        renewed_expires_at = (
            db_check.query(AIExecutionReservation.expires_at)
            .filter(AIExecutionReservation.reservation_id == res_id)
            .scalar()
        )
        assert renewed_expires_at > orig_expires_at

    # Second independent request MUST still be rejected (429) past original expiration
    with Session(engine, autoflush=False) as db2:
        with pytest.raises(HTTPException) as exc_info:
            AIGuardService(db2).reserve_execution(
                user_id=91002, company_id=91002, evaluation_id=91002, operation="explanation"
            )
        assert exc_info.value.status_code == 429

    # Release worker -> watcher marks FAILED -> 3rd request admitted
    worker_release.set()
    for _ in range(40):
        with Session(engine, autoflush=False) as db_done:
            st = (
                db_done.query(AIExecutionReservation.status)
                .filter(AIExecutionReservation.reservation_id == res_id)
                .scalar()
            )
            if st == "FAILED":
                break
        time.sleep(0.05)
    assert st == "FAILED"

    with Session(engine, autoflush=False) as db3:
        res_id_3 = AIGuardService(db3).reserve_execution(
            user_id=91002, company_id=91002, evaluation_id=91002, operation="explanation"
        )
        AIGuardService(db3).release_execution(res_id_3, succeeded=True)
        assert db3.query(AuditLog).filter(AuditLog.actor_id == 91002).count() == 2
