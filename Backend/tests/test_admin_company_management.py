from datetime import datetime, timedelta, timezone
from uuid import uuid4

import pytest
from sqlalchemy import event

from app.core.roles import CompanyRole, UserRole
from app.main import app
from app.models.audit_log_model import AuditLog
from app.models.company_invitation_model import (
    CompanyInvitation,
    CompanyInvitationStatus,
)
from app.models.company_membership_model import (
    CompanyMembership,
    CompanyMembershipStatus,
)
from app.models.company_model import Company
from app.models.company_sector_model import CompanySector
from app.models.company_sizes_model import CompanySize
from app.models.evaluation_model import Evaluation, EvaluationStatus
from app.models.methodology_model import Methodology, MethodologyStatus
from app.models.notification_event_preference_request import NotificationEventType
from app.models.notification_model import (
    Notification,
    NotificationChannel,
    NotificationStatus,
)
from app.models.user_model import User
from app.services.token_service import get_current_user


def _seed_companies_dataset(db_session, count: int = 8):
    suffix = uuid4().hex
    admin = User(
        name="Platform",
        lastname="Admin",
        email=f"plat-admin-{suffix}@test.local",
        password="hash",
        role=UserRole.ADMIN,
        active=True,
    )
    company_admin = User(
        name="Company",
        lastname="Admin",
        email=f"comp-admin-{suffix}@test.local",
        password="hash",
        role=UserRole.USER,
        active=True,
    )
    inactive_user = User(
        name="Inactive",
        lastname="Member",
        email=f"inactive-user-{suffix}@test.local",
        password="hash",
        role=UserRole.USER,
        active=False,
    )
    db_session.add_all([admin, company_admin, inactive_user])
    db_session.flush()

    sector = CompanySector(name=f"Sector-{suffix}")
    size = CompanySize(name=f"Size-{suffix}")
    methodology = Methodology(
        name=f"Met-{suffix}",
        version=f"HU079-{suffix}",
        status=MethodologyStatus.PUBLISHED,
        is_active=False,
    )
    db_session.add_all([sector, size, methodology])
    db_session.flush()

    companies = []
    for idx in range(count):
        comp = Company(
            name=f"Empresa-{idx:02d}-{suffix}",
            sector_id=sector.id,
            size_id=size.id,
            active=idx % 2 == 0,
            biannual_evaluation=idx == 0,
            next_evaluation=(
                datetime.now(timezone.utc).replace(tzinfo=None) + timedelta(days=90)
                if idx == 0
                else None
            ),
        )
        db_session.add(comp)
        db_session.flush()
        companies.append(comp)

    # Link company_admin actively to company[0] and company[2] (both active).
    db_session.add_all([
        CompanyMembership(
            user_id=company_admin.id,
            company_id=companies[0].id,
            role=CompanyRole.COMPANY_ADMIN,
            status=CompanyMembershipStatus.ACTIVE,
        ),
        CompanyMembership(
            user_id=company_admin.id,
            company_id=companies[2].id,
            role=CompanyRole.COMPANY_ADMIN,
            status=CompanyMembershipStatus.ACTIVE,
        ),
        CompanyMembership(
            user_id=inactive_user.id,
            company_id=companies[0].id,
            role=CompanyRole.COLLABORATOR,
            status=CompanyMembershipStatus.INACTIVE,
        ),
    ])

    completed_eval = Evaluation(
        user_id=company_admin.id,
        company_id=companies[0].id,
        methodology_id=methodology.id,
        global_score=78.5,
        status=EvaluationStatus.COMPLETED,
    )
    db_session.add(completed_eval)
    db_session.flush()

    return {
        "admin": admin,
        "company_admin": company_admin,
        "inactive_user": inactive_user,
        "sector": sector,
        "size": size,
        "methodology": methodology,
        "companies": companies,
        "completed_eval": completed_eval,
        "suffix": suffix,
    }


