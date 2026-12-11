"""PostgreSQL integration tests for HU-070 (T01, T02, T03).

Requires an explicitly provisioned and authorized isolated PostgreSQL test
database validated by ``tests.postgres_test_guard`` via ``tests.conftest``.
"""

from unittest.mock import patch
from uuid import uuid4

import pytest
from sqlalchemy import select, text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import sessionmaker

from app.core.roles import UserRole
from app.database.seed import INITIAL_METHODOLOGY_VERSION, seed_database
from app.main import app
from app.models.ambit_model import Ambit
from app.models.audit_log_model import AuditLog
from app.models.company_model import Company
from app.models.evaluation_ambit_score_model import EvaluationAmbitScore
from app.models.evaluation_model import Evaluation, EvaluationStatus
from app.models.indicator_answer_model import IndicatorAnswer
from app.models.indicator_model import Indicator
from app.models.maturity_level_model import MaturityLevel
from app.models.methodology_model import Methodology, MethodologyStatus
from app.models.user_model import User
from app.services.audit_service import REDACTED_VALUE, AuditService
from app.services.methodology_service import MethodologyService
from app.services.token_service import get_current_user
from fastapi import HTTPException
from tests.conftest import engine
from tests.postgres_test_guard import verify_engine_identity

SessionLocal = sessionmaker(
    bind=engine,
    autoflush=False,
    autocommit=False,
    expire_on_commit=False,
)


def _create_synthetic_actor(db, unique_id: str) -> User:
    actor = User(
        name="HU070 Actor",
        lastname="Synthetic",
        email=f"hu070-actor-{unique_id}@test.local",
        password="synthetic-password-hash",
        role=UserRole.ADMIN,
        active=True,
    )
    db.add(actor)
    db.flush()
    return actor


def _cleanup_entities(
    *,
    audit_ids: list[int] | None = None,
    evaluation_ids: list[int] | None = None,
    methodology_ids: list[int] | None = None,
    company_ids: list[int] | None = None,
    user_ids: list[int] | None = None,
    restore_active_methodology_id: int | None = None,
) -> None:
    with SessionLocal() as cleanup_db:
        if audit_ids:
            cleanup_db.query(AuditLog).filter(
                AuditLog.id.in_(audit_ids)
            ).delete(synchronize_session=False)
        if methodology_ids:
            cleanup_db.query(AuditLog).filter(
                AuditLog.resource_type == "methodology",
                AuditLog.resource_id.in_(methodology_ids),
            ).delete(synchronize_session=False)
        if evaluation_ids:
            cleanup_db.query(EvaluationAmbitScore).filter(
                EvaluationAmbitScore.evaluation_id.in_(evaluation_ids)
            ).delete(synchronize_session=False)
            cleanup_db.query(Evaluation).filter(
                Evaluation.id.in_(evaluation_ids)
            ).delete(synchronize_session=False)
        if methodology_ids:
            cleanup_db.query(MaturityLevel).filter(
                MaturityLevel.methodology_id.in_(methodology_ids)
            ).delete(synchronize_session=False)
            cleanup_db.query(Ambit).filter(
                Ambit.methodology_id.in_(methodology_ids)
            ).delete(synchronize_session=False)
            cleanup_db.query(Methodology).filter(
                Methodology.id.in_(methodology_ids)
            ).delete(synchronize_session=False)
        if company_ids:
            cleanup_db.query(Company).filter(
                Company.id.in_(company_ids)
            ).delete(synchronize_session=False)
        if user_ids:
            cleanup_db.query(User).filter(
                User.id.in_(user_ids)
            ).delete(synchronize_session=False)
        if restore_active_methodology_id is not None:
            prev = cleanup_db.get(Methodology, restore_active_methodology_id)
            if prev is not None:
                prev.is_active = True
        cleanup_db.commit()


