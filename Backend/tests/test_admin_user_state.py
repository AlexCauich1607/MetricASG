from uuid import uuid4
import pytest
from sqlalchemy import text
from app.core.roles import UserRole, CompanyRole
from app.models.user_model import User
from app.models.company_model import Company
from app.models.company_membership_model import CompanyMembership, CompanyMembershipStatus
from app.models.audit_log_model import AuditLog
from app.services.admin_service import AdminService
from app.services.account_membership_lock import lock_account_membership_changes
from app.services.auth_service import AuthService
from fastapi import HTTPException


def account(db, role=UserRole.USER, active=True):
    user = User(name="State test", email=f"state-{uuid4().hex}@test.local", password="test-hash", role=role, active=active)
    db.add(user)
    db.flush()
    return user


def company_link(db, users, active=True):
    company = Company(name=f"State company {uuid4().hex}", active=active)
    db.add(company)
    db.flush()
    for user in users:
        db.add(CompanyMembership(user_id=user.id, company_id=company.id, role=CompanyRole.COMPANY_ADMIN, status=CompanyMembershipStatus.ACTIVE))
    db.flush()
    return company


def test_self_deactivation_rejected(db_session):
    admin = account(db_session, UserRole.ADMIN)
    uid = admin.id
    db_session.commit()
    with pytest.raises(HTTPException) as exc:
        AdminService().change_user_state(uid, db_session, uid, False)
    assert exc.value.status_code == 409
    assert db_session.get(User, uid).active is True


def test_inactive_actor_cannot_change_state(db_session):
    actor = account(db_session, UserRole.ADMIN, False)
    target = account(db_session)
    aid, uid = actor.id, target.id
    db_session.commit()
    with pytest.raises(HTTPException) as exc:
        AdminService().change_user_state(uid, db_session, aid, False)
    assert exc.value.status_code == 403
    assert db_session.get(User, uid).active is True


def test_multiple_companies_and_inactive_replacement(db_session):
    actor = account(db_session, UserRole.ADMIN)
    target = account(db_session)
    replacement = account(db_session)
    inactive = account(db_session, active=False)
    company_link(db_session, [target, replacement])
    blocked = company_link(db_session, [target, inactive])
    aid, uid, name = actor.id, target.id, blocked.name
    db_session.commit()
    with pytest.raises(HTTPException) as exc:
        AdminService().change_user_state(uid, db_session, aid, False)
    assert exc.value.status_code == 409 and name in exc.value.detail
    assert db_session.get(User, uid).active is True
    assert db_session.query(AuditLog).filter_by(action="user.state_changed", resource_type="user", resource_id=uid).count() == 0


def test_explicit_state_idempotent_preserves_memberships(db_session):
    actor = account(db_session, UserRole.ADMIN)
    target = account(db_session)
    replacement = account(db_session)
    company_link(db_session, [target, replacement])
    company_link(db_session, [target], active=False)
    aid, uid = actor.id, target.id
    db_session.commit()
    service = AdminService()
    service.change_user_state(uid, db_session, aid, False)
    service.change_user_state(uid, db_session, aid, False)
    assert db_session.get(User, uid).active is False
    assert db_session.query(CompanyMembership).filter_by(user_id=uid, status=CompanyMembershipStatus.ACTIVE).count() == 2
    assert db_session.query(AuditLog).filter_by(action="user.state_changed", resource_type="user", resource_id=uid).count() == 1
    service.change_user_state(uid, db_session, aid, True)
    assert db_session.get(User, uid).active is True


def test_deactivated_account_access_token_rejected(client, db_session):
    from datetime import datetime, timedelta
    from uuid import uuid4
    from app.models.auth_session_model import AuthSession

    actor = account(db_session, UserRole.ADMIN)
    target = account(db_session)
    sid = str(uuid4())
    db_session.add(
        AuthSession(
            sid=sid,
            user_id=target.id,
            expires_at=datetime.utcnow() + timedelta(days=1),
        )
    )
    db_session.flush()
    token = AuthService().create_token({"id": str(target.id), "role": UserRole.USER.value, "sid": sid})
    headers = {"Authorization": f"Bearer {token}"}
    assert client.get("/api/users/profile/me", headers=headers).status_code == 200
    AdminService().change_user_state(target.id, db_session, actor.id, False)
    assert client.get("/api/users/profile/me", headers=headers).status_code == 401


def test_transaction_lock_excludes_another_connection(independent_db_connections):
    from sqlalchemy.orm import Session
    first, second = independent_db_connections
    with Session(bind=first) as session:
        lock_account_membership_changes(session)
        assert second.execute(text("SELECT pg_try_advisory_xact_lock(62062, 1)")).scalar() is False
        second.rollback()
        session.rollback()
        assert second.execute(text("SELECT pg_try_advisory_xact_lock(62062, 1)")).scalar() is True
        second.rollback()
