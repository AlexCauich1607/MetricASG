"""IF12-52 / DEC-R02-03: Differential Privacy Benchmarking tests (OBS-R02-C01..05)."""

from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from statistics import mean
from threading import Event
from unittest.mock import patch
from uuid import uuid4

import pytest
from fastapi import HTTPException
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.roles import CompanyRole, UserRole
from app.models.ambit_model import Ambit
from app.models.benchmark_publication_model import (
    BenchmarkPrivacyBudget,
    BenchmarkPublication,
)
from app.models.company_membership_model import (
    CompanyMembership,
    CompanyMembershipStatus,
)
from app.models.company_model import Company
from app.models.company_sector_model import CompanySector
from app.models.company_sizes_model import CompanySize
from app.models.evaluation_ambit_score_model import EvaluationAmbitScore
from app.models.evaluation_model import Evaluation, EvaluationStatus
from app.models.maturity_level_model import MaturityLevel
from app.models.methodology_model import Methodology, MethodologyStatus
from app.models.user_model import User
from app.services.auth_service import AuthService
from app.services.benchmark_service import (
    GLOBAL_BUDGET_KEY,
    QUANTIZED_SCORE_RANGE,
    SCORE_MAX,
    SCORE_MIN,
    SCORE_QUANTUM,
    SCORE_RANGE,
    BenchmarkService,
    clamp_score,
    sample_discrete_laplace,
    sample_laplace,
)
from tests.test_auth_session_concurrency import _resolve_committed_engine

PASSWORD = "Test-Password-123!"


def _seed_cohort(db_session, *, num_companies: int, score_base: float = 6.0):
    sector = CompanySector(name=f"DP-Sector-{uuid4().hex[:6]}")
    size = CompanySize(name=f"DP-Size-{uuid4().hex[:6]}")
    methodology = Methodology(
        name=f"DP-Meth-{uuid4().hex[:6]}",
        version=f"1.0-{uuid4().hex[:6]}",
        status=MethodologyStatus.ARCHIVED,
        is_active=False,
    )
    db_session.add_all([sector, size, methodology])
    db_session.flush()

    level = MaturityLevel(
        methodology_id=methodology.id,
        name="Medium",
        description="Medium",
        value=2,
        min_score=0.0,
        max_score=10.0,
        color="#64748B",
    )
    ambit_a = Ambit(methodology_id=methodology.id, name="Ambiental", letter="A")
    ambit_s = Ambit(methodology_id=methodology.id, name="Social", letter="S")
    ambit_g = Ambit(methodology_id=methodology.id, name="Gobernanza", letter="G")
    db_session.add_all([level, ambit_a, ambit_s, ambit_g])
    db_session.flush()

    users = []
    companies = []
    for i in range(num_companies):
        user = User(
            name=f"User {i}",
            email=f"dp-u-{i}-{uuid4().hex[:6]}@test.local",
            password=AuthService().hash_password(PASSWORD),
            role=UserRole.USER,
            active=True,
        )
        company = Company(
            name=f"Co {i}-{uuid4().hex[:6]}",
            sector_id=sector.id,
            size_id=size.id,
            active=True,
        )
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
        score_val = min(10.0, max(0.0, score_base + (i % 5) * 0.5))
        ev = Evaluation(
            user_id=user.id,
            company_id=company.id,
            methodology_id=methodology.id,
            status=EvaluationStatus.COMPLETED,
            global_score=score_val,
            global_maturity_level_id=level.id,
            date=datetime.utcnow(),
        )
        db_session.add(ev)
        db_session.flush()

        for amb in (ambit_a, ambit_s, ambit_g):
            db_session.add(
                EvaluationAmbitScore(
                    evaluation_id=ev.id,
                    ambit_id=amb.id,
                    score=score_val,
                    maturity_level_id=level.id,
                )
            )
        users.append(user)
        companies.append(company)

    db_session.flush()
    return sector, size, methodology, level, [ambit_a, ambit_s, ambit_g], users, companies


