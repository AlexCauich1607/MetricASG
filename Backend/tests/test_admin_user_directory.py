from uuid import uuid4

import pytest
from app.core.roles import CompanyRole, UserRole
from app.main import app
from app.models.company_membership_model import CompanyMembership, CompanyMembershipStatus
from app.models.company_model import Company
from app.models.user_model import User
from app.services.token_service import get_current_user


@pytest.fixture
def directory_accounts(db_session):
    suffix = uuid4().hex
    def account(label, role=UserRole.USER, active=True):
        user = User(name=label, email=f"{label}-{suffix}@test.local",
                    password="test-hash", role=role, active=active)
        db_session.add(user)
        db_session.flush()
        return user

    admin = account("admin", UserRole.ADMIN)
    multi = account("multi")
    empty = account("empty", active=False)
    former = account("former")
    for i in range(4):
        company = Company(name=f"Directory {i} {suffix}", active=i != 3)
        db_session.add(company)
        db_session.flush()
        db_session.add(CompanyMembership(
            user_id=multi.id, company_id=company.id,
            role=CompanyRole.COMPANY_ADMIN if i == 0 else CompanyRole.COLLABORATOR,
            status=CompanyMembershipStatus.INACTIVE if i == 2 else CompanyMembershipStatus.ACTIVE,
        ))
        if i == 0:
            db_session.add(CompanyMembership(
                user_id=former.id, company_id=company.id,
                role=CompanyRole.AUDITOR, status=CompanyMembershipStatus.INACTIVE,
            ))
    db_session.flush()
    return admin, multi, empty, former


def test_directory_memberships_summary_and_safe_fields(client, directory_accounts):
    admin, multi, empty, former = directory_accounts
    app.dependency_overrides[get_current_user] = lambda: admin
    response = client.get("/api/admin/users/directory")
    assert response.status_code == 200, response.text
    body = response.json()
    rows = body["users"]
    by_id = {row["id"]: row for row in rows}
    assert len(by_id) == len(rows)
    assert by_id[multi.id]["company_count"] == 2
    links = by_id[multi.id]["memberships"]
    assert len(links) == 4
    assert {link["role"] for link in links} == {"COMPANY_ADMIN", "COLLABORATOR"}
    assert any(not link["company_active"] for link in links)
    assert any(link["status"] == "INACTIVE" for link in links)
    assert by_id[empty.id]["memberships"] == []
    assert by_id[empty.id]["active"] is False
    assert by_id[former.id]["company_count"] == 0
    assert by_id[admin.id]["role"] == "admin"
    assert all("password" not in row and "profile_photo" not in row for row in rows)
    assert body["summary"] == {
        "total": len(rows),
        "administrators": sum(row["role"] == "admin" for row in rows),
        "active": sum(row["active"] for row in rows),
        "without_company": sum(row["role"] == "user" and row["company_count"] == 0 for row in rows),
    }


@pytest.mark.parametrize("endpoint", ["/api/admin/users", "/api/admin/users/directory"])
def test_directory_requires_admin(client, directory_accounts, endpoint):
    _, multi, _, _ = directory_accounts
    assert client.get(endpoint).status_code == 401
    app.dependency_overrides[get_current_user] = lambda: multi
    assert client.get(endpoint).status_code == 403


def test_legacy_list_excludes_password(client, directory_accounts):
    admin, multi, _, _ = directory_accounts
    app.dependency_overrides[get_current_user] = lambda: admin
    response = client.get("/api/admin/users")
    assert response.status_code == 200, response.text
    body = response.json()
    assert set(body) == {"users", "admin"}
    assert any(row["id"] == multi.id for row in body["users"])
    assert any(row["id"] == admin.id for row in body["admin"])
    assert all("password" not in row for row in body["users"] + body["admin"])


def test_create_admin_response_excludes_password(client, directory_accounts):
    admin, _, _, _ = directory_accounts
    app.dependency_overrides[get_current_user] = lambda: admin
    response = client.post("/api/auth/create-admin", json={
        "name": "New", "lastname": "Admin",
        "email": f"new-admin-{uuid4().hex}@test.local",
        "password": "Password123!",
    })
    assert response.status_code == 200, response.text
    assert response.json()["role"] == "admin"
    assert "password" not in response.json()
