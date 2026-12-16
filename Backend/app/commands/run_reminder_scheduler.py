import argparse
import json
import logging
import os
import signal
import sys
import tempfile
import threading
import time
from datetime import datetime, time as datetime_time, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

from app.commands.generate_improvement_action_notifications import (
    main as generate_improvement_action_notifications,
)
from app.commands.generate_reevaluation_reminders import (
    main as generate_reevaluation_reminders,
)
from app.commands.process_email_outbox import (
    main as process_email_outbox,
)
from app.core.config import settings

logging.basicConfig(level=logging.INFO)

logger = logging.getLogger(__name__)

DEFAULT_HEARTBEAT_INTERVAL_SECONDS = 30.0
DEFAULT_MAX_STALE_SECONDS = 120.0
DEFAULT_MAX_JOB_DURATION_SECONDS = 600.0


def get_heartbeat_path() -> Path:
    configured = os.environ.get("SCHEDULER_HEARTBEAT_FILE", "").strip()
    if configured:
        return Path(configured)
    return Path(tempfile.gettempdir()) / "metricasg_scheduler_heartbeat.json"


def write_heartbeat(
    *,
    state: str,
    heartbeat_path: Path | None = None,
    job: str | None = None,
    job_started_at: float | None = None,
    heartbeat_interval_seconds: float = DEFAULT_HEARTBEAT_INTERVAL_SECONDS,
    now: float | None = None,
) -> None:
    target = heartbeat_path or get_heartbeat_path()
    timestamp = time.time() if now is None else float(now)
    payload = {
        "pid": os.getpid(),
        "state": state,
        "job": job,
        "updated_at": timestamp,
        "job_started_at": job_started_at,
        "heartbeat_interval_seconds": float(heartbeat_interval_seconds),
    }
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = target.with_name(f".{target.name}.{os.getpid()}.tmp")
    tmp_path.write_text(json.dumps(payload), encoding="utf-8")
    os.replace(tmp_path, target)


def check_scheduler_health(
    heartbeat_path: Path | None = None,
    *,
    now: float | None = None,
    max_stale_seconds: float = DEFAULT_MAX_STALE_SECONDS,
    max_job_duration_seconds: float = DEFAULT_MAX_JOB_DURATION_SECONDS,
) -> tuple[bool, str]:
    target = heartbeat_path or get_heartbeat_path()
    if not target.exists():
        return False, "missing"

    try:
        data = json.loads(target.read_text(encoding="utf-8"))
    except (OSError, ValueError, TypeError):
        return False, "unreadable"

    if not isinstance(data, dict):
        return False, "invalid"

    state = data.get("state")
    updated_at = data.get("updated_at")
    job_started_at = data.get("job_started_at")

    if not isinstance(state, str) or not isinstance(updated_at, (int, float)):
        return False, "invalid"

    if state == "stopped":
        return False, "stopped"

    current = time.time() if now is None else float(now)
    if (current - float(updated_at)) > max_stale_seconds:
        return False, "stale"

    if state == "running" and isinstance(job_started_at, (int, float)):
        if (current - float(job_started_at)) > max_job_duration_seconds:
            return False, "blocked"

    return True, state


def run_notification_jobs(
    *,
    heartbeat_path: Path | None = None,
    stop_event: threading.Event | None = None,
    heartbeat_interval_seconds: float = DEFAULT_HEARTBEAT_INTERVAL_SECONDS,
) -> None:
    jobs = (
        (
            "Reevaluation reminders",
            generate_reevaluation_reminders,
        ),
        (
            "Improvement action notifications",
            generate_improvement_action_notifications,
        ),
        (
            "Email outbox processor",
            process_email_outbox,
        ),
    )

    for name, job in jobs:
        if stop_event is not None and stop_event.is_set():
            logger.info("Skipping %s due to shutdown signal", name)
            break
        started_at = time.time()
        if heartbeat_path is not None:
            write_heartbeat(
                state="running",
                heartbeat_path=heartbeat_path,
                job=name,
                job_started_at=started_at,
                heartbeat_interval_seconds=heartbeat_interval_seconds,
                now=started_at,
            )
        try:
            job()
        except Exception:
            logger.exception(
                "%s processing failed",
                name,
            )


def seconds_until_next_run(
    timezone_info: ZoneInfo,
    hour: int = 9,
    now: datetime | None = None,
) -> float:
    if not 0 <= hour <= 23:
        raise ValueError("hour must be between 0 and 23")

    if now is None:
        now = datetime.now(timezone_info)
    else:
        if now.tzinfo is None or now.utcoffset() is None:
            raise ValueError("now must be timezone-aware")

        now = now.astimezone(timezone_info)

    next_run = datetime.combine(
        now.date(),
        datetime_time(hour=hour),
        tzinfo=timezone_info,
    )

    if next_run <= now:
        next_run = datetime.combine(
            now.date() + timedelta(days=1),
            datetime_time(hour=hour),
            tzinfo=timezone_info,
        )

    return (
        next_run.astimezone(timezone.utc)
        - now.astimezone(timezone.utc)
    ).total_seconds()


