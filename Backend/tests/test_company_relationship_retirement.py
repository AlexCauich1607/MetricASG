import pytest

from app.main import app


LEGACY_COMPANY_RELATIONSHIP_PREFIX = "/api/company-relationships"


def test_legacy_company_relationship_routes_not_registered_in_fastapi():
    registered_paths = [
        getattr(route, "path", "")
        for route in app.routes
    ]

    legacy_paths = [
        path
        for path in registered_paths
        if path.startswith(LEGACY_COMPANY_RELATIONSHIP_PREFIX)
    ]

    assert legacy_paths == []


def test_legacy_company_relationship_routes_absent_from_openapi(client):
    response = client.get("/openapi.json")

    assert response.status_code == 200
    openapi_paths = response.json()["paths"]

    legacy_openapi_paths = [
        path
        for path in openapi_paths
        if path.startswith(LEGACY_COMPANY_RELATIONSHIP_PREFIX)
    ]

    assert legacy_openapi_paths == []


@pytest.mark.parametrize(
    "method, endpoint",
    [
        ("GET", "/api/company-relationships/"),
        ("POST", "/api/company-relationships/"),
        ("POST", "/api/company-relationships/me"),
        ("GET", "/api/company-relationships/1"),
        ("PUT", "/api/company-relationships/1"),
        ("DELETE", "/api/company-relationships/1"),
    ],
)
def test_legacy_company_relationship_endpoints_return_404(
    client,
    method,
    endpoint,
):
    response = client.request(method, endpoint)

    assert response.status_code == 404


def test_current_company_and_membership_routes_remain_registered(client):
    registered_paths = {
        getattr(route, "path", "")
        for route in app.routes
    }

    expected_paths = {
        "/api/companies",
        "/api/companies/me/memberships",
        "/api/companies/{company_id}",
        "/api/companies/{company_id}/members",
        "/api/companies/{company_id}/members/{membership_id}",
        "/api/company-invitations",
        "/api/company-invitations/accept",
    }

    assert expected_paths.issubset(registered_paths)

    openapi_response = client.get("/openapi.json")
    assert openapi_response.status_code == 200
    openapi_paths = set(openapi_response.json()["paths"].keys())

    assert expected_paths.issubset(openapi_paths)
