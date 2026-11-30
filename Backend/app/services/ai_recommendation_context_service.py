
from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from app.models.ai_recommendation_request import (
    AIRecommendationConstraints,
    AIRecommendationRequest,
)
from app.models.evaluation_indicator_response_model import (
    EvaluationIndicatorResponse,
)
from app.models.evaluation_model import Evaluation
from app.models.ai_recommendation_model import AIRecommendation
from app.models.indicator_answer_model import IndicatorAnswer
from app.models.ambit_model import Ambit
from app.models.indicator_model import Indicator
from app.models.maturity_level_model import MaturityLevel
from app.services.evaluations_service import EvaluationService
from app.services.ai_recommendation_gap_service import (
    AIRecommendationGapService,
)
from app.services.improvement_action_service import (
    ImprovementActionService,
)

class AIRecommendationContextService:
    """Construye el contexto autorizado para recomendaciones ASG."""

    def __init__(self, db: Session):
        self.db = db

    def _load_previous_recommendations(
        self,
        evaluation_id: int,
    ) -> list[dict]:
        """Load proposal history after evaluation authorization."""

        recommendations = (
            self.db.query(AIRecommendation)
            .filter(
                AIRecommendation.evaluation_id == evaluation_id
            )
            .order_by(AIRecommendation.id)
            .all()
        )

        return [
            {
                "id": recommendation.id,
                "indicator_id": recommendation.indicator_id,
                "gap_description": recommendation.gap_description,
                "title": recommendation.title,
                "description": recommendation.description,
                "priority": recommendation.priority.value,
                "status": recommendation.status.value,
            }
            for recommendation in recommendations
        ]

    def build_context(
        self,
        evaluation_id: int,
        user_id: int,
        constraints: AIRecommendationConstraints | None = None,
    ) -> AIRecommendationRequest:
        # Validar autorización y recuperar resultados oficiales.
        results = EvaluationService(self.db).get_results_by_id(
            evaluation_id=evaluation_id,
            user_id=user_id,
        )

        evaluation = self.db.get(Evaluation, evaluation_id)

        if (
            evaluation is None
            or evaluation.methodology is None
            or results["global_score"] is None
            or not results["global_maturity_level"]
            or not results["ambits"]
            or any(
                ambit["score"] is None
                or not ambit["maturity_level"]
                for ambit in results["ambits"]
            )
        ):
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Evaluation results are incomplete for AI recommendations",
            )

        # Obtener acciones existentes con autorización.
        actions = ImprovementActionService(self.db).list_actions(
            evaluation_id=evaluation_id,
            user_id=user_id,
        )

        # Recuperar únicamente los indicadores asociados a las brechas.
        indicator_ids = {
            action.indicator_id
            for action in actions
            if action.indicator_id is not None
        }

        # Include evaluated indicators even when no action exists.
        evaluated_indicator_ids = set()

        for ambit in results["ambits"]:
            for component in ambit.get("components") or []:
                for raw in component["indicators"]:
                    evaluated_indicator_ids.add(
                        raw["indicator_id"]
                    )

            for raw in ambit.get("unassigned_indicators") or []:
                evaluated_indicator_ids.add(
                    raw["indicator_id"]
                )

        indicator_ids.update(evaluated_indicator_ids)

        indicators = {}
        responses = {}
        answers = {}
        maturity_levels = {}

        if indicator_ids:
            indicator_records = (
                self.db.query(Indicator)
                .join(Ambit, Indicator.ambit_id == Ambit.id)
                .filter(
                    Indicator.id.in_(indicator_ids),
                    Ambit.methodology_id == evaluation.methodology_id,
                )
                .all()
            )

            indicators = {
                indicator.id: indicator
                for indicator in indicator_records
            }

            response_records = (
                self.db.query(EvaluationIndicatorResponse)
                .filter(
                    EvaluationIndicatorResponse.evaluation_id
                    == evaluation_id,
                    EvaluationIndicatorResponse.indicator_id.in_(
                        indicator_ids
                    ),
                )
                .all()
            )

            responses = {
                response.indicator_id: response
                for response in response_records
            }

            answer_ids = {
                response.indicator_answer_id
                for response in response_records
                if response.indicator_answer_id is not None
            }

            if answer_ids:
                answer_records = (
                    self.db.query(IndicatorAnswer)
                    .filter(IndicatorAnswer.id.in_(answer_ids))
                    .all()
                )

                answers = {
                    answer.id: answer
                    for answer in answer_records
                }

            # The full historical scale is required to identify
            # the maximum attainable maturity.
            maturity_records = (
                self.db.query(MaturityLevel)
                .filter(
                    MaturityLevel.methodology_id
                    == evaluation.methodology_id,
                )
                .all()
            )

            maturity_levels = {
                maturity.id: maturity
                for maturity in maturity_records
            }


        # Reuse the authorized methodological presentation.
        # These fields provide context only: no score recalculation.
        indicator_context = {}

        def register_indicator(raw, ambit, component=None):
            indicator_id = raw["indicator_id"]

            if indicator_id not in indicator_ids:
                return

            if indicator_id in indicator_context:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="Duplicate indicator in evaluation context",
                )

            title = raw.get("title")

            indicator_context[indicator_id] = {
                "indicator_title": (
                    title.strip() or None
                    if isinstance(title, str)
                    else None
                ),
                "indicator_score": raw.get("score"),
                "ambit_id": ambit["ambit_id"],
                "ambit_name": ambit["ambit_name"],
                "component_id": (
                    component["component_id"]
                    if component is not None else None
                ),
                "component_name": (
                    component["name"]
                    if component is not None else None
                ),
                "component_description": (
                    component.get("description")
                    if component is not None else None
                ),
            }

        for ambit in results["ambits"]:
            for component in ambit.get("components") or []:
                for raw in component["indicators"]:
                    register_indicator(
                        raw, ambit, component
                    )

            for raw in ambit.get("unassigned_indicators") or []:
                register_indicator(raw, ambit)

        gaps = []

        for action in actions:
            indicator = indicators.get(action.indicator_id)
            response = responses.get(action.indicator_id)

            answer = (
                answers.get(response.indicator_answer_id)
                if response is not None
                else None
            )

            maturity = (
                maturity_levels.get(response.maturity_level_id)
                if response is not None
                else None
            )

            # Validar consistencia de las relaciones metodológicas.
            if action.indicator_id is not None:
                if (
                    indicator is None
                    or response is None
                    or maturity is None
                    or (
                        response.indicator_answer_id is not None
                        and answer is None
                    )
                    or (
                        answer is not None
                        and (
                            answer.indicator_id != action.indicator_id
                            or answer.maturity_level_id
                            != response.maturity_level_id
                        )
                    )
                ):
                    raise HTTPException(
                        status_code=status.HTTP_409_CONFLICT,
                        detail=(
                            "Inconsistent indicator methodology "
                            "for AI recommendations"
                        ),
                    )

            metadata = indicator_context.get(
                action.indicator_id, {}
            )

            if indicator is not None and metadata:
                if (
                    metadata["ambit_id"]
                    != indicator.ambit_id
                    or metadata["indicator_score"]
                    != response.score
                ):
                    raise HTTPException(
                        status_code=status.HTTP_409_CONFLICT,
                        detail=(
                            "Inconsistent enriched indicator "
                            "evaluation context"
                        ),
                    )

            gaps.append({
                **metadata,
                "indicator_id": action.indicator_id,
                "indicator_question": (
                    indicator.question if indicator else None
                ),
                "indicator_answer": (
                    answer.text if answer and answer.text else None
                ),
                "maturity_level": (
                    maturity.name if maturity else None
                ),
                "description": action.gap_description,
                "priority": action.priority.value,
            })

        # Detect analytical opportunities independently of
        # manually registered improvement actions.
        if evaluated_indicator_ids:
            maturity_values = tuple(
                level.value
                for level in maturity_levels.values()
            )

            if not maturity_values:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="Evaluation maturity levels are unavailable",
                )

            maximum_maturity = max(maturity_values)

            for indicator_id in sorted(evaluated_indicator_ids):
                indicator = indicators.get(indicator_id)
                response = responses.get(indicator_id)
                metadata = indicator_context.get(indicator_id)

                if (
                    indicator is None
                    or response is None
                    or metadata is None
                ):
                    raise HTTPException(
                        status_code=status.HTTP_409_CONFLICT,
                        detail="Incomplete evaluated indicator context",
                    )

                maturity = maturity_levels.get(
                    response.maturity_level_id
                )

                answer = (
                    answers.get(response.indicator_answer_id)
                    if response.indicator_answer_id is not None
                    else None
                )

                if (
                    maturity is None
                    or response.score != maturity.value
                    or metadata["ambit_id"] != indicator.ambit_id
                    or metadata["indicator_score"] != response.score
                    or (
                        response.indicator_answer_id is not None
                        and answer is None
                    )
                    or (
                        answer is not None
                        and (
                            answer.indicator_id != indicator_id
                            or answer.maturity_level_id
                            != response.maturity_level_id
                        )
                    )
                ):
                    raise HTTPException(
                        status_code=status.HTTP_409_CONFLICT,
                        detail=(
                            "Inconsistent historical indicator "
                            "context for AI recommendations"
                        ),
                    )

                try:
                    priority = AIRecommendationGapService.classify(
                        score=response.score,
                        maturity_values=maturity_values,
                    )
                except ValueError:
                    raise HTTPException(
                        status_code=status.HTTP_409_CONFLICT,
                        detail="Invalid indicator maturity scale",
                    ) from None

                if priority is None:
                    continue

                gap_description = (
                    f"El indicador presenta un nivel de madurez "
                    f"{maturity.name} ({response.score}), inferior "
                    f"al valor maximo metodologico "
                    f"({maximum_maturity})."
                )

                gaps.append({
                    **metadata,
                    "indicator_id": indicator_id,
                    "indicator_question": indicator.question,
                    "indicator_answer": (
                        answer.text
                        if answer is not None and answer.text
                        else None
                    ),
                    "maturity_level": maturity.name,
                    "description": gap_description,
                    "priority": priority,
                })

        # Preserve manual gaps and avoid identical context entries.
        unique_gaps = {}

        for gap in gaps:
            key = (
                gap["indicator_id"],
                gap["description"],
                gap["priority"],
            )
            unique_gaps.setdefault(key, gap)

        gaps = list(unique_gaps.values())

        return AIRecommendationRequest.model_validate({
            "evaluation": {
                "id": evaluation.id,
                "date": evaluation.date,
                "methodology": {
                    "id": evaluation.methodology.id,
                    "name": evaluation.methodology.name,
                    "version": evaluation.methodology.version,
                },
            },
            "global_result": {
                "score": results["global_score"],
                "maturity_level": results["global_maturity_level"],
            },
            "ambits": [
                {
                    "id": ambit["ambit_id"],
                    "name": ambit["ambit_name"],
                    "score": ambit["score"],
                    "maturity_level": ambit["maturity_level"],
                    "feedback": ambit["feedback"],
                }
                for ambit in results["ambits"]
            ],
            "gaps": gaps,
            "existing_actions": [
                {
                    "id": action.id,
                    "indicator_id": action.indicator_id,
                    "description": action.description,
                    "priority": action.priority.value,
                    "status": action.status.value,
                    "target_date": action.target_date,
                }
                for action in actions
            ],
            "previous_recommendations": (
                self._load_previous_recommendations(
                    evaluation_id
                )
            ),
            "constraints": (
                constraints.model_dump()
                if constraints is not None
                else {}
            ),
        })