def _snapshot_methodology_state(db, methodology_id: int) -> dict:
    methodology = db.execute(
        select(Methodology).where(Methodology.id == methodology_id)
    ).scalar_one()
    ambits = (
        db.execute(
            select(Ambit)
            .where(Ambit.methodology_id == methodology_id)
            .order_by(Ambit.id.asc())
        )
        .scalars()
        .all()
    )
    levels = (
        db.execute(
            select(MaturityLevel)
            .where(MaturityLevel.methodology_id == methodology_id)
            .order_by(MaturityLevel.id.asc())
        )
        .scalars()
        .all()
    )
    evaluations = (
        db.execute(
            select(Evaluation)
            .where(Evaluation.methodology_id == methodology_id)
            .order_by(Evaluation.id.asc())
        )
        .scalars()
        .all()
    )
    eval_ids = [e.id for e in evaluations]
    ambit_scores = (
        db.execute(
            select(EvaluationAmbitScore)
            .where(EvaluationAmbitScore.evaluation_id.in_(eval_ids))
            .order_by(EvaluationAmbitScore.id.asc())
        )
        .scalars()
        .all()
        if eval_ids
        else []
    )
    return {
        "methodology": (
            methodology.id,
            methodology.name,
            methodology.version,
            methodology.status.value,
            methodology.is_active,
        ),
        "ambits": tuple(
            (a.id, a.name, a.letter, a.color, a.is_removable, a.methodology_id)
            for a in ambits
        ),
        "maturity_levels": tuple(
            (
                ml.id,
                ml.name,
                ml.value,
                ml.min_score,
                ml.max_score,
                ml.color,
                ml.is_removable,
                ml.methodology_id,
            )
            for ml in levels
        ),
        "evaluations": tuple(
            (
                e.id,
                e.user_id,
                e.company_id,
                e.methodology_id,
                e.global_maturity_level_id,
                e.global_score,
                e.status.value,
            )
            for e in evaluations
        ),
        "ambit_scores": tuple(
            (
                s.id,
                s.evaluation_id,
                s.ambit_id,
                s.maturity_level_id,
                s.score,
            )
            for s in ambit_scores
        ),
    }


def test_seed_is_idempotent_across_draft_published_and_archived(db_session):
    verify_engine_identity(engine)

    unique_id = uuid4().hex
    synthetic_version = f"seed-test-{unique_id}"

    with patch("app.database.seed.INITIAL_METHODOLOGY_VERSION", synthetic_version):
        # 1. Inexistent methodology -> creates PUBLISHED, 3 ambits, 3 maturity levels
        seed_database(db=db_session)
        existing_initial = db_session.execute(
            select(Methodology).where(
                Methodology.version == synthetic_version
            )
        ).scalar_one()

        initial_id = existing_initial.id
        snap_after_first = _snapshot_methodology_state(db_session, initial_id)
        assert len(snap_after_first["ambits"]) == 3
        assert len(snap_after_first["maturity_levels"]) == 3

        # 2. Customize min_score + add historical Evaluation & EvaluationAmbitScore
        target_level_id = snap_after_first["maturity_levels"][0][0]
        target_level = db_session.get(MaturityLevel, target_level_id)
        custom_min = target_level.min_score + 0.25
        target_level.min_score = custom_min
        db_session.flush()

        user = _create_synthetic_actor(db_session, f"seed-{unique_id}")
        company = Company(name=f"Seed Co {unique_id}", active=True)
        db_session.add(company)
        db_session.flush()

        evaluation = Evaluation(
            user_id=user.id,
            company_id=company.id,
            methodology_id=initial_id,
            global_maturity_level_id=target_level_id,
            global_score=7.25,
            status=EvaluationStatus.COMPLETED,
        )
        db_session.add(evaluation)
        db_session.flush()

        ambit_score = EvaluationAmbitScore(
            evaluation_id=evaluation.id,
            ambit_id=snap_after_first["ambits"][0][0],
            maturity_level_id=target_level_id,
            score=7.25,
        )
        db_session.add(ambit_score)
        db_session.flush()

        snap_published_before = _snapshot_methodology_state(db_session, initial_id)

        # 3. Repeated execution on PUBLISHED must match immutable snapshot exactly
        seed_database(db=db_session)
        db_session.expire_all()
        snap_published_after = _snapshot_methodology_state(db_session, initial_id)
        assert snap_published_after == snap_published_before

        # 4. Repeated execution on ARCHIVED must preserve ARCHIVED status & values
        existing_initial.is_active = False
        existing_initial.status = MethodologyStatus.ARCHIVED
        db_session.flush()
        snap_archived_before = _snapshot_methodology_state(db_session, initial_id)

        seed_database(db=db_session)
        db_session.expire_all()
        snap_archived_after = _snapshot_methodology_state(db_session, initial_id)
        assert snap_archived_after == snap_archived_before
        assert snap_archived_after["methodology"][3] == "ARCHIVED"
        assert snap_archived_after["methodology"][4] is False

        # 5. Repeated execution on DRAFT performs legitimate draft score update
        existing_initial.status = MethodologyStatus.DRAFT
        db_session.flush()

        seed_database(db=db_session)
        db_session.expire_all()
        snap_draft_after = _snapshot_methodology_state(db_session, initial_id)
        assert snap_draft_after["maturity_levels"][0][3] == 6
        assert len(snap_draft_after["maturity_levels"]) == 3


