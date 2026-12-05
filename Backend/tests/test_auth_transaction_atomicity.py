"""HU-068-T03: transaction atomicity and rollback boundaries."""

import pytest

from sqlalchemy import inspect, text
from starlette.requests import Request

from app.models.audit_log_model import AuditLog
from app.models.refresh_session_model import RefreshSession
from app.models.user_model import User
from app.services.audit_service import AuditService
from app.services.auth_service import AuthService

from tests.test_token_purpose_and_sessions import (
    api,
    user,
    PASSWORD,
    NEW_PASSWORD,
    _login,
    _refresh,
    _change_password,
)

from tests.test_token_claim_boundaries import other_user


class InjectedFailure(RuntimeError):
    """Controlled synthetic failure."""


def refresh_request(token):
    return Request({
        "type": "http",
        "method": "POST",
        "path": "/api/auth/refresh-token",
        "headers": [
            (
                b"cookie",
                ("refresh_token=" + token).encode("ascii"),
            )
        ],
        "query_string": b"",
    })


def account_state(db, user_id):
    db.expire_all()

    account = db.get(User, user_id)

    sessions = (
        db.query(RefreshSession)
        .filter(RefreshSession.user_id == user_id)
        .order_by(RefreshSession.id)
        .all()
    )

    audit = (
        db.query(AuditLog)
        .filter(
            AuditLog.resource_type == "user",
            AuditLog.resource_id == user_id,
        )
        .order_by(AuditLog.id)
        .all()
    )

    return (
        account.password,
        account.last_login,
        tuple(
            (row.id, row.jti, row.revoked_at, row.expires_at)
            for row in sessions
        ),
        tuple((row.id, row.action) for row in audit),
    )


def pending_clean(db):
    return (
        not db.new
        and not db.deleted
        and not any(
            db.is_modified(obj, include_collections=False)
            for obj in db.dirty
        )
    )


def assert_unchanged_after_failure(db, user_id, before):
    clean = pending_clean(db)

    # Never rollback here: doing so would hide a missing
    # rollback in the production operation.
    try:
        usable = db.execute(text("SELECT 1")).scalar_one() == 1
        unchanged = account_state(db, user_id) == before
    except Exception:
        pytest.fail("Database session not usable after failure")

    assert clean, "Pending changes remain after failure"
    assert usable, "Database session is not usable"
    assert unchanged, "Account transaction changed after failure"


def inject_audit_failure(monkeypatch, action):
    original = AuditService.record

    def failing_record(db, **kwargs):
        result = original(db=db, **kwargs)

        if kwargs.get("action") == action:
            # Force pending operations to reach PostgreSQL.
            # This remains an uncommitted transaction.
            db.flush()
            raise InjectedFailure("Synthetic audit failure")

        return result

    monkeypatch.setattr(
        AuditService,
        "record",
        staticmethod(failing_record),
    )


def inject_signing_failure(monkeypatch, purpose):
    from app.services import auth_service

    original = auth_service.jwt.encode

    def failing_encode(claims, *args, **kwargs):
        if claims.get("token_use") == purpose:
            raise InjectedFailure("Synthetic signing failure")

        return original(claims, *args, **kwargs)

    monkeypatch.setattr(
        auth_service.jwt,
        "encode",
        failing_encode,
    )


def test_trx01_password_change_preserves_other_account_sessions(
    api, db_session, user, other_user
):
    access, _ = _login(api, user)
    _, other_refresh = _login(api, other_user)

    other_id = other_user.id
    before = account_state(db_session, other_id)

    response = _change_password(
        api, access, PASSWORD, NEW_PASSWORD
    )

    assert response.status_code == 200

    unchanged = account_state(db_session, other_id) == before
    assert unchanged

    assert _refresh(api, other_refresh).status_code == 200


def test_trx02_password_audit_failure_rolls_back(
    api, db_session, user, monkeypatch
):
    _login(api, user)
    _login(api, user)

    user_id = user.id
    before = account_state(db_session, user_id)

    inject_audit_failure(
        monkeypatch, "user.password_changed"
    )

    with pytest.raises(InjectedFailure):
        AuthService().chage_password(
            user_id=user_id,
            new_password=NEW_PASSWORD,
            bf_password=PASSWORD,
            db=db_session,
        )

    assert_unchanged_after_failure(
        db_session, user_id, before
    )


def test_trx03_refresh_signing_failure_preserves_old_session(
    api, db_session, user, monkeypatch
):
    _, refresh = _login(api, user)

    user_id = user.id
    before = account_state(db_session, user_id)

    inject_signing_failure(monkeypatch, "refresh")

    with pytest.raises(InjectedFailure):
        AuthService().refresh(
            refresh_request(refresh),
            db_session,
        )

    assert_unchanged_after_failure(
        db_session, user_id, before
    )


def test_trx04_login_signing_failure_has_no_partial_commit(
    db_session, user, monkeypatch
):
    # Commit the fixture SAVEPOINT before testing.
    # The outer test transaction remains isolated.
    db_session.commit()

    user_id = user.id
    email = user.email
    before = account_state(db_session, user_id)

    inject_signing_failure(monkeypatch, "refresh")

    with pytest.raises(InjectedFailure):
        AuthService().login(
            email, PASSWORD, db_session
        )

    assert_unchanged_after_failure(
        db_session, user_id, before
    )


def test_trx05_login_audit_failure_rolls_back(
    db_session, user, monkeypatch
):
    db_session.commit()

    user_id = user.id
    email = user.email
    before = account_state(db_session, user_id)

    inject_audit_failure(
        monkeypatch, "auth.login_succeeded"
    )

    with pytest.raises(InjectedFailure):
        AuthService().login(
            email, PASSWORD, db_session
        )

    assert_unchanged_after_failure(
        db_session, user_id, before
    )


def test_trx06_logout_audit_failure_preserves_session(
    api, db_session, user, monkeypatch
):
    _, refresh = _login(api, user)

    user_id = user.id
    before = account_state(db_session, user_id)

    inject_audit_failure(
        monkeypatch, "auth.logout_succeeded"
    )

    with pytest.raises(InjectedFailure):
        AuthService().logout(
            refresh_request(refresh),
            db_session,
        )

    assert_unchanged_after_failure(
        db_session, user_id, before
    )


def test_trx07_access_signing_failure_preserves_refresh_session(
    api, db_session, user, monkeypatch
):
    _, refresh = _login(api, user)

    user_id = user.id
    before = account_state(db_session, user_id)

    inject_signing_failure(monkeypatch, "access")

    with pytest.raises(InjectedFailure):
        AuthService().refresh(
            refresh_request(refresh),
            db_session,
        )

    assert_unchanged_after_failure(
        db_session, user_id, before
    )


def test_trx08_password_commit_failure_rolls_back(
    api, db_session, user, monkeypatch
):
    _login(api, user)
    _login(api, user)

    user_id = user.id
    before = account_state(db_session, user_id)

    def failing_commit():
        db_session.flush()
        raise InjectedFailure("Synthetic commit failure")

    monkeypatch.setattr(
        db_session,
        "commit",
        failing_commit,
    )

    with pytest.raises(InjectedFailure):
        AuthService().chage_password(
            user_id=user_id,
            new_password=NEW_PASSWORD,
            bf_password=PASSWORD,
            db=db_session,
        )

    assert_unchanged_after_failure(
        db_session, user_id, before
    )