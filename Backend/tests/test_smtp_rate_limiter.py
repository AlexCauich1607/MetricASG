from concurrent.futures import ThreadPoolExecutor
from unittest.mock import MagicMock

from app.core.config import settings
from app.services.email_outbox_service import (
    EmailOutboxService,
    SmtpRateLimiter,
    _DeliverySnapshot,
)
from app.services.smtp_transport import SmtpAmbiguousError, SmtpTransientError


class _FakeClock:
    def __init__(self, initial: float = 100.0) -> None:
        self.now = initial
        self.sleeps: list[float] = []

    def __call__(self) -> float:
        return self.now

    def sleep(self, seconds: float) -> None:
        self.sleeps.append(seconds)
        self.now += seconds


def _make_snapshot(order_id: int) -> _DeliverySnapshot:
    from datetime import datetime, timedelta, timezone

    return _DeliverySnapshot(
        order_id=order_id,
        delivery_generation=1,
        attempts=1,
        lease_owner="worker-1",
        lease_expires_at=datetime.now(timezone.utc) + timedelta(seconds=60),
        message_id=f"<msg-{order_id}@metricasg.invalid>",
        recipient="synthetic@example.invalid",
        company_name="Synthetic Co",
        token="synthetic-token",
    )


def test_rate_limiter_default_zero_no_sleep():
    clock = _FakeClock()
    limiter = SmtpRateLimiter(clock=clock, sleeper=clock.sleep)
    assert limiter.acquire(0.0) == 0.0
    assert limiter.acquire(0.0) == 0.0
    assert clock.sleeps == []


def test_rate_limiter_preserves_interval_across_consecutive_batches(monkeypatch):
    clock = _FakeClock(initial=10.0)
    limiter = SmtpRateLimiter(clock=clock, sleeper=clock.sleep)
    monkeypatch.setattr(settings, "smtp_enabled", True)
    monkeypatch.setattr(settings, "smtp_min_interval_seconds", 1.1)

    svc = EmailOutboxService()
    batches = [
        [(_make_snapshot(1), None), (None, None)],
        [(_make_snapshot(2), None), (None, None)],
    ]
    batch_iter = iter(batches)
    current_items = []

    def fake_claim(db, *, worker_prefix, specific_order_id=None):
        return current_items.pop(0)

    monkeypatch.setattr(svc, "_claim_single_eligible_order", fake_claim)
    monkeypatch.setattr(svc, "_deliver_snapshot", lambda db, snap: "SENT")

    current_items = batches[0]
    res1 = svc.process_batch(MagicMock(), rate_limiter=limiter)
    current_items = batches[1]
    res2 = svc.process_batch(MagicMock(), rate_limiter=limiter)

    assert res1["sent"] == 1
    assert res2["sent"] == 1
    # First batch acquires at t=10.0 (no sleep), then empty slot at 11.1 (sleeps 1.1),
    # second batch acquires at 12.2 (sleeps 1.1) — interval strictly >= 1.1s across batches.
    assert len(clock.sleeps) >= 2
    assert all(s >= 1.09 for s in clock.sleeps)


def test_rate_limiter_concurrent_threads():
    clock = _FakeClock(initial=0.0)
    limiter = SmtpRateLimiter(clock=clock, sleeper=lambda s: None)

    with ThreadPoolExecutor(max_workers=4) as pool:
        waits = list(pool.map(lambda _: limiter.acquire(1.1), range(4)))

    # Slot 0 has 0.0 wait; slots 1..3 are serialized at 1.1, 2.2, 3.3
    assert sorted(round(w, 2) for w in waits) == [0.0, 1.1, 2.2, 3.3]


def test_deliver_single_order_respects_disabled_inline_and_smtp(monkeypatch):
    svc = EmailOutboxService()
    monkeypatch.setattr(settings, "smtp_enabled", False)
    assert svc.deliver_single_order(MagicMock(), order_id=1) == "PENDING"

    monkeypatch.setattr(settings, "smtp_enabled", True)
    monkeypatch.setattr(settings, "outbox_inline_delivery_enabled", False)
    assert svc.deliver_single_order(MagicMock(), order_id=1) == "PENDING"


def test_process_batch_handles_delivery_errors_with_rate_limit(monkeypatch):
    clock = _FakeClock(initial=50.0)
    limiter = SmtpRateLimiter(clock=clock, sleeper=clock.sleep)
    monkeypatch.setattr(settings, "smtp_enabled", True)
    monkeypatch.setattr(settings, "smtp_min_interval_seconds", 1.1)

    svc = EmailOutboxService()
    items = [(_make_snapshot(10), None), (_make_snapshot(11), None), (None, None)]
    monkeypatch.setattr(svc, "_claim_single_eligible_order", lambda db, **kw: items.pop(0))

    outcomes = iter(["RETRY_PENDING", "FAILED_PERMANENT"])
    monkeypatch.setattr(svc, "_deliver_snapshot", lambda db, snap: next(outcomes))

    stats = svc.process_batch(MagicMock(), rate_limiter=limiter)
    assert stats["retry_pending"] == 1
    assert stats["failed_permanent"] == 1
    assert len(clock.sleeps) >= 1
