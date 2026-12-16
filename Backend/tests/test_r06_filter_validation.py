"""Tests for R-06 JSON filter validation in BaseController, UsersController, and BaseService."""

from unittest.mock import MagicMock, patch

from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.controllers.company_sector_controller import CompanySectorController
from app.controllers.user_controller import UsersController
from app.database.database import get_db
from app.models.company_sector_model import CompanySector
from app.models.user_model import User
from app.services.base_service import BaseService
from app.services.token_service import get_current_user, require_admin


def _build_test_client():
    app = FastAPI()
    sector_controller = CompanySectorController()
    users_controller = UsersController()
    app.include_router(sector_controller.router)
    app.include_router(users_controller.router)

    fake_admin = MagicMock(id=1, role="ADMIN", active=True)
    fake_db = MagicMock()

    app.dependency_overrides[get_current_user] = lambda: fake_admin
    app.dependency_overrides[require_admin] = lambda: fake_admin
    app.dependency_overrides[get_db] = lambda: fake_db

    return TestClient(app, raise_server_exceptions=False)


def test_r06_malformed_json_returns_422_on_base_and_users_controllers():
    client = _build_test_client()

    for path in ("/api/company-sectors/", "/api/users/"):
        resp = client.get(path, params={"filters": "{malformed"})
        assert resp.status_code == 422, f"{path} returned {resp.status_code}"


def test_r06_non_object_json_returns_422_on_base_and_users_controllers():
    client = _build_test_client()

    for payload in ("[1, 2]", '"text"', "123", "true", "null"):
        for path in ("/api/company-sectors/", "/api/users/"):
            resp = client.get(path, params={"filters": payload})
            assert resp.status_code == 422, (
                f"{path} with filters={payload!r} returned {resp.status_code}"
            )


def test_r06_invalid_field_value_types_return_422():
    client = _build_test_client()

    invalid_payloads = [
        '{"id": "not-an-int"}',
        '{"id": true}',
        '{"id": {"nested": 1}}',
        '{"id": [1, "bad"]}',
        '{"name": 123}',
        '{"name": ["ok", 456]}',
    ]
    for payload in invalid_payloads:
        resp = client.get("/api/company-sectors/", params={"filters": payload})
        assert resp.status_code == 422, (
            f"filters={payload!r} returned {resp.status_code}"
        )

    user_invalid = [
        '{"active": "not-a-bool"}',
        '{"id": "abc"}',
        '{"email": 999}',
    ]
    for payload in user_invalid:
        resp = client.get("/api/users/", params={"filters": payload})
        assert resp.status_code == 422, (
            f"/api/users/ filters={payload!r} returned {resp.status_code}"
        )


def test_r06_valid_filters_and_absent_filters_are_preserved():
    client = _build_test_client()

    with patch.object(BaseService, "read_all", return_value=[]) as mock_read_all:
        resp_absent = client.get("/api/company-sectors/")
        assert resp_absent.status_code == 200
        mock_read_all.assert_called_with(
            filters={}, order_by=None, order_dir="asc", limit=100, offset=0
        )

        resp_empty = client.get("/api/company-sectors/", params={"filters": ""})
        assert resp_empty.status_code == 200
        mock_read_all.assert_called_with(
            filters={}, order_by=None, order_dir="asc", limit=100, offset=0
        )

        resp_valid = client.get(
            "/api/company-sectors/",
            params={"filters": '{"name": "Agro", "id": [1, 2]}'},
        )
        assert resp_valid.status_code == 200
        mock_read_all.assert_called_with(
            filters={"name": "Agro", "id": [1, 2]},
            order_by=None,
            order_dir="asc",
            limit=100,
            offset=0,
        )

        resp_user_valid = client.get(
            "/api/users/",
            params={"filters": '{"active": true, "name": "Ana"}'},
        )
        assert resp_user_valid.status_code == 200
        mock_read_all.assert_called_with(
            filters={"active": True, "name": "Ana"},
            order_by=None,
            order_dir="asc",
            limit=100,
            offset=0,
        )


