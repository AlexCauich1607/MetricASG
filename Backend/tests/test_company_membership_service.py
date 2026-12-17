from uuid import uuid4
from app.main import app
from unittest.mock import patch
from app.services.token_service import get_current_user
from app.models.company_model import Company
from app.models.company_sector_model import CompanySector
from app.models.company_sizes_model import CompanySize
from app.models.company_membership_model import (
    CompanyMembership,
    CompanyMembershipStatus,
)
from app.models.user_model import User
from app.services.company_membership_service import (
    CompanyMembershipService,
)
from app.core.roles import CompanyRole
import pytest
from fastapi import HTTPException
from app.models.audit_log_model import AuditLog
from app.models.company_create_request import CompanyUpdateRequest

@pytest.mark.parametrize(
    "member_role",
    [
        CompanyRole.COMPANY_ADMIN,
        CompanyRole.ASG_MANAGER,
        CompanyRole.COLLABORATOR,
        CompanyRole.AUDITOR,
    ],
)
def test_list_company_members_success(db_session, member_role):
    unique_id = uuid4().hex

    company = Company(
        name=f"Test Company {unique_id}",
        active=True,
    )

    requester = User(
        name="Ana",
        lastname="López",
        email=f"requester-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    other_user = User(
        name="Carlos",
        lastname="Pérez",
        email=f"member-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([company, requester, other_user])
    db_session.flush()

    requester_membership = CompanyMembership(
        company_id=company.id,
        user_id=requester.id,
        role=CompanyRole.COMPANY_ADMIN,
        status=CompanyMembershipStatus.ACTIVE,
    )

    other_membership = CompanyMembership(
        company_id=company.id,
        user_id=other_user.id,
        role=member_role,
        status=CompanyMembershipStatus.INACTIVE,
    )

    db_session.add_all([
        requester_membership,
        other_membership,
    ])
    db_session.flush()

    service = CompanyMembershipService()

    members = service.list_members(
        db=db_session,
        company_id=company.id,
        current_user_id=requester.id,
    )

    assert len(members) == 2

    members_by_user_id = {
        member.user_id: member
        for member in members
    }

    assert members_by_user_id[requester.id].status == (
        CompanyMembershipStatus.ACTIVE
    )

    assert members_by_user_id[other_user.id].status == (
        CompanyMembershipStatus.INACTIVE
    )

    assert members_by_user_id[requester.id].email == requester.email

    assert members_by_user_id[other_user.id].email == other_user.email

    assert members_by_user_id[requester.id].membership_id == (
        requester_membership.id
    )

    assert members_by_user_id[other_user.id].membership_id == (
        other_membership.id
    )
    assert members_by_user_id[requester.id].role == (
        CompanyRole.COMPANY_ADMIN
    )

    assert members_by_user_id[other_user.id].role == member_role

    assert members_by_user_id[other_user.id].model_dump(
        mode="json"
    )["role"] == member_role.value


@pytest.mark.parametrize(
    "scenario, expected_status",
    [
        ("company_not_found", 404),
        ("company_inactive", 404),
        ("membership_not_found", 403),
        ("membership_inactive", 403),
        ("user_inactive", 403),
    ],
)
def test_list_company_members_rejects_unauthorized_access(
    db_session,
    scenario,
    expected_status,
):
    unique_id = uuid4().hex

    company = Company(
        name=f"Company {unique_id}",
        active=scenario != "company_inactive",
    )

    requester = User(
        email=f"requester-{unique_id}@example.com",
        password="test-password",
        active=scenario != "user_inactive",
    )

    db_session.add_all([company, requester])
    db_session.flush()

    if scenario != "membership_not_found":
        membership = CompanyMembership(
            company_id=company.id,
            user_id=requester.id,
            status=(
                CompanyMembershipStatus.INACTIVE
                if scenario == "membership_inactive"
                else CompanyMembershipStatus.ACTIVE
            ),
        )

        db_session.add(membership)
        db_session.flush()

    requested_company_id = (
        -1 if scenario == "company_not_found"
        else company.id
    )

    service = CompanyMembershipService()

    with pytest.raises(HTTPException) as exc_info:
        service.list_members(
            db=db_session,
            company_id=requested_company_id,
            current_user_id=requester.id,
        )

    assert exc_info.value.status_code == expected_status


def test_remove_company_member_success(db_session):
    unique_id = uuid4().hex

    company = Company(
        name=f"Company {unique_id}",
        active=True,
    )

    requester = User(
        name="Ana",
        email=f"requester-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    target_user = User(
        name="Carlos",
        email=f"member-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([company, requester, target_user])
    db_session.flush()

    requester_membership = CompanyMembership(
        company_id=company.id,
        user_id=requester.id,
        status=CompanyMembershipStatus.ACTIVE,
    )

    target_membership = CompanyMembership(
        company_id=company.id,
        user_id=target_user.id,
        status=CompanyMembershipStatus.ACTIVE,
    )

    db_session.add_all([
        requester_membership,
        target_membership,
    ])
    db_session.flush()

    service = CompanyMembershipService()

    result = service.remove_member(
        db=db_session,
        company_id=company.id,
        membership_id=target_membership.id,
        current_user_id=target_user.id,
    )

    assert result.id == target_membership.id
    assert result.status == CompanyMembershipStatus.INACTIVE

    db_session.expire_all()

    saved_membership = db_session.get(
        CompanyMembership,
        target_membership.id,
    )

    saved_user = db_session.get(
        User,
        target_user.id,
    )

    assert saved_membership is not None
    assert saved_membership.status == CompanyMembershipStatus.INACTIVE

    assert saved_user is not None
    assert saved_user.active is True

    remaining_active_members = (
        db_session.query(CompanyMembership)
        .filter(
            CompanyMembership.company_id == company.id,
            CompanyMembership.status
            == CompanyMembershipStatus.ACTIVE,
        )
        .count()
    )

    assert remaining_active_members == 1

    # Verificar el evento de auditoría de la baja.
    audit_events = (
        db_session.query(AuditLog)
        .filter(
            AuditLog.action == "company_member.removed",
            AuditLog.resource_type == "company_membership",
            AuditLog.resource_id == target_membership.id,
        )
        .all()
    )

    assert len(audit_events) == 1

    audit_event = audit_events[0]

    assert audit_event.actor_id == target_user.id
    assert audit_event.company_id == company.id
    assert audit_event.context == {
        "user_id": target_user.id,
        "previous_status": "ACTIVE",
        "new_status": "INACTIVE",
        "role": target_membership.role.value,
    }
    assert audit_event.created_at is not None


def test_remove_last_active_company_member_is_rejected(db_session):
    unique_id = uuid4().hex

    company = Company(
        name=f"Company {unique_id}",
        active=True,
    )

    requester = User(
        name="Ana",
        email=f"requester-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([company, requester])
    db_session.flush()

    membership = CompanyMembership(
        company_id=company.id,
        user_id=requester.id,
        status=CompanyMembershipStatus.ACTIVE,
    )

    db_session.add(membership)
    db_session.flush()

    service = CompanyMembershipService()

    with pytest.raises(HTTPException) as exc_info:
        service.remove_member(
            db=db_session,
            company_id=company.id,
            membership_id=membership.id,
            current_user_id=requester.id,
        )

    assert exc_info.value.status_code == 409
    assert exc_info.value.detail == (
        "Cannot remove the last active company member"
    )

    # La membresía debe permanecer activa.
    db_session.refresh(membership)

    assert membership.status == CompanyMembershipStatus.ACTIVE

    # Una eliminación rechazada no debe generar auditoría de baja.
    audit_events = (
        db_session.query(AuditLog)
        .filter(
            AuditLog.action == "company_member.removed",
            AuditLog.resource_type == "company_membership",
            AuditLog.resource_id == membership.id,
        )
        .all()
    )

    assert audit_events == []

    db_session.expire_all()

    saved_membership = db_session.get(
        CompanyMembership,
        membership.id,
    )

    assert saved_membership is not None
    assert saved_membership.status == CompanyMembershipStatus.ACTIVE


@pytest.mark.parametrize(
    "scenario, expected_status",
    [
        ("company_not_found", 404),
        ("company_inactive", 404),
        ("requester_not_member", 403),
        ("requester_membership_inactive", 403),
        ("requester_user_inactive", 403),
        ("target_not_found", 404),
        ("target_other_company", 404),
        ("target_already_inactive", 403),
    ],
)
def test_remove_company_member_rejects_invalid_operations(
    db_session,
    scenario,
    expected_status,
):
    unique_id = uuid4().hex

    company = Company(
        name=f"Company {unique_id}",
        active=scenario != "company_inactive",
    )

    other_company = Company(
        name=f"Other Company {unique_id}",
        active=True,
    )

    requester = User(
        email=f"requester-{unique_id}@example.com",
        password="test-password",
        active=scenario != "requester_user_inactive",
    )

    target_user = User(
        email=f"target-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([
        company,
        other_company,
        requester,
        target_user,
    ])
    db_session.flush()

    if scenario != "requester_not_member":
        requester_membership = CompanyMembership(
            company_id=company.id,
            user_id=requester.id,
            status=(
                CompanyMembershipStatus.INACTIVE
                if scenario == "requester_membership_inactive"
                else CompanyMembershipStatus.ACTIVE
            ),
        )
        db_session.add(requester_membership)

    target_membership = CompanyMembership(
        company_id=(
            other_company.id
            if scenario == "target_other_company"
            else company.id
        ),
        user_id=target_user.id,
        status=(
            CompanyMembershipStatus.INACTIVE
            if scenario == "target_already_inactive"
            else CompanyMembershipStatus.ACTIVE
        ),
    )

    db_session.add(target_membership)
    db_session.flush()

    requested_company_id = (
        -1 if scenario == "company_not_found"
        else company.id
    )

    requested_membership_id = (
        -1 if scenario == "target_not_found"
        else target_membership.id
    )

    service = CompanyMembershipService()

    with pytest.raises(HTTPException) as exc_info:
        service.remove_member(
            db=db_session,
            company_id=requested_company_id,
            membership_id=requested_membership_id,
            current_user_id=requester.id,
        )

    assert exc_info.value.status_code == expected_status

    db_session.expire_all()

    saved_target = db_session.get(
        CompanyMembership,
        target_membership.id,
    )

    assert saved_target is not None

    expected_target_status = (
        CompanyMembershipStatus.INACTIVE
        if scenario == "target_already_inactive"
        else CompanyMembershipStatus.ACTIVE
    )

    assert saved_target.status == expected_target_status


def test_remove_another_company_member_is_forbidden(db_session):
    unique_id = uuid4().hex

    company = Company(
        name=f"Company {unique_id}",
        active=True,
    )

    requester = User(
        name="Ana",
        email=f"requester-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    target_user = User(
        name="Carlos",
        email=f"target-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([company, requester, target_user])
    db_session.flush()

    requester_membership = CompanyMembership(
        company_id=company.id,
        user_id=requester.id,
        status=CompanyMembershipStatus.ACTIVE,
    )

    target_membership = CompanyMembership(
        company_id=company.id,
        user_id=target_user.id,
        status=CompanyMembershipStatus.ACTIVE,
    )

    db_session.add_all([
        requester_membership,
        target_membership,
    ])
    db_session.flush()

    target_membership_id = target_membership.id

    service = CompanyMembershipService()

    with pytest.raises(HTTPException) as exc_info:
        service.remove_member(
            db=db_session,
            company_id=company.id,
            membership_id=target_membership_id,
            current_user_id=requester.id,
        )

    assert exc_info.value.status_code == 403
    assert exc_info.value.detail == (
        "Insufficient company permissions"
    )

    db_session.expire_all()

    saved_membership = db_session.get(
        CompanyMembership,
        target_membership_id,
    )

    assert saved_membership is not None
    assert saved_membership.status == CompanyMembershipStatus.ACTIVE


@pytest.mark.parametrize(
    "role, expected_status",
    [
        (CompanyRole.COMPANY_ADMIN, 200),
        (CompanyRole.ASG_MANAGER, 200),
        (CompanyRole.COLLABORATOR, 200),
        (CompanyRole.AUDITOR, 200),
    ],
)
def test_list_company_members_enforces_company_roles(
    db_session,
    role,
    expected_status,
):
    unique_id = uuid4().hex

    company = Company(
        name=f"Role Test Company {unique_id}",
        active=True,
    )

    requester = User(
        name="Test",
        lastname="Member",
        email=f"role-member-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([company, requester])
    db_session.flush()

    membership = CompanyMembership(
        company_id=company.id,
        user_id=requester.id,
        role=role,
        status=CompanyMembershipStatus.ACTIVE,
    )

    db_session.add(membership)
    db_session.flush()

    service = CompanyMembershipService()

    if expected_status == 403:
        with pytest.raises(HTTPException) as exc:
            service.list_members(
                db=db_session,
                company_id=company.id,
                current_user_id=requester.id,
            )

        assert exc.value.status_code == 403
        assert exc.value.detail == (
            "Insufficient company permissions"
        )
    else:
        members = service.list_members(
            db=db_session,
            company_id=company.id,
            current_user_id=requester.id,
        )

        assert len(members) == 1
        assert members[0].user_id == requester.id


def create_membership_role_scenario(
    db_session,
    requester_role=CompanyRole.COMPANY_ADMIN,
    target_role=CompanyRole.COLLABORATOR,
):
    unique_id = uuid4().hex

    company = Company(
        name=f"Removal Company {unique_id}",
        active=True,
    )

    requester = User(
        name="Requester",
        lastname="Test",
        email=f"removal-requester-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    target = User(
        name="Target",
        lastname="Test",
        email=f"removal-target-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([company, requester, target])
    db_session.flush()

    requester_membership = CompanyMembership(
        company_id=company.id,
        user_id=requester.id,
        role=requester_role,
        status=CompanyMembershipStatus.ACTIVE,
    )

    target_membership = CompanyMembership(
        company_id=company.id,
        user_id=target.id,
        role=target_role,
        status=CompanyMembershipStatus.ACTIVE,
    )

    db_session.add_all([
        requester_membership,
        target_membership,
    ])
    db_session.flush()

    return (
        company,
        requester,
        requester_membership,
        target_membership,
    )


def test_company_admin_can_remove_another_member(db_session):
    company, requester, _, target = (
        create_membership_role_scenario(db_session)
    )

    removed = CompanyMembershipService().remove_member(
        db=db_session,
        company_id=company.id,
        membership_id=target.id,
        current_user_id=requester.id,
    )

    assert removed.id == target.id
    assert removed.status == CompanyMembershipStatus.INACTIVE


@pytest.mark.parametrize(
    "role",
    [
        CompanyRole.ASG_MANAGER,
        CompanyRole.COLLABORATOR,
        CompanyRole.AUDITOR,
    ],
)
def test_non_admin_cannot_remove_another_member(
    db_session,
    role,
):
    company, requester, _, target = (
        create_membership_role_scenario(
            db_session,
            requester_role=role,
        )
    )

    with pytest.raises(HTTPException) as exc:
        CompanyMembershipService().remove_member(
            db=db_session,
            company_id=company.id,
            membership_id=target.id,
            current_user_id=requester.id,
        )

    assert exc.value.status_code == 403
    assert target.status == CompanyMembershipStatus.ACTIVE


@pytest.mark.parametrize(
    "role",
    [
        CompanyRole.ASG_MANAGER,
        CompanyRole.COLLABORATOR,
        CompanyRole.AUDITOR,
    ],
)
def test_member_can_leave_company(
    db_session,
    role,
):
    company, requester, membership, _ = (
        create_membership_role_scenario(
            db_session,
            requester_role=role,
            target_role=CompanyRole.COMPANY_ADMIN,
        )
    )

    removed = CompanyMembershipService().remove_member(
        db=db_session,
        company_id=company.id,
        membership_id=membership.id,
        current_user_id=requester.id,
    )

    assert removed.status == CompanyMembershipStatus.INACTIVE


def test_last_company_admin_cannot_leave(db_session):
    company, requester, membership, _ = (
        create_membership_role_scenario(db_session)
    )

    with pytest.raises(HTTPException) as exc:
        CompanyMembershipService().remove_member(
            db=db_session,
            company_id=company.id,
            membership_id=membership.id,
            current_user_id=requester.id,
        )

    assert exc.value.status_code == 409
    assert exc.value.detail == (
        "Cannot remove the last active company administrator"
    )


def test_inactive_company_admin_cannot_remove_another_admin(db_session):
    company, requester, _, target = (
        create_membership_role_scenario(
            db_session,
            requester_role=CompanyRole.COMPANY_ADMIN,
            target_role=CompanyRole.COMPANY_ADMIN,
        )
    )

    # Desactivar la membresía del solicitante deja
    # al objetivo como único administrador activo.
    requester_membership = (
        db_session.query(CompanyMembership)
        .filter(
            CompanyMembership.user_id == requester.id,
            CompanyMembership.company_id == company.id,
        )
        .one()
    )

    requester_membership.status = CompanyMembershipStatus.INACTIVE
    db_session.flush()

    with pytest.raises(HTTPException) as exc:
        CompanyMembershipService().remove_member(
            db=db_session,
            company_id=company.id,
            membership_id=target.id,
            current_user_id=requester.id,
        )

    assert exc.value.status_code == 403


def test_company_admin_can_remove_admin_when_another_remains(
    db_session,
):
    company, requester, _, target = (
        create_membership_role_scenario(
            db_session,
            requester_role=CompanyRole.COMPANY_ADMIN,
            target_role=CompanyRole.COMPANY_ADMIN,
        )
    )

    removed = CompanyMembershipService().remove_member(
        db=db_session,
        company_id=company.id,
        membership_id=target.id,
        current_user_id=requester.id,
    )

    assert removed.status == CompanyMembershipStatus.INACTIVE


@pytest.mark.parametrize(
    "scenario, expected_company",
    [
        ("active_membership", True),
        ("inactive_membership", False),
        ("inactive_company", False),
        ("another_user", False),
    ],
)
def test_list_user_memberships_filters_access(
    db_session,
    scenario,
    expected_company,
):
    unique_id = uuid4().hex

    company = Company(
        name=f"Membership Company {unique_id}",
        active=scenario != "inactive_company",
    )

    current_user = User(
        name="Ana",
        lastname="López",
        email=f"current-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    other_user = User(
        name="Carlos",
        lastname="Pérez",
        email=f"other-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([company, current_user, other_user])
    db_session.flush()

    membership = CompanyMembership(
        company_id=company.id,
        user_id=(
            other_user.id
            if scenario == "another_user"
            else current_user.id
        ),
        role=CompanyRole.ASG_MANAGER,
        status=(
            CompanyMembershipStatus.INACTIVE
            if scenario == "inactive_membership"
            else CompanyMembershipStatus.ACTIVE
        ),
    )

    db_session.add(membership)
    db_session.flush()

    memberships = CompanyMembershipService().list_user_memberships(
        db=db_session,
        current_user_id=current_user.id,
    )

    if expected_company:
        assert len(memberships) == 1

        result = memberships[0]

        assert result.membership_id == membership.id
        assert result.company_id == company.id
        assert result.company_name == company.name
        assert result.role == CompanyRole.ASG_MANAGER

    else:
        assert memberships == []


def test_list_my_company_memberships_http(client, db_session):
    unique_id = uuid4().hex

    company = Company(
        name=f"HTTP Membership Company {unique_id}",
        active=True,
    )

    user = User(
        name="Ana",
        lastname="López",
        email=f"http-member-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([company, user])
    db_session.flush()

    membership = CompanyMembership(
        company_id=company.id,
        user_id=user.id,
        role=CompanyRole.ASG_MANAGER,
        status=CompanyMembershipStatus.ACTIVE,
    )

    db_session.add(membership)
    db_session.flush()

    app.dependency_overrides[get_current_user] = lambda: user

    response = client.get(
        "/api/companies/me/memberships"
    )

    assert response.status_code == 200, response.text

    body = response.json()

    assert len(body) == 1

    assert body[0]["membership_id"] == membership.id
    assert body[0]["company_id"] == company.id
    assert body[0]["company_name"] == company.name
    assert body[0]["role"] == CompanyRole.ASG_MANAGER.value
    assert body[0]["joined_at"] is not None

def test_authenticated_user_creates_company_with_admin_membership(
    client,
    db_session,
):
    unique_id = uuid4().hex

    user = User(
        name="Personal",
        lastname="Owner",
        email=f"company-owner-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add(user)
    db_session.flush()

    user_id = user.id
    users_before = db_session.query(User).count()
    companies_before = db_session.query(Company).count()
    memberships_before = db_session.query(CompanyMembership).count()

    company_name = f"Personal Company {unique_id}"

    app.dependency_overrides[get_current_user] = lambda: user

    try:
        response = client.post(
            "/api/companies",
            json={
                "name": company_name,
                "sector_id": None,
                "size_id": None,
            },
        )

        assert response.status_code == 201, response.text

        body = response.json()

        assert body["name"] == company_name
        assert body["sector_id"] is None
        assert body["size_id"] is None
        assert body["active"] is True

        company = db_session.get(Company, body["id"])

        assert company is not None
        assert company.name == company_name

        membership = (
            db_session.query(CompanyMembership)
            .filter(
                CompanyMembership.company_id == company.id,
                CompanyMembership.user_id == user_id,
            )
            .one()
        )

        assert membership.role == CompanyRole.COMPANY_ADMIN
        assert membership.status == CompanyMembershipStatus.ACTIVE

        audit_event = (
            db_session.query(AuditLog)
            .filter(
                AuditLog.action == "company.created",
                AuditLog.resource_type == "company",
                AuditLog.resource_id == company.id,
            )
            .one()
        )

        assert audit_event.actor_id == user_id
        assert audit_event.company_id == company.id
        assert audit_event.context == {
            "creator_membership_id": membership.id,
            "creator_role": CompanyRole.COMPANY_ADMIN.value,
        }

        assert db_session.query(User).count() == users_before
        assert db_session.query(Company).count() == companies_before + 1
        assert (
            db_session.query(CompanyMembership).count()
            == memberships_before + 1
        )

        assert db_session.get(User, user_id) is not None

        memberships_response = client.get(
            "/api/companies/me/memberships"
        )

        assert memberships_response.status_code == 200

        memberships = memberships_response.json()

        assert any(
            item["company_id"] == company.id
            and item["role"] == CompanyRole.COMPANY_ADMIN.value
            for item in memberships
        )

    finally:
        app.dependency_overrides.pop(get_current_user, None)

def test_inactive_user_cannot_create_company(db_session):
    unique_id = uuid4().hex

    user = User(
        name="Inactive",
        lastname="Owner",
        email=f"inactive-company-owner-{unique_id}@example.com",
        password="test-password",
        active=False,
    )

    db_session.add(user)
    db_session.flush()

    companies_before = db_session.query(Company).count()
    memberships_before = db_session.query(CompanyMembership).count()

    with pytest.raises(HTTPException) as exc_info:
        CompanyMembershipService().create_company(
            db=db_session,
            current_user_id=user.id,
            name=f"Rejected Company {unique_id}",
        )

    assert exc_info.value.status_code == 403
    assert exc_info.value.detail == "Active user account required"

    assert db_session.query(Company).count() == companies_before
    assert (
        db_session.query(CompanyMembership).count()
        == memberships_before
    )

def test_create_company_rolls_back_on_commit_failure(db_session):
    unique_id = uuid4().hex

    user = User(
        name="Rollback",
        lastname="Owner",
        email=f"company-commit-rollback-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add(user)
    db_session.flush()

    company_name = f"Rollback Company {unique_id}"

    companies_before = db_session.query(Company).count()
    memberships_before = db_session.query(CompanyMembership).count()

    with patch.object(
        db_session,
        "commit",
        side_effect=RuntimeError("Simulated commit failure"),
    ), patch.object(
        db_session,
        "rollback",
        wraps=db_session.rollback,
    ) as mock_rollback:

        with pytest.raises(
            RuntimeError,
            match="Simulated commit failure",
        ):
            CompanyMembershipService().create_company(
                db=db_session,
                current_user_id=user.id,
                name=company_name,
            )

        mock_rollback.assert_called_once()

    db_session.expire_all()

    assert (
        db_session.query(Company)
        .filter(Company.name == company_name)
        .count()
        == 0
    )

    assert db_session.query(Company).count() == companies_before

    assert (
        db_session.query(CompanyMembership).count()
        == memberships_before
    )

    assert (
        db_session.query(AuditLog)
        .filter(
            AuditLog.action == "company.created",
            AuditLog.context["creator_role"].as_string()
            == CompanyRole.COMPANY_ADMIN.value,
        )
        .count()
        == 0
    )

def test_create_company_rolls_back_on_audit_failure(db_session):
    unique_id = uuid4().hex

    user = User(
        name="Audit",
        lastname="Rollback",
        email=f"company-audit-rollback-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add(user)
    db_session.flush()

    user_id = user.id
    company_name = f"Audit Rollback Company {unique_id}"

    companies_before = db_session.query(Company).count()
    memberships_before = db_session.query(CompanyMembership).count()
    audits_before = db_session.query(AuditLog).count()

    with patch(
        "app.services.company_membership_service.AuditService.record",
        side_effect=RuntimeError("Audit recording failed"),
    ), patch.object(
        db_session,
        "rollback",
        wraps=db_session.rollback,
    ) as mock_rollback:

        with pytest.raises(
            RuntimeError,
            match="Audit recording failed",
        ):
            CompanyMembershipService().create_company(
                db=db_session,
                current_user_id=user_id,
                name=company_name,
            )

        mock_rollback.assert_called_once()

    db_session.expire_all()

    assert (
        db_session.query(Company)
        .filter(Company.name == company_name)
        .count()
        == 0
    )

    assert db_session.query(Company).count() == companies_before

    assert (
        db_session.query(CompanyMembership).count()
        == memberships_before
    )

    assert db_session.query(AuditLog).count() == audits_before

@pytest.mark.parametrize(
    "invalid_field, expected_detail",
    [
        ("sector_id", "Company sector not found"),
        ("size_id", "Company size not found"),
    ],
)
def test_create_company_rejects_unknown_catalog_reference(
    client,
    db_session,
    invalid_field,
    expected_detail,
):
    unique_id = uuid4().hex

    user = User(
        name="Catalog",
        lastname="Validation",
        email=f"catalog-validation-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add(user)
    db_session.flush()

    company_name = f"Invalid Catalog Company {unique_id}"

    companies_before = db_session.query(Company).count()
    memberships_before = db_session.query(CompanyMembership).count()
    audits_before = db_session.query(AuditLog).count()

    app.dependency_overrides[get_current_user] = lambda: user

    try:
        response = client.post(
            "/api/companies",
            json={
                "name": company_name,
                invalid_field: 999999999,
            },
        )

        assert response.status_code == 422, response.text
        assert response.json()["detail"] == expected_detail

        assert db_session.query(Company).count() == companies_before
        assert (
            db_session.query(CompanyMembership).count()
            == memberships_before
        )
        assert db_session.query(AuditLog).count() == audits_before

    finally:
        app.dependency_overrides.pop(get_current_user, None)

def test_create_company_accepts_valid_catalog_references(
    client,
    db_session,
):
    unique_id = uuid4().hex

    sector = CompanySector(
        name=f"Test Sector {unique_id}",
    )

    company_size = CompanySize(
        name=f"Test Size {unique_id}",
    )

    user = User(
        name="Catalog",
        lastname="Owner",
        email=f"catalog-owner-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([sector, company_size, user])
    db_session.flush()

    company_name = f"Catalog Company {unique_id}"

    app.dependency_overrides[get_current_user] = lambda: user

    try:
        response = client.post(
            "/api/companies",
            json={
                "name": company_name,
                "sector_id": sector.id,
                "size_id": company_size.id,
            },
        )

        assert response.status_code == 201, response.text

        body = response.json()

        assert body["name"] == company_name
        assert body["sector_id"] == sector.id
        assert body["size_id"] == company_size.id
        assert body["active"] is True

        company = db_session.get(Company, body["id"])

        assert company is not None
        assert company.sector_id == sector.id
        assert company.size_id == company_size.id

        membership = (
            db_session.query(CompanyMembership)
            .filter(
                CompanyMembership.company_id == company.id,
                CompanyMembership.user_id == user.id,
            )
            .one()
        )

        assert membership.role == CompanyRole.COMPANY_ADMIN
        assert membership.status == CompanyMembershipStatus.ACTIVE

    finally:
        app.dependency_overrides.pop(get_current_user, None)


@pytest.mark.parametrize(
    "member_role",
    [
        CompanyRole.COMPANY_ADMIN,
        CompanyRole.ASG_MANAGER,
        CompanyRole.COLLABORATOR,
        CompanyRole.AUDITOR,
    ],
)
def test_get_company_allows_active_members(
    db_session,
    member_role,
):
    unique_id = uuid4().hex

    company = Company(
        name=f"Company {unique_id}",
        active=True,
    )

    requester = User(
        email=f"requester-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([company, requester])
    db_session.flush()

    membership = CompanyMembership(
        company_id=company.id,
        user_id=requester.id,
        role=member_role,
        status=CompanyMembershipStatus.ACTIVE,
    )

    db_session.add(membership)
    db_session.flush()

    result = CompanyMembershipService().get_company(
        db=db_session,
        company_id=company.id,
        current_user_id=requester.id,
    )

    assert result.id == company.id
    assert result.name == company.name
    assert result.active is True


@pytest.mark.parametrize(
    "scenario, expected_status",
    [
        ("company_not_found", 404),
        ("company_inactive", 404),
        ("membership_not_found", 403),
        ("membership_inactive", 403),
        ("user_inactive", 403),
    ],
)
def test_get_company_rejects_unauthorized_access(
    db_session,
    scenario,
    expected_status,
):
    unique_id = uuid4().hex

    company = Company(
        name=f"Company {unique_id}",
        active=scenario != "company_inactive",
    )

    requester = User(
        email=f"requester-{unique_id}@example.com",
        password="test-password",
        active=scenario != "user_inactive",
    )

    db_session.add_all([company, requester])
    db_session.flush()

    if scenario != "membership_not_found":
        membership = CompanyMembership(
            company_id=company.id,
            user_id=requester.id,
            role=CompanyRole.COMPANY_ADMIN,
            status=(
                CompanyMembershipStatus.INACTIVE
                if scenario == "membership_inactive"
                else CompanyMembershipStatus.ACTIVE
            ),
        )

        db_session.add(membership)
        db_session.flush()

    requested_company_id = (
        -1 if scenario == "company_not_found"
        else company.id
    )

    with pytest.raises(HTTPException) as exc_info:
        CompanyMembershipService().get_company(
            db=db_session,
            company_id=requested_company_id,
            current_user_id=requester.id,
        )

    assert exc_info.value.status_code == expected_status


def test_update_company_success_and_audit(db_session):
    unique_id = uuid4().hex

    company = Company(
        name=f"Original Company {unique_id}",
        active=True,
    )

    administrator = User(
        email=f"admin-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([company, administrator])
    db_session.flush()

    membership = CompanyMembership(
        company_id=company.id,
        user_id=administrator.id,
        role=CompanyRole.COMPANY_ADMIN,
        status=CompanyMembershipStatus.ACTIVE,
    )

    db_session.add(membership)
    db_session.flush()

    company_id = company.id
    administrator_id = administrator.id
    original_name = company.name

    payload = CompanyUpdateRequest(
        name="  Empresa Actualizada  ",
    )

    result = CompanyMembershipService().update_company(
        db=db_session,
        company_id=company_id,
        current_user_id=administrator_id,
        payload=payload,
    )

    assert result.id == company_id
    assert result.name == "Empresa Actualizada"

    db_session.expire_all()

    updated_company = db_session.get(Company, company_id)

    assert updated_company is not None
    assert updated_company.name == "Empresa Actualizada"

    audit = (
        db_session.query(AuditLog)
        .filter(
            AuditLog.action == "company.updated",
            AuditLog.resource_type == "company",
            AuditLog.resource_id == company_id,
        )
        .order_by(AuditLog.id.desc())
        .first()
    )

    assert audit is not None
    assert audit.actor_id == administrator_id
    assert audit.company_id == company_id
    assert audit.context["previous_values"]["name"] == original_name
    assert audit.context["new_values"]["name"] == "Empresa Actualizada"


@pytest.mark.parametrize(
    "member_role",
    [
        CompanyRole.ASG_MANAGER,
        CompanyRole.COLLABORATOR,
        CompanyRole.AUDITOR,
    ],
)
def test_update_company_rejects_non_admin_roles(
    db_session,
    member_role,
):
    unique_id = uuid4().hex

    company = Company(
        name=f"Original Company {unique_id}",
        active=True,
    )

    requester = User(
        email=f"requester-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([company, requester])
    db_session.flush()

    membership = CompanyMembership(
        company_id=company.id,
        user_id=requester.id,
        role=member_role,
        status=CompanyMembershipStatus.ACTIVE,
    )

    db_session.add(membership)
    db_session.flush()

    company_id = company.id
    requester_id = requester.id
    original_name = company.name

    # Confirmar los datos iniciales para que el rollback
    # de update_company() no elimine la empresa de prueba.
    db_session.commit()

    with pytest.raises(HTTPException) as exc_info:
        CompanyMembershipService().update_company(
            db=db_session,
            company_id=company_id,
            current_user_id=requester_id,
            payload=CompanyUpdateRequest(
                name="Unauthorized Change",
            ),
        )

    assert exc_info.value.status_code == 403

    db_session.expire_all()

    unchanged_company = db_session.get(Company, company_id)

    assert unchanged_company is not None
    assert unchanged_company.name == original_name


@pytest.mark.parametrize(
    "payload_data",
    [
        {},
        {"name": None},
        {"name": "   "},
        {"sector_id": 999999999},
        {"size_id": 999999999},
    ],
)
def test_update_company_rejects_invalid_payloads(
    db_session,
    payload_data,
):
    unique_id = uuid4().hex

    company = Company(
        name=f"Original Company {unique_id}",
        active=True,
    )

    administrator = User(
        email=f"admin-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([company, administrator])
    db_session.flush()

    membership = CompanyMembership(
        company_id=company.id,
        user_id=administrator.id,
        role=CompanyRole.COMPANY_ADMIN,
        status=CompanyMembershipStatus.ACTIVE,
    )

    db_session.add(membership)
    db_session.flush()

    company_id = company.id
    administrator_id = administrator.id
    original_name = company.name

    # Preservar los datos iniciales frente al rollback
    # ejecutado por update_company().
    db_session.commit()

    with pytest.raises(HTTPException) as exc_info:
        CompanyMembershipService().update_company(
            db=db_session,
            company_id=company_id,
            current_user_id=administrator_id,
            payload=CompanyUpdateRequest(**payload_data),
        )

    assert exc_info.value.status_code == 422

    db_session.expire_all()

    unchanged_company = db_session.get(Company, company_id)

    assert unchanged_company is not None
    assert unchanged_company.name == original_name


def test_update_company_preserves_omitted_fields(db_session):
    unique_id = uuid4().hex

    sector = CompanySector(name=f"Sector {unique_id}")
    size = CompanySize(name=f"Size {unique_id}")

    company = Company(
        name=f"Original Company {unique_id}",
        sector_id=None,
        size_id=None,
        active=True,
    )

    administrator = User(
        email=f"admin-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([sector, size, company, administrator])
    db_session.flush()

    company.sector_id = sector.id
    company.size_id = size.id

    membership = CompanyMembership(
        company_id=company.id,
        user_id=administrator.id,
        role=CompanyRole.COMPANY_ADMIN,
        status=CompanyMembershipStatus.ACTIVE,
    )

    db_session.add(membership)
    db_session.flush()

    company_id = company.id
    administrator_id = administrator.id
    original_sector_id = sector.id
    original_size_id = size.id

    result = CompanyMembershipService().update_company(
        db=db_session,
        company_id=company_id,
        current_user_id=administrator_id,
        payload=CompanyUpdateRequest(
            name="Empresa Renombrada",
        ),
    )

    assert result.name == "Empresa Renombrada"
    assert result.sector_id == original_sector_id
    assert result.size_id == original_size_id


def test_update_company_clears_optional_fields(db_session):
    unique_id = uuid4().hex

    sector = CompanySector(name=f"Sector {unique_id}")
    size = CompanySize(name=f"Size {unique_id}")

    company = Company(
        name=f"Original Company {unique_id}",
        active=True,
    )

    administrator = User(
        email=f"admin-{unique_id}@example.com",
        password="test-password",
        active=True,
    )

    db_session.add_all([sector, size, company, administrator])
    db_session.flush()

    company.sector_id = sector.id
    company.size_id = size.id

    membership = CompanyMembership(
        company_id=company.id,
        user_id=administrator.id,
        role=CompanyRole.COMPANY_ADMIN,
        status=CompanyMembershipStatus.ACTIVE,
    )

    db_session.add(membership)
    db_session.flush()

    company_id = company.id
    administrator_id = administrator.id
    original_name = company.name

    result = CompanyMembershipService().update_company(
        db=db_session,
        company_id=company_id,
        current_user_id=administrator_id,
        payload=CompanyUpdateRequest(
            sector_id=None,
            size_id=None,
        ),
    )

    assert result.name == original_name
    assert result.sector_id is None
    assert result.size_id is None

    db_session.expire_all()

    updated_company = db_session.get(Company, company_id)

    assert updated_company is not None
    assert updated_company.sector_id is None
    assert updated_company.size_id is None


@pytest.mark.parametrize(
    "scenario, expected_status",
    [
        ("company_not_found", 404),
        ("company_inactive", 404),
        ("membership_not_found", 403),
        ("membership_inactive", 403),
        ("user_inactive", 403),
    ],
)
def test_update_company_rejects_inactive_or_missing_access(
    db_session,
    scenario,
    expected_status,
):
    unique_id = uuid4().hex

    company = Company(
        name=f"Original Company {unique_id}",
        active=scenario != "company_inactive",
    )

    requester = User(
        email=f"admin-{unique_id}@example.com",
        password="test-password",
        active=scenario != "user_inactive",
    )

    db_session.add_all([company, requester])
    db_session.flush()

    if scenario != "membership_not_found":
        membership = CompanyMembership(
            company_id=company.id,
            user_id=requester.id,
            role=CompanyRole.COMPANY_ADMIN,
            status=(
                CompanyMembershipStatus.INACTIVE
                if scenario == "membership_inactive"
                else CompanyMembershipStatus.ACTIVE
            ),
        )
        db_session.add(membership)
        db_session.flush()

    company_id = company.id
    requester_id = requester.id
    original_name = company.name

    db_session.commit()

    requested_company_id = (
        -1 if scenario == "company_not_found"
        else company_id
    )

    with pytest.raises(HTTPException) as exc_info:
        CompanyMembershipService().update_company(
            db=db_session,
            company_id=requested_company_id,
            current_user_id=requester_id,
            payload=CompanyUpdateRequest(
                name="Cambio no autorizado",
            ),
        )

    assert exc_info.value.status_code == expected_status

    db_session.expire_all()

    unchanged_company = db_session.get(Company, company_id)

    assert unchanged_company is not None
    assert unchanged_company.name == original_name


@pytest.mark.parametrize("role", list(CompanyRole))
def test_update_member_role_preserves_membership_and_audits(db_session, role):
    company, actor, _, target = create_membership_role_scenario(
        db_session, target_role=CompanyRole.COLLABORATOR)
    original_id, original_joined = target.id, target.joined_at
    result = CompanyMembershipService().update_member_role(
        db_session, company.id, target.id, actor.id, role)
    assert result.id == original_id and result.joined_at == original_joined
    assert result.status == CompanyMembershipStatus.ACTIVE and result.role == role
    logs = db_session.query(AuditLog).filter_by(
        action="company_member.role_updated", resource_id=target.id).all()
    assert len(logs) == int(role != CompanyRole.COLLABORATOR)
    if logs:
        assert logs[0].context["previous_role"] == "COLLABORATOR"
        assert logs[0].context["new_role"] == role.value


@pytest.mark.parametrize("actor_role", [CompanyRole.COLLABORATOR, CompanyRole.ASG_MANAGER, CompanyRole.AUDITOR])
def test_update_member_role_requires_company_admin(db_session, actor_role):
    company, actor, _, target = create_membership_role_scenario(
        db_session, requester_role=actor_role)
    with pytest.raises(HTTPException) as exc:
        CompanyMembershipService().update_member_role(
            db_session, company.id, target.id, actor.id, CompanyRole.COMPANY_ADMIN)
    assert exc.value.status_code == 403


def test_update_member_role_rejects_self_cross_company_and_inactive(db_session):
    company, actor, own, target = create_membership_role_scenario(db_session)
    other_company, _, _, other = create_membership_role_scenario(db_session)
    svc = CompanyMembershipService()
    for membership_id, expected in [(own.id, 403), (other.id, 404)]:
        with pytest.raises(HTTPException) as exc:
            svc.update_member_role(db_session, company.id, membership_id, actor.id, CompanyRole.AUDITOR)
        assert exc.value.status_code == expected
    target.status = CompanyMembershipStatus.INACTIVE
    db_session.flush()
    with pytest.raises(HTTPException) as exc:
        svc.update_member_role(db_session, company.id, target.id, actor.id, CompanyRole.AUDITOR)
    assert exc.value.status_code == 409


def test_update_member_role_inactive_account_and_revoked_admin(db_session):
    company, actor, own, target = create_membership_role_scenario(db_session)
    user = db_session.get(User, target.user_id)
    user.active = False
    db_session.flush()
    with pytest.raises(HTTPException) as exc:
        CompanyMembershipService().update_member_role(db_session, company.id, target.id, actor.id, CompanyRole.COMPANY_ADMIN)
    assert exc.value.status_code == 409
    own.role = CompanyRole.COLLABORATOR
    db_session.flush()
    with pytest.raises(HTTPException) as exc:
        CompanyMembershipService().update_member_role(db_session, company.id, target.id, actor.id, CompanyRole.COMPANY_ADMIN)
    assert exc.value.status_code == 403

@pytest.mark.parametrize("first_role", [CompanyRole.AUDITOR, CompanyRole.COLLABORATOR])
def test_concurrent_admin_demotions_preserve_active_admin(independent_db_connections, first_role):
    """Prove real PostgreSQL blocking and refresh of stale actor authorization."""
    from concurrent.futures import ThreadPoolExecutor
    from time import monotonic, sleep
    from sqlalchemy import text
    from sqlalchemy.orm import Session

    first, second = independent_db_connections
    company_id = None
    user_ids = []
    with Session(bind=first, expire_on_commit=False) as db1, Session(bind=second, expire_on_commit=False) as db2:
        try:
            company, actor, own, target = create_membership_role_scenario(
                db1, target_role=CompanyRole.COMPANY_ADMIN)
            company_id, own_id, target_id = company.id, own.id, target.id
            user_ids = [actor.id, target.user_id]
            db1.commit()

            # Keep the second actor's old admin role in the identity map.
            stale_actor = db2.get(CompanyMembership, target_id)
            assert stale_actor.role == CompanyRole.COMPANY_ADMIN
            second_pid = db2.execute(text("SELECT pg_backend_pid()")).scalar_one()
            first_pid = db1.execute(text("SELECT pg_backend_pid()")).scalar_one()
            assert first_pid != second_pid
            db2.execute(text("SET LOCAL lock_timeout = '12s'"))
            db2.execute(text("SET LOCAL statement_timeout = '15s'"))
            db1.execute(text("SET LOCAL lock_timeout = '12s'"))
            CompanyMembershipService().update_member_role(
                db1, company_id, target_id, user_ids[0], first_role)

            def attempt_reverse_demotion():
                try:
                    CompanyMembershipService().update_member_role(
                        db2, company_id, own_id, user_ids[1], CompanyRole.AUDITOR)
                    db2.commit()
                    return 204
                except HTTPException as exc:
                    db2.rollback()
                    return exc.status_code
                finally:
                    db2.rollback()

            with ThreadPoolExecutor(max_workers=1) as executor:
                future = executor.submit(attempt_reverse_demotion)
                try:
                    deadline = monotonic() + 6
                    blocked = False
                    while monotonic() < deadline and not future.done():
                        blockers = db1.execute(text("SELECT pg_blocking_pids(:pid)"),
                                               {"pid": second_pid}).scalar_one()
                        if first_pid in blockers:
                            blocked = True
                            break
                        sleep(0.05)
                    assert blocked, "Second transaction did not wait for first transaction"
                    db1.commit()
                finally:
                    # Release the lock even if the blocking assertion fails.
                    db1.rollback()
                assert future.result(timeout=20) == 403

            db1.expire_all()
            rows = db1.query(CompanyMembership).filter_by(company_id=company_id).all()
            assert len(rows) == 2
            assert all(row.status == CompanyMembershipStatus.ACTIVE for row in rows)
            assert {row.id: row.role for row in rows} == {
                own_id: CompanyRole.COMPANY_ADMIN, target_id: first_role}
            assert db1.query(User).filter(User.id.in_(user_ids), User.active.is_(True)).count() == 2
            logs = db1.query(AuditLog).filter_by(
                company_id=company_id, action="company_member.role_updated").all()
            assert len(logs) == 1
            assert logs[0].resource_id == target_id
            assert logs[0].actor_id == user_ids[0]
            assert logs[0].context["previous_role"] == "COMPANY_ADMIN"
            assert logs[0].context["new_role"] == first_role.value
        finally:
            db2.rollback()
            db1.rollback()
            if company_id is not None:
                db1.query(AuditLog).filter_by(company_id=company_id).delete(synchronize_session=False)
                db1.query(CompanyMembership).filter_by(company_id=company_id).delete(synchronize_session=False)
                db1.query(Company).filter_by(id=company_id).delete(synchronize_session=False)
                db1.query(User).filter(User.id.in_(user_ids)).delete(synchronize_session=False)
                db1.commit()
