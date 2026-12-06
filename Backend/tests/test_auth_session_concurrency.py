"""HU-068-T03.1C: committed transactions on a dedicated PostgreSQL database.

No ordinary test database is modified by this module. Only explicitly
identified synthetic accounts are removed during teardown.
"""
import os
from concurrent.futures import ThreadPoolExecutor
from threading import Event
from time import monotonic
from uuid import uuid4

import pytest
from fastapi import HTTPException
from sqlalchemy import create_engine, text, or_, and_
from sqlalchemy.engine import make_url
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.roles import UserRole
from app.models.audit_log_model import AuditLog
from app.models.refresh_session_model import RefreshSession
from app.models.user_model import User
from app.services.audit_service import AuditService
from app.services.auth_service import AuthService
from tests.test_auth_transaction_atomicity import refresh_request
from tests.test_token_purpose_and_sessions import PASSWORD, NEW_PASSWORD

EXPECTED = ("metricasg-estab-a-db", "metricasg_estab_a_t01", "estab_a_user", 5432)


@pytest.fixture
def committed_account():
    explicit_db = os.environ.get("ESTAB_A_TEST_DB")
    if explicit_db is None:
        pytest.skip("Dedicated committed-transaction test database required")
    if explicit_db != EXPECTED[1]:
        raise RuntimeError("Unexpected dedicated database name")
    url = make_url(settings.database_url)
    if (url.host, url.database, url.username, url.port) != EXPECTED:
        raise RuntimeError("Unexpected application database target")
    engine = create_engine(
        url,
        isolation_level="READ COMMITTED",
        connect_args={"connect_timeout": 5, "options":
                      "-c lock_timeout=15000 -c statement_timeout=20000 "
                      "-c idle_in_transaction_session_timeout=30000"},
    )
    uid = None
    email = f"hu068-con-{uuid4().hex}@test.local"
    try:
        with engine.connect() as conn:
            identity = conn.execute(text(
                "SELECT current_database(), current_user"
            )).one()
            if tuple(identity) != (EXPECTED[1], EXPECTED[2]):
                raise RuntimeError("Unexpected database identity")
            head = conn.execute(text(
                "SELECT version_num FROM alembic_version"
            )).scalar_one()
            if head != "c60b8a2f419e":
                raise RuntimeError("Unexpected migration head")
        with Session(engine, autoflush=False) as db:
            account = User(name="HU068 concurrency synthetic", email=email,
                           password=AuthService().hash_password(PASSWORD),
                           role=UserRole.USER, active=True)
            db.add(account)
            db.flush()
            uid = account.id
            db.commit()
        with Session(engine, autoflush=False) as db:
            result = AuthService().login(email, PASSWORD, db)
            token = result["refresh_token"]
        yield engine, uid, email, token
    finally:
        try:
            if uid is not None:
                with Session(engine, autoflush=False) as db:
                    owned = db.query(User).filter_by(id=uid, email=email).first()
                    if owned is not None:
                        db.query(AuditLog).filter(or_(
                            AuditLog.actor_id == uid,
                            and_(AuditLog.resource_type == "user",
                                 AuditLog.resource_id == uid),
                        )).delete(synchronize_session=False)
                        db.query(RefreshSession).filter_by(user_id=uid).delete(
                            synchronize_session=False)
                        db.query(User).filter_by(id=uid, email=email).delete(
                            synchronize_session=False)
                        db.commit()
                        print("SYNTHETIC_CLEANUP=PASS", flush=True)
        finally:
            engine.dispose()


def run_race(engine, first_op, second_op, reached, release):
    """Pause A at a service boundary; release after B finishes or waits on A."""
    pids = {}
    second_started = Event()

    def worker(label, operation):
        with Session(engine, autoflush=False) as db:
            pids[label] = db.execute(text("SELECT pg_backend_pid()")).scalar_one()
            if label == "B":
                second_started.set()
            try:
                operation(db)
                return 200
            except HTTPException as exc:
                db.rollback()
                return exc.status_code

    with ThreadPoolExecutor(max_workers=2) as pool:
        first = pool.submit(worker, "A", first_op)
        try:
            if not reached.wait(8):
                if first.done():
                    first.result()
                raise RuntimeError("First operation did not reach its checkpoint")
            second = pool.submit(worker, "B", second_op)
            if not second_started.wait(8):
                raise RuntimeError("Second connection did not start")
            if pids["A"] == pids["B"]:
                raise RuntimeError("Workers share a PostgreSQL connection")
            mode = None
            deadline = monotonic() + 8
            with engine.connect() as observer:
                while monotonic() < deadline:
                    if second.done():
                        # Propagate unexpected worker exceptions before classifying.
                        second.result()
                        mode = "completed_before_release"
                        break
                    blocked = observer.execute(text(
                        "SELECT :blocker = ANY(pg_blocking_pids(:waiter))"
                    ), {"blocker": pids["A"], "waiter": pids["B"]}).scalar_one()
                    if blocked:
                        mode = "blocked_by_first"
                        break
                    # Polling interval only; elapsed time is not a success criterion.
                    second_started.clear()
                    second_started.wait(0.025)
            if mode is None:
                raise RuntimeError("No observable race ordering; diagnostic inconclusive")
        finally:
            release.set()
        a = first.result(timeout=25)
        b = second.result(timeout=25)
    return a, b, mode