def test_obs_c04_raw_aggregates_isolate_cohort_and_clamp_extremes(db_session):
    sector, size, methodology, level, ambits, users, companies = _seed_cohort(
        db_session, num_companies=2, score_base=5.0
    )

    # 1. Historical older COMPLETED evaluation for company 0 with extreme score -> must be ignored
    older_ev = Evaluation(
        user_id=users[0].id,
        company_id=companies[0].id,
        methodology_id=methodology.id,
        status=EvaluationStatus.COMPLETED,
        global_score=999.0,
        global_maturity_level_id=level.id,
        date=datetime.utcnow(),
    )
    # 2. DRAFT evaluation for company 1 with extreme score -> must be ignored
    draft_ev = Evaluation(
        user_id=users[1].id,
        company_id=companies[1].id,
        methodology_id=methodology.id,
        status=EvaluationStatus.DRAFT,
        global_score=999.0,
        global_maturity_level_id=level.id,
        date=datetime.utcnow(),
    )
    db_session.add_all([older_ev, draft_ev])
    db_session.flush()
    #Wait: older_ev got a higher id than companies[0]'s initial eval because it was inserted later!
    # So let's insert a NEWER valid evaluation for company 0 with out-of-range -5.0 (clamped to 0.0)
    # and make sure older_ev (999.0) is NOT selected!
    newer_ev = Evaluation(
        user_id=users[0].id,
        company_id=companies[0].id,
        methodology_id=methodology.id,
        status=EvaluationStatus.COMPLETED,
        global_score=-5.0,  # out-of-range -> clamped to 0.0
        global_maturity_level_id=level.id,
        date=datetime.utcnow(),
    )
    db_session.add(newer_ev)
    db_session.flush()
    for amb in ambits:
        db_session.add(
            EvaluationAmbitScore(
                evaluation_id=older_ev.id, ambit_id=amb.id, score=999.0, maturity_level_id=level.id
            )
        )
        db_session.add(
            EvaluationAmbitScore(
                evaluation_id=draft_ev.id, ambit_id=amb.id, score=999.0, maturity_level_id=level.id
            )
        )
        db_session.add(
            EvaluationAmbitScore(
                evaluation_id=newer_ev.id, ambit_id=amb.id, score=15.0, maturity_level_id=level.id  # clamped to 10.0
            )
        )

    # 3. External company in different sector with same methodology -> must be excluded
    other_sector = CompanySector(name=f"OtherSec-{uuid4().hex[:6]}")
    db_session.add(other_sector)
    db_session.flush()
    ext_co = Company(name="External Co", sector_id=other_sector.id, size_id=size.id, active=True)
    db_session.add(ext_co)
    db_session.flush()
    ext_ev = Evaluation(
        user_id=users[0].id,
        company_id=ext_co.id,
        methodology_id=methodology.id,
        status=EvaluationStatus.COMPLETED,
        global_score=9.0,
        global_maturity_level_id=level.id,
        date=datetime.utcnow(),
    )
    db_session.add(ext_ev)
    db_session.flush()
    for amb in ambits:
        db_session.add(
            EvaluationAmbitScore(
                evaluation_id=ext_ev.id, ambit_id=amb.id, score=9.0, maturity_level_id=level.id
            )
        )
    db_session.flush()

    svc = BenchmarkService(db_session)
    true_count, bounded_sum, raw_ambits = svc._compute_cohort_raw_aggregates(
        methodology_id=methodology.id, sector_id=sector.id, size_id=size.id
    )
    # Company 0 latest global = clamp(-5.0) = 0.0; Company 1 global = 5.5 -> sum = 5.5
    assert true_count == 2
    assert bounded_sum == pytest.approx(5.5)
    # Company 0 latest ambit = clamp(15.0) = 10.0; Company 1 ambit = 5.5 -> sum = 15.5
    for item in raw_ambits:
        assert item["count"] == 2
        assert item["bounded_sum"] == pytest.approx(15.5)


