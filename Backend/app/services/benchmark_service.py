"""IF12-52 / DEC-R02-03: Differential Privacy Benchmarking Service (OBS-R02-C01..05, P02)."""

from __future__ import annotations

import math
import secrets

from fastapi import HTTPException, status
from sqlalchemy import BigInteger, Numeric, cast, func, text
from sqlalchemy.orm import Session

from app.core.config import settings
from app.models.ambit_model import Ambit
from app.models.benchmark_publication_model import (
    BenchmarkPrivacyBudget,
    BenchmarkPublication,
)
from app.models.company_model import Company
from app.models.evaluation_ambit_score_model import EvaluationAmbitScore
from app.models.evaluation_model import Evaluation, EvaluationStatus

_CSPRNG = secrets.SystemRandom()
_BENCHMARK_GLOBAL_LOCK_NAMESPACE = 62081
_BENCHMARK_GLOBAL_LOCK_KEY = 0
GLOBAL_BUDGET_KEY = "__GLOBAL__"

SCORE_MIN = 0.0
SCORE_MAX = 10.0
SCORE_RANGE = SCORE_MAX - SCORE_MIN
SCORE_QUANTUM = 10_000
QUANTIZED_SCORE_RANGE = int(SCORE_RANGE * SCORE_QUANTUM)


def _sample_bernoulli_exp(num: int, den: int) -> int:
    """Exact Bernoulli(exp(-num/den)) for 0 <= num <= den using only integer CSPRNG."""
    if num == 0:
        return 1
    k = 1
    while True:
        if _CSPRNG.randrange(k * den) >= num:
            return 1 if (k % 2 == 1) else 0
        k += 1


def sample_discrete_laplace(scale: int) -> int:
    """Exact Discrete Laplace(0, scale) over Z via Canonne-Kamath-Steinke (2020).

    Uses pure integer arithmetic with OS CSPRNG (secrets.SystemRandom) to avoid
    IEEE-754 floating-point bucket vulnerabilities in finite precision.
    """
    t = int(scale)
    if t < 1:
        raise ValueError("Discrete Laplace integer scale must be >= 1")
    while True:
        u = _CSPRNG.randrange(t)
        if not _sample_bernoulli_exp(u, t):
            continue
        d = 0
        while _sample_bernoulli_exp(1, 1):
            d += 1
        y = d * t + u
        sign_neg = _CSPRNG.getrandbits(1)
        if sign_neg and y == 0:
            continue
        return -y if sign_neg else y


def sample_laplace(scale: float) -> float:
    """Compatibility wrapper returning integer Discrete Laplace noise with conservative scale."""
    if scale <= 0:
        raise ValueError("Laplace scale must be positive")
    return float(sample_discrete_laplace(max(1, math.ceil(scale))))


def clamp_score(value: float) -> float:
    return round(min(SCORE_MAX, max(SCORE_MIN, float(value))), 4)


def make_cohort_key(methodology_id: int, sector_id: int, size_id: int) -> str:
    return f"{int(methodology_id)}:{int(sector_id)}:{int(size_id)}"