def test_admin_company_directory_authorization_pagination_and_no_n_plus_one(
    client,
    db_session,
):
    data = _seed_companies_dataset(db_session, count=8)
    admin = data["admin"]
    company_admin = data["company_admin"]
    suffix = data["suffix"]

    # Unauthenticated and non-platform-admin (including COMPANY_ADMIN) are denied.
    assert client.get("/api/admin/companies/directory").status_code == 401
    app.dependency_overrides[get_current_user] = lambda: company_admin
    assert client.get("/api/admin/companies/directory").status_code == 403
    assert client.get(f"/api/admin/companies/{data['companies'][0].id}").status_code == 403

    app.dependency_overrides[get_current_user] = lambda: admin

    engine = db_session.get_bind()
    executed_sql: list[str] = []

    def _count_queries(_conn, _cursor, statement, _parameters, _context, _executemany):
        executed_sql.append(statement)

    event.listen(engine, "before_cursor_execute", _count_queries)
    try:
        r_small = client.get(
            "/api/admin/companies/directory",
            params={"limit": 2, "offset": 0, "search": suffix},
        )
        assert r_small.status_code == 200, r_small.text
        count_small = len(executed_sql)

        executed_sql.clear()
        r_large = client.get(
            "/api/admin/companies/directory",
            params={"limit": 8, "offset": 0, "search": suffix},
        )
        assert r_large.status_code == 200, r_large.text
        count_large = len(executed_sql)
    finally:
        event.remove(engine, "before_cursor_execute", _count_queries)

    assert count_small == count_large
    assert count_large <= 8

    body = r_large.json()
    assert body["total"] == 8
    ids = [c["id"] for c in body["companies"]]
    assert ids == sorted(ids)

    filtered = client.get(
        "/api/admin/companies/directory",
        params={
            "limit": 10,
            "offset": 0,
            "search": suffix,
            "active": "true",
            "sector_id": data["sector"].id,
            "size_id": data["size"].id,
        },
    )
    assert filtered.status_code == 200
    assert filtered.json()["total"] == 4


def test_dec_r03_01_state_changes_audit_idempotency_and_preservation(
    client,
    db_session,
):
    data = _seed_companies_dataset(db_session, count=4)
    admin = data["admin"]
    company = data["companies"][0]
    company_admin = data["company_admin"]
    inactive_user = data["inactive_user"]
    other_company = data["companies"][2]
    original_next_eval = company.next_evaluation

    invitation = CompanyInvitation(
        company_id=company.id,
        invited_by_user_id=company_admin.id,
        email=f"pending-{data['suffix']}@test.local",
        role=CompanyRole.COLLABORATOR,
        token_hash=f"hash-{data['suffix']}",
        status=CompanyInvitationStatus.PENDING,
        expires_at=datetime.now(timezone.utc) + timedelta(days=7),
    )
    notif_comp0 = Notification(
        user_id=company_admin.id,
        company_id=company.id,
        event_type=NotificationEventType.IMPROVEMENT_ACTION_DUE.value,
        channel=NotificationChannel.IN_APP,
        status=NotificationStatus.SENT,
        title="Notif Comp 0",
        deduplication_key=f"hu079-company-0-{data['suffix']}",
        message="Msg 0",
    )
    notif_other = Notification(
        user_id=company_admin.id,
        company_id=other_company.id,
        event_type=NotificationEventType.IMPROVEMENT_ACTION_DUE.value,
        channel=NotificationChannel.IN_APP,
        status=NotificationStatus.SENT,
        title="Notif Other",
        deduplication_key=f"hu079-other-{data['suffix']}",
        message="Msg Other",
    )
    db_session.add_all([invitation, notif_comp0, notif_other])
    db_session.flush()

    app.dependency_overrides[get_current_user] = lambda: admin

    # Blank/short reason rejected.
    bad_reason = client.patch(
        f"/api/admin/companies/{company.id}/state",
        json={"active": False, "reason": "   ab   "},
    )
    assert bad_reason.status_code == 422

    # Deactivate company with sanitized reason.
    deact = client.patch(
        f"/api/admin/companies/{company.id}/state",
        json={"active": False, "reason": "  Suspensión\npor\tauditoría  "},
    )
    assert deact.status_code == 200, deact.text
    assert deact.json()["changed"] is True
    assert deact.json()["company"]["active"] is False

    # Idempotent repeat does not fail or duplicate audit.
    deact_again = client.patch(
        f"/api/admin/companies/{company.id}/state",
        json={"active": False, "reason": "Repetición idempotente"},
    )
    assert deact_again.status_code == 200
    assert deact_again.json()["changed"] is False

    audit_deact = (
        db_session.query(AuditLog)
        .filter(
            AuditLog.resource_type == "company",
            AuditLog.resource_id == company.id,
            AuditLog.action == "company.deactivated",
        )
        .all()
    )
    assert len(audit_deact) == 1
    assert audit_deact[0].context["reason"] == "Suspensión por auditoría"

    # Effectiveness of deactivation: member access, evaluations, and company notifications blocked;
    # other active company of the same user remains operational.
    app.dependency_overrides[get_current_user] = lambda: company_admin
    assert client.get(f"/api/companies/{company.id}/members").status_code == 404
    assert client.get(f"/api/companies/{other_company.id}/members").status_code == 200

    center_resp = client.get("/api/notifications/me/center", params={"limit": 20, "offset": 0})
    assert center_resp.status_code == 200
    center_ids = {n["id"] for n in center_resp.json()}
    assert notif_comp0.id not in center_ids
    assert notif_other.id in center_ids

    # Reactivate company: preserves history, next_evaluation, inactive user, inactive membership, and invitation.
    app.dependency_overrides[get_current_user] = lambda: admin
    react = client.patch(
        f"/api/admin/companies/{company.id}/state",
        json={"active": True, "reason": "Regularización completada"},
    )
    assert react.status_code == 200, react.text
    assert react.json()["changed"] is True
    assert react.json()["company"]["active"] is True
    assert react.json()["company"]["biannual_evaluation"] is True

    db_session.refresh(company)
    db_session.refresh(inactive_user)
    db_session.refresh(invitation)
    assert company.next_evaluation == original_next_eval
    assert inactive_user.active is False
    assert invitation.status == CompanyInvitationStatus.PENDING

    completed = db_session.get(Evaluation, data["completed_eval"].id)
    assert completed is not None and completed.status == EvaluationStatus.COMPLETED


