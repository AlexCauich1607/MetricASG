import json
from uuid import uuid4

import pytest

from app.core.roles import UserRole
from app.main import app
from app.models.ambit_model import Ambit
from app.models.ambit_component_model import AmbitComponent
from app.models.audit_log_model import AuditLog
from app.models.indicator_model import Indicator
from app.models.methodology_model import (
    Methodology,
    MethodologyStatus,
)
from app.models.user_model import User
from app.services.token_service import get_current_user


COMPONENTS = "/api/ambit-components/"
INDICATORS = "/api/indicators/"


@pytest.fixture
def catalog(client, db_session):
    db = db_session

    admin = User(
        name="Components Admin",
        email=f"admin-{uuid4().hex}@test.local",
        password="test-password",
        role=UserRole.ADMIN,
        active=True,
    )

    methodology = Methodology(
        name="Components methodology",
        version=uuid4().hex,
        status=MethodologyStatus.DRAFT,
        is_active=False,
    )

    other_methodology = Methodology(
        name="Other methodology",
        version=uuid4().hex,
        status=MethodologyStatus.DRAFT,
        is_active=False,
    )

    db.add_all([admin, methodology, other_methodology])
    db.flush()

    environmental = Ambit(
        name="Environmental",
        methodology_id=methodology.id,
    )

    social = Ambit(
        name="Social",
        methodology_id=methodology.id,
    )

    external = Ambit(
        name="External",
        methodology_id=other_methodology.id,
    )

    db.add_all([environmental, social, external])
    db.flush()

    app.dependency_overrides[get_current_user] = lambda: admin

    return {
        "client": client,
        "db": db,
        "admin": admin,
        "methodology": methodology,
        "environmental": environmental,
        "social": social,
        "external": external,
    }


def create_component(catalog, **changes):
    payload = {
        "ambit_id": catalog["environmental"].id,
        "name": "Water",
    }

    payload.update(changes)

    response = catalog["client"].post(
        COMPONENTS,
        json=payload,
    )

    assert response.status_code == 200, response.text

    return response.json()


def create_indicator(catalog, **changes):
    payload = {
        "ambit_id": catalog["environmental"].id,
        "question": "Water management question",
    }

    payload.update(changes)

    response = catalog["client"].post(
        INDICATORS,
        json=payload,
    )

    assert response.status_code == 200, response.text

    return response.json()


def test_component_crud_and_audit(catalog):
    client = catalog["client"]
    db = catalog["db"]

    component = create_component(
        catalog,
        name="  Water management  ",
    )

    assert component["name"] == "Water management"
    assert component["display_order"] == 0

    item_id = component["id"]
    url = COMPONENTS + str(item_id)

    response = client.get(url)

    assert response.status_code == 200
    assert response.json()["id"] == item_id

    response = client.put(
        url,
        json={
            "name": "Water efficiency",
            "description": "Updated description",
            "display_order": 4,
        },
    )

    assert response.status_code == 200, response.text
    assert response.json()["display_order"] == 4
    assert response.json()["name"] == "Water efficiency"

    response = client.delete(url)

    assert response.status_code == 200
    assert response.json() == {"success": True}
    assert client.get(url).status_code == 404

    events = (
        db.query(AuditLog)
        .filter(
            AuditLog.resource_type == "ambit_components",
            AuditLog.resource_id == item_id,
        )
        .all()
    )

    assert len(events) == 3

    assert {event.action for event in events} == {
        "methodology_catalog.created",
        "methodology_catalog.updated",
        "methodology_catalog.deleted",
    }

    for event in events:
        assert event.actor_id == catalog["admin"].id
        assert event.context["methodology_id"] == (
            catalog["methodology"].id
        )


