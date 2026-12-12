"""Integration and unit tests for R-04.1: unequivocal bootstrap provenance."""

from unittest.mock import MagicMock, patch
from uuid import uuid4

from sqlalchemy import select

from app.core.roles import UserRole
from app.database import seed as seed_module
from app.database.seed import INITIAL_METHODOLOGY_NAME, seed_database
from app.models.ambit_model import Ambit
from app.models.maturity_level_model import MaturityLevel
from app.models.methodology_model import Methodology, MethodologyStatus
from app.models.user_model import User
from app.services.token_service import get_current_user, require_admin


def test_r04_1_legitimate_bootstrap_sets_provenance_and_is_idempotent(db_session):
    synthetic_version = f"r041-boot-{uuid4().hex}"

    with patch.object(seed_module, "INITIAL_METHODOLOGY_VERSION", synthetic_version):
        created = seed_database(db=db_session)
        assert created.version == synthetic_version
        assert created.name == INITIAL_METHODOLOGY_NAME
        assert created.status == MethodologyStatus.PUBLISHED
        assert created.is_bootstrap is True

        ambit_count_1 = (
            db_session.query(Ambit)
            .filter(Ambit.methodology_id == created.id)
            .count()
        )
        level_count_1 = (
            db_session.query(MaturityLevel)
            .filter(MaturityLevel.methodology_id == created.id)
            .count()
        )
        assert ambit_count_1 == 3
        assert level_count_1 == 3

        # Re-execution must be strictly idempotent
        repeated = seed_database(db=db_session)
        assert repeated.id == created.id
        assert repeated.is_bootstrap is True
        assert (
            db_session.query(Ambit)
            .filter(Ambit.methodology_id == created.id)
            .count()
            == 3
        )
        assert (
            db_session.query(MaturityLevel)
            .filter(MaturityLevel.methodology_id == created.id)
            .count()
            == 3
        )


def test_r04_1_manual_methodology_with_identical_attributes_is_not_populated(db_session):
    synthetic_version = f"r041-manual-{uuid4().hex}"

    # Temporarily clear any existing active methodology so manual record can be active=True
    prev_active = db_session.execute(
        select(Methodology).where(Methodology.is_active.is_(True))
    ).scalar_one_or_none()
    if prev_active is not None:
        prev_active.is_active = False
        db_session.flush()

    manual = Methodology(
        name=INITIAL_METHODOLOGY_NAME,
        version=synthetic_version,
        status=MethodologyStatus.PUBLISHED,
        is_active=True,
        is_bootstrap=False,
    )
    db_session.add(manual)
    db_session.flush()

    with patch.object(seed_module, "INITIAL_METHODOLOGY_VERSION", synthetic_version):
        result = seed_database(db=db_session)

    assert result.id == manual.id
    assert result.is_bootstrap is False
    assert (
        db_session.query(Ambit)
        .filter(Ambit.methodology_id == manual.id)
        .count()
        == 0
    )
    assert (
        db_session.query(MaturityLevel)
        .filter(MaturityLevel.methodology_id == manual.id)
        .count()
        == 0
    )


def test_r04_1_ordinary_endpoints_cannot_set_or_modify_is_bootstrap(client, db_session):
    admin = User(
        name="Admin",
        lastname="R041",
        email=f"admin-r041-{uuid4().hex}@example.com",
        password="synthetic-hashed-password",
        role=UserRole.ADMIN,
        active=True,
    )
    db_session.add(admin)
    db_session.flush()

    client.app.dependency_overrides[get_current_user] = lambda: admin
    client.app.dependency_overrides[require_admin] = lambda: admin

    try:
        version_attempt = f"r041-api-{uuid4().hex}"
        resp_create_spoof = client.post(
            "/api/methodologies/",
            json={
                "name": INITIAL_METHODOLOGY_NAME,
                "version": version_attempt,
                "is_bootstrap": True,
            },
        )
        assert resp_create_spoof.status_code == 422

        # Ordinary valid creation always sets is_bootstrap=False
        resp_create_ok = client.post(
            "/api/methodologies/",
            json={
                "name": "Manual Method",
                "version": version_attempt,
            },
        )
        assert resp_create_ok.status_code == 200
        created_id = resp_create_ok.json()["id"]
        created_obj = db_session.get(Methodology, created_id)
        assert created_obj is not None
        assert created_obj.is_bootstrap is False

        # Ordinary update cannot set is_bootstrap=True
        resp_update_spoof = client.put(
            f"/api/methodologies/{created_id}",
            json={"is_bootstrap": True},
        )
        assert resp_update_spoof.status_code == 422
        db_session.refresh(created_obj)
        assert created_obj.is_bootstrap is False
    finally:
        client.app.dependency_overrides.pop(get_current_user, None)
        client.app.dependency_overrides.pop(require_admin, None)


def test_r04_1_historical_archived_methodology_preserved_even_if_bootstrap(db_session):
    synthetic_version = f"r041-arch-{uuid4().hex}"
    archived = Methodology(
        name=INITIAL_METHODOLOGY_NAME,
        version=synthetic_version,
        status=MethodologyStatus.ARCHIVED,
        is_active=False,
        is_bootstrap=True,
    )
    db_session.add(archived)
    db_session.flush()

    with patch.object(seed_module, "INITIAL_METHODOLOGY_VERSION", synthetic_version):
        result = seed_database(db=db_session)

    assert result.id == archived.id
    assert result.status == MethodologyStatus.ARCHIVED
    assert result.is_active is False
    assert (
        db_session.query(Ambit)
        .filter(Ambit.methodology_id == archived.id)
        .count()
        == 0
    )