def test_enable_new_cycle_rules_and_draft_immutability(client, db_session):
    data = _seed_companies_dataset(db_session, count=4)
    db_session.commit()
    admin = data["admin"]
    company = data["companies"][0]
    inactive_company = data["companies"][1]
    methodology = data["methodology"]
    company_admin = data["company_admin"]

    app.dependency_overrides[get_current_user] = lambda: admin

    # Inactive company cannot enable a cycle.
    res_inactive = client.post(
        f"/api/admin/companies/{inactive_company.id}/enable-cycle",
        json={"reason": "Intento en empresa inactiva"},
    )
    assert res_inactive.status_code == 409

    # Active company in waiting period can enable a new cycle without altering completed evaluation.
    res_enable = client.post(
        f"/api/admin/companies/{company.id}/enable-cycle",
        json={"reason": "Habilitación extraordinaria aprobada"},
    )
    assert res_enable.status_code == 200, res_enable.text
    assert res_enable.json()["company"]["cycle_eligible"] is True
    assert res_enable.json()["company"]["operations"]["can_enable_new_cycle"] is False

    completed = db_session.get(Evaluation, data["completed_eval"].id)
    assert completed.status == EvaluationStatus.COMPLETED

    # Enabling again when already eligible returns 409.
    res_duplicate = client.post(
        f"/api/admin/companies/{company.id}/enable-cycle",
        json={"reason": "Intento duplicado"},
    )
    assert res_duplicate.status_code == 409

    # If a DRAFT evaluation exists, enabling a cycle returns 409.
    company.biannual_evaluation = True
    company.next_evaluation = datetime.now(timezone.utc).replace(tzinfo=None) + timedelta(days=90)
    db_session.add(
        Evaluation(
            user_id=company_admin.id,
            company_id=company.id,
            methodology_id=methodology.id,
            status=EvaluationStatus.DRAFT,
        )
    )
    db_session.commit()

    res_with_draft = client.post(
        f"/api/admin/companies/{company.id}/enable-cycle",
        json={"reason": "Con borrador abierto"},
    )
    assert res_with_draft.status_code == 409