def test_component_order_and_filter(catalog):
    water = create_component(
        catalog,
        name="Water",
        display_order=2,
    )

    energy = create_component(
        catalog,
        name="Energy",
        display_order=1,
    )

    waste = create_component(
        catalog,
        name="Waste",
        display_order=2,
    )

    create_component(
        catalog,
        name="Employment",
        ambit_id=catalog["social"].id,
    )

    response = catalog["client"].get(
        COMPONENTS,
        params={
            "filters": json.dumps({
                "ambit_id": catalog["environmental"].id,
            }),
        },
    )

    assert response.status_code == 200, response.text

    assert [
        item["id"] for item in response.json()
    ] == [
        energy["id"],
        water["id"],
        waste["id"],
    ]


@pytest.mark.parametrize(
    "changes",
    [
        {"name": ""},
        {"name": "   "},
        {"name": None},
        {"name": "x" * 151},
        {"name": 123},
        {"display_order": -1},
        {"display_order": None},
        {"display_order": 1.5},
        {"display_order": True},
        {"display_order": 2147483648},
        {"ambit_id": 0},
        {"ambit_id": "1"},
        {"ambit_id": 2147483648},
        {"description": 123},
        {"id": 999},
        {"unknown_field": True},
    ],
)
def test_invalid_component_payload(catalog, changes):
    payload = {
        "ambit_id": catalog["environmental"].id,
        "name": "Water",
    }

    payload.update(changes)

    response = catalog["client"].post(
        COMPONENTS,
        json=payload,
    )

    assert response.status_code == 422, response.text


@pytest.mark.parametrize(
    "changes",
    [
        {"title": "x" * 256},
        {"title": 123},
        {"component_id": -1},
        {"component_id": True},
        {"component_id": 2147483648},
        {"question": 123},
        {"id": 999},
    ],
)
def test_invalid_indicator_payload(catalog, changes):
    payload = {
        "ambit_id": catalog["environmental"].id,
        "question": "Question",
    }

    payload.update(changes)

    response = catalog["client"].post(
        INDICATORS,
        json=payload,
    )

    assert response.status_code == 422, response.text


def test_duplicate_component_rejected(catalog):
    create_component(catalog)

    response = catalog["client"].post(
        COMPONENTS,
        json={
            "ambit_id": catalog["environmental"].id,
            "name": "  Water  ",
        },
    )

    assert response.status_code == 409, response.text


def test_same_name_allowed_in_different_ambits(catalog):
    create_component(catalog)

    create_component(
        catalog,
        ambit_id=catalog["social"].id,
    )


def test_missing_resources(catalog):
    client = catalog["client"]

    response = client.post(
        COMPONENTS,
        json={
            "ambit_id": 2147483647,
            "name": "Missing ambit",
        },
    )

    assert response.status_code == 404

    response = client.post(
        INDICATORS,
        json={
            "ambit_id": catalog["environmental"].id,
            "component_id": 2147483647,
            "question": "Question",
        },
    )

    assert response.status_code == 404

    url = COMPONENTS + "2147483647"

    assert client.get(url).status_code == 404

    assert client.put(
        url, json={"name": "Missing"}
    ).status_code == 404

    assert client.delete(url).status_code == 404


@pytest.mark.parametrize("target", ["social", "external"])
def test_cross_ambit_association_rejected(catalog, target):
    component = create_component(
        catalog,
        ambit_id=catalog[target].id,
    )

    response = catalog["client"].post(
        INDICATORS,
        json={
            "ambit_id": catalog["environmental"].id,
            "component_id": component["id"],
            "question": "Invalid association",
        },
    )

    assert response.status_code == 409, response.text


@pytest.mark.parametrize("target", ["social", "external"])
def test_component_cannot_change_ambit(catalog, target):
    component = create_component(catalog)

    response = catalog["client"].put(
        COMPONENTS + str(component["id"]),
        json={"ambit_id": catalog[target].id},
    )

    assert response.status_code == 409, response.text