def test_obs_c01_c03_exact_epsilon_accounting_and_oblivious_suppression(db_session, monkeypatch):
    monkeypatch.setattr(settings, "benchmark_min_group_size", 5)
    monkeypatch.setattr(settings, "benchmark_dp_epsilon_per_publication", 1.0)
    monkeypatch.setattr(settings, "benchmark_dp_max_epsilon_budget", 5.0)
    monkeypatch.setattr(settings, "benchmark_dp_global_max_epsilon_budget", 20.0)

    # Empty cohort (0 companies) -> deterministic draw with 0 noise -> suppressed
    sector, size, methodology, _, _, _, _ = _seed_cohort(db_session, num_companies=0)
    captured_scales: list[float] = []

    def zero_noise(scale: int) -> int:
        captured_scales.append(scale)
        return 0

    svc = BenchmarkService(db_session)
    with patch("app.services.benchmark_service.sample_discrete_laplace", side_effect=zero_noise):
        pub_empty = svc.publish_cohort(methodology_id=methodology.id, sector_id=sector.id, size_id=size.id)

    assert pub_empty.available is False
    assert pub_empty.status == "SUPPRESSED"
    assert pub_empty.global_average is None
    assert pub_empty.ambits_json == []
    # Exact epsilon accounting: 2 global draws + 2*3 ambit draws = 8 draws;
    # conservative integer ceil scales give spent_effective <= 1.0 (and exact target sum == 1.0).
    assert len(captured_scales) == 8
    spent_from_scales = (
        1.0 / captured_scales[0]
        + QUANTIZED_SCORE_RANGE / captured_scales[1]
        + sum(
            1.0 / captured_scales[2 + 2 * i] + QUANTIZED_SCORE_RANGE / captured_scales[3 + 2 * i]
            for i in range(3)
        )
    )
    assert 0.9 < spent_from_scales <= 1.0 + 1e-9


def test_if12_52_common_reference_immutable_across_repeated_queries_and_no_exact_counts(
    client, db_session, monkeypatch
):
    monkeypatch.setattr(settings, "benchmark_min_group_size", 5)
    monkeypatch.setattr(settings, "benchmark_dp_epsilon_per_publication", 1.0)
    monkeypatch.setattr(settings, "benchmark_dp_max_epsilon_budget", 3.0)
    monkeypatch.setattr(settings, "benchmark_dp_global_max_epsilon_budget", 20.0)

    sector, size, methodology, _, _, users, companies = _seed_cohort(db_session, num_companies=12)

    admin = User(
        name="DP Admin",
        email=f"dp-admin-{uuid4().hex[:6]}@test.local",
        password=AuthService().hash_password(PASSWORD),
        role=UserRole.ADMIN,
        active=True,
    )
    db_session.add(admin)
    db_session.flush()

    admin_tok = client.post("/api/auth/login", json={"email": admin.email, "password": PASSWORD}).json()["access_token"]
    u0_tok = client.post("/api/auth/login", json={"email": users[0].email, "password": PASSWORD}).json()["access_token"]
    u1_tok = client.post("/api/auth/login", json={"email": users[1].email, "password": PASSWORD}).json()["access_token"]

    assert (
        client.post(
            f"/api/benchmark/publish?methodology_id={methodology.id}&sector_id={sector.id}&size_id={size.id}",
            headers={"Authorization": f"Bearer {u0_tok}"},
        ).status_code
        == 403
    )

    with patch("app.services.benchmark_service.sample_discrete_laplace", return_value=0):
        pub_res = client.post(
            f"/api/benchmark/publish?methodology_id={methodology.id}&sector_id={sector.id}&size_id={size.id}",
            headers={"Authorization": f"Bearer {admin_tok}"},
        )
    assert pub_res.status_code == 200

    q0 = client.get(
        f"/api/benchmark?company_id={companies[0].id}&methodology_id={methodology.id}",
        headers={"Authorization": f"Bearer {u0_tok}"},
    )
    q0_repeat = client.get(
        f"/api/benchmark?company_id={companies[0].id}&methodology_id={methodology.id}",
        headers={"Authorization": f"Bearer {u0_tok}"},
    )
    q1 = client.get(
        f"/api/benchmark?company_id={companies[1].id}&methodology_id={methodology.id}",
        headers={"Authorization": f"Bearer {u1_tok}"},
    )
    assert q0.status_code == 200
    assert q0.json() == q0_repeat.json()
    assert q0.json() == q1.json()
    data = q0.json()
    assert data["available"] is True
    assert data["protected"] is True
    assert data["is_statistical_estimate"] is True
    assert "company_count" not in data
    assert "count" not in data
    assert SCORE_MIN <= data["global_average"] <= SCORE_MAX
    assert len(data["ambits"]) == 3


