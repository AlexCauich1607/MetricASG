from sqlalchemy.orm import Session

from app.database.database import SessionLocal
from app.models.ambit_model import Ambit
from app.models.evaluation_ambit_score_model import EvaluationAmbitScore
from app.models.evaluation_indicator_response_model import EvaluationIndicatorResponse
from app.models.evaluation_model import Evaluation
from app.models.feedback_ambit_model import FeedbackAmbit
from app.models.indicator_answer_model import IndicatorAnswer
from app.models.indicator_model import Indicator
from app.models.maturity_level_model import MaturityLevel
from app.models.maturity_level_score_range_model import MaturityLevelScoreRange
from app.models.methodology_model import Methodology, MethodologyStatus


INITIAL_METHODOLOGY_VERSION = "1.0.0"
INITIAL_METHODOLOGY_NAME = "Metodología ASG"


def seed_database(db: Session | None = None):
    owns_session = db is None
    session: Session = SessionLocal() if db is None else db

    try:
        methodology = (
            session.query(Methodology)
            .filter(
                Methodology.version
                == INITIAL_METHODOLOGY_VERSION
            )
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
            )

            session.add(methodology)
            session.flush()
            created_methodology = True

        # Allow initial bootstrap only when creating the methodology from scratch,
        # when it is in DRAFT, or when migration ab81f5a292c8 created the initial
        # PUBLISHED 1.0.0 shell with an empty catalog and no evaluations.
        # Preserve already-initialized PUBLISHED methodologies, ARCHIVED
        # methodologies, and all historical evaluations untouched.
        if not created_methodology and methodology.status != MethodologyStatus.DRAFT:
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
            has_evaluations = (
                session.query(Evaluation.id)
                .filter(Evaluation.methodology_id == methodology.id)
                .first()
                is not None
            )
            is_uninitialized_bootstrap = (
                methodology.version == INITIAL_METHODOLOGY_VERSION
                and methodology.name == INITIAL_METHODOLOGY_NAME
                and methodology.status == MethodologyStatus.PUBLISHED
                and methodology.is_active is True
                and not has_ambits
                and not has_maturity_levels
                and not has_evaluations
            )
            if not is_uninitialized_bootstrap:
                return methodology

        ambits_data = [
            {
                "name": "Ambiental",
                "description": "",
                "letter": "A",
                "color": "#37AB48",
                "is_removable": False,
            },
            {
                "name": "Social",
                "description": "",
                "letter": "S",
                "color": "#1565C0",
                "is_removable": False,
            },
            {
                "name": "Gobernanza",
                "description": "",
                "letter": "G",
                "color": "#4527A0",
                "is_removable": False,
            },
        ]

        for data in ambits_data:
            exists = (
                session.query(Ambit)
                .filter(
                    Ambit.letter == data["letter"],
                    Ambit.methodology_id == methodology.id,
                )
                .first()
            )

            if not exists:
                session.add(
                    Ambit(
                        **data,
                        methodology_id=methodology.id,
                    )
                )

        maturity_levels_data = [
            {
                "name": "Básico",
                "value": 6,
                "description": "",
                "min_score": 6,
                "max_score": 7.5,
                "color": "#a6074c",
                "is_removable": False,
            },
            {
                "name": "Intermedio",
                "value": 8,
                "description": "",
                "min_score": 7.5,
                "max_score": 9.5,
                "color": "#13b46e",
                "is_removable": False,
            },
            {
                "name": "Avanzado",
                "value": 10,
                "description": "",
                "min_score": 9.5,
                "max_score": 10,
                "color": "#0a4057",
                "is_removable": False,
            },
        ]

        for data in maturity_levels_data:
            existing = (
                session.query(MaturityLevel)
                .filter(
                    MaturityLevel.value == data["value"],
                    MaturityLevel.methodology_id
                    == methodology.id,
                )
                .first()
            )

            if existing:
                if methodology.status == MethodologyStatus.DRAFT:
                    existing.min_score = data["min_score"]
                    existing.max_score = data["max_score"]
            else:
                session.add(
                    MaturityLevel(
                        **data,
                        methodology_id=methodology.id,
                    )
                )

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