def test_indicator_optional_fields_and_partial_update(catalog):
    client = catalog["client"]

    component = create_component(catalog)

    legacy = create_indicator(catalog)

    assert legacy["title"] is None
    assert legacy["component_id"] is None

    indicator = create_indicator(
        catalog,
        title="  Water efficiency  ",
        component_id=component["id"],
    )

    assert indicator["title"] == "Water efficiency"

    url = INDICATORS + str(indicator["id"])

    response = client.put(
        url,
        json={"question": "Updated question"},
    )

    assert response.status_code == 200, response.text

    assert response.json()["component_id"] == component["id"]
    assert response.json()["title"] == "Water efficiency"

    response = client.put(
        url,
        json={"title": "   "},
    )

    assert response.status_code == 200
    assert response.json()["title"] is None
    assert response.json()["component_id"] == component["id"]


def test_indicator_move_requires_compatible_component(catalog):
    component = create_component(catalog)

    indicator = create_indicator(
        catalog,
        component_id=component["id"],
    )

    url = INDICATORS + str(indicator["id"])

    response = catalog["client"].put(
        url,
        json={"ambit_id": catalog["social"].id},
    )

    assert response.status_code == 409, response.text

    stored = catalog["client"].get(url).json()

    assert stored["ambit_id"] == catalog["environmental"].id
    assert stored["component_id"] == component["id"]


def test_used_component_deletion_and_unlink(catalog):
    client = catalog["client"]

    component = create_component(catalog)

    indicator = create_indicator(
        catalog,
        component_id=component["id"],
        title="Water efficiency",
    )

    component_url = COMPONENTS + str(component["id"])
    indicator_url = INDICATORS + str(indicator["id"])

    response = client.delete(component_url)

    assert response.status_code == 409, response.text

    response = client.get(indicator_url)

    assert response.json()["component_id"] == component["id"]

    response = client.put(
        indicator_url,
        json={"component_id": None},
    )

    assert response.status_code == 200, response.text
    assert response.json()["component_id"] is None

    assert client.delete(component_url).status_code == 200

    response = client.get(indicator_url)

    assert response.status_code == 200
    assert response.json()["title"] == "Water efficiency"


@pytest.mark.parametrize(
    "status",
    [
        MethodologyStatus.PUBLISHED,
        MethodologyStatus.ARCHIVED,
    ],
)
def test_protected_methodology(catalog, status):
    client = catalog["client"]
    db = catalog["db"]

    component = create_component(catalog)

    indicator = create_indicator(
        catalog,
        component_id=component["id"],
    )

    catalog["methodology"].status = status
    db.flush()

    component_url = COMPONENTS + str(component["id"])
    indicator_url = INDICATORS + str(indicator["id"])

    assert client.get(component_url).status_code == 200
    assert client.get(indicator_url).status_code == 200

    responses = [
        client.post(
            COMPONENTS,
            json={
                "ambit_id": catalog["environmental"].id,
                "name": "New component",
            },
        ),
        client.put(
            component_url,
            json={"name": "Modified"},
        ),
        client.delete(component_url),
        client.post(
            INDICATORS,
            json={
                "ambit_id": catalog["environmental"].id,
                "question": "New question",
            },
        ),
        client.put(
            indicator_url,
            json={"title": "Modified"},
        ),
        client.delete(indicator_url),
    ]

    for response in responses:
        assert response.status_code == 409, response.text

    db.expire_all()

    stored_component = db.get(
        AmbitComponent, component["id"]
    )

    stored_indicator = db.get(
        Indicator, indicator["id"]
    )

    assert stored_component.name == "Water"
    assert stored_indicator.title is None


def test_regular_user_cannot_modify_catalog(catalog):
    db = catalog["db"]
    client = catalog["client"]

    component = create_component(catalog)

    indicator = create_indicator(catalog)

    user = User(
        name="Regular user",
        email=f"user-{uuid4().hex}@test.local",
        password="test-password",
        role=UserRole.USER,
        active=True,
    )

    db.add(user)
    db.flush()

    app.dependency_overrides[get_current_user] = lambda: user

    component_url = COMPONENTS + str(component["id"])
    indicator_url = INDICATORS + str(indicator["id"])

    assert client.get(component_url).status_code == 200

    responses = [
        client.post(
            COMPONENTS,
            json={
                "ambit_id": catalog["environmental"].id,
                "name": "Unauthorized",
            },
        ),
        client.put(
            component_url,
            json={"name": "Unauthorized"},
        ),
        client.delete(component_url),
        client.put(
            indicator_url,
            json={"component_id": component["id"]},
        ),
    ]

    for response in responses:
        assert response.status_code == 403, response.text