def _populate_valid_methodology_structure(db, methodology_id: int) -> tuple[Ambit, MaturityLevel, Indicator]:
    ambit = Ambit(
        name="Ambiental",
        letter="A",
        color="#37AB48",
        methodology_id=methodology_id,
    )
    maturity = MaturityLevel(
        name="Básico",
        value=6,
        min_score=6,
        max_score=10,
        color="#a6074c",
        methodology_id=methodology_id,
    )
    db.add_all([ambit, maturity])
    db.flush()

    indicator = Indicator(
        ambit_id=ambit.id,
        question="R-05 test indicator question",
    )
    db.add(indicator)
    db.flush()
    return ambit, maturity, indicator


def test_seed_completes_post_migration_bootstrap_and_preserves_committed_state():
    verify_engine_identity(engine)

    unique_id = uuid4().hex
    synthetic_version = f"seed-boot-{unique_id}"
    methodology_ids: list[int] = []
    previous_active_id: int | None = None

    try:
        # 1. Simulate post-migration ab81f5a292c8 state: PUBLISHED 1.0.0 with is_active=True
        with SessionLocal() as migration_db:
            prev_active = migration_db.execute(
                select(Methodology).where(Methodology.is_active.is_(True))
            ).scalar_one_or_none()
            if prev_active is not None:
                previous_active_id = prev_active.id
                prev_active.is_active = False
                migration_db.flush()

            shell = Methodology(
                name="Metodología ASG",
                version=synthetic_version,
                status=MethodologyStatus.PUBLISHED,
                is_active=True,
            )
            migration_db.add(shell)
            migration_db.commit()
            methodology_ids.append(shell.id)

        # 2. Execute seed_database in a separate committed session -> completes bootstrap
        with patch("app.database.seed.INITIAL_METHODOLOGY_VERSION", synthetic_version):
            with SessionLocal() as seed_db:
                seed_database(db=seed_db)

        # 3. Capture immutable snapshot from an independent session
        with SessionLocal() as verify_db_1:
            snap_before = _snapshot_methodology_state(verify_db_1, methodology_ids[0])
            assert snap_before["methodology"][3] == "PUBLISHED"
            assert snap_before["methodology"][4] is True
            assert len(snap_before["ambits"]) == 3
            assert len(snap_before["maturity_levels"]) == 3

            # Bootstrap alone creates ambits + maturity levels (partial catalog);
            # structural readiness still requires indicators before activation.
            with pytest.raises(HTTPException) as exc_info:
                MethodologyService(verify_db_1)._validate_structural_readiness(
                    verify_db_1.get(Methodology, methodology_ids[0])
                )
            assert exc_info.value.status_code == 409

        # 4. Repeat seed_database in another committed session -> must be strict no-op
        with patch("app.database.seed.INITIAL_METHODOLOGY_VERSION", synthetic_version):
            with SessionLocal() as repeat_db:
                seed_database(db=repeat_db)

        # 5. Verify immutable snapshot from independent session matches exactly
        with SessionLocal() as verify_db_2:
            snap_after = _snapshot_methodology_state(verify_db_2, methodology_ids[0])
            assert snap_after == snap_before

    finally:
        _cleanup_entities(
            methodology_ids=methodology_ids,
            restore_active_methodology_id=previous_active_id,
        )