def gate():
    reached, release = Event(), Event()

    def pause():
        reached.set()
        if not release.wait(25):
            raise RuntimeError("Timed out at synthetic checkpoint")
    return reached, release, pause


def pause_access_signing(service, monkeypatch, pause):
    original = service.create_token

    def wrapped(data):
        pause()
        return original(data)
    monkeypatch.setattr(service, "create_token", wrapped)


def account_counts(engine, uid):
    with Session(engine, autoflush=False) as db:
        sessions = db.query(RefreshSession).filter_by(user_id=uid).all()
        active = sum(row.revoked_at is None for row in sessions)
        logout_audits = db.query(AuditLog).filter_by(
            resource_type="user", resource_id=uid,
            action="auth.logout_succeeded").count()
        return active, len(sessions), logout_audits


def report(case, outcome, counts):
    a, b, mode = outcome
    active, total, audits = counts
    print(f"RACE={case} MODE={mode} A={a} B={b} ACTIVE={active} "
          f"TOTAL_SESSIONS={total} LOGOUT_AUDITS={audits}", flush=True)


def test_con01_same_refresh_only_one_rotation(committed_account, monkeypatch):
    engine, uid, _, token = committed_account
    a, b = AuthService(), AuthService()
    reached, release, pause = gate()
    pause_access_signing(a, monkeypatch, pause)
    outcome = run_race(engine, lambda db: a.refresh(refresh_request(token), db),
                       lambda db: b.refresh(refresh_request(token), db),
                       reached, release)
    counts = account_counts(engine, uid)
    report("CON-01", outcome, counts)
    assert sorted(outcome[:2]) == [200, 401]
    assert counts[:2] == (1, 2)


def test_con02_refresh_and_password_change(committed_account, monkeypatch):
    engine, uid, _, token = committed_account
    a, b = AuthService(), AuthService()
    reached, release, pause = gate()
    pause_access_signing(a, monkeypatch, pause)
    outcome = run_race(engine, lambda db: a.refresh(refresh_request(token), db),
                       lambda db: b.chage_password(uid, NEW_PASSWORD, PASSWORD, db),
                       reached, release)
    counts = account_counts(engine, uid)
    report("CON-02", outcome, counts)
    assert outcome[0] in (200, 401) and outcome[1] == 200
    assert counts[0] == 0
    with Session(engine, autoflush=False) as db:
        account = db.get(User, uid)
        assert AuthService().verify_password(NEW_PASSWORD, account.password)


def test_con03_login_and_password_change(committed_account, monkeypatch):
    engine, uid, email, _ = committed_account
    a, b = AuthService(), AuthService()
    reached, release, pause = gate()
    original = a.verify_password

    def checked(plain, hashed):
        valid = original(plain, hashed)
        if valid:
            pause()
        return valid

    monkeypatch.setattr(a, "verify_password", checked)
    outcome = run_race(engine, lambda db: a.login(email, PASSWORD, db),
                       lambda db: b.chage_password(uid, NEW_PASSWORD, PASSWORD, db),
                       reached, release)
    counts = account_counts(engine, uid)
    report("CON-03", outcome, counts)
    assert outcome[0] in (200, 401) and outcome[1] == 200
    assert counts[0] == 0
    with Session(engine, autoflush=False) as db:
        account = db.get(User, uid)
        assert AuthService().verify_password(NEW_PASSWORD, account.password)


def test_con04_logout_first_rejects_refresh(committed_account, monkeypatch):
    engine, uid, _, token = committed_account
    a, b = AuthService(), AuthService()
    reached, release, pause = gate()
    original = AuditService.record

    def recorded(db, **kwargs):
        result = original(db=db, **kwargs)
        if kwargs.get("action") == "auth.logout_succeeded":
            pause()
        return result

    monkeypatch.setattr(AuditService, "record", staticmethod(recorded))
    outcome = run_race(engine, lambda db: a.logout(refresh_request(token), db),
                       lambda db: b.refresh(refresh_request(token), db),
                       reached, release)
    counts = account_counts(engine, uid)
    report("CON-04", outcome, counts)
    assert outcome[:2] == (200, 401)
    assert counts == (0, 1, 1)


def test_con05_refresh_first_logout_old_session_is_idempotent(committed_account, monkeypatch):
    engine, uid, _, token = committed_account
    a, b = AuthService(), AuthService()
    reached, release, pause = gate()
    pause_access_signing(a, monkeypatch, pause)
    outcome = run_race(engine, lambda db: a.refresh(refresh_request(token), db),
                       lambda db: b.logout(refresh_request(token), db),
                       reached, release)
    counts = account_counts(engine, uid)
    report("CON-05", outcome, counts)
    assert outcome[:2] == (200, 200)
    assert counts == (1, 2, 0)