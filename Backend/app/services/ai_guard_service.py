"""Persistent multi-process reservation, rate, and atomic budget guards for AI endpoints (PROD-05)."""

from __future__ import annotations

from concurrent.futures import TimeoutError as FuturesTimeoutError
from datetime import datetime, timedelta, timezone
from threading import Thread
from uuid import uuid4

from fastapi import HTTPException, status
from sqlalchemy import text
from sqlalchemy.engine import Engine
from sqlalchemy.orm import Session

from app.core.config import settings
from app.models.ai_execution_reservation_model import AIExecutionReservation
from app.models.audit_log_model import AuditLog

_AI_ACTIONS = ("ai.explanation_requested", "ai.recommendations_requested")
_AI_ADMISSION_LOCK_NAMESPACE = 62072
_AI_ADMISSION_LOCK_KEY = 1
_RESERVATION_GRACE_SECONDS = 5


class AIGuardService:
    """Enforces atomic multi-process AI reservations, rate limits, and global budget."""

    def __init__(self, db: Session):
        self.db = db

    def _acquire_admission_lock(self) -> None:
        bind = self.db.get_bind()
        if bind is None or bind.dialect.name != "postgresql":
            return
        self.db.execute(
            text("SELECT pg_advisory_xact_lock(:ns, :key)"),
            {"ns": _AI_ADMISSION_LOCK_NAMESPACE, "key": _AI_ADMISSION_LOCK_KEY},
        )

    def _expire_orphaned_reservations(self, now: datetime) -> None:
        (
            self.db.query(AIExecutionReservation)
            .filter(
                AIExecutionReservation.status == "RESERVED",
                AIExecutionReservation.expires_at <= now,
            )
            .update(
                {
                    AIExecutionReservation.status: "EXPIRED",
                    AIExecutionReservation.released_at: now,
                },
                synchronize_session=False,
            )
        )

    def reserve_execution(
        self,
        *,
        user_id: int,
        company_id: int | None,
        evaluation_id: int,
        operation: str,
    ) -> str:
        """Atomically validate limits, record consumption, and persist an execution reservation."""
        if operation not in {"explanation", "recommendations"}:
            raise ValueError(f"Unsupported AI operation: {operation}")

        try:
            self._acquire_admission_lock()
            now = datetime.now(timezone.utc)
            self._expire_orphaned_reservations(now)

            active_user_reservation = (
                self.db.query(AIExecutionReservation.id)
                .filter(
                    AIExecutionReservation.user_id == user_id,
                    AIExecutionReservation.status == "RESERVED",
                    AIExecutionReservation.expires_at > now,
                )
                .first()
            )
            if active_user_reservation is not None:
                raise HTTPException(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    detail="An AI request for this user is already in progress",
                )

            if company_id is not None:
                active_company_reservation = (
                    self.db.query(AIExecutionReservation.id)
                    .filter(
                        AIExecutionReservation.company_id == company_id,
                        AIExecutionReservation.status == "RESERVED",
                        AIExecutionReservation.expires_at > now,
                    )
                    .first()
                )
                if active_company_reservation is not None:
                    raise HTTPException(
                        status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                        detail="An AI request for this company is already in progress",
                    )

            one_hour_ago = now - timedelta(hours=1)
            one_day_ago = now - timedelta(days=1)

            user_count = (
                self.db.query(AuditLog)
                .filter(
                    AuditLog.actor_id == user_id,
                    AuditLog.action.in_(_AI_ACTIONS),
                    AuditLog.created_at >= one_hour_ago,
                )
                .count()
            )
            if user_count >= settings.ai_user_rate_limit_per_hour:
                raise HTTPException(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    detail="User AI request rate limit exceeded",
                )

            if company_id is not None:
                company_count = (
                    self.db.query(AuditLog)
                    .filter(
                        AuditLog.company_id == company_id,
                        AuditLog.action.in_(_AI_ACTIONS),
                        AuditLog.created_at >= one_hour_ago,
                    )
                    .count()
                )
                if company_count >= settings.ai_company_rate_limit_per_hour:
                    raise HTTPException(
                        status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                        detail="Company AI request rate limit exceeded",
                    )

            global_count = (
                self.db.query(AuditLog)
                .filter(
                    AuditLog.action.in_(_AI_ACTIONS),
                    AuditLog.created_at >= one_day_ago,
                )
                .count()
            )
            if global_count >= settings.ai_global_daily_limit:
                raise HTTPException(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    detail="Global AI daily budget exceeded",
                )

            reservation_id = str(uuid4())
            expires_at = now + timedelta(
                seconds=settings.ai_timeout_seconds + _RESERVATION_GRACE_SECONDS
            )

            self.db.add(
                AuditLog(
                    actor_id=user_id,
                    company_id=company_id,
                    action=f"ai.{operation}_requested",
                    resource_type="evaluation",
                    resource_id=evaluation_id,
                    context={"operation": operation},
                )
            )
            self.db.add(
                AIExecutionReservation(
                    reservation_id=reservation_id,
                    user_id=user_id,
                    company_id=company_id,
                    operation=operation,
                    status="RESERVED",
                    expires_at=expires_at,
                )
            )
            self.db.commit()
            return reservation_id
        except HTTPException:
            self.db.rollback()
            raise
        except Exception:
            self.db.rollback()
            raise

    def renew_reservation(self, reservation_id: str) -> bool:
        """Extend an active reservation's expiration without opening a long transaction."""
        try:
            now = datetime.now(timezone.utc)
            new_exp = now + timedelta(
                seconds=settings.ai_timeout_seconds + _RESERVATION_GRACE_SECONDS
            )
            updated = (
                self.db.query(AIExecutionReservation)
                .filter(
                    AIExecutionReservation.reservation_id == reservation_id,
                    AIExecutionReservation.status == "RESERVED",
                    AIExecutionReservation.expires_at > now,
                )
                .update(
                    {AIExecutionReservation.expires_at: new_exp},
                    synchronize_session=False,
                )
            )
            self.db.commit()
            return updated > 0
        except Exception:
            self.db.rollback()
            raise

    def release_execution(self, reservation_id: str, *, succeeded: bool) -> None:
        """Release a persistent execution reservation without refunding consumed budget."""
        try:
            now = datetime.now(timezone.utc)
            next_status = "COMPLETED" if succeeded else "FAILED"
            (
                self.db.query(AIExecutionReservation)
                .filter(
                    AIExecutionReservation.reservation_id == reservation_id,
                    AIExecutionReservation.status == "RESERVED",
                )
                .update(
                    {
                        AIExecutionReservation.status: next_status,
                        AIExecutionReservation.released_at: now,
                    },
                    synchronize_session=False,
                )
            )
            self.db.commit()
        except Exception:
            try:
                self.db.rollback()
            except Exception:
                pass

    @staticmethod
    def release_detached(bind, reservation_id: str, *, succeeded: bool) -> None:
        """Release a reservation from a fresh short-lived Session when a local worker finishes."""
        if not isinstance(bind, Engine):
            return
        detached_db = Session(bind=bind)
        try:
            AIGuardService(detached_db).release_execution(
                reservation_id, succeeded=succeeded
            )
        finally:
            detached_db.close()

    @staticmethod
    def watch_and_release_until_done(
        bind,
        reservation_id: str,
        future,
        *,
        renew_interval_seconds: float | None = None,
    ) -> None:
        """Keep an active local worker's reservation renewed until completion, then release."""
        if not isinstance(bind, Engine):
            return
        interval = (
            float(renew_interval_seconds)
            if renew_interval_seconds is not None
            else max(0.5, float(settings.ai_timeout_seconds) / 2.0)
        )

        def _watcher() -> None:
            while not future.done():
                try:
                    future.result(timeout=interval)
                    break
                except FuturesTimeoutError:
                    try:
                        detached_db = Session(bind=bind)
                        try:
                            AIGuardService(detached_db).renew_reservation(reservation_id)
                        finally:
                            detached_db.close()
                    except Exception:
                        pass
                except Exception:
                    break
            AIGuardService.release_detached(bind, reservation_id, succeeded=False)

        Thread(target=_watcher, daemon=True).start()