class BenchmarkService:
    """Manages immutable DP benchmark publications and read-only user queries."""

    def __init__(self, db: Session):
        self.db = db

    def _acquire_global_admission_lock(self) -> None:
        bind = self.db.get_bind()
        if bind is None or bind.dialect.name != "postgresql":
            return
        self.db.execute(
            text("SELECT pg_advisory_xact_lock(:ns, :key)"),
            {"ns": _BENCHMARK_GLOBAL_LOCK_NAMESPACE, "key": _BENCHMARK_GLOBAL_LOCK_KEY},
        )

    def _compute_cohort_raw_aggregates(
        self,
        *,
        methodology_id: int,
        sector_id: int,
        size_id: int,
    ) -> tuple[int, float, list[dict]]:
        true_count, bounded_global_sum_q, raw_ambits = (
            self._compute_cohort_raw_aggregates_quantized(
                methodology_id=methodology_id,
                sector_id=sector_id,
                size_id=size_id,
            )
        )
        return true_count, bounded_global_sum_q / float(SCORE_QUANTUM), raw_ambits

    def _compute_cohort_raw_aggregates_quantized(
        self,
        *,
        methodology_id: int,
        sector_id: int,
        size_id: int,
    ) -> tuple[int, int, list[dict]]:
        """Compute exact bounded sums and counts for the requested cohort only (internal)."""
        latest_evaluations = (
            self.db.query(
                Evaluation.company_id.label("company_id"),
                func.max(Evaluation.id).label("evaluation_id"),
            )
            .join(Company, Company.id == Evaluation.company_id)
            .filter(
                Company.active.is_(True),
                Company.sector_id == sector_id,
                Company.size_id == size_id,
                Evaluation.status == EvaluationStatus.COMPLETED,
                Evaluation.methodology_id == methodology_id,
            )
            .group_by(Evaluation.company_id)
            .subquery()
        )

        quantized_global = cast(
            func.round(
                cast(
                    func.least(SCORE_MAX, func.greatest(SCORE_MIN, Evaluation.global_score))
                    * SCORE_QUANTUM,
                    Numeric,
                )
            ),
            BigInteger,
        )

        eligible_evaluations = (
            self.db.query(
                Evaluation.id.label("evaluation_id"),
                Evaluation.company_id.label("company_id"),
                quantized_global.label("bounded_global_score_q"),
            )
            .join(
                latest_evaluations,
                Evaluation.id == latest_evaluations.c.evaluation_id,
            )
            .filter(Evaluation.global_score.isnot(None))
            .subquery()
        )

        global_stats = (
            self.db.query(
                func.count(func.distinct(eligible_evaluations.c.company_id)),
                func.coalesce(func.sum(eligible_evaluations.c.bounded_global_score_q), 0),
            )
            .one()
        )

        true_count = int(global_stats[0] or 0)
        bounded_global_sum_q = int(global_stats[1] or 0)

        # OBS-R02-C04 & F03: strictly filter EvaluationAmbitScore by eligible_evaluations BEFORE outerjoin
        # to Ambit, and quantize each individual contribution to integer 10^-4 units BEFORE summing.
        quantized_ambit = cast(
            func.round(
                cast(
                    func.least(SCORE_MAX, func.greatest(SCORE_MIN, EvaluationAmbitScore.score))
                    * SCORE_QUANTUM,
                    Numeric,
                )
            ),
            BigInteger,
        )
        eligible_ambit_scores = (
            self.db.query(
                EvaluationAmbitScore.ambit_id.label("ambit_id"),
                eligible_evaluations.c.company_id.label("company_id"),
                quantized_ambit.label("bounded_score_q"),
            )
            .join(
                eligible_evaluations,
                EvaluationAmbitScore.evaluation_id == eligible_evaluations.c.evaluation_id,
            )
            .filter(EvaluationAmbitScore.score.isnot(None))
            .subquery()
        )

        ambit_rows = (
            self.db.query(
                Ambit.id,
                Ambit.name,
                Ambit.letter,
                func.count(func.distinct(eligible_ambit_scores.c.company_id)).label("company_count"),
                func.coalesce(func.sum(eligible_ambit_scores.c.bounded_score_q), 0).label("bounded_sum_q"),
            )
            .outerjoin(
                eligible_ambit_scores,
                eligible_ambit_scores.c.ambit_id == Ambit.id,
            )
            .filter(Ambit.methodology_id == methodology_id)
            .group_by(Ambit.id, Ambit.name, Ambit.letter)
            .order_by(Ambit.id)
            .all()
        )

        raw_ambits = [
            {
                "ambit_id": row.id,
                "name": row.name,
                "letter": row.letter,
                "count": int(row.company_count or 0),
                "bounded_sum_q": int(row.bounded_sum_q or 0),
                "bounded_sum": int(row.bounded_sum_q or 0) / float(SCORE_QUANTUM),
            }
            for row in ambit_rows
        ]
        return true_count, bounded_global_sum_q, raw_ambits

    def _get_or_create_budget(
        self,
        *,
        cohort_key: str,
        methodology_id: int,
        sector_id: int,
        size_id: int,
        max_epsilon: float,
    ) -> BenchmarkPrivacyBudget:
        budget = (
            self.db.query(BenchmarkPrivacyBudget)
            .filter(BenchmarkPrivacyBudget.cohort_key == cohort_key)
            .with_for_update()
            .first()
        )
        if budget is None:
            budget = BenchmarkPrivacyBudget(
                cohort_key=cohort_key,
                methodology_id=methodology_id,
                sector_id=sector_id,
                size_id=size_id,
                consumed_epsilon=0.0,
                max_epsilon=max_epsilon,
                publication_count=0,
            )
            self.db.add(budget)
            self.db.flush()
        return budget

    def publish_cohort(
        self,
        *,
        methodology_id: int,
        sector_id: int,
        size_id: int,
    ) -> BenchmarkPublication:
        """Atomically consume global & cohort privacy budgets and persist an immutable DP publication."""
        if not settings.effective_benchmark_dp_enabled:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="Protected benchmarking is currently disabled",
            )

        cohort_key = make_cohort_key(methodology_id, sector_id, size_id)
        epsilon_pub = float(settings.benchmark_dp_epsilon_per_publication)
        max_cohort_budget = float(settings.benchmark_dp_max_epsilon_budget)
        max_global_budget = float(settings.benchmark_dp_global_max_epsilon_budget)
        min_group = int(settings.benchmark_min_group_size)

        try:
            # Deterministic lock order: global advisory lock -> global budget row -> cohort budget row.
            self._acquire_global_admission_lock()

            global_budget = self._get_or_create_budget(
                cohort_key=GLOBAL_BUDGET_KEY,
                methodology_id=0,
                sector_id=0,
                size_id=0,
                max_epsilon=max_global_budget,
            )
            if global_budget.consumed_epsilon + epsilon_pub > global_budget.max_epsilon + 1e-9:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="Global privacy budget exhausted across benchmark cohorts",
                )

            cohort_budget = self._get_or_create_budget(
                cohort_key=cohort_key,
                methodology_id=methodology_id,
                sector_id=sector_id,
                size_id=size_id,
                max_epsilon=max_cohort_budget,
            )
            if cohort_budget.consumed_epsilon + epsilon_pub > cohort_budget.max_epsilon + 1e-9:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="Privacy budget exhausted for this benchmark cohort",
                )

            true_count, bounded_global_sum_q, raw_ambits = (
                self._compute_cohort_raw_aggregates_quantized(
                    methodology_id=methodology_id,
                    sector_id=sector_id,
                    size_id=size_id,
                )
            )

            # OBS-R02-C01: Exact sequential composition accounting across ALL draws.
            # Sum of epsilons = 0.15 + 0.35 + K * (0.15/K + 0.35/K) = 1.00 * epsilon_pub.
            k_ambits = max(1, len(raw_ambits))
            eps_count_global = 0.15 * epsilon_pub
            eps_sum_global = 0.35 * epsilon_pub
            eps_count_ambit = (0.15 * epsilon_pub) / k_ambits
            eps_sum_ambit = (0.35 * epsilon_pub) / k_ambits

            # P02 / OBS-R02-C02 & C03: Exact integer Discrete Laplace over quantized sums
            # (10^-4 resolution) and integer counts; conservative ceil scale preserves eps.
            # Suppression depends ONLY on noisy counts (never on true_count == 0 or raw_global is None).
            noisy_global_count = float(
                true_count + sample_discrete_laplace(max(1, math.ceil(1.0 / eps_count_global)))
            )
            noisy_global_sum_q = bounded_global_sum_q + sample_discrete_laplace(
                max(1, math.ceil(QUANTIZED_SCORE_RANGE / eps_sum_global))
            )
            noisy_global_sum = noisy_global_sum_q / float(SCORE_QUANTUM)

            noisy_ambit_draws = [
                (
                    item,
                    float(
                        item["count"]
                        + sample_discrete_laplace(max(1, math.ceil(1.0 / eps_count_ambit)))
                    ),
                    (
                        int(item.get("bounded_sum_q", int(round(item["bounded_sum"] * SCORE_QUANTUM))))
                        + sample_discrete_laplace(
                            max(1, math.ceil(QUANTIZED_SCORE_RANGE / eps_sum_ambit))
                        )
                    )
                    / float(SCORE_QUANTUM),
                )
                for item in raw_ambits
            ]

            threshold = float(min_group)
            if noisy_global_count < threshold:
                pub_status = "SUPPRESSED"
                available = False
                published_global = None
                published_ambits: list[dict] = []
            else:
                pub_status = "PUBLISHED"
                available = True
                published_global = clamp_score(noisy_global_sum / noisy_global_count)
                published_ambits = [
                    {
                        "ambit_id": item["ambit_id"],
                        "name": item["name"],
                        "letter": item["letter"],
                        "average": clamp_score(noisy_sum / noisy_count),
                    }
                    for item, noisy_count, noisy_sum in noisy_ambit_draws
                    if noisy_count >= threshold
                ]

            global_budget.consumed_epsilon = float(global_budget.consumed_epsilon) + epsilon_pub
            global_budget.publication_count = int(global_budget.publication_count) + 1

            cohort_budget.consumed_epsilon = float(cohort_budget.consumed_epsilon) + epsilon_pub
            cohort_budget.publication_count = int(cohort_budget.publication_count) + 1

            publication = BenchmarkPublication(
                cohort_key=cohort_key,
                publication_version=cohort_budget.publication_count,
                methodology_id=methodology_id,
                sector_id=sector_id,
                size_id=size_id,
                status=pub_status,
                available=available,
                global_average=published_global,
                ambits_json=published_ambits,
                epsilon_spent=epsilon_pub,
                mechanism="discrete_laplace_bounded_sum_count_v3",
            )
            self.db.add(publication)
            self.db.commit()
            self.db.refresh(publication)
            return publication
        except HTTPException:
            self.db.rollback()
            raise
        except Exception:
            self.db.rollback()
            raise

    def get_aggregated_results(
        self,
        company_id: int,
        methodology_id: int,
        sector_id: int | None = None,
        size_id: int | None = None,
    ) -> dict:
        """Read-only consultation of the latest immutable DP publication."""
        if not settings.effective_benchmark_dp_enabled or sector_id is None or size_id is None:
            return {
                "available": False,
                "methodology_id": methodology_id,
                "global_average": None,
                "ambits": [],
                "protected": True,
                "is_statistical_estimate": True,
            }

        cohort_key = make_cohort_key(methodology_id, sector_id, size_id)
        publication = (
            self.db.query(BenchmarkPublication)
            .filter(BenchmarkPublication.cohort_key == cohort_key)
            .order_by(BenchmarkPublication.publication_version.desc())
            .first()
        )

        if publication is None or not publication.available:
            return {
                "available": False,
                "methodology_id": methodology_id,
                "global_average": None,
                "ambits": [],
                "protected": True,
                "is_statistical_estimate": True,
            }

        return {
            "available": True,
            "methodology_id": methodology_id,
            "global_average": publication.global_average,
            "ambits": publication.ambits_json or [],
            "protected": True,
            "is_statistical_estimate": True,
            "publication_version": publication.publication_version,
        }