def test_t07_1_atomicity_audit_failure_rolls_back_business_change(
    monkeypatch,
):
    from sqlalchemy.orm import sessionmaker

    from app.services.admin_company_service import AdminCompanyService
    from app.services.audit_service import AuditService
    from tests.conftest import engine

    SessionLocal = sessionmaker(
        bind=engine, autoflush=False, autocommit=False, expire_on_commit=False
    )

    with SessionLocal.begin() as seed_db:
        data = _seed_companies_dataset(seed_db, count=4)
        admin_id = data["admin"].id
        active_id = data["companies"][0].id
        inactive_id = data["companies"][1].id
        other_id = data["companies"][2].id
        extra_id = data["companies"][3].id
        user_ids = [
            data["admin"].id,
            data["company_admin"].id,
            data["inactive_user"].id,
        ]
        eval_id = data["completed_eval"].id
        sector_id = data["sector"].id
        size_id = data["size"].id
        met_id = data["methodology"].id

    def _boom(*_args, **_kwargs):
        raise RuntimeError("Simulated audit persistence failure")

    monkeypatch.setattr(AuditService, "record", _boom)
    service = AdminCompanyService()

    try:
        with SessionLocal() as s1:
            with pytest.raises(RuntimeError, match="Simulated audit"):
                service.change_company_state(
                    s1, active_id, admin_id, False, "Motivo válido"
                )
        with SessionLocal() as verifier:
            assert verifier.get(Company, active_id).active is True

        with SessionLocal() as s2:
            with pytest.raises(RuntimeError, match="Simulated audit"):
                service.change_company_state(
                    s2, inactive_id, admin_id, True, "Motivo válido"
                )
        with SessionLocal() as verifier:
            assert verifier.get(Company, inactive_id).active is False

        with SessionLocal() as s3:
            with pytest.raises(RuntimeError, match="Simulated audit"):
                service.enable_new_cycle(
                    s3, active_id, admin_id, "Motivo válido"
                )
        with SessionLocal() as verifier:
            assert verifier.get(Company, active_id).biannual_evaluation is True
    finally:
        with SessionLocal.begin() as clean:
            clean.query(AuditLog).filter(AuditLog.resource_id.in_([active_id, inactive_id])).delete(synchronize_session=False)
            clean.query(Evaluation).filter(Evaluation.id == eval_id).delete(synchronize_session=False)
            clean.query(CompanyMembership).filter(CompanyMembership.company_id.in_([active_id, other_id])).delete(synchronize_session=False)
            clean.query(Company).filter(Company.id.in_([active_id, inactive_id, other_id, extra_id])).delete(synchronize_session=False)
            clean.query(Methodology).filter(Methodology.id == met_id).delete(synchronize_session=False)
            clean.query(CompanySector).filter(CompanySector.id == sector_id).delete(synchronize_session=False)
            clean.query(CompanySize).filter(CompanySize.id == size_id).delete(synchronize_session=False)
            clean.query(User).filter(User.id.in_(user_ids)).delete(synchronize_session=False)


def test_t07_2_concurrent_admin_operations_with_independent_sessions():
    from concurrent.futures import ThreadPoolExecutor
    import threading
    from sqlalchemy.orm import sessionmaker

    from app.services.admin_company_service import AdminCompanyService
    from tests.conftest import engine

    SessionLocal = sessionmaker(
        bind=engine, autoflush=False, autocommit=False, expire_on_commit=False
    )

    with SessionLocal.begin() as seed_db:
        data = _seed_companies_dataset(seed_db, count=4)
        admin_id = data["admin"].id
        company_id = data["companies"][0].id
        company_ids = [c.id for c in data["companies"]]
        user_ids = [
            data["admin"].id,
            data["company_admin"].id,
            data["inactive_user"].id,
        ]
        eval_id = data["completed_eval"].id
        sector_id = data["sector"].id
        size_id = data["size"].id
        met_id = data["methodology"].id

    service = AdminCompanyService()

    try:
        barrier = threading.Barrier(2, timeout=10)

        def _deactivate():
            with SessionLocal() as session:
                barrier.wait()
                return service.change_company_state(
                    session, company_id, admin_id, False, "Desactivación concurrente"
                ).changed

        with ThreadPoolExecutor(max_workers=2) as pool:
            f1 = pool.submit(_deactivate)
            f2 = pool.submit(_deactivate)
            results = [f1.result(timeout=15), f2.result(timeout=15)]

        assert sorted(results) == [False, True]

        with SessionLocal() as verifier:
            deact_audits = (
                verifier.query(AuditLog)
                .filter(
                    AuditLog.resource_type == "company",
                    AuditLog.resource_id == company_id,
                    AuditLog.action == "company.deactivated",
                )
                .all()
            )
            assert len(deact_audits) == 1

        with SessionLocal() as session:
            service.change_company_state(
                session, company_id, admin_id, True, "Reactivación previa a ciclo"
            )

        barrier_cycle = threading.Barrier(2, timeout=10)

        def _enable_cycle():
            with SessionLocal() as session:
                barrier_cycle.wait()
                try:
                    service.enable_new_cycle(
                        session, company_id, admin_id, "Habilitación concurrente"
                    )
                    return "OK"
                except Exception as exc:
                    return getattr(exc, "status_code", 500)

        with ThreadPoolExecutor(max_workers=2) as pool:
            c1 = pool.submit(_enable_cycle)
            c2 = pool.submit(_enable_cycle)
            cycle_results = [c1.result(timeout=15), c2.result(timeout=15)]

        assert cycle_results.count("OK") == 1
        assert cycle_results.count(409) == 1

        with SessionLocal() as verifier:
            cycle_audits = (
                verifier.query(AuditLog)
                .filter(
                    AuditLog.resource_type == "company",
                    AuditLog.resource_id == company_id,
                    AuditLog.action == "company.evaluation_cycle_enabled",
                )
                .all()
            )
            assert len(cycle_audits) == 1
    finally:
        with SessionLocal.begin() as clean:
            clean.query(AuditLog).filter(AuditLog.resource_id.in_(company_ids)).delete(synchronize_session=False)
            clean.query(Evaluation).filter(Evaluation.company_id.in_(company_ids)).delete(synchronize_session=False)
            clean.query(CompanyMembership).filter(CompanyMembership.company_id.in_(company_ids)).delete(synchronize_session=False)
            clean.query(Company).filter(Company.id.in_(company_ids)).delete(synchronize_session=False)
            clean.query(Methodology).filter(Methodology.id == met_id).delete(synchronize_session=False)
            clean.query(CompanySector).filter(CompanySector.id == sector_id).delete(synchronize_session=False)
            clean.query(CompanySize).filter(CompanySize.id == size_id).delete(synchronize_session=False)
            clean.query(User).filter(User.id.in_(user_ids)).delete(synchronize_session=False)