def test_seed_does_not_modify_historical_empty_published_methodologies(db_session):
    verify_engine_identity(engine)

    unique_id = uuid4().hex
    inactive_version = f"hist-inactive-{unique_id}"
    renamed_version = f"hist-renamed-{unique_id}"

    # Case A: Historical PUBLISHED empty methodology with is_active=False
    inactive_hist = Methodology(
        name="Metodología ASG",
        version=inactive_version,
        status=MethodologyStatus.PUBLISHED,
        is_active=False,
    )
    # Case B: Historical PUBLISHED empty methodology with different name
    renamed_hist = Methodology(
        name="Custom Historical Methodology",
        version=renamed_version,
        status=MethodologyStatus.PUBLISHED,
        is_active=False,
    )
    db_session.add_all([inactive_hist, renamed_hist])
    db_session.flush()

    with patch("app.database.seed.INITIAL_METHODOLOGY_VERSION", inactive_version):
        seed_database(db=db_session)

    with patch("app.database.seed.INITIAL_METHODOLOGY_VERSION", renamed_version):
        seed_database(db=db_session)

    db_session.expire_all()
    snap_inactive = _snapshot_methodology_state(db_session, inactive_hist.id)
    snap_renamed = _snapshot_methodology_state(db_session, renamed_hist.id)
    assert snap_inactive["ambits"] == ()
    assert snap_inactive["maturity_levels"] == ()
    assert snap_renamed["ambits"] == ()
    assert snap_renamed["maturity_levels"] == ()


def test_audit_persistence_sanitizes_and_preserves_metadata_in_postgres():
    verify_engine_identity(engine)

    unique_id = uuid4().hex
    user_ids: list[int] = []
    audit_ids: list[int] = []

    try:
        with SessionLocal() as db:
            actor = _create_synthetic_actor(db, f"audit-{unique_id}")
            user_ids.append(actor.id)

            audit_log = AuditService.record(
                db=db,
                action="hu070.audit_persistence_check",
                resource_type="methodology",
                resource_id=987654,
                actor_id=actor.id,
                company_id=None,
                context={
                    "version": "hu070-test",
                    "token_type": "bearer",
                    "password": "synthetic-secret-password",
                    "nested": {
                        "refresh_token": "synthetic-rt-999",
                        "headers": {
                            "Authorization": "Bearer synthetic-jwt-secret-123",
                        },
                        "note": "Embedded eyJhbGciOiJIUzI1NiJ9.eyJpZCI6MX0.sig12345",
                    },
                },
            )
            db.flush()
            audit_ids.append(audit_log.id)
            db.commit()

        with SessionLocal() as verify_db:
            persisted = verify_db.get(AuditLog, audit_ids[0])
            assert persisted is not None
            assert persisted.actor_id == user_ids[0]
            assert persisted.action == "hu070.audit_persistence_check"
            assert persisted.resource_type == "methodology"
            assert persisted.resource_id == 987654
            assert persisted.created_at is not None
            assert persisted.context["version"] == "hu070-test"
            assert persisted.context["token_type"] == "bearer"
            assert persisted.context["password"] == REDACTED_VALUE
            assert persisted.context["nested"]["refresh_token"] == REDACTED_VALUE
            assert (
                persisted.context["nested"]["headers"]["Authorization"]
                == REDACTED_VALUE
            )
            assert (
                persisted.context["nested"]["note"]
                == f"Embedded {REDACTED_VALUE}"
            )
    finally:
        _cleanup_entities(audit_ids=audit_ids, user_ids=user_ids)


