"""Integration tests for R-05.1: complete initial catalog and real evaluation flow."""

from uuid import uuid4

import pytest
from sqlalchemy import select

from app.core.roles import UserRole
from app.database.seed import seed_database
from app.models.ambit_model import Ambit
from app.models.company_membership_model import (
    CompanyMembership,
    CompanyMembershipStatus,
    CompanyRole,
)
from app.models.company_model import Company
from app.models.feedback_ambit_model import FeedbackAmbit
from app.models.indicator_answer_model import IndicatorAnswer
from app.models.indicator_model import Indicator
from app.models.maturity_level_model import MaturityLevel
from app.models.maturity_level_score_range_model import MaturityLevelScoreRange
from app.models.methodology_model import Methodology, MethodologyStatus
from app.models.user_model import User
from app.services.evaluations_service import EvaluationService
from app.services.methodology_service import MethodologyService


def _ensure_bootstrapped_1_0_0(db_session) -> Methodology:
    existing = db_session.execute(
        select(Methodology).where(Methodology.version == "1.0.0")
    ).scalar_one_or_none()
    if existing is not None:
        assert existing.is_bootstrap is True
    methodology = seed_database(db=db_session)
    assert methodology.is_bootstrap is True
    return methodology


def test_r05_1_catalog_counts_no_duplicates_and_structural_readiness(db_session):
    methodology = _ensure_bootstrapped_1_0_0(db_session)
    assert methodology.version == "1.0.0"
    assert methodology.status == MethodologyStatus.PUBLISHED

    ambits = (
        db_session.query(Ambit)
        .filter(Ambit.methodology_id == methodology.id)
        .all()
    )
    levels = (
        db_session.query(MaturityLevel)
        .filter(MaturityLevel.methodology_id == methodology.id)
        .order_by(MaturityLevel.value.asc())
        .all()
    )
    ambit_ids = [a.id for a in ambits]
    level_ids = [l.id for l in levels]

    indicators = (
        db_session.query(Indicator)
        .filter(Indicator.ambit_id.in_(ambit_ids))
        .all()
    )
    answers = (
        db_session.query(IndicatorAnswer)
        .filter(IndicatorAnswer.indicator_id.in_([i.id for i in indicators]))
        .all()
    )
    feedbacks = (
        db_session.query(FeedbackAmbit)
        .filter(FeedbackAmbit.ambit_id.in_(ambit_ids))
        .all()
    )
    score_ranges = (
        db_session.query(MaturityLevelScoreRange)
        .filter(MaturityLevelScoreRange.maturity_level_id.in_(level_ids))
        .all()
    )

    assert len(ambits) == 3
    assert len(levels) == 3
    assert len(indicators) == 30
    assert len(answers) == 90
    assert len(feedbacks) == 9
    assert len(score_ranges) == 3
    assert all(i.title is None and i.component_id is None and bool(i.question) for i in indicators)
    assert all(bool(a.text) for a in answers)
    assert all(bool(f.text) for f in feedbacks)
    assert all(sr.min_score == 0 and sr.max_score == 100 for sr in score_ranges)

    # Structural readiness passes without modification
    MethodologyService(db_session)._validate_structural_readiness(methodology)

    # Second execution produces zero duplicates
    seed_database(db=db_session)
    assert db_session.query(Ambit).filter(Ambit.methodology_id == methodology.id).count() == 3
    assert db_session.query(Indicator).filter(Indicator.ambit_id.in_(ambit_ids)).count() == 30
    assert db_session.query(IndicatorAnswer).filter(IndicatorAnswer.indicator_id.in_([i.id for i in indicators])).count() == 90


