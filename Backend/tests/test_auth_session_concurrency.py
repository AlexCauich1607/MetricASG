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
from alembic.config import Config
from alembic.script import ScriptDirectory
from fastapi import HTTPException
from sqlalchemy import text, or_, and_
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.roles import UserRole
from app.models.audit_log_model import AuditLog
from app.models.auth_session_model import AuthSession
from app.models.refresh_session_model import RefreshSession
from app.models.user_model import User
from app.services.audit_service import AuditService
from app.services.auth_service import AuthService
from app.services.token_service import get_current_user
from fastapi.security import HTTPAuthorizationCredentials
from tests.postgres_test_guard import (
    assert_app_settings_match_test_target,
    create_guarded_engine,
    load_expected_test_config,
    verify_engine_identity,
)
from tests.test_auth_transaction_atomicity import refresh_request
from tests.test_token_purpose_and_sessions import PASSWORD, NEW_PASSWORD


def _verify_committed_database_ready(engine, config) -> None:
    """Verify committed-DB identity, non-savepoint marker tag, and Alembic heads."""
    expected_heads = sorted(
        ScriptDirectory.from_config(Config("alembic.ini")).get_heads()
    )
    with engine.connect() as conn:
        identity = conn.execute(text(
            "SELECT current_database(), current_user"
        )).one()
        if tuple(identity) != (config.expected_name, config.expected_user):
            raise RuntimeError("Unexpected database identity")
        env_tag = conn.execute(text(
            "SELECT environment_tag FROM public._test_environment_guard WHERE id = 1"
        )).scalar_one_or_none()
        if env_tag is None or "savepoint" in env_tag.lower():
            raise RuntimeError(
                "Committed concurrency suite cannot run on savepoint DB"
            )
        applied = sorted(
            conn.execute(text(
                "SELECT version_num FROM public.alembic_version"
            )).scalars().all()
        )
        if applied != expected_heads:
            raise RuntimeError(
                f"Unexpected migration heads: {applied} != {expected_heads}"
            )


def _resolve_committed_engine():
    explicit_db = os.environ.get("ESTAB_A_TEST_DB")
    if explicit_db is None:
        pytest.skip("Dedicated committed-transaction test database required")
    config = load_expected_test_config()
    if explicit_db != config.expected_name:
        raise RuntimeError("Unexpected dedicated database name")
    if explicit_db == "metricasg_hu069r_b2":
        raise RuntimeError("Committed concurrency suite cannot run on savepoint DB")
    assert_app_settings_match_test_target(settings.database_url)
    engine = create_guarded_engine(settings.database_url)
    try:
        verify_engine_identity(engine)
        _verify_committed_database_ready(engine, config)
    except Exception:
        engine.dispose()
        raise
    return engine, config


