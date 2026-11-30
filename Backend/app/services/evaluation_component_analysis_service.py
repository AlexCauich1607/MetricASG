from collections import defaultdict

from sqlalchemy.orm import selectinload

from ..models.ambit_model import Ambit
from ..models.evaluation_model import Evaluation
from ..models.evaluation_indicator_response_model import (
    EvaluationIndicatorResponse,
)
from ..models.indicator_model import Indicator
from ..models.indicator_answer_model import IndicatorAnswer
from ..models.maturity_level_model import MaturityLevel


class EvaluationComponentAnalysisService:
    """Read-only analysis based on persisted evaluation scores."""

    def __init__(self, db):
        self.db = db

    def build(self, evaluation: Evaluation) -> dict:

        ambits = (
            self.db.query(Ambit)
            .options(
                selectinload(Ambit.components),
                selectinload(Ambit.indicators),
            )
            .filter(
                Ambit.methodology_id == evaluation.methodology_id
            )
            .order_by(Ambit.id)
            .all()
        )

        responses = (
            self.db.query(EvaluationIndicatorResponse)
            .join(
                Indicator,
                Indicator.id
                == EvaluationIndicatorResponse.indicator_id,
            )
            .join(
                Ambit,
                Ambit.id == Indicator.ambit_id,
            )
            .filter(
                EvaluationIndicatorResponse.evaluation_id
                == evaluation.id,
                Ambit.methodology_id
                == evaluation.methodology_id,
            )
            .all()
        )

        responses_by_indicator = {
            response.indicator_id: response
            for response in responses
        }

        levels = (
            self.db.query(MaturityLevel)
            .filter(
                MaturityLevel.methodology_id
                == evaluation.methodology_id
            )
            .all()
        )

        levels_by_id = {
            level.id: level for level in levels
        }

        answer_ids = {
            response.indicator_answer_id
            for response in responses
            if response.indicator_answer_id is not None
        }

        answers_by_id = {}

        if answer_ids:

            answers = (
                self.db.query(IndicatorAnswer)
                .join(
                    Indicator,
                    Indicator.id == IndicatorAnswer.indicator_id,
                )
                .join(
                    Ambit,
                    Ambit.id == Indicator.ambit_id,
                )
                .filter(
                    IndicatorAnswer.id.in_(answer_ids),
                    Ambit.methodology_id
                    == evaluation.methodology_id,
                )
                .all()
            )

            answers_by_id = {
                answer.id: answer
                for answer in answers
            }

        result = {}

        for ambit in ambits:

            components = sorted(
                ambit.components,
                key=lambda item: (
                    item.display_order,
                    item.id,
                ),
            )

            component_ids = {
                component.id for component in components
            }

            grouped = defaultdict(list)

            unassigned = []

            for indicator in sorted(
                ambit.indicators,
                key=lambda item: item.id,
            ):

                indicator_result = self._build_indicator(
                    indicator,
                    responses_by_indicator,
                    levels_by_id,
                    answers_by_id,
                )

                if indicator.component_id in component_ids:
                    grouped[indicator.component_id].append(
                        indicator_result
                    )
                else:
                    unassigned.append(indicator_result)

            component_results = []

            for component in components:

                indicators = grouped[component.id]

                scores = [
                    item["score"]
                    for item in indicators
                    if item["score"] is not None
                ]

                component_results.append({
                    "component_id": component.id,
                    "name": component.name,
                    "description": component.description,
                    "display_order": component.display_order,
                    "score": (
                        sum(scores) / len(scores)
                        if scores else None
                    ),
                    "indicator_count": len(indicators),
                    "answered_count": len(scores),
                    "indicators": indicators,
                })

            result[ambit.id] = {
                "components": component_results,
                "unassigned_indicators": unassigned,
            }

        return result

    @staticmethod
    def _build_indicator(
        indicator,
        responses_by_indicator,
        levels_by_id,
        answers_by_id,
    ) -> dict:

        response = responses_by_indicator.get(indicator.id)

        level = (
            levels_by_id.get(response.maturity_level_id)
            if response is not None
            else None
        )

        answer = (
            answers_by_id.get(response.indicator_answer_id)
            if response is not None
            else None
        )

        if answer is not None and (
            answer.indicator_id != indicator.id
            or answer.maturity_level_id
            != response.maturity_level_id
        ):
            answer = None

        return {
            "indicator_id": indicator.id,
            "title": indicator.title,
            "question": indicator.question,
            "score": (
                response.score
                if response is not None
                else None
            ),
            "maturity_level_id": (
                response.maturity_level_id
                if response is not None
                else None
            ),
            "maturity_level": (
                level.name if level else None
            ),
            "maturity_color": (
                level.color if level else None
            ),
            "indicator_answer_id": (
                response.indicator_answer_id
                if response is not None
                else None
            ),
            "answer_text": (
                answer.text if answer else None
            ),
        }
