"""Focused tests for C1.1 R03 residuals: IF14-08, IF14-06, AUD-09."""

from datetime import date, datetime, timezone
from uuid import uuid4

from app.core.config import settings
from app.core.roles import UserRole
from app.main import app
from app.models.ambit_component_model import AmbitComponent
from app.models.ambit_model import Ambit
from app.models.company_sector_model import CompanySector
from app.models.methodology_model import Methodology, MethodologyStatus
from app.models.user_model import User
from app.reports.presentation import build_context
from app.services.base_service import BaseService
from app.services.methodology_catalog_service import MethodologyCatalogService
from app.services.token_service import get_current_user


def test_if14_08_base_service_pagination_stable_order_and_over_100(client, db_session):
    suffix = uuid4().hex
    user = User(
        name="Viewer",
        email=f"if1408-{suffix}@test.local",
        password="hash",
        role=UserRole.USER,
        active=True,
    )
    db_session.add(user)
    db_session.flush()

    sectors = [CompanySector(name=f"Sec-{i:03d}-{suffix}") for i in range(105)]
    db_session.add_all(sectors)
    db_session.flush()

    svc = BaseService(CompanySector, db_session)
    page1 = svc.read_all(filters={"name": "Sec-"}, limit=100, offset=0)
    page2 = svc.read_all(filters={"name": "Sec-"}, limit=100, offset=100)
    assert len(page1) == 100
    assert len(page2) >= 5
    assert [s.id for s in page1] == sorted(s.id for s in page1)
    assert set(s.id for s in page1).isdisjoint(s.id for s in page2)

    # HTTP route preserves array response, R-06 filters, IF14-09 auth, and pagination.
    app.dependency_overrides[get_current_user] = lambda: user
    r1 = client.get("/api/company-sectors/", params={"limit": 50, "offset": 0})
    r2 = client.get("/api/company-sectors/", params={"limit": 50, "offset": 50})
    assert r1.status_code == 200 and r2.status_code == 200
    assert len(r1.json()) == 50
    assert set(x["id"] for x in r1.json()).isdisjoint(x["id"] for x in r2.json())

    # Invalid limit > 100 or offset < 0 rejected by FastAPI validation.
    assert client.get("/api/company-sectors/", params={"limit": 101}).status_code == 422
    assert client.get("/api/company-sectors/", params={"offset": -1}).status_code == 422


def test_if14_08_methodology_pages_do_not_overlap(db_session):
    from app.services.methodology_service import MethodologyService

    suffix = uuid4().hex
    db_session.add_all([
        Methodology(name=f"Page-{i}-{suffix}", version=f"PAGE-{i}-{suffix}",
                    status=MethodologyStatus.DRAFT, is_active=False)
        for i in range(105)
    ])
    db_session.flush()
    svc = MethodologyService(db_session)
    first = svc.read_all(limit=100)
    second = svc.read_all(limit=100, offset=100)
    assert len(first) == 100
    assert len(second) >= 5
    assert first[-1].id < second[0].id
    assert len(svc.read_all(limit=101)) == 100


def test_if14_08_ambit_component_orders_by_display_order_before_limit(db_session):
    suffix = uuid4().hex
    met = Methodology(
        name=f"Met-{suffix}",
        version=f"IF1408-{suffix}",
        status=MethodologyStatus.DRAFT,
        is_active=False,
    )
    db_session.add(met)
    db_session.flush()
    ambit = Ambit(
        name=f"Amb-{suffix}",
        letter="A",
        color="#487C25",
        methodology_id=met.id,
    )
    db_session.add(ambit)
    db_session.flush()

    c_late = AmbitComponent(
        ambit_id=ambit.id,
        name=f"Late-{suffix}",
        display_order=20,
    )
    c_early = AmbitComponent(
        ambit_id=ambit.id,
        name=f"Early-{suffix}",
        display_order=1,
    )
    db_session.add_all([c_late, c_early])
    db_session.flush()

    rows = MethodologyCatalogService(AmbitComponent, db_session).read_all(
        filters={"ambit_id": ambit.id},
        limit=1,
        offset=0,
    )
    assert len(rows) == 1
    assert rows[0].id == c_early.id


def test_if14_06_benchmark_preserves_exact_quantized_integer_sum(db_session):
    from app.services.benchmark_service import BenchmarkService
    from tests.test_if12_52_dp_benchmarking import _seed_cohort

    sector, size, methodology, *_ = _seed_cohort(
        db_session, num_companies=2, score_base=5.1234
    )
    count, q_sum, ambits = BenchmarkService(db_session)._compute_cohort_raw_aggregates_quantized(
        methodology_id=methodology.id, sector_id=sector.id, size_id=size.id
    )
    assert count == 2
    assert isinstance(q_sum, int)
    assert q_sum == 107468
    assert len(ambits) == 3
    assert all(item["bounded_sum_q"] == q_sum for item in ambits)



def test_aud_09_day_and_year_boundary_uses_reminder_timezone(monkeypatch):
    monkeypatch.setattr(settings, "reminder_timezone", "America/Merida")  # UTC-6
    # 2027-01-01T03:00:00Z is still 2026-12-31 21:00 in America/Merida!
    utc_instant = datetime(2027, 1, 1, 3, 0, 0, tzinfo=timezone.utc)

    snapshot = {
        "evaluation_id": 1,
        "evaluation_date": datetime(2026, 12, 31, 18, 0, 0),
        "generated_at": utc_instant,
        "company_id": 1,
        "methodology_id": 1,
        "methodology_version": "1.0",
        "global_score": 80.0,
        "global_maturity": "Avanzado",
        "ambits": [
            {"ambit_id": 1, "letter": "A", "ambit_name": "Ambiental", "score": 80.0, "color": "#487C25", "maturity_level": "Avanzado", "feedback": None},
            {"ambit_id": 2, "letter": "S", "ambit_name": "Social", "score": 80.0, "color": "#315D91", "maturity_level": "Avanzado", "feedback": None},
            {"ambit_id": 3, "letter": "G", "ambit_name": "Gobernanza", "score": 80.0, "color": "#6B46C1", "maturity_level": "Avanzado", "feedback": None},
        ],
        "history": [],
        "benchmark": {"available": False, "methodology_id": 1, "global_average": None, "ambits": []},
        "recommendations": [],
        "role": "COMPANY_ADMIN",
        "indicator_catalog": {
            1: {"id": 1, "ambit_id": 1, "ambit_name": "Ambiental", "ambit_color": "#487C25", "code": "A01", "title": "Ind", "question": "Q", "score": 80.0, "maturity": "Avanzado", "maturity_color": "#487C25"}
        },
        "actions": [
            {"id": 10, "indicator_id": 1, "title": "Act", "gap_description": "G", "description": "D", "priority": "HIGH", "responsible": "R", "target_date": "2026-12-31", "status": "PENDING"}
        ],
        "maturity_levels": [
            {"name": "Básico", "minimum": 0.0, "maximum": 50.0, "color": "#94A3B8"},
            {"name": "Avanzado", "minimum": 50.0, "maximum": 100.0, "color": "#487C25"},
        ],
    }

    ctx = build_context(snapshot)
    # Cutoff in America/Merida is 2026-12-31, so target_date=2026-12-31 has days == 0 ("Próxima a vencer", NOT "Vencida"!).
    assert ctx["method_notes"]["cutoff"] == "31/12/2026"
    assert ctx["plan"]["actions"][0]["temporal_label"] == "Próxima a vencer"