@pytest.fixture
def committed_account():
    engine, _ = _resolve_committed_engine()
    uid = None
    email = f"hu068-con-{uuid4().hex}@test.local"
    try:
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
                        db.query(AuthSession).filter_by(user_id=uid).delete(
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
            db.execute(text("SET LOCAL lock_timeout = '15000'"))
            db.execute(text("SET LOCAL statement_timeout = '20000'"))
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


def _cleanup_synthetic_users(engine, user_ids):
    if not user_ids:
        return
    with Session(engine, autoflush=False) as db:
        db.query(AuditLog).filter(or_(
            AuditLog.actor_id.in_(user_ids),
            and_(AuditLog.resource_type == "user",
                 AuditLog.resource_id.in_(user_ids)),
        )).delete(synchronize_session=False)
        db.query(RefreshSession).filter(
            RefreshSession.user_id.in_(user_ids)
        ).delete(synchronize_session=False)
        db.query(AuthSession).filter(
            AuthSession.user_id.in_(user_ids)
        ).delete(synchronize_session=False)
        db.query(User).filter(User.id.in_(user_ids)).delete(
            synchronize_session=False
        )
        db.commit()


def test_committed_persistence_visible_from_independent_physical_connection():
    """OBS-HU069R-03: verify real commits and audit logs from a distinct pg_backend_pid."""
    engine, _ = _resolve_committed_engine()
    service = AuthService()
    created_ids = []
    user_email = f"hu069r-persist-{uuid4().hex}@test.local"
    admin_email = f"hu069r-admin-{uuid4().hex}@test.local"

    try:
        with engine.connect() as reader_conn:
            reader_pid = reader_conn.execute(text("SELECT pg_backend_pid()")).scalar_one()

            # 1. create_user commits user + user.created audit
            with Session(engine, autoflush=False) as wdb:
                writer_pid = wdb.execute(text("SELECT pg_backend_pid()")).scalar_one()
                assert writer_pid != reader_pid
                created_user = service.create_user({
                    "name": "Persist",
                    "lastname": "User",
                    "position": "Analyst",
                    "email": user_email,
                    "phone": "9991112233",
                    "password": PASSWORD,
                }, wdb)
                created_ids.append(created_user.id)

            # 2. create_admin commits admin + user.created audit
            with Session(engine, autoflush=False) as wdb:
                assert wdb.execute(text("SELECT pg_backend_pid()")).scalar_one() != reader_pid
                created_admin = service.create_admin({
                    "name": "Persist",
                    "lastname": "Admin",
                    "email": admin_email,
                    "password": PASSWORD,
                }, wdb, actor_id=created_user.id)
                created_ids.append(created_admin.id)

            # 3. Failed login commits auth.login_failed despite HTTPException(401)
            with Session(engine, autoflush=False) as wdb:
                with pytest.raises(HTTPException) as exc:
                    service.login(user_email, "WrongPassword!99", wdb)
                assert exc.value.status_code == 401

            # 4. Successful login commits last_login, RefreshSession, auth.login_succeeded
            with Session(engine, autoflush=False) as wdb:
                login_res = service.login(user_email, PASSWORD, wdb)
                refresh_tok = login_res["refresh_token"]

            # 5. Refresh rotates RefreshSession
            with Session(engine, autoflush=False) as wdb:
                refresh_res = service.refresh(refresh_request(refresh_tok), wdb)
                rotated_tok = refresh_res["refresh_token"]

            # 6. Logout revokes session + auth.logout_succeeded
            with Session(engine, autoflush=False) as wdb:
                service.logout(refresh_request(rotated_tok), wdb)

            # 7. Password change updates hash, revokes sessions + user.password_changed
            with Session(engine, autoflush=False) as wdb:
                service.chage_password(created_user.id, NEW_PASSWORD, PASSWORD, wdb)

            # Verify from independent physical connection (fresh READ COMMITTED txn)
            reader_conn.rollback()
            with Session(bind=reader_conn, autoflush=False) as rdb:
                u = rdb.get(User, created_user.id)
                assert u is not None
                assert u.last_login is not None
                assert service.verify_password(NEW_PASSWORD, u.password)

                sessions = rdb.query(RefreshSession).filter_by(
                    user_id=created_user.id
                ).all()
                assert len(sessions) == 2
                assert all(s.revoked_at is not None for s in sessions)

                logical_sessions = rdb.query(AuthSession).filter_by(
                    user_id=created_user.id
                ).all()
                assert len(logical_sessions) == 1
                assert logical_sessions[0].revoked_at is not None

                # Verify revoked access JWT is rejected from independent connection
                with pytest.raises(HTTPException) as auth_exc:
                    get_current_user(
                        HTTPAuthorizationCredentials(
                            scheme="Bearer",
                            credentials=login_res["access_token"],
                        ),
                        rdb,
                    )
                assert auth_exc.value.status_code == 401

                user_audits = {
                    row.action
                    for row in rdb.query(AuditLog).filter_by(
                        resource_type="user", resource_id=created_user.id
                    ).all()
                }
                assert {
                    "user.created",
                    "auth.login_failed",
                    "auth.login_succeeded",
                    "auth.logout_succeeded",
                    "user.password_changed",
                }.issubset(user_audits)

                admin_audits = rdb.query(AuditLog).filter_by(
                    resource_type="user",
                    resource_id=created_admin.id,
                    action="user.created",
                ).all()
                assert len(admin_audits) == 1
                assert admin_audits[0].actor_id == created_user.id
    finally:
        _cleanup_synthetic_users(engine, created_ids)
        engine.dispose()


def test_con07_refresh_and_logout_with_access_sid_leaves_zero_active_sessions(
    committed_account, monkeypatch
):
    from starlette.requests import Request

    engine, uid, email, _ = committed_account
    with Session(engine, autoflush=False) as db:
        login_res = AuthService().login(email, PASSWORD, db)
        access_tok = login_res["access_token"]
        refresh_tok_2 = login_res["refresh_token"]

    def access_logout_request():
        scope = {
            "type": "http",
            "method": "POST",
            "path": "/api/auth/logout",
            "headers": [
                (b"authorization", f"Bearer {access_tok}".encode()),
                (b"cookie", f"refresh_token={refresh_tok_2}".encode()),
            ],
        }
        return Request(scope)

    a, b = AuthService(), AuthService()
    reached, release, pause = gate()
    pause_access_signing(a, monkeypatch, pause)
    outcome = run_race(
        engine,
        lambda db: a.refresh(refresh_request(refresh_tok_2), db),
        lambda db: b.logout(access_logout_request(), db),
        reached,
        release,
    )
    assert outcome[1] == 200
    with Session(engine, autoflush=False) as db:
        sid_sessions = db.query(AuthSession).filter_by(user_id=uid, revoked_at=None).all()
        assert len(sid_sessions) == 1  # only initial committed_account session remains
        rs_for_revoked = (
            db.query(RefreshSession)
            .filter(
                RefreshSession.user_id == uid,
                RefreshSession.auth_session_id != sid_sessions[0].id,
                RefreshSession.revoked_at.is_(None),
            )
            .all()
        )
        assert rs_for_revoked == []


def test_con08_login_vs_deactivation_leaves_zero_active_sessions(
    committed_account, monkeypatch
):
    from app.services.admin_service import AdminService

    engine, uid, email, _ = committed_account
    admin_id = None
    try:
        with Session(engine, autoflush=False) as db:
            admin = User(
                name="CON08 Admin",
                email=f"con08-admin-{uuid4().hex}@test.local",
                password=AuthService().hash_password(PASSWORD),
                role=UserRole.ADMIN,
                active=True,
            )
            db.add(admin)
            db.flush()
            admin_id = admin.id
            db.commit()

        a = AuthService()
        reached, release, pause = gate()
        pause_access_signing(a, monkeypatch, pause)
        outcome = run_race(
            engine,
            lambda db: a.login(email, PASSWORD, db),
            lambda db: AdminService().change_user_state(uid, db, admin_id, False),
            reached,
            release,
        )
        assert outcome[1] == 200
        with Session(engine, autoflush=False) as db:
            assert db.get(User, uid).active is False
            assert db.query(AuthSession).filter_by(user_id=uid, revoked_at=None).count() == 0
            assert db.query(RefreshSession).filter_by(user_id=uid, revoked_at=None).count() == 0
    finally:
        if admin_id is not None:
            with Session(engine, autoflush=False) as db:
                db.query(AuditLog).filter_by(actor_id=admin_id).delete(synchronize_session=False)
                db.query(User).filter_by(id=admin_id).delete(synchronize_session=False)
                db.commit()


def test_con09_refresh_vs_deactivation_leaves_zero_active_sessions(
    committed_account, monkeypatch
):
    from app.services.admin_service import AdminService

    engine, uid, _, refresh_tok = committed_account
    admin_id = None
    try:
        with Session(engine, autoflush=False) as db:
            admin = User(
                name="CON09 Admin",
                email=f"con09-admin-{uuid4().hex}@test.local",
                password=AuthService().hash_password(PASSWORD),
                role=UserRole.ADMIN,
                active=True,
            )
            db.add(admin)
            db.flush()
            admin_id = admin.id
            db.commit()

        a = AuthService()
        reached, release, pause = gate()
        pause_access_signing(a, monkeypatch, pause)
        outcome = run_race(
            engine,
            lambda db: a.refresh(refresh_request(refresh_tok), db),
            lambda db: AdminService().change_user_state(uid, db, admin_id, False),
            reached,
            release,
        )
        assert outcome[1] == 200
        with Session(engine, autoflush=False) as db:
            assert db.get(User, uid).active is False
            assert db.query(AuthSession).filter_by(user_id=uid, revoked_at=None).count() == 0
            assert db.query(RefreshSession).filter_by(user_id=uid, revoked_at=None).count() == 0
    finally:
        if admin_id is not None:
            with Session(engine, autoflush=False) as db:
                db.query(AuditLog).filter_by(actor_id=admin_id).delete(synchronize_session=False)
                db.query(User).filter_by(id=admin_id).delete(synchronize_session=False)
                db.commit()


def test_committed_guard_rejects_mismatched_and_protected_targets(monkeypatch):
    """OBS-HU069R-02/04: closed failure on mismatched opt-in or protected DB."""
    from tests.postgres_test_guard import PostgresTestGuardError

    def _set_target_env(*, opt_in: str, db_name: str, user: str = "u", run_id: str = "run-guard-test"):
        url = f"postgresql://{user}:p@db:5432/{db_name}"
        monkeypatch.setenv("ESTAB_A_TEST_DB", opt_in)
        monkeypatch.setenv("TEST_DB_EXPECTED_HOST", "db")
        monkeypatch.setenv("TEST_DB_EXPECTED_PORT", "5432")
        monkeypatch.setenv("TEST_DB_EXPECTED_NAME", db_name)
        monkeypatch.setenv("TEST_DB_EXPECTED_USER", user)
        monkeypatch.setenv("TEST_DB_RUN_ID", run_id)
        monkeypatch.setenv("TEST_DATABASE_URL", url)
        monkeypatch.setenv("DATABASE_URL", url)

    _set_target_env(opt_in="wrong_db_name", db_name="metricasg_hu069r_committed")
    with pytest.raises(RuntimeError, match="Unexpected dedicated database name"):
        _resolve_committed_engine()

    _set_target_env(opt_in="metricasg_hu069r_b2", db_name="metricasg_hu069r_b2")
    with pytest.raises(RuntimeError, match="savepoint DB"):
        _resolve_committed_engine()

    _set_target_env(opt_in="metricasg_test_db", db_name="metricasg_test_db")
    with pytest.raises(PostgresTestGuardError, match="protected database"):
        _resolve_committed_engine()

    # Empty TEST_DB_RUN_ID fails closed
    _set_target_env(
        opt_in="metricasg_hu069r_committed",
        db_name="metricasg_hu069r_committed",
        user="hu069r_tester_committed",
        run_id="",
    )
    with pytest.raises(PostgresTestGuardError, match="TEST_DB_RUN_ID"):
        _resolve_committed_engine()

    # Savepoint-tagged _test_environment_guard fails closed even with another DB name
    class _FakeScalar:
        def __init__(self, val):
            self._val = val

        def one(self):
            return self._val

        def scalar_one_or_none(self):
            return self._val

    class _FakeConn:
        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def execute(self, stmt):
            sql = str(stmt)
            if "current_database()" in sql:
                return _FakeScalar(("custom_savepoint_db", "tester"))
            if "environment_tag" in sql:
                return _FakeScalar("ci_savepoint_env")
            return _FakeScalar(None)

    class _FakeEngine:
        def connect(self):
            return _FakeConn()

    fake_cfg = load_expected_test_config({
        "DATABASE_URL": "postgresql://tester:p@db:5432/custom_savepoint_db",
        "TEST_DATABASE_URL": "postgresql://tester:p@db:5432/custom_savepoint_db",
        "TEST_DB_EXPECTED_HOST": "db",
        "TEST_DB_EXPECTED_PORT": "5432",
        "TEST_DB_EXPECTED_NAME": "custom_savepoint_db",
        "TEST_DB_EXPECTED_USER": "tester",
        "TEST_DB_RUN_ID": "run-1",
    })
    with pytest.raises(RuntimeError, match="savepoint DB"):
        _verify_committed_database_ready(_FakeEngine(), fake_cfg)