def test_obs_c05_global_and_cohort_budgets_persist_across_deletes(db_session, monkeypatch):
    monkeypatch.setattr(settings, "benchmark_min_group_size", 5)
    monkeypatch.setattr(settings, "benchmark_dp_epsilon_per_publication", 1.0)
    monkeypatch.setattr(settings, "benchmark_dp_max_epsilon_budget", 5.0)
    monkeypatch.setattr(settings, "benchmark_dp_global_max_epsilon_budget", 2.0)

    s1, z1, m1, _, _, _, _ = _seed_cohort(db_session, num_companies=1)
    s2, z2, m2, _, _, _, _ = _seed_cohort(db_session, num_companies=1)
    s3, z3, m3, _, _, _, _ = _seed_cohort(db_session, num_companies=1)

    svc = BenchmarkService(db_session)
    p1 = svc.publish_cohort(methodology_id=m1.id, sector_id=s1.id, size_id=z1.id)
    svc.publish_cohort(methodology_id=m2.id, sector_id=s2.id, size_id=z2.id)

    # Global budget (2.0) is now exhausted -> publishing a 3rd DIFFERENT cohort must fail with 409!
    with pytest.raises(HTTPException) as exc:
        svc.publish_cohort(methodology_id=m3.id, sector_id=s3.id, size_id=z3.id)
    assert exc.value.status_code == 409

    # Deleting p1 does NOT reset global or cohort budget
    db_session.query(BenchmarkPublication).filter_by(id=p1.id).delete()
    db_session.flush()
    with pytest.raises(HTTPException) as exc2:
        svc.publish_cohort(methodology_id=m3.id, sector_id=s3.id, size_id=z3.id)
    assert exc2.value.status_code == 409


def test_p02_discrete_laplace_exact_integer_distribution_and_zero_float_math():
    """Verify P02: sample_discrete_laplace returns exact ints with symmetric zero-mean."""
    draws = [sample_discrete_laplace(5) for _ in range(400)]
    assert all(type(d) is int for d in draws)
    assert any(d > 0 for d in draws) and any(d < 0 for d in draws)
    assert abs(mean(draws)) < 1.5


def test_if12_52_reproducible_utility_simulation_across_cohort_sizes():
    """Evaluate actual discrete noisy-sum / noisy-count mechanism utility across cohort sizes."""
    import math

    eps_pub = 1.0
    eps_count = 0.15 * eps_pub
    eps_sum = 0.35 * eps_pub
    min_group = 10.0

    results = {}
    for n in (10, 25, 50, 100):
        true_mean = 6.5
        true_sum_q = int(round(n * true_mean * SCORE_QUANTUM))
        abs_errors = []
        suppressed = 0
        trials = 250
        t_count = max(1, math.ceil(1.0 / eps_count))
        t_sum = max(1, math.ceil(QUANTIZED_SCORE_RANGE / eps_sum))
        for _ in range(trials):
            nc = float(n + sample_discrete_laplace(t_count))
            ns = (true_sum_q + sample_discrete_laplace(t_sum)) / float(SCORE_QUANTUM)
            if nc < min_group:
                suppressed += 1
            else:
                est = clamp_score(ns / nc)
                abs_errors.append(abs(est - true_mean))
        results[n] = {
            "mae": mean(abs_errors) if abs_errors else None,
            "suppression_rate": suppressed / trials,
        }
    # Larger cohorts must have lower suppression and reasonable MAE
    assert results[100]["suppression_rate"] < 0.05
    assert results[100]["mae"] < results[25]["mae"]