def test_r06_unrelated_internal_exception_is_not_converted_to_4xx():
    client = _build_test_client()

    with patch.object(
        BaseService, "read_all", side_effect=RuntimeError("unexpected db failure")
    ):
        resp = client.get(
            "/api/company-sectors/",
            params={"filters": '{"name": "Agro"}'},
        )
        assert resp.status_code == 500


def test_r06_base_service_ignores_non_column_attributes_in_filters_and_order_by():
    mock_db = MagicMock()
    mock_query = mock_db.query.return_value
    mock_query.filter.return_value = mock_query
    mock_query.order_by.return_value = mock_query
    mock_query.offset.return_value = mock_query
    mock_query.limit.return_value = mock_query
    mock_query.all.return_value = []

    service = BaseService(CompanySector, mock_db)
    result = service.read_all(
        filters={"metadata": "evil", "nonexistent": "x", "name": "Agro"},
        order_by="metadata",
    )

    assert result == []
    # Only the real column 'name' should trigger query.filter(...), not 'metadata'
    mock_query.filter.assert_called_once()
    # Non-column 'metadata' is ignored; only deterministic PK tie-breaker order is applied.
    mock_query.order_by.assert_called_once()
    order_arg = mock_query.order_by.call_args.args[0]
    assert getattr(order_arg.element, "key", None) == "id"
    mock_query.offset.assert_called_once_with(0)
    mock_query.limit.assert_called_once_with(100)
    mock_query.all.assert_called_once()

def test_r06_residual_nan_infinity_out_of_range_enum_and_datetime_return_422():
    from app.controllers.evaluation_controller import EvaluationsController
    from app.models.evaluation_model import EvaluationStatus

    app = FastAPI()
    app.include_router(EvaluationsController().router)
    app.include_router(CompanySectorController().router)
    app.include_router(UsersController().router)

    fake_admin = MagicMock(id=1, role="ADMIN", active=True)
    fake_db = MagicMock()
    app.dependency_overrides[get_current_user] = lambda: fake_admin
    app.dependency_overrides[require_admin] = lambda: fake_admin
    app.dependency_overrides[get_db] = lambda: fake_db

    client = TestClient(app, raise_server_exceptions=False)

    # Non-standard JSON constants must be rejected with 422
    for payload in ('{"id": NaN}', '{"id": Infinity}', '{"id": -Infinity}'):
        resp = client.get("/api/company-sectors/", params={"filters": payload})
        assert resp.status_code == 422, f"payload={payload} returned {resp.status_code}"

    # Out-of-range PostgreSQL int32 must be rejected with 422
    for bad_int in ('{"id": 99999999999999999999}', '{"id": -2147483649}'):
        resp = client.get("/api/company-sectors/", params={"filters": bad_int})
        assert resp.status_code == 422, f"payload={bad_int} returned {resp.status_code}"

    # Invalid enum value on Evaluation.status must be rejected with 422
    resp_enum = client.get(
        "/api/evaluations/",
        params={"filters": '{"status": "NOT_A_STATUS"}'},
    )
    assert resp_enum.status_code == 422

    # Invalid datetime string on User.joined must be rejected with 422
    resp_dt = client.get(
        "/api/users/",
        params={"filters": '{"joined": "not-a-date"}'},
    )
    assert resp_dt.status_code == 422

    # Valid enum and valid ISO datetime must pass validation
    with patch.object(BaseService, "read_all", return_value=[]):
        resp_ok_enum = client.get(
            "/api/evaluations/",
            params={"filters": f'{{"status": "{EvaluationStatus.COMPLETED.value}"}}'},
        )
        assert resp_ok_enum.status_code == 200

        resp_ok_dt = client.get(
            "/api/users/",
            params={"filters": '{"joined": "2026-12-11T10:00:00Z"}'},
        )
        assert resp_ok_dt.status_code == 200