def wait_with_heartbeat(
    delay_seconds: float,
    stop_event: threading.Event,
    *,
    heartbeat_path: Path | None = None,
    heartbeat_interval_seconds: float = DEFAULT_HEARTBEAT_INTERVAL_SECONDS,
) -> bool:
    """Wait up to delay_seconds, refreshing heartbeat periodically.

    Returns True if interrupted by stop_event, False when delay elapsed.
    """
    remaining = max(0.0, float(delay_seconds))
    interval = max(0.05, float(heartbeat_interval_seconds))
    target = heartbeat_path or get_heartbeat_path()

    while remaining > 0.0:
        write_heartbeat(
            state="sleeping",
            heartbeat_path=target,
            heartbeat_interval_seconds=interval,
        )
        step = min(remaining, interval)
        if stop_event.wait(timeout=step):
            return True
        remaining -= step

    return stop_event.is_set()


def run_scheduler(
    *,
    stop_event: threading.Event | None = None,
    heartbeat_path: Path | None = None,
    heartbeat_interval_seconds: float = DEFAULT_HEARTBEAT_INTERVAL_SECONDS,
    max_iterations: int | None = None,
) -> None:
    tz = ZoneInfo(settings.reminder_timezone)
    event = stop_event or threading.Event()
    target = heartbeat_path or get_heartbeat_path()

    def _handle_shutdown(signum, _frame):
        logger.info("Received signal %s; initiating graceful shutdown", signum)
        event.set()

    previous_sigterm = None
    previous_sigint = None
    if threading.current_thread() is threading.main_thread():
        previous_sigterm = signal.getsignal(signal.SIGTERM)
        previous_sigint = signal.getsignal(signal.SIGINT)
        signal.signal(signal.SIGTERM, _handle_shutdown)
        signal.signal(signal.SIGINT, _handle_shutdown)

    logger.info(
        "Notification scheduler started. Timezone: %s",
        tz.key,
    )
    write_heartbeat(
        state="starting",
        heartbeat_path=target,
        heartbeat_interval_seconds=heartbeat_interval_seconds,
    )

    last_daily_run_date = None
    iterations = 0

    try:
        while not event.is_set():
            if max_iterations is not None and iterations >= max_iterations:
                break
            iterations += 1

            now_local = datetime.now(tz)
            if last_daily_run_date != now_local.date() and now_local.hour >= 9:
                run_notification_jobs(
                    heartbeat_path=target,
                    stop_event=event,
                    heartbeat_interval_seconds=heartbeat_interval_seconds,
                )
                last_daily_run_date = now_local.date()
            elif settings.outbox_processor_enabled:
                started_at = time.time()
                write_heartbeat(
                    state="running",
                    heartbeat_path=target,
                    job="Email outbox processor",
                    job_started_at=started_at,
                    heartbeat_interval_seconds=heartbeat_interval_seconds,
                    now=started_at,
                )
                try:
                    process_email_outbox()
                except Exception:
                    logger.exception("Email outbox processing failed")

            if event.is_set():
                break

            if settings.outbox_processor_enabled:
                delay = float(settings.outbox_poll_interval_seconds)
            else:
                delay = seconds_until_next_run(tz)

            logger.info(
                "Next scheduler wakeup in %.0f seconds",
                delay,
            )

            if wait_with_heartbeat(
                delay,
                event,
                heartbeat_path=target,
                heartbeat_interval_seconds=heartbeat_interval_seconds,
            ):
                break
    finally:
        write_heartbeat(
            state="stopped",
            heartbeat_path=target,
            heartbeat_interval_seconds=heartbeat_interval_seconds,
        )
        if threading.current_thread() is threading.main_thread():
            if previous_sigterm is not None:
                signal.signal(signal.SIGTERM, previous_sigterm)
            if previous_sigint is not None:
                signal.signal(signal.SIGINT, previous_sigint)
        logger.info("Notification scheduler stopped cleanly")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="MetricASG notification scheduler")
    parser.add_argument(
        "--healthcheck",
        action="store_true",
        help="Verify scheduler heartbeat health and exit 0 if healthy, 1 otherwise.",
    )
    args = parser.parse_args(argv)

    if args.healthcheck:
        healthy, reason = check_scheduler_health()
        if not healthy:
            logger.error("Scheduler healthcheck failed: %s", reason)
            return 1
        return 0

    run_scheduler()
    return 0


if __name__ == "__main__":
    sys.exit(main())
