from uuid import uuid4

from sqlalchemy import event

from app.core.roles import CompanyRole, UserRole
from app.main import app
from app.models.company_membership_model import (
    CompanyMembership,
    CompanyMembershipStatus,
)
from app.models.company_model import Company
from app.models.user_model import User
from app.services.token_service import get_current_user


def _seed_directory_dataset(db_session, count: int = 12):
    suffix = uuid4().hex
    admin = User(
        name="Root",
        lastname="Admin",
        email=f"root-{suffix}@test.local",
        password="secret",
        role=UserRole.ADMIN,
        active=True,
    )
    db_session.add(admin)
    db_session.flush()

    company = Company(name=f"DirCo-{suffix}", active=True)
    db_session.add(company)
    db_session.flush()

    created_users = []
    for idx in range(count):
        user = User(
            name=f"Usuario{idx:02d}",
            lastname="Prueba",
            email=f"user{idx:02d}-{suffix}@test.local",
            password="secret",
            role=UserRole.USER,
            active=idx % 2 == 0,
        )
        db_session.add(user)
        db_session.flush()
        created_users.append(user)

        if idx < 6:
            db_session.add(
                CompanyMembership(
                    user_id=user.id,
                    company_id=company.id,
                    role=CompanyRole.COLLABORATOR,
                    status=CompanyMembershipStatus.ACTIVE,
                )
            )
    db_session.flush()
    return admin, company, created_users, suffix


def test_admin_directory_pagination_search_filters_and_global_summary(
    client,
    db_session,
):
    admin, company, created_users, suffix = _seed_directory_dataset(db_session, 12)
    app.dependency_overrides[get_current_user] = lambda: admin

    # Page 1 with limit=5
    resp1 = client.get(
        "/api/admin/users/directory",
        params={"limit": 5, "offset": 0, "search": suffix},
    )
    assert resp1.status_code == 200, resp1.text
    body1 = resp1.json()
    assert len(body1["users"]) == 5
    assert body1["total"] == 13  # 12 users + 1 admin matching suffix
    assert body1["limit"] == 5
    assert body1["offset"] == 0
    # Deterministic order by id asc
    ids1 = [u["id"] for u in body1["users"]]
    assert ids1 == sorted(ids1)

    # Page 2 has no overlap with Page 1
    resp2 = client.get(
        "/api/admin/users/directory",
        params={"limit": 5, "offset": 5, "search": suffix},
    )
    assert resp2.status_code == 200, resp2.text
    body2 = resp2.json()
    ids2 = [u["id"] for u in body2["users"]]
    assert set(ids1).isdisjoint(ids2)
    # Global summary remains identical across pages/filters
    assert body2["summary"] == body1["summary"]

    # Combined filters: role=user, active=true, company_id=company.id
    resp_filtered = client.get(
        "/api/admin/users/directory",
        params={
            "limit": 10,
            "offset": 0,
            "role": "user",
            "active": "true",
            "company_id": company.id,
        },
    )
    assert resp_filtered.status_code == 200, resp_filtered.text
    filtered_body = resp_filtered.json()
    assert filtered_body["total"] == 3  # idx 0, 2, 4
    assert len(filtered_body["users"]) == 3
    assert filtered_body["summary"] == body1["summary"]
    assert all("password" not in u for u in filtered_body["users"])


def test_admin_directory_avoids_n_plus_one_queries(client, db_session):
    admin, _, _, suffix = _seed_directory_dataset(db_session, 15)
    app.dependency_overrides[get_current_user] = lambda: admin

    engine = db_session.get_bind()
    executed_sql: list[str] = []

    def _count_queries(_conn, _cursor, statement, _parameters, _context, _executemany):
        executed_sql.append(statement)

    event.listen(engine, "before_cursor_execute", _count_queries)
    try:
        resp_small = client.get(
            "/api/admin/users/directory",
            params={"limit": 2, "offset": 0, "search": suffix},
        )
        assert resp_small.status_code == 200
        count_small = len(executed_sql)

        executed_sql.clear()
        resp_large = client.get(
            "/api/admin/users/directory",
            params={"limit": 15, "offset": 0, "search": suffix},
        )
        assert resp_large.status_code == 200
        count_large = len(executed_sql)
    finally:
        event.remove(engine, "before_cursor_execute", _count_queries)

    # Constant query count regardless of page size (no per-user N+1 queries).
    assert count_small == count_large
    assert count_large <= 8