def test_methodology_transactions_commit_and_rollback_with_session_recovery():
    verify_engine_identity(engine)

    unique_id = uuid4().hex
    user_ids: list[int] = []
    methodology_ids: list[int] = []
    previous_active_id: int | None = None

    try:
        # 1. Setup synthetic actor and two methodologies in committed session
        with SessionLocal() as setup_db:
            prev_active = setup_db.execute(
                select(Methodology).where(Methodology.is_active.is_(True))
            ).scalar_one_or_none()
            if prev_active is not None:
                previous_active_id = prev_active.id

            actor = _create_synthetic_actor(setup_db, f"tx-{unique_id}")
            user_ids.append(actor.id)
            setup_db.commit()

            service = MethodologyService(setup_db)
            first = service.create(
                {"name": f"HU070 First {unique_id}", "version": f"hu070-1-{unique_id}"},
                actor_id=actor.id,
            )
            methodology_ids.append(first.id)
            _populate_valid_methodology_structure(setup_db, first.id)
            setup_db.commit()

            second = service.create(
                {"name": f"HU070 Second {unique_id}", "version": f"hu070-2-{unique_id}"},
                actor_id=actor.id,
            )
            methodology_ids.append(second.id)
            _populate_valid_methodology_structure(setup_db, second.id)
            setup_db.commit()

            service.publish(first.id, actor_id=actor.id)
            service.publish(second.id, actor_id=actor.id)
            service.activate(first.id, actor_id=actor.id)

        # 2. Verify committed persistence from independent session
        with SessionLocal() as verify_db:
            stored_first = verify_db.get(Methodology, methodology_ids[0])
            stored_second = verify_db.get(Methodology, methodology_ids[1])
            assert stored_first.status == MethodologyStatus.PUBLISHED
            assert stored_first.is_active is True
            assert stored_second.status == MethodologyStatus.PUBLISHED
            assert stored_second.is_active is False

        # 3. Pre-commit audit failure after bulk deactivation flush + session recovery
        with SessionLocal() as failing_db:
            with patch(
                "app.services.methodology_service.AuditService.record",
                side_effect=RuntimeError("controlled audit failure"),
            ):
                with pytest.raises(RuntimeError, match="controlled audit failure"):
                    MethodologyService(failing_db).activate(
                        methodology_ids[1],
                        actor_id=user_ids[0],
                    )

            # Session must be recovered and usable before closing
            assert failing_db.execute(text("SELECT 1")).scalar_one() == 1
            recovered_first = failing_db.get(Methodology, methodology_ids[0])
            assert recovered_first.is_active is True

        # 4. Real PostgreSQL IntegrityError during MethodologyService.commit() + session recovery
        with SessionLocal() as conflict_db:
            service = MethodologyService(conflict_db)
            duplicate_version = f"hu070-1-{unique_id}"

            draft = service.create(
                {"name": f"HU070 Conflict {unique_id}", "version": f"hu070-tmp-{unique_id}"},
                actor_id=user_ids[0],
            )
            methodology_ids.append(draft.id)

            original_commit = conflict_db.commit

            def _commit_after_concurrent_conflict():
                # Simulate concurrent session committing the conflicting version
                # after MethodologyService's pre-check already passed.
                with SessionLocal() as racer_db:
                    racer_row = racer_db.get(Methodology, methodology_ids[0])
                    assert racer_row.version == duplicate_version
                return original_commit()

            # Bypass only the pre-check duplicate query for this call so PostgreSQL
            # enforces uq/unique constraint during MethodologyService.update's commit()
            with patch.object(
                service,
                "get_or_error",
                return_value=draft,
            ):
                with patch.object(
                    conflict_db,
                    "query",
                ) as mock_query:
                    mock_query.return_value.filter.return_value.first.return_value = None
                    with patch.object(
                        conflict_db,
                        "commit",
                        side_effect=_commit_after_concurrent_conflict,
                    ):
                        with pytest.raises(IntegrityError):
                            service.update(
                                draft.id,
                                {"version": duplicate_version},
                                actor_id=user_ids[0],
                            )

            # MethodologyService rolled back; session remains healthy
            assert conflict_db.execute(text("SELECT 1")).scalar_one() == 1
            assert conflict_db.get(Methodology, draft.id).version == f"hu070-tmp-{unique_id}"

        # 5. Independent session before/after check: no partial commit or orphan audit
        with SessionLocal() as after_db:
            assert after_db.get(Methodology, methodology_ids[0]).is_active is True
            assert after_db.get(Methodology, methodology_ids[1]).is_active is False
            failed_audit = after_db.execute(
                select(AuditLog).where(
                    AuditLog.action == "methodology.activated",
                    AuditLog.resource_type == "methodology",
                    AuditLog.resource_id == methodology_ids[1],
                )
            ).scalars().all()
            assert failed_audit == []

    finally:
        _cleanup_entities(
            methodology_ids=methodology_ids,
            user_ids=user_ids,
            restore_active_methodology_id=previous_active_id,
        )


