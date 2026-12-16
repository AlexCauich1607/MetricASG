
import json
import logging

from fastapi import HTTPException, status
from pydantic import ValidationError

from app.models.ai_recommendation_request import (
    AIRecommendationRequest,
)
from app.models.ai_recommendation_response import (
    AIRecommendationResponse,
)


from app.services.ai_recommendation_deduplication_service import (
    AIRecommendationDeduplicationService,
)


logger = logging.getLogger(__name__)


class AIRecommendationValidationService:
    """Valida las recomendaciones generadas contra el contexto ASG."""

    def validate(
        self,
        raw_response: str,
        context: AIRecommendationRequest,
    ) -> AIRecommendationResponse:
        try:
            payload = json.loads(raw_response)

            if (
                not isinstance(payload, dict)
                or "recommendations" not in payload
            ):
                raise ValueError("Missing recommendations")

            response = AIRecommendationResponse.model_validate(
                payload
            )

        except json.JSONDecodeError as exc:
            logger.warning(
                "AI_RECOMMENDATION_JSON_ERROR "
                "evaluation_id=%s line=%s column=%s "
                "response_length=%s markdown_fence=%s",
                context.evaluation.id,
                exc.lineno,
                exc.colno,
                len(raw_response),
                raw_response.strip().startswith("```"),
            )

            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                detail="Invalid AI recommendation response",
            ) from None

        except ValidationError as exc:
            safe_errors = [
                {
                    "type": error["type"],
                    "location": [
                        part if isinstance(part, int)
                        else part if part in {
                            "recommendations",
                            "indicator_id",
                            "gap_description",
                            "title",
                            "description",
                            "justification",
                            "priority",
                        }
                        else "<unknown>"
                        for part in error["loc"]
                    ],
                }
                for error in exc.errors(
                    include_input=False,
                    include_context=False,
                    include_url=False,
                )
            ]

            logger.warning(
                "AI_RECOMMENDATION_SCHEMA_ERROR "
                "evaluation_id=%s errors=%s",
                context.evaluation.id,
                safe_errors,
            )

            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                detail="Invalid AI recommendation response",
            ) from None

        except (ValueError, TypeError) as exc:
            logger.warning(
                "AI_RECOMMENDATION_STRUCTURE_ERROR "
                "evaluation_id=%s error_type=%s",
                context.evaluation.id,
                type(exc).__name__,
            )

            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                detail="Invalid AI recommendation response",
            ) from None

        allowed_gaps = {
            (
                gap.indicator_id,
                gap.description,
                gap.priority,
            )
            for gap in context.gaps
        }

        seen_recommendations = set()

        for recommendation in response.recommendations:
            gap_key = (
                recommendation.indicator_id,
                recommendation.gap_description,
                recommendation.priority,
            )

            if gap_key not in allowed_gaps:
                raise HTTPException(
                    status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                    detail=(
                        "AI recommendation does not match "
                        "an authorized evaluation gap"
                    ),
                )

            recommendation_key = (
                AIRecommendationDeduplicationService.build_key(
                    indicator_id=recommendation.indicator_id,
                    title=recommendation.title,
                    description=recommendation.description,
                )
            )

            if recommendation_key in seen_recommendations:
                raise HTTPException(
                    status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                    detail="Duplicate AI recommendation",
                )

            seen_recommendations.add(recommendation_key)


        if not context.gaps and response.recommendations:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                detail=(
                    "AI recommendations require "
                    "registered evaluation gaps"
                ),
            )

        return response