@pytest.mark.migration
def test_p03_c9d6e4f3a1b5_downgrade_guard_preserves_consumed_budget():
    """P03: c9d6e4f3a1b5 downgrade is allowed when empty and rejected when budget is consumed."""
    from pathlib import Path
    from alembic import command
    from alembic.config import Config
    from sqlalchemy import text
    from tests.postgres_test_guard import (
        verify_migration_engine_identity,
        create_guarded_migration_engine,
        validate_migration_environment,
    )

    backend_root = Path(__file__).resolve().parents[1]
    mig_cfg = validate_migration_environment()

    engine = create_guarded_migration_engine(mig_cfg.test_database_url)
    verify_migration_engine_identity(engine)
    cfg = Config(str(backend_root / "alembic.ini"))
    cfg.attributes["configure_logging"] = False
    cfg.set_main_option("script_location", str(backend_root / "alembic"))
    cfg.set_main_option("sqlalchemy.url", mig_cfg.test_database_url)
    assert cfg.get_main_option("sqlalchemy.url") == mig_cfg.test_database_url

    cohort_key = f"p03-guard-{uuid4().hex[:8]}"
    try:
        command.upgrade(cfg, "c9d6e4f3a1b5")
        with engine.begin() as conn:
            pub_cnt = conn.execute(text("SELECT COUNT(*) FROM benchmark_publications")).scalar_one()
            bud_cnt = conn.execute(
                text(
                    "SELECT COUNT(*) FROM benchmark_privacy_budgets "
                    "WHERE consumed_epsilon > 0 OR publication_count > 0"
                )
            ).scalar_one()
        assert pub_cnt == 0 and bud_cnt == 0

        # Empty -> downgrade allowed
        command.downgrade(cfg, "b8c5d3e2f9a4")
        command.upgrade(cfg, "c9d6e4f3a1b5")

        # Insert consumed budget -> downgrade must fail and preserve revision + row
        with engine.begin() as conn:
            conn.execute(
                text(
                    "INSERT INTO benchmark_privacy_budgets "
                    "(cohort_key, methodology_id, sector_id, size_id, consumed_epsilon, max_epsilon, publication_count) "
                    "VALUES (:ck, 1, 1, 1, 1.0, 5.0, 1)"
                ),
                {"ck": cohort_key},
            )

        with pytest.raises(RuntimeError, match="must not be reset"):
            command.downgrade(cfg, "b8c5d3e2f9a4")

        with engine.connect() as conn:
            rev = conn.execute(text("SELECT version_num FROM alembic_version")).scalar_one()
            preserved = conn.execute(
                text("SELECT COUNT(*) FROM benchmark_privacy_budgets WHERE cohort_key = :ck"),
                {"ck": cohort_key},
            ).scalar_one()
        assert rev == "c9d6e4f3a1b5"
        assert preserved == 1
    finally:
        with engine.begin() as conn:
            conn.execute(
                text("DELETE FROM benchmark_privacy_budgets WHERE cohort_key = :ck"),
                {"ck": cohort_key},
            )
        engine.dispose()