def test_seed_rolls_back_partial_writes_on_failure_and_recovers_session():
    verify_engine_identity(engine)

    unique_id = uuid4().hex
    synthetic_version = f"seed-rb-{unique_id}"

    with SessionLocal() as db:
        with patch("app.database.seed.INITIAL_METHODOLOGY_VERSION", synthetic_version):
            with patch.object(
                db,
                "commit",
                side_effect=RuntimeError("controlled seed commit failure"),
            ):
                with pytest.raises(RuntimeError, match="controlled seed commit failure"):
                    seed_database(db=db)

        # Immediately after exception, before closing session or starting another query:
        # verify rollback cleared pending session state and partial methodology.
        assert db.in_transaction() is False
        assert not db.new
        assert not db.dirty
        assert not db.deleted
        assert (
            db.execute(
                select(Methodology).where(Methodology.version == synthetic_version)
            ).scalar_one_or_none()
            is None
        )
        assert db.execute(text("SELECT 1")).scalar_one() == 1

    with SessionLocal() as verify_db:
        persisted = verify_db.execute(
            select(Methodology).where(Methodology.version == synthetic_version)
        ).scalar_one_or_none()
        assert persisted is None


def test_r05_allows_empty_draft_rejects_invalid_publish_and_activate_and_preserves_history(
    client,
    db_session,
):
    verify_engine_identity(engine)

    unique_id = uuid4().hex
    admin = _create_synthetic_actor(db_session, f"r05-{unique_id}")
    service = MethodologyService(db_session)

    # 1. Empty DRAFT creation is allowed
    empty_draft = service.create(
        {"name": f"R05 Empty Draft {unique_id}", "version": f"r05-empty-{unique_id}"},
        actor_id=admin.id,
    )
    assert empty_draft.status == MethodologyStatus.DRAFT

    # 2. Publishing empty DRAFT is rejected (HTTP 409, no state change, no audit)
    app.dependency_overrides[get_current_user] = lambda: admin
    try:
        resp_pub = client.post(f"/api/methodologies/{empty_draft.id}/publish")
        assert resp_pub.status_code == 409
    finally:
        app.dependency_overrides.pop(get_current_user, None)

    db_session.expire_all()
    assert service.read(empty_draft.id).status == MethodologyStatus.DRAFT
    assert (
        db_session.execute(
            select(AuditLog).where(
                AuditLog.action == "methodology.published",
                AuditLog.resource_id == empty_draft.id,
            )
        )
        .scalars()
        .all()
        == []
    )

    # 3. Incomplete structures are rejected on publish:
    # 3a. Ambit without indicators
    ambit = Ambit(
        name="Ambiental",
        letter="A",
        color="#37AB48",
        methodology_id=empty_draft.id,
    )
    db_session.add(ambit)
    db_session.flush()
    with pytest.raises(HTTPException) as exc_no_ind:
        service.publish(empty_draft.id, actor_id=admin.id)
    assert exc_no_ind.value.status_code == 409

    # 3b. Ambit + Indicator without maturity levels
    indicator = Indicator(ambit_id=ambit.id, question="Q1")
    db_session.add(indicator)
    db_session.flush()
    with pytest.raises(HTTPException) as exc_no_ml:
        service.publish(empty_draft.id, actor_id=admin.id)
    assert exc_no_ml.value.status_code == 409

    # 3c. Maturity level with invalid range (min_score > max_score)
    bad_ml = MaturityLevel(
        name="Invalid",
        value=5,
        min_score=8,
        max_score=6,
        color="#000000",
        methodology_id=empty_draft.id,
    )
    db_session.add(bad_ml)
    db_session.flush()
    with pytest.raises(HTTPException) as exc_bad_range:
        service.publish(empty_draft.id, actor_id=admin.id)
    assert exc_bad_range.value.status_code == 409

    # Fix maturity level range and ensure IndicatorAnswer exists
    bad_ml.min_score = 4
    bad_ml.max_score = 10
    db_session.flush()

    # 3c-bis. Maturity levels with a gap between reachable scores (6..7 and 9..10)
    bad_ml.value = 6
    bad_ml.min_score = 6
    bad_ml.max_score = 7
    gap_ml = MaturityLevel(
        name="High",
        value=10,
        min_score=9,
        max_score=10,
        color="#111111",
        methodology_id=empty_draft.id,
    )
    db_session.add(gap_ml)
    db_session.flush()
    with pytest.raises(HTTPException) as exc_gap:
        service.publish(empty_draft.id, actor_id=admin.id)
    assert exc_gap.value.status_code == 409

    # Close the gap (6..8 and 8..10) so intermediate score 8.0 is covered
    bad_ml.max_score = 8
    gap_ml.min_score = 8
    db_session.flush()

    # 3d. Indicator without valid IndicatorAnswer
    db_session.query(IndicatorAnswer).filter(
        IndicatorAnswer.indicator_id == indicator.id
    ).delete(synchronize_session=False)
    db_session.flush()
    with pytest.raises(HTTPException) as exc_no_ans:
        service.publish(empty_draft.id, actor_id=admin.id)
    assert exc_no_ans.value.status_code == 409

    # Restore valid answer -> publish and activate succeed
    db_session.add(
        IndicatorAnswer(
            indicator_id=indicator.id,
            maturity_level_id=bad_ml.id,
            text="Valid answer",
        )
    )
    db_session.flush()

    published_valid = service.publish(empty_draft.id, actor_id=admin.id)
    assert published_valid.status == MethodologyStatus.PUBLISHED
    activated_valid = service.activate(empty_draft.id, actor_id=admin.id)
    assert activated_valid.is_active is True

    # 4. Historical PUBLISHED empty methodology:
    #    - Consultation remains allowed
    #    - Activation is rejected (HTTP 409) without deactivating previously active
    hist_empty = Methodology(
        name=f"Historical Empty {unique_id}",
        version=f"r05-hist-empty-{unique_id}",
        status=MethodologyStatus.PUBLISHED,
        is_active=False,
    )
    db_session.add(hist_empty)
    db_session.commit()

    assert service.read(hist_empty.id).id == hist_empty.id

    app.dependency_overrides[get_current_user] = lambda: admin
    try:
        resp_act = client.post(f"/api/methodologies/{hist_empty.id}/activate")
        assert resp_act.status_code == 409
    finally:
        app.dependency_overrides.pop(get_current_user, None)

    db_session.expire_all()
    assert service.read(hist_empty.id).is_active is False
    assert service.read(empty_draft.id).is_active is True
    assert (
        db_session.execute(
            select(AuditLog).where(
                AuditLog.action == "methodology.activated",
                AuditLog.resource_id == hist_empty.id,
            )
        )
        .scalars()
        .all()
        == []
    )
