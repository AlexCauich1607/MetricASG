import pytest

from app.commands import run_reminder_scheduler as scheduler


def test_run_notification_jobs_executes_both(monkeypatch):
    executed = []

    monkeypatch.setattr(
        scheduler,
        "generate_reevaluation_reminders",
        lambda: executed.append("reevaluation"),
    )

    monkeypatch.setattr(
        scheduler,
        "generate_improvement_action_notifications",
        lambda: executed.append("improvement"),
    )

    scheduler.run_notification_jobs()

    assert executed == [
        "reevaluation",
        "improvement",
    ]


def test_run_notification_jobs_continues_when_reevaluation_fails(
    monkeypatch,
    caplog,
):
    executed = []

    def failed_reevaluation():
        executed.append("reevaluation")
        raise RuntimeError("Reevaluation processing failed")

    monkeypatch.setattr(
        scheduler,
        "generate_reevaluation_reminders",
        failed_reevaluation,
    )

    monkeypatch.setattr(
        scheduler,
        "generate_improvement_action_notifications",
        lambda: executed.append("improvement"),
    )

    scheduler.run_notification_jobs()

    assert executed == [
        "reevaluation",
        "improvement",
    ]

    assert "Reevaluation reminders processing failed" in caplog.text


def test_run_notification_jobs_handles_improvement_failure(
    monkeypatch,
    caplog,
):
    executed = []

    def failed_improvement():
        executed.append("improvement")
        raise RuntimeError("Improvement processing failed")

    monkeypatch.setattr(
        scheduler,
        "generate_reevaluation_reminders",
        lambda: executed.append("reevaluation"),
    )

    monkeypatch.setattr(
        scheduler,
        "generate_improvement_action_notifications",
        failed_improvement,
    )

    scheduler.run_notification_jobs()

    assert executed == [
        "reevaluation",
        "improvement",
    ]

    assert (
        "Improvement action notifications processing failed"
        in caplog.text
    )


def test_wait_with_heartbeat_interrupts_cleanly_and_updates_heartbeat(tmp_path):
    import threading
    import time

    hb_file = tmp_path / "hb.json"
    stop_event = threading.Event()

    def _trigger_stop():
        time.sleep(0.08)
        stop_event.set()

    timer = threading.Thread(target=_trigger_stop)
    timer.start()
    interrupted = scheduler.wait_with_heartbeat(
        60.0,
        stop_event,
        heartbeat_path=hb_file,
        heartbeat_interval_seconds=0.05,
    )
    timer.join(timeout=2.0)

    assert interrupted is True
    healthy, state = scheduler.check_scheduler_health(hb_file)
    assert healthy is True
    assert state == "sleeping"


def test_check_scheduler_health_distinguishes_states(tmp_path):
    hb_file = tmp_path / "hb.json"

    assert scheduler.check_scheduler_health(hb_file) == (False, "missing")

    now = 1000.0
    scheduler.write_heartbeat(
        state="sleeping",
        heartbeat_path=hb_file,
        now=now,
    )
    assert scheduler.check_scheduler_health(hb_file, now=now + 10) == (True, "sleeping")
    assert scheduler.check_scheduler_health(hb_file, now=now + 200) == (False, "stale")

    scheduler.write_heartbeat(
        state="running",
        heartbeat_path=hb_file,
        job="Email outbox processor",
        job_started_at=now,
        now=now + 50,
    )
    assert scheduler.check_scheduler_health(
        hb_file, now=now + 60, max_job_duration_seconds=600.0
    ) == (True, "running")
    assert scheduler.check_scheduler_health(
        hb_file, now=now + 700, max_stale_seconds=1000.0, max_job_duration_seconds=600.0
    ) == (False, "blocked")

    scheduler.write_heartbeat(state="stopped", heartbeat_path=hb_file, now=now + 10)
    assert scheduler.check_scheduler_health(hb_file, now=now + 11) == (False, "stopped")


def test_run_scheduler_stops_on_signal_event_and_marks_stopped(monkeypatch, tmp_path):
    import threading

    hb_file = tmp_path / "hb.json"
    stop_event = threading.Event()
    monkeypatch.setattr(scheduler.settings, "outbox_processor_enabled", True)
    monkeypatch.setattr(scheduler.settings, "outbox_poll_interval_seconds", 30)
    monkeypatch.setattr(scheduler, "process_email_outbox", lambda: stop_event.set())

    scheduler.run_scheduler(
        stop_event=stop_event,
        heartbeat_path=hb_file,
        heartbeat_interval_seconds=0.05,
        max_iterations=3,
    )

    assert stop_event.is_set()
    assert scheduler.check_scheduler_health(hb_file) == (False, "stopped")
