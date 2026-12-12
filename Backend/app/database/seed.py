import json
from functools import lru_cache
from pathlib import Path

from sqlalchemy import text
from sqlalchemy.orm import Session

from app.database.database import SessionLocal
from app.models.ambit_model import Ambit
from app.models.evaluation_model import Evaluation
from app.models.feedback_ambit_model import FeedbackAmbit
from app.models.indicator_answer_model import IndicatorAnswer
from app.models.indicator_model import Indicator
from app.models.maturity_level_model import MaturityLevel
from app.models.methodology_model import Methodology, MethodologyStatus
from app.services.methodology_service import MethodologyService


INITIAL_METHODOLOGY_VERSION = "1.0.0"
INITIAL_METHODOLOGY_NAME = "Metodología ASG"
# Derived from authorized source SHA-256:
# 841bf2e4c586f3d4dc5caaaacfee656fb620e6c52bd65a329d569badb774c59a
CATALOG_FILE_PATH = Path(__file__).with_name("initial_methodology_catalog.json")
_BOOTSTRAP_ADVISORY_LOCK_ID = 71007101


@lru_cache(maxsize=1)
def load_initial_methodology_catalog() -> dict:
    with CATALOG_FILE_PATH.open("r", encoding="utf-8") as handle:
        return json.load(handle)