def test_rejected_operation_does_not_record_success(catalog):
    db = catalog["db"]

    component = create_component(catalog)

    response = catalog["client"].put(
        COMPONENTS + str(component["id"]),
        json={"display_order": -1},
    )

    assert response.status_code == 422

    count = (
        db.query(AuditLog)
        .filter(
            AuditLog.resource_type == "ambit_components",
            AuditLog.resource_id == component["id"],
            AuditLog.action == "methodology_catalog.updated",
        )
        .count()
    )

    assert count == 0



def test_explicit_openapi_write_contracts():
    schema = app.openapi()

    definitions = schema["components"]["schemas"]

    expected = {
        ("POST", COMPONENTS): "AmbitComponentCreate",
        ("PUT", COMPONENTS + "{item_id}"): "AmbitComponentUpdate",
        ("POST", INDICATORS): "IndicatorCreate",
        ("PUT", INDICATORS + "{item_id}"): "IndicatorUpdate",
    }

    for (method, path), name in expected.items():
        assert name in definitions

        request = (
            schema["paths"][path][method.lower()]
            ["requestBody"]["content"]["application/json"]["schema"]
        )

        assert request["$ref"].endswith("/" + name)


def test_explicit_null_component_update(catalog):
    component = create_component(catalog)

    indicator = create_indicator(
        catalog,
        component_id=component["id"],
        title="Water efficiency",
    )

    response = catalog["client"].put(
        INDICATORS + str(indicator["id"]),
        json={"component_id": None},
    )

    assert response.status_code == 200, response.text
    assert response.json()["component_id"] is None
    assert response.json()["title"] == "Water efficiency"


def test_methodology_lock_prevents_concurrent_catalog_change(
    independent_db_connections,
):
    from sqlalchemy import text
    from sqlalchemy.exc import OperationalError
    from sqlalchemy.orm import Session
    from fastapi import HTTPException
    from app.services.methodology_catalog_service import (
        MethodologyCatalogService,
    )

    first, second = independent_db_connections

    for connection in (first, second):
        database = connection.execute(
            text("SELECT current_database()")
        ).scalar_one()

        assert database == "metricasg_test_db"
        connection.rollback()

    version = uuid4().hex

    methodology_id = first.execute(
        text("""
            INSERT INTO methodologies
                (name, version, status, is_active)
            VALUES
                (:name, :version, 'DRAFT', false)
            RETURNING id
        """),
        {
            "name": "Concurrent catalog lock test",
            "version": version,
        },
    ).scalar_one()

    first.commit()

    try:
        first.execute(
            text("""
                UPDATE methodologies
                SET status = 'PUBLISHED'
                WHERE id = :id
            """),
            {"id": methodology_id},
        )

        # The publication transaction holds the row lock.
        with Session(bind=second) as db:
            db.execute(
                text("SET LOCAL lock_timeout = '500ms'")
            )

            service = MethodologyCatalogService(
                AmbitComponent,
                db,
            )

            with pytest.raises(OperationalError) as exc:
                service._ensure_draft(methodology_id)

            code = (
                getattr(exc.value.orig, "pgcode", None)
                or getattr(exc.value.orig, "sqlstate", None)
            )

            assert code == "55P03"
            db.rollback()

        # Publish and release the lock.
        first.commit()

        with Session(bind=second) as db:
            service = MethodologyCatalogService(
                AmbitComponent,
                db,
            )

            with pytest.raises(HTTPException) as exc:
                service._ensure_draft(methodology_id)

            assert exc.value.status_code == 409
            db.rollback()

    finally:
        first.rollback()
        second.rollback()

        first.execute(
            text("""
                DELETE FROM methodologies
                WHERE id = :id AND version = :version
            """),
            {
                "id": methodology_id,
                "version": version,
            },
        )

        first.commit()
