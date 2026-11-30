import uuid

import pytest

from sqlalchemy.exc import IntegrityError

from app.models.ambit_model import Ambit
from app.models.ambit_component_model import AmbitComponent
from app.models.indicator_model import Indicator
from app.models.methodology_model import (
    Methodology,
    MethodologyStatus,
)


@pytest.fixture
def catalog(db_session):
    db = db_session

    methodology = Methodology(
        name="Component test",
        version=uuid.uuid4().hex,
        status=MethodologyStatus.DRAFT,
        is_active=False,
    )

    db.add(methodology)
    db.flush()

    environmental = Ambit(
        name="Environmental",
        methodology_id=methodology.id,
    )

    social = Ambit(
        name="Social",
        methodology_id=methodology.id,
    )

    db.add_all([environmental, social])
    db.flush()

    return db, environmental, social


def test_legacy_indicator_remains_compatible(catalog):
    db, environmental, _ = catalog

    indicator = Indicator(
        ambit_id=environmental.id,
        question="Legacy question",
    )

    db.add(indicator)
    db.flush()
    db.refresh(indicator)

    assert indicator.title is None
    assert indicator.component_id is None
    assert indicator.component is None


def test_component_relationship_and_order(catalog):
    db, environmental, _ = catalog

    water = AmbitComponent(
        ambit_id=environmental.id,
        name="Water",
        display_order=2,
    )

    energy = AmbitComponent(
        ambit_id=environmental.id,
        name="Energy",
        display_order=1,
    )

    db.add_all([water, energy])
    db.flush()

    indicator = Indicator(
        ambit_id=environmental.id,
        question="Water management question",
        title="Water management",
        component=water,
    )

    db.add(indicator)
    db.flush()
    db.refresh(indicator)

    assert indicator.component_id == water.id
    assert indicator.component.id == water.id

    db.expire(environmental, ["components"])

    assert [
        component.name
        for component in environmental.components
    ] == ["Energy", "Water"]

    assert indicator.id in [
        item.id for item in water.indicators
    ]


def test_cross_ambit_assignment_is_rejected(catalog):
    db, environmental, social = catalog

    component = AmbitComponent(
        ambit_id=social.id,
        name="Employment",
    )

    db.add(component)
    db.flush()

    with pytest.raises(IntegrityError):
        with db.begin_nested():
            db.add(
                Indicator(
                    ambit_id=environmental.id,
                    question="Invalid association",
                    component_id=component.id,
                )
            )
            db.flush()


def test_used_component_cannot_be_deleted(catalog):
    db, environmental, _ = catalog

    component = AmbitComponent(
        ambit_id=environmental.id,
        name="Water",
    )

    db.add(component)
    db.flush()

    indicator = Indicator(
        ambit_id=environmental.id,
        question="Water question",
        title="Water management",
        component=component,
    )

    db.add(indicator)
    db.flush()

    component_id = component.id
    indicator_id = indicator.id

    list(component.indicators)

    with pytest.raises(IntegrityError):
        with db.begin_nested():
            db.delete(component)
            db.flush()

    db.refresh(indicator)

    assert indicator.component_id == component_id

    indicator.component = None

    db.flush()
    db.refresh(indicator)

    assert indicator.component_id is None
    assert indicator.ambit_id == environmental.id
    assert indicator.title == "Water management"

    db.delete(component)
    db.flush()

    assert db.get(Indicator, indicator_id) is not None


@pytest.mark.parametrize(
    "name,display_order",
    [
        ("", 0),
        ("   ", 0),
        ("Invalid order", -1),
    ],
)
def test_invalid_component_is_rejected(
    catalog,
    name,
    display_order,
):
    db, environmental, _ = catalog

    with pytest.raises(IntegrityError):
        with db.begin_nested():
            db.add(
                AmbitComponent(
                    ambit_id=environmental.id,
                    name=name,
                    display_order=display_order,
                )
            )
            db.flush()


def test_duplicate_component_name_is_rejected(catalog):
    db, environmental, _ = catalog

    db.add(
        AmbitComponent(
            ambit_id=environmental.id,
            name="Water",
        )
    )

    db.flush()

    with pytest.raises(IntegrityError):
        with db.begin_nested():
            db.add(
                AmbitComponent(
                    ambit_id=environmental.id,
                    name="Water",
                )
            )
            db.flush()


def test_ambit_deletion_preserves_cascade(catalog):
    db, environmental, _ = catalog

    component = AmbitComponent(
        ambit_id=environmental.id,
        name="Water",
    )

    db.add(component)
    db.flush()

    indicator = Indicator(
        ambit_id=environmental.id,
        question="Water question",
        component=component,
    )

    db.add(indicator)
    db.flush()

    component_id = component.id
    indicator_id = indicator.id

    db.expire_all()

    db.delete(environmental)
    db.flush()
    db.expire_all()

    assert db.get(Indicator, indicator_id) is None
    assert db.get(AmbitComponent, component_id) is None