def seed_database(db: Session | None = None):
    owns_session = db is None
    session: Session = SessionLocal() if db is None else db

    try:
        dialect_name = getattr(
            getattr(getattr(session, "bind", None), "dialect", None),
            "name",
            None,
        )
        if dialect_name == "postgresql":
            session.execute(
                text("SELECT pg_advisory_xact_lock(:lock_id)"),
                {"lock_id": _BOOTSTRAP_ADVISORY_LOCK_ID},
            )

        methodology = (
            session.query(Methodology)
            .filter(Methodology.version == INITIAL_METHODOLOGY_VERSION)
            .first()
        )

        created_methodology = False

        if not methodology:
            active_methodology = (
                session.query(Methodology)
                .filter(Methodology.is_active.is_(True))
                .first()
            )

            methodology = Methodology(
                name=INITIAL_METHODOLOGY_NAME,
                version=INITIAL_METHODOLOGY_VERSION,
                status=MethodologyStatus.PUBLISHED,
                is_active=active_methodology is None,
                is_bootstrap=True,
            )

            session.add(methodology)
            session.flush()
            created_methodology = True

        # Explicit state classification for existing methodology records:
        # 1. Manual or historical without bootstrap provenance -> untouched.
        # 2. ARCHIVED or with existing evaluations -> untouched.
        # 3. Complete bootstrap catalog -> strict idempotent no-op (no overwrites).
        # 4. Unexpected partial bootstrap -> fail explicitly without overwriting.
        # 5. Empty bootstrap (no ambits, no levels, no indicators, no evaluations) -> populate.
        if not created_methodology:
            if methodology.is_bootstrap is not True:
                return methodology

            if methodology.status == MethodologyStatus.ARCHIVED:
                return methodology

            has_evaluations = (
                session.query(Evaluation.id)
                .filter(Evaluation.methodology_id == methodology.id)
                .first()
                is not None
            )
            if has_evaluations:
                return methodology

            has_ambits = (
                session.query(Ambit.id)
                .filter(Ambit.methodology_id == methodology.id)
                .first()
                is not None
            )
            has_maturity_levels = (
                session.query(MaturityLevel.id)
                .filter(MaturityLevel.methodology_id == methodology.id)
                .first()
                is not None
            )
            has_indicators = (
                session.query(Indicator.id)
                .join(Ambit, Indicator.ambit_id == Ambit.id)
                .filter(Ambit.methodology_id == methodology.id)
                .first()
                is not None
            )

            if has_ambits and has_maturity_levels and has_indicators:
                return methodology

            if has_ambits or has_maturity_levels or has_indicators:
                raise RuntimeError(
                    "Unexpected partial bootstrap methodology state; "
                    "refusing to overwrite existing catalog"
                )

            if methodology.status == MethodologyStatus.PUBLISHED and methodology.is_active is not True:
                return methodology

        catalog = load_initial_methodology_catalog()

        ambit_map: dict[int, Ambit] = {}
        for data in catalog["ambits"]:
            ambit = (
                session.query(Ambit)
                .filter(
                    Ambit.letter == data["letter"],
                    Ambit.methodology_id == methodology.id,
                )
                .first()
            )
            if not ambit:
                ambit = Ambit(
                    name=data["name"],
                    description=data["description"],
                    letter=data["letter"],
                    color=data["color"],
                    is_removable=data["is_removable"],
                    methodology_id=methodology.id,
                )
                session.add(ambit)
                session.flush()
            ambit_map[data["id"]] = ambit

        level_map: dict[int, MaturityLevel] = {}
        for data in catalog["maturity_levels"]:
            level = (
                session.query(MaturityLevel)
                .filter(
                    MaturityLevel.value == data["value"],
                    MaturityLevel.methodology_id == methodology.id,
                )
                .first()
            )
            if level:
                if methodology.status == MethodologyStatus.DRAFT:
                    level.min_score = data["min_score"]
                    level.max_score = data["max_score"]
            else:
                level = MaturityLevel(
                    name=data["name"],
                    value=data["value"],
                    description=data["description"],
                    min_score=data["min_score"],
                    max_score=data["max_score"],
                    color=data["color"],
                    is_removable=data["is_removable"],
                    methodology_id=methodology.id,
                )
                session.add(level)
                session.flush()
            level_map[data["id"]] = level

        indicator_map: dict[int, Indicator] = {}
        for data in catalog["indicators"]:
            db_ambit = ambit_map[data["ambit_id"]]
            indicator = (
                session.query(Indicator)
                .filter(
                    Indicator.ambit_id == db_ambit.id,
                    Indicator.question == data["question"],
                )
                .first()
            )
            if not indicator:
                indicator = Indicator(
                    ambit_id=db_ambit.id,
                    component_id=data["component_id"],
                    title=data["title"],
                    question=data["question"],
                )
                session.add(indicator)
                session.flush()
            indicator_map[data["id"]] = indicator

        for fb in catalog["feedback_ambit"]:
            db_ambit = ambit_map[fb["ambit_id"]]
            db_level = level_map[fb["maturity_level_id"]]
            existing_fb = (
                session.query(FeedbackAmbit)
                .filter(
                    FeedbackAmbit.ambit_id == db_ambit.id,
                    FeedbackAmbit.maturity_level_id == db_level.id,
                )
                .first()
            )
            if existing_fb:
                existing_fb.text = fb["text"]
            else:
                session.add(
                    FeedbackAmbit(
                        ambit_id=db_ambit.id,
                        maturity_level_id=db_level.id,
                        text=fb["text"],
                    )
                )

        for ans in catalog["indicator_answers"]:
            db_indicator = indicator_map[ans["indicator_id"]]
            db_level = level_map[ans["maturity_level_id"]]
            existing_ans = (
                session.query(IndicatorAnswer)
                .filter(
                    IndicatorAnswer.indicator_id == db_indicator.id,
                    IndicatorAnswer.maturity_level_id == db_level.id,
                )
                .first()
            )
            if existing_ans:
                existing_ans.text = ans["text"]
            else:
                session.add(
                    IndicatorAnswer(
                        indicator_id=db_indicator.id,
                        maturity_level_id=db_level.id,
                        text=ans["text"],
                    )
                )

        session.flush()
        MethodologyService(session)._validate_structural_readiness(methodology)

        session.commit()
        return methodology

    except Exception:
        session.rollback()
        raise

    finally:
        if owns_session:
            session.close()


if __name__ == "__main__":
    seed_database()