def test_t07_3_negative_authorization_on_admin_company_writes(client, db_session):
    data = _seed_companies_dataset(db_session, count=4)
    db_session.flush()
    company_id = data["companies"][0].id

    app.dependency_overrides[get_current_user] = lambda: data["company_admin"]
    assert client.patch(
        f"/api/admin/companies/{company_id}/state",
        json={"active": False, "reason": "No autorizado"},
    ).status_code == 403
    assert client.post(
        f"/api/admin/companies/{company_id}/enable-cycle",
        json={"reason": "No autorizado"},
    ).status_code == 403

    inactive_admin = User(
        name="Inactive",
        lastname="Admin",
        email=f"inact-adm-{data['suffix']}@test.local",
        password="hash",
        role=UserRole.ADMIN,
        active=False,
    )
    db_session.add(inactive_admin)
    db_session.flush()

    app.dependency_overrides[get_current_user] = lambda: inactive_admin
    assert client.patch(
        f"/api/admin/companies/{company_id}/state",
        json={"active": False, "reason": "Admin inactivo"},
    ).status_code == 403

    # Revoked admin role (demoted to USER) denied.
    data["admin"].role = UserRole.USER
    db_session.flush()
    app.dependency_overrides[get_current_user] = lambda: data["admin"]
    assert client.patch(
        f"/api/admin/companies/{company_id}/state",
        json={"active": False, "reason": "Rol revocado"},
    ).status_code == 403


def test_t07_4_historical_immutability_across_operations(client, db_session):
    data = _seed_companies_dataset(db_session, count=4)
    admin = data["admin"]
    company = data["companies"][0]
    other_company = data["companies"][2]
    completed_eval = data["completed_eval"]
    original_next_eval = company.next_evaluation
    original_score = completed_eval.global_score
    original_methodology_id = completed_eval.methodology_id

    app.dependency_overrides[get_current_user] = lambda: admin

    assert client.patch(
        f"/api/admin/companies/{company.id}/state",
        json={"active": False, "reason": "Pausa operativa"},
    ).status_code == 200
    assert client.patch(
        f"/api/admin/companies/{company.id}/state",
        json={"active": True, "reason": "Reanudación operativa"},
    ).status_code == 200
    assert client.post(
        f"/api/admin/companies/{company.id}/enable-cycle",
        json={"reason": "Nuevo ciclo autorizado"},
    ).status_code == 200

    db_session.expire_all()
    persisted_eval = db_session.get(Evaluation, completed_eval.id)
    assert persisted_eval.status == EvaluationStatus.COMPLETED
    assert persisted_eval.global_score == original_score
    assert persisted_eval.methodology_id == original_methodology_id

    persisted_company = db_session.get(Company, company.id)
    assert persisted_company.next_evaluation == original_next_eval
    assert db_session.get(Company, other_company.id).active is True

    revoked_membership = (
        db_session.query(CompanyMembership)
        .filter(
            CompanyMembership.company_id == company.id,
            CompanyMembership.user_id == data["inactive_user"].id,
        )
        .one()
    )
    assert revoked_membership.status == CompanyMembershipStatus.INACTIVE


def test_t07_5_company_detail_bounded_pagination(client, db_session):
    data = _seed_companies_dataset(db_session, count=4)
    db_session.flush()
    app.dependency_overrides[get_current_user] = lambda: data["admin"]

    resp = client.get(
        f"/api/admin/companies/{data['companies'][0].id}",
        params={
            "members_limit": 1,
            "members_offset": 0,
            "evaluations_limit": 1,
            "evaluations_offset": 0,
        },
    )
    assert resp.status_code == 200, resp.text
    body = resp.json()
    assert len(body["members"]) == 1
    assert body["members_total"] == 2
    assert body["members_limit"] == 1
    assert body["total_evaluations_count"] == 1