def test_r04_1_failure_during_bootstrap_rolls_back_transactional_provenance():
    owned_db = MagicMock()
    owned_db.query.return_value.filter.return_value.first.side_effect = [
        None,  # existing methodology
        None,  # active methodology
        RuntimeError("simulated flush/query failure"),
    ]

    with patch.object(seed_module, "SessionLocal", return_value=owned_db):
        try:
            seed_database()
            assert False, "Expected RuntimeError"
        except RuntimeError as exc:
            assert "simulated flush/query failure" in str(exc)

    owned_db.rollback.assert_called_once()
    owned_db.commit.assert_not_called()
    owned_db.close.assert_called_once()


def test_r04_1_real_postgres_rollback_leaves_no_partial_state(independent_db_connections):
    from tests.conftest import TestingSessionLocal

    first_conn, second_conn = independent_db_connections
    synthetic_version = f"r041-real-rb-{uuid4().hex}"

    # Clean up any leftover synthetic row just in case
    try:
        with TestingSessionLocal(bind=first_conn) as seed_db:
            with patch.object(seed_module, "INITIAL_METHODOLOGY_VERSION", synthetic_version):
                with patch(
                    "app.services.methodology_service.MethodologyService._validate_structural_readiness",
                    side_effect=RuntimeError("induced validation failure"),
                ):
                    try:
                        seed_database(db=seed_db)
                        assert False, "Expected RuntimeError"
                    except RuntimeError as exc:
                        assert "induced validation failure" in str(exc)

        # Verify from an independent connection that nothing was persisted
        row = second_conn.execute(
            select(Methodology.id).where(Methodology.version == synthetic_version)
        ).first()
        assert row is None
    finally:
        first_conn.rollback()
        second_conn.rollback()


def test_r04_1_real_1_0_0_bootstrap_from_scratch_when_absent(db_session):
    """Verify real INITIAL_METHODOLOGY_VERSION ('1.0.0') bootstrap without patching version."""
    existing = db_session.execute(
        select(Methodology).where(Methodology.version == "1.0.0")
    ).scalar_one_or_none()
    if existing is not None:
        # Remove dependent rows in savepoint to simulate a clean 1.0.0 absence
        ambit_ids = [
            row[0]
            for row in db_session.query(Ambit.id)
            .filter(Ambit.methodology_id == existing.id)
            .all()
        ]
        if ambit_ids:
            from app.models.indicator_model import Indicator
            db_session.query(Indicator).filter(Indicator.ambit_id.in_(ambit_ids)).delete(synchronize_session=False)
            db_session.query(Ambit).filter(Ambit.id.in_(ambit_ids)).delete(synchronize_session=False)
        db_session.query(MaturityLevel).filter(MaturityLevel.methodology_id == existing.id).delete(synchronize_session=False)
        db_session.delete(existing)
        db_session.flush()

    created = seed_database(db=db_session)
    assert created.version == "1.0.0"
    assert created.name == INITIAL_METHODOLOGY_NAME
    assert created.is_bootstrap is True
    assert created.status == MethodologyStatus.PUBLISHED


def test_obs10_partial_bootstrap_raises_explicit_error_without_overwriting():
    from app.database.database import SessionLocal

    synthetic_version = f"obs10-partial-{uuid4().hex}"
    partial_id = None
    previous_active_id = None

    try:
        with SessionLocal() as setup_db:
            prev_active = setup_db.execute(
                select(Methodology).where(Methodology.is_active.is_(True))
            ).scalar_one_or_none()
            if prev_active is not None:
                previous_active_id = prev_active.id
                prev_active.is_active = False
                setup_db.flush()

            partial = Methodology(
                name=INITIAL_METHODOLOGY_NAME,
                version=synthetic_version,
                status=MethodologyStatus.PUBLISHED,
                is_active=True,
                is_bootstrap=True,
            )
            setup_db.add(partial)
            setup_db.flush()
            partial_id = partial.id

            only_ambit = Ambit(
                name="Ambiental Custom",
                letter="A",
                color="#37AB48",
                methodology_id=partial.id,
            )
            setup_db.add(only_ambit)
            setup_db.commit()

        with SessionLocal() as seed_db:
            with patch.object(
                seed_module, "INITIAL_METHODOLOGY_VERSION", synthetic_version
            ):
                try:
                    seed_database(db=seed_db)
                    assert False, "Expected RuntimeError for partial bootstrap"
                except RuntimeError as exc:
                    assert "partial bootstrap" in str(exc).lower()

        with SessionLocal() as verify_db:
            assert (
                verify_db.query(Ambit)
                .filter(Ambit.methodology_id == partial_id)
                .count()
                == 1
            )
            assert (
                verify_db.query(MaturityLevel)
                .filter(MaturityLevel.methodology_id == partial_id)
                .count()
                == 0
            )
    finally:
        with SessionLocal() as cleanup_db:
            if partial_id is not None:
                cleanup_db.query(Ambit).filter(
                    Ambit.methodology_id == partial_id
                ).delete(synchronize_session=False)
                cleanup_db.query(Methodology).filter(
                    Methodology.id == partial_id
                ).delete(synchronize_session=False)
            if previous_active_id is not None:
                prev = cleanup_db.get(Methodology, previous_active_id)
                if prev is not None:
                    prev.is_active = True
            cleanup_db.commit()
