from fastapi import HTTPException, status
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session
from app.core.roles import CompanyRole

from app.models.ai_recommendation_model import AIRecommendation
from app.models.evaluation_model import Evaluation
from app.services.ai_recommendation_deduplication_service import (
    AIRecommendationDeduplicationService,
)
from app.models.ai_recommendation_request import AIRecommendationRequest
from app.models.ai_recommendation_response import AIRecommendationResponse
from app.services.improvement_action_service import ImprovementActionService
from app.services.ai_recommendation_validation_service import (
    AIRecommendationValidationService,
)
from app.services.audit_service import AuditService
from app.models.improvement_action_model import ImprovementPriority

class AIRecommendationPersistenceService:
    """Almacena propuestas validadas pendientes de revisión."""

    def __init__(self, db: Session):
        self.db = db

    def save_recommendations(
        self,
        *,
        evaluation_id: int,
        user_id: int,
        context: AIRecommendationRequest,
        response: AIRecommendationResponse,
    ) -> list[AIRecommendation]:

        if context.evaluation.id != evaluation_id:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                detail="Evaluation context mismatch",
            )

        action_service = ImprovementActionService(self.db)

        evaluation = action_service.get_evaluation_or_error(
            evaluation_id=evaluation_id,
            user_id=user_id,
            allowed_roles=(
                CompanyRole.COMPANY_ADMIN,
                CompanyRole.ASG_MANAGER,
            ),
        )

        action_service.validate_evaluation_completed(evaluation)

        validated_response = AIRecommendationValidationService().validate(
            raw_response=response.model_dump_json(),
            context=context,
        )

        saved = []

        try:
            if not validated_response.recommendations:
                self.db.commit()
                return saved

            # Serialize AI recommendation persistence for this
            # evaluation. Provider calls occur outside this lock.
            locked_evaluation = (
                self.db.query(Evaluation)
                .filter(Evaluation.id == evaluation_id)
                .populate_existing()
                .with_for_update()
                .first()
            )

            if locked_evaluation is None:
                raise HTTPException(
                    status_code=status.HTTP_404_NOT_FOUND,
                    detail="Evaluation not found",
                )

            # Recheck authorization and completion after acquiring
            # the lock, rather than relying on the earlier snapshot.
            evaluation = action_service.get_evaluation_or_error(
                evaluation_id=evaluation_id,
                user_id=user_id,
                allowed_roles=(
                    CompanyRole.COMPANY_ADMIN,
                    CompanyRole.ASG_MANAGER,
                ),
            )

            action_service.validate_evaluation_completed(evaluation)

            previous_recommendations = (
                self.db.query(AIRecommendation)
                .filter(
                    AIRecommendation.evaluation_id == evaluation_id
                )
                .all()
            )

            existing_keys = {
                AIRecommendationDeduplicationService.build_key(
                    indicator_id=recommendation.indicator_id,
                    title=recommendation.title,
                    description=recommendation.description,
                )
                for recommendation in previous_recommendations
            }

            for proposal in validated_response.recommendations:
                proposal_key = (
                    AIRecommendationDeduplicationService.build_key(
                        indicator_id=proposal.indicator_id,
                        title=proposal.title,
                        description=proposal.description,
                    )
                )

                if proposal_key in existing_keys:
                    continue

                existing_keys.add(proposal_key)

                recommendation = AIRecommendation(
                    evaluation_id=evaluation_id,
                    indicator_id=proposal.indicator_id,
                    gap_description=proposal.gap_description,
                    title=proposal.title,
                    description=proposal.description,
                    justification=proposal.justification,
                    priority=ImprovementPriority(proposal.priority),
                )

                self.db.add(recommendation)
                saved.append(recommendation)

            self.db.flush()

            for recommendation in saved:
                AuditService.record(
                    db=self.db,
                    action="ai_recommendation.generated",
                    resource_type="ai_recommendation",
                    resource_id=recommendation.id,
                    actor_id=user_id,
                    company_id=evaluation.company_id,
                    context={
                        "evaluation_id": evaluation_id,
                        "indicator_id": recommendation.indicator_id,
                        "gap_description": recommendation.gap_description,
                        "title": recommendation.title,
                        "description": recommendation.description,
                        "justification": recommendation.justification,
                        "priority": recommendation.priority.value,
                        "status": recommendation.status.value,
                    },
                )

            self.db.commit()

            for recommendation in saved:
                self.db.refresh(recommendation)

            return saved

        except (HTTPException, SQLAlchemyError):
            self.db.rollback()
            raise