def test_f03_per_contribution_quantization_and_adjacent_dataset_sensitivity(db_session):
    """F03: Each company contribution is quantized before summing and bounded by QUANTIZED_SCORE_RANGE."""
    sector, size, methodology, level, ambits, users, companies = _seed_cohort(
        db_session, num_companies=4, score_base=0.0
    )
    # 3 companies with 0.00004 (quantizes individually to 0, whereas float sum 0.00012 would round to 1)
    # plus 1 company with -5.0 (clamped to 0.0).
    for idx, sc in enumerate([0.00004, 0.00004, 0.00004, -5.0]):
        ev = (
            db_session.query(Evaluation)
            .filter(Evaluation.company_id == companies[idx].id)
            .one()
        )
        ev.global_score = sc
        for amb_row in (
            db_session.query(EvaluationAmbitScore)
            .filter(EvaluationAmbitScore.evaluation_id == ev.id)
            .all()
        ):
            amb_row.score = sc
    db_session.flush()

    svc = BenchmarkService(db_session)
    cnt_a, sum_a, amb_a = svc._compute_cohort_raw_aggregates(
        methodology_id=methodology.id, sector_id=sector.id, size_id=size.id
    )
    assert cnt_a == 4
    assert int(round(sum_a * SCORE_QUANTUM)) == 0
    assert all(item["bounded_sum_q"] == 0 for item in amb_a)

    # Adjacent dataset B: add 1 company with extreme out-of-range score 999.0 -> bounded by QUANTIZED_SCORE_RANGE
    u_adj = User(
        name="Adj User",
        email=f"adj-{uuid4().hex[:6]}@test.local",
        password=AuthService().hash_password(PASSWORD),
        role=UserRole.USER,
        active=True,
    )
    db_session.add(u_adj)
    db_session.flush()
    co_adj = Company(name="Adj Co", sector_id=sector.id, size_id=size.id, active=True)
    db_session.add(co_adj)
    db_session.flush()
    ev_adj = Evaluation(
        user_id=u_adj.id,
        company_id=co_adj.id,
        methodology_id=methodology.id,
        status=EvaluationStatus.COMPLETED,
        global_score=999.0,
        global_maturity_level_id=level.id,
        date=datetime.utcnow(),
    )
    db_session.add(ev_adj)
    db_session.flush()
    for amb in ambits:
        db_session.add(
            EvaluationAmbitScore(
                evaluation_id=ev_adj.id, ambit_id=amb.id, score=999.0, maturity_level_id=level.id
            )
        )
    db_session.flush()

    cnt_b, sum_b, amb_b = svc._compute_cohort_raw_aggregates(
        methodology_id=methodology.id, sector_id=sector.id, size_id=size.id
    )
    assert cnt_b - cnt_a == 1
    assert abs(int(round(sum_b * SCORE_QUANTUM)) - int(round(sum_a * SCORE_QUANTUM))) == QUANTIZED_SCORE_RANGE
    for item_a, item_b in zip(amb_a, amb_b):
        assert item_b["count"] - item_a["count"] == 1
        assert abs(item_b["bounded_sum_q"] - item_a["bounded_sum_q"]) == QUANTIZED_SCORE_RANGE


def test_if12_52_concurrent_publish_different_cohorts_respects_atomic_global_budget(monkeypatch):
    engine, _ = _resolve_committed_engine()
    cohort_a = "99901:99902:99903"
    cohort_b = "99904:99905:99906"
    monkeypatch.setattr(settings, "benchmark_min_group_size", 5)
    monkeypatch.setattr(settings, "benchmark_dp_epsilon_per_publication", 1.0)
    monkeypatch.setattr(settings, "benchmark_dp_max_epsilon_budget", 5.0)
    monkeypatch.setattr(settings, "benchmark_dp_global_max_epsilon_budget", 1.0)

    try:
        with Session(engine, autoflush=False) as db:
            db.query(BenchmarkPublication).filter(
                BenchmarkPublication.cohort_key.in_([cohort_a, cohort_b])
            ).delete(synchronize_session=False)
            db.query(BenchmarkPrivacyBudget).filter(
                BenchmarkPrivacyBudget.cohort_key.in_([cohort_a, cohort_b, GLOBAL_BUDGET_KEY])
            ).delete(synchronize_session=False)
            db.commit()

        barrier = Event()
        go = Event()

        def worker(idx):
            with Session(engine, autoflush=False) as db:
                if idx == 0:
                    barrier.set()
                    assert go.wait(10)
                    args = (99901, 99902, 99903)
                else:
                    assert barrier.wait(10)
                    go.set()
                    args = (99904, 99905, 99906)
                try:
                    BenchmarkService(db).publish_cohort(
                        methodology_id=args[0], sector_id=args[1], size_id=args[2]
                    )
                    return 200
                except HTTPException as exc:
                    return exc.status_code

        with ThreadPoolExecutor(max_workers=2) as pool:
            f1 = pool.submit(worker, 0)
            f2 = pool.submit(worker, 1)
            results = sorted([f1.result(timeout=15), f2.result(timeout=15)])
        assert results == [200, 409]
    finally:
        with Session(engine, autoflush=False) as db:
            db.query(BenchmarkPublication).filter(
                BenchmarkPublication.cohort_key.in_([cohort_a, cohort_b])
            ).delete(synchronize_session=False)
            db.query(BenchmarkPrivacyBudget).filter(
                BenchmarkPrivacyBudget.cohort_key.in_([cohort_a, cohort_b, GLOBAL_BUDGET_KEY])
            ).delete(synchronize_session=False)
            db.commit()
        engine.dispose()