def test_r05_1_real_evaluation_homogeneous_mixed_and_boundary_classifications(db_session):
    methodology = _ensure_bootstrapped_1_0_0(db_session)
    if not methodology.is_active:
        db_session.query(Methodology).filter(Methodology.is_active.is_(True)).update({"is_active": False})
        methodology.is_active = True
        db_session.flush()

    ambits = (
        db_session.query(Ambit)
        .filter(Ambit.methodology_id == methodology.id)
        .order_by(Ambit.letter.asc())
        .all()
    )
    levels = {
        l.value: l
        for l in db_session.query(MaturityLevel)
        .filter(MaturityLevel.methodology_id == methodology.id)
        .all()
    }
    indicators = (
        db_session.query(Indicator)
        .filter(Indicator.ambit_id.in_([a.id for a in ambits]))
        .order_by(Indicator.id.asc())
        .all()
    )
    answer_by_ind_val = {}
    for ans in (
        db_session.query(IndicatorAnswer)
        .filter(IndicatorAnswer.indicator_id.in_([i.id for i in indicators]))
        .all()
    ):
        for val, lvl in levels.items():
            if ans.maturity_level_id == lvl.id:
                answer_by_ind_val[(ans.indicator_id, val)] = ans.id

    def _run_eval(values_list):
        uid = uuid4().hex
        user = User(
            name="Eval",
            lastname="Tester",
            email=f"eval-{uid}@example.com",
            password="synthetic-password",
            role=UserRole.USER,
            active=True,
        )
        company = Company(name=f"Eval Co {uid}", active=True)
        db_session.add_all([user, company])
        db_session.flush()
        db_session.add(
            CompanyMembership(
                user_id=user.id,
                company_id=company.id,
                role=CompanyRole.COMPANY_ADMIN,
                status=CompanyMembershipStatus.ACTIVE,
            )
        )
        db_session.flush()

        responses = [
            {
                "indicator_id": ind.id,
                "indicator_answer_id": answer_by_ind_val[(ind.id, val)],
            }
            for ind, val in zip(indicators, values_list)
        ]
        return EvaluationService(db_session).submit_evaluation(
            {"company_id": company.id, "responses": responses},
            user.id,
        )

    # 1. Homogeneous minimum (all 6 -> global 6.00 -> Básico)
    res_min = _run_eval([6] * 30)
    assert res_min["global_score"] == 6.0
    assert res_min["global_maturity_level_id"] == levels[6].id

    # 2. Homogeneous maximum (all 10 -> global 10.00 -> Avanzado)
    res_max = _run_eval([10] * 30)
    assert res_max["global_score"] == 10.0
    assert res_max["global_maturity_level_id"] == levels[10].id

    ambit_ind = {
        a.letter: [i for i in indicators if i.ambit_id == a.id]
        for a in ambits
    }
    ordered = ambit_ind["A"] + ambit_ind["S"] + ambit_ind["G"]

    def _run_ordered(vals):
        uid = uuid4().hex
        user = User(
            name="Eval",
            lastname="Tester",
            email=f"eval-{uid}@example.com",
            password="synthetic-password",
            role=UserRole.USER,
            active=True,
        )
        company = Company(name=f"Eval Co {uid}", active=True)
        db_session.add_all([user, company])
        db_session.flush()
        db_session.add(
            CompanyMembership(
                user_id=user.id,
                company_id=company.id,
                role=CompanyRole.COMPANY_ADMIN,
                status=CompanyMembershipStatus.ACTIVE,
            )
        )
        db_session.flush()
        responses = [
            {
                "indicator_id": ind.id,
                "indicator_answer_id": answer_by_ind_val[(ind.id, val)],
            }
            for ind, val in zip(ordered, vals)
        ]
        return EvaluationService(db_session).submit_evaluation(
            {"company_id": company.id, "responses": responses},
            user.id,
        )

    # 3. 284/30 = 9.4667 (< 9.50) -> Intermedio
    res_947 = _run_ordered([10] * 22 + [8] * 8)
    assert res_947["global_score"] == pytest.approx(284 / 30)
    assert res_947["global_maturity_level_id"] == levels[8].id

    # 4. 286/30 = 9.5333 (>= 9.50) -> Avanzado
    res_953 = _run_ordered([10] * 23 + [8] * 7)
    assert res_953["global_score"] == pytest.approx(286 / 30)
    assert res_953["global_maturity_level_id"] == levels[10].id

    # 5. 224/30 = 7.4667 (< 7.50) -> Básico
    res_747 = _run_ordered([6] * 8 + [8] * 22)
    assert res_747["global_score"] == pytest.approx(224 / 30)
    assert res_747["global_maturity_level_id"] == levels[6].id

    # 6. 226/30 = 7.5333 (>= 7.50) -> Intermedio
    res_753 = _run_ordered([6] * 7 + [8] * 23)
    assert res_753["global_score"] == pytest.approx(226 / 30)
    assert res_753["global_maturity_level_id"] == levels[8].id
