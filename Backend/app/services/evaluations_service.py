from collections import defaultdict
from datetime import date
from fastapi import HTTPException
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.orm import selectinload, joinedload

from dateutil.relativedelta import relativedelta

from ..models.feedback_ambit_model import FeedbackAmbit

from ..models.user_model import User

from ..models.evaluation_evidence_model import EvaluationEvidence, EvidenceType

from ..models.evaluation_ambit_score_model import EvaluationAmbitScore
from ..models.evaluation_indicator_response_model import EvaluationIndicatorResponse
from ..models.evaluation_model import Evaluation, EvaluationStatus
from ..models.ambit_model import Ambit;
from ..models.indicator_model import Indicator;
from ..models.indicator_answer_model import IndicatorAnswer;
from ..models.maturity_level_model import MaturityLevel;
from ..services.evidence_storage_service import EvidenceStorageService
from ..services.methodology_service import MethodologyService
from ..models.methodology_model import Methodology
from ..models.company_model import Company
from ..models.company_membership_model import (
    CompanyMembership,
    CompanyMembershipStatus,
)
from app.core.company_permissions import require_company_role
from app.core.roles import CompanyRole
from app.services.audit_service import AuditService

from ..services.evaluation_component_analysis_service import (
    EvaluationComponentAnalysisService,
)


class EvaluationService:

    def __init__(self, db):
        self.db = db

    def _lock_company_for_evaluation(
        self,
        company_id: int,
    ) -> Company:
        company = (
            self.db.query(Company)
            .filter(
                Company.id == company_id,
                Company.active.is_(True),
            )
            .with_for_update()
            .first()
        )

        if company is None:
            raise HTTPException(
                status_code=404,
                detail="Company not found or inactive",
            )

        if company.biannual_evaluation:
            next_evaluation = company.next_evaluation

            if (
                next_evaluation is None
                or next_evaluation.date() > date.today()
            ):
                raise HTTPException(
                    status_code=409,
                    detail=(
                        "The company is not yet eligible "
                        "for a new evaluation cycle"
                    ),
                )

        return company

    def _resolve_company_id(
        self,
        user_id: int,
        company_id: int | None = None,
    ) -> int:
        query = (
            self.db.query(CompanyMembership)
            .join(
                Company,
                CompanyMembership.company_id == Company.id,
            )
            .filter(
                CompanyMembership.user_id == user_id,
                CompanyMembership.status == CompanyMembershipStatus.ACTIVE,
                Company.active.is_(True),
            )
        )

        if company_id is not None:
            membership = query.filter(
                CompanyMembership.company_id == company_id
            ).first()

            if membership is None:
                raise HTTPException(
                    status_code=403,
                    detail="User does not have an active membership in this company",
                )

            return membership.company_id

        memberships = query.limit(2).all()

        if not memberships:
            raise HTTPException(
                status_code=403,
                detail="User does not have an active company membership",
            )

        if len(memberships) > 1:
            raise HTTPException(
                status_code=400,
                detail="Company selection is required",
            )

        return memberships[0].company_id

    def get_structure(self):
        methodology = MethodologyService(self.db).get_active()

        ambits = (
            self.db.query(Ambit)
            .options(
                selectinload(Ambit.components),
                selectinload(Ambit.indicators)
                .selectinload(Indicator.answers),
            )
            .filter(Ambit.methodology_id == methodology.id)
            .order_by(Ambit.id)
            .all()
        )

        maturity_levels = (
            self.db.query(MaturityLevel)
            .filter(
                MaturityLevel.methodology_id == methodology.id
            )
            .order_by(MaturityLevel.value, MaturityLevel.id)
            .all()
        )

        levels_by_id = {
            level.id: level
            for level in maturity_levels
        }

        result = {
            "methodology_id": methodology.id,
            "methodology_version": methodology.version,
            "ambits": [],
        }

        for ambit in ambits:

            components = sorted(
                ambit.components,
                key=lambda item: (
                    item.display_order,
                    item.id,
                ),
            )

            component_positions = {
                component.id: position
                for position, component in enumerate(components)
            }

            ambit_data = {
                "id": ambit.id,
                "name": ambit.name,
                "letter": ambit.letter,
                "color": ambit.color,
                "components": [
                    {
                        "id": component.id,
                        "ambit_id": component.ambit_id,
                        "name": component.name,
                        "description": component.description,
                        "display_order": component.display_order,
                    }
                    for component in components
                ],
                "indicators": [],
            }

            indicators = sorted(
                ambit.indicators,
                key=lambda indicator: (
                    component_positions.get(
                        indicator.component_id,
                        len(components),
                    ),
                    indicator.id,
                ),
            )

            for indicator in indicators:

                indicator_data = {
                    "id": indicator.id,
                    "title": indicator.title,
                    "question": indicator.question,
                    "component_id": indicator.component_id,
                    "answers": [],
                }

                for answer in indicator.answers:

                    level = levels_by_id.get(
                        answer.maturity_level_id
                    )

                    indicator_data["answers"].append({
                        "id": answer.id,
                        "maturity_level_id":
                            answer.maturity_level_id,
                        "maturity_name":
                            level.name if level else None,
                        "value":
                            level.value if level else None,
                        "text": answer.text,
                    })

                indicator_data["answers"].sort(
                    key=lambda item: (
                        item["value"] is None,
                        item["value"]
                        if item["value"] is not None
                        else 0,
                        item["id"],
                    )
                )

                ambit_data["indicators"].append(
                    indicator_data
                )

            result["ambits"].append(ambit_data)

        return result

    def save_draft(
        self,
        payload: dict,
        user_id: int,
        storage: EvidenceStorageService | None = None,
    ):
        responses = payload["responses"]

        user = self.db.query(User).filter(User.id == user_id).first()
        if not user:
            raise HTTPException(404, "User not found")

        company_id = self._resolve_company_id(
            user_id=user_id,
            company_id=payload.get("company_id"),
        )

        require_company_role(
            self.db,
            user,
            company_id,
            CompanyRole.COMPANY_ADMIN,
            CompanyRole.ASG_MANAGER,
            CompanyRole.COLLABORATOR,
        )

        methodology = MethodologyService(self.db).get_active()

        self.validate_duplicate_indicators(responses)

        validated_responses = []

        for r in responses:
            indicator = self.get_indicator_or_error(
                r["indicator_id"],
                methodology.id,
            )

            answer = self.get_indicator_answer_or_error(
                r["indicator_answer_id"]
            )

            self.validate_answer_belongs_to_indicator(
                indicator,
                answer,
            )

            maturity = self.get_maturity_level_or_error(
                answer.maturity_level_id,
                answer.id,
                methodology.id,
            )

            validated_responses.append(
                {
                    "indicator_id": indicator.id,
                    "indicator_answer_id": answer.id,
                    "maturity_level_id": maturity.id,
                    "score": maturity.value,
                }
            )

        files_to_delete: list[str] = []

        try:
            self._lock_company_for_evaluation(company_id)

            evaluation = (
                self.db.query(Evaluation)
                .filter(
                    Evaluation.user_id == user_id,
                    Evaluation.company_id == company_id,
                    Evaluation.methodology_id == methodology.id,
                    Evaluation.status == EvaluationStatus.DRAFT,
                )
                .with_for_update()
                .first()
            )

            if not evaluation:
                evaluation = Evaluation(
                    user_id=user_id,
                    company_id=company_id,
                    methodology_id=methodology.id,
                    date=date.today(),
                    status=EvaluationStatus.DRAFT,
                )
                self.db.add(evaluation)
                self.db.flush()
            else:
                evaluation.global_score = None
                evaluation.global_maturity_level_id = None

                self.db.query(EvaluationAmbitScore).filter(
                    EvaluationAmbitScore.evaluation_id == evaluation.id
                ).delete(synchronize_session=False)

            existing_responses = {
                response.indicator_id: response
                for response in (
                    self.db.query(EvaluationIndicatorResponse)
                    .filter(
                        EvaluationIndicatorResponse.evaluation_id == evaluation.id
                    )
                    .all()
                )
            }

            submitted_indicator_ids = set()

            for r in validated_responses:
                indicator_id = r["indicator_id"]
                submitted_indicator_ids.add(indicator_id)

                response = existing_responses.get(indicator_id)

                if response is None:
                    response = EvaluationIndicatorResponse(
                        evaluation_id=evaluation.id,
                        indicator_id=indicator_id,
                        indicator_answer_id=r["indicator_answer_id"],
                        maturity_level_id=r["maturity_level_id"],
                        score=r["score"],
                    )

                    self.db.add(response)

                elif response.indicator_answer_id != r["indicator_answer_id"]:
                    response.indicator_answer_id = r["indicator_answer_id"]
                    response.maturity_level_id = r["maturity_level_id"]
                    response.score = r["score"]


            for indicator_id, response in existing_responses.items():
                if indicator_id not in submitted_indicator_ids:
                    evidence_query = self.db.query(
                        EvaluationEvidence
                    ).filter(
                        EvaluationEvidence.evaluation_id == evaluation.id,
                        EvaluationEvidence.indicator_id == indicator_id,
                    )

                    file_evidences = evidence_query.filter(
                        EvaluationEvidence.type == EvidenceType.FILE,
                        EvaluationEvidence.storage_key.isnot(None),
                    ).all()

                    files_to_delete.extend(
                        evidence.storage_key
                        for evidence in file_evidences
                    )
                    if files_to_delete and storage is None:
                        raise RuntimeError(
                            "Evidence storage is required to clean up deleted files"
                        )

                    evidence_query.delete(
                        synchronize_session=False
                    )

                    self.db.delete(response)

            self.db.commit()

        except IntegrityError as exc:
            self.db.rollback()

            if (
                getattr(exc.orig, "diag", None)
                and exc.orig.diag.constraint_name
                == "uq_evaluations_company_user_methodology_draft"
            ):
                raise HTTPException(
                    status_code=409,
                    detail="The evaluation draft was modified concurrently. Please retry.",
                ) from exc

            raise

        except SQLAlchemyError:
            self.db.rollback()
            raise

        except Exception:
            self.db.rollback()
            raise

        # La transacción de PostgreSQL ya fue confirmada.
        # Los archivos físicos solamente se eliminan después del commit.
        if files_to_delete:
            if storage is None:
                raise RuntimeError(
                    "Evidence storage is required to clean up deleted files"
                )

            for storage_key in files_to_delete:
                try:
                    storage.delete_file(storage_key)
                except FileNotFoundError:
                    pass

        return {
            "evaluation_id": evaluation.id,
            "status": evaluation.status.value,
        }


    def get_draft(
        self,
        user_id: int,
        company_id: int | None = None,
    ):
        user = self.db.query(User).filter(
            User.id == user_id
        ).first()

        if not user:
            raise HTTPException(
                status_code=404,
                detail="User not found"
            )

        company_id = self._resolve_company_id(
            user_id=user_id,
            company_id=company_id,
        )

        require_company_role(
            self.db,
            user,
            company_id,
            CompanyRole.COMPANY_ADMIN,
            CompanyRole.ASG_MANAGER,
            CompanyRole.COLLABORATOR,
        )

        methodology = MethodologyService(self.db).get_active()

        evaluation = (
            self.db.query(Evaluation)
            .filter(
                Evaluation.user_id == user_id,
                Evaluation.company_id == company_id,
                Evaluation.methodology_id == methodology.id,
                Evaluation.status == EvaluationStatus.DRAFT,
            )
            .first()
        )

        if not evaluation:
            return None

        responses = (
            self.db.query(EvaluationIndicatorResponse)
            .filter(
                EvaluationIndicatorResponse.evaluation_id == evaluation.id
            )
            .order_by(EvaluationIndicatorResponse.indicator_id)
            .all()
        )

        return {
            "evaluation_id": evaluation.id,
            "status": evaluation.status.value,
            "responses": [
                {
                    "indicator_id": response.indicator_id,
                    "indicator_answer_id": response.indicator_answer_id,
                }
                for response in responses
            ],
        }

    def submit_evaluation(self, payload: dict, user_id: int):
        responses = payload["responses"]
        user = self.db.query(User).filter(User.id == user_id).first()
        if not user:
            raise HTTPException(404, "User not found")

        company_id = self._resolve_company_id(
            user_id=user_id,
            company_id=payload.get("company_id"),
        )

        require_company_role(
            self.db,
            user,
            company_id,
            CompanyRole.COMPANY_ADMIN,
            CompanyRole.ASG_MANAGER,
        )

        methodology = MethodologyService(self.db).get_active()

        self.validate_duplicate_indicators(responses)
        self.validate_evaluation_completeness(
            responses,
            methodology.id,
        )

        try:
            company = self._lock_company_for_evaluation(company_id)

            evaluation = (
                self.db.query(Evaluation)
                .filter(
                    Evaluation.user_id == user_id,
                    Evaluation.company_id == company_id,
                    Evaluation.methodology_id == methodology.id,
                    Evaluation.status == EvaluationStatus.DRAFT,
                )
                .with_for_update()
                .first()
            )

            if evaluation is None:
                evaluation = Evaluation(
                    user_id=user_id,
                    company_id=company_id,
                    methodology_id=methodology.id,
                    date=date.today(),
                    status=EvaluationStatus.COMPLETED,
                )

                self.db.add(evaluation)
                self.db.flush()
            else:
                self.db.query(EvaluationIndicatorResponse).filter(
                    EvaluationIndicatorResponse.evaluation_id == evaluation.id
                ).delete(synchronize_session=False)

                self.db.query(EvaluationAmbitScore).filter(
                    EvaluationAmbitScore.evaluation_id == evaluation.id
                ).delete(synchronize_session=False)


            ambit_scores = defaultdict(list)


            for r in responses:
                indicator = self.get_indicator_or_error(r["indicator_id"],
                    methodology.id,
                )
                answer = self.get_indicator_answer_or_error(
                    r["indicator_answer_id"]
                )

                self.validate_answer_belongs_to_indicator(
                    indicator,
                    answer
                )

                maturity = self.get_maturity_level_or_error(
                    answer.maturity_level_id,
                    answer.id,
                    methodology.id
                )

                response = EvaluationIndicatorResponse(
                    evaluation_id=evaluation.id,
                    indicator_id=indicator.id,
                    indicator_answer_id=answer.id,
                    maturity_level_id=maturity.id,
                    score=maturity.value,
                )

                self.db.add(response)

                ambit_scores[indicator.ambit_id].append(maturity.value)


            global_scores = []


            for ambit_id, scores in ambit_scores.items():
                avg_score = self.calculate_ambit_score(scores)
                maturity_level = self.get_maturity_level_for_score(
                    avg_score,
                    methodology.id,
                )
                ambit_score = EvaluationAmbitScore(
                    evaluation_id=evaluation.id,
                    ambit_id=ambit_id,
                    score=avg_score,
                    maturity_level_id = maturity_level.id,
                )

                self.db.add(ambit_score)
                global_scores.append(avg_score)


            evaluation.global_score = self.calculate_global_score(
                global_scores
            )

            global_maturity_level = self.get_maturity_level_for_score(
                evaluation.global_score,
                methodology.id,
            )

            evaluation.global_maturity_level_id = global_maturity_level.id

            # Registrar la fecha efectiva de finalización.
            completed_date = date.today()
            evaluation.date = completed_date
            evaluation.status = EvaluationStatus.COMPLETED

            # El estado pertenece a la empresa, no al usuario.
            company.biannual_evaluation = True
            company.next_evaluation = (
                completed_date + relativedelta(months=6)
            )

            AuditService.record(
                db=self.db,
                action="evaluation.submitted",
                resource_type="evaluation",
                resource_id=evaluation.id,
                actor_id=user_id,
                company_id=company_id,
                context={
                    "methodology_id": methodology.id,
                },
            )

            self.db.commit()

        except Exception:
            self.db.rollback()
            raise

        return {
            "evaluation_id": evaluation.id,
            "global_score": evaluation.global_score,
            "global_maturity_level_id": evaluation.global_maturity_level_id,
            "status": evaluation.status.value,
        }

    def get_latest_results(
        self,
        user_id: int,
        company_id: int | None = None,
    ):
        resolved_company_id = self._resolve_company_id(
            user_id=user_id,
            company_id=company_id,
        )

        evaluation = (
            self.db.query(Evaluation)
            .filter(
                Evaluation.company_id == resolved_company_id,
                Evaluation.status == EvaluationStatus.COMPLETED,
            )
            .order_by(Evaluation.id.desc())
            .first()
        )

        if evaluation is None:
            raise HTTPException(
                status_code=404,
                detail="No evaluations found",
            )

        return self._build_evaluation_results(evaluation)


    def get_results_by_id(self, evaluation_id: int, user_id: int):
        evaluation = (
            self.db.query(Evaluation)
            .join(
                CompanyMembership,
                CompanyMembership.company_id == Evaluation.company_id,
            )
            .join(
                Company,
                Company.id == Evaluation.company_id,
            )
            .filter(
                Evaluation.id == evaluation_id,
                Evaluation.status == EvaluationStatus.COMPLETED,
                CompanyMembership.user_id == user_id,
                CompanyMembership.status == CompanyMembershipStatus.ACTIVE,
                Company.active.is_(True),
            )
            .first()
        )

        if evaluation is None:
            raise HTTPException(
                status_code=404,
                detail="Evaluation not found",
            )

        return self._build_evaluation_results(evaluation)


    def _build_evaluation_results(self, evaluation: Evaluation):
        ambit_results = []

        methodology = evaluation.methodology

        component_analysis = (
            EvaluationComponentAnalysisService(self.db)
            .build(evaluation)
        )

        ambit_scores = (
            self.db.query(EvaluationAmbitScore)
            .filter(EvaluationAmbitScore.evaluation_id == evaluation.id)
            .all()
        )

        for ambit_score in ambit_scores:


            maturity = (
                self.db.query(MaturityLevel)
                .filter(
                    MaturityLevel.id == ambit_score.maturity_level_id,
                    MaturityLevel.methodology_id == evaluation.methodology_id,
                )
                .first()
            )

            feedback = None
            if maturity:
                fb = (
                    self.db.query(FeedbackAmbit)
                    .filter(
                        FeedbackAmbit.ambit_id == ambit_score.ambit_id,
                        FeedbackAmbit.maturity_level_id == maturity.id
                    )
                    .first()
                )
                feedback = fb.text if fb else None

            ambit = self.db.query(Ambit).get(ambit_score.ambit_id)

            ambit_results.append({
                "ambit_id": ambit.id,
                "ambit_name": ambit.name,
                "score": ambit_score.score,
                "letter": ambit.letter,
                "color": ambit.color,
                "maturity_level": maturity.name if maturity else None,
                "maturity_color": maturity.color if maturity else None,
                "feedback": feedback,
                **component_analysis.get(
                    ambit.id,
                    {
                        "components": [],
                        "unassigned_indicators": [],
                    },
                )
            })
        global_level = (
            self.db.query(MaturityLevel)
            .filter(
                MaturityLevel.id == evaluation.global_maturity_level_id,
                MaturityLevel.methodology_id == evaluation.methodology_id,
            )
            .first()
        )
        return {
            "evaluation_id": evaluation.id,
            "methodology_id": evaluation.methodology_id,
            "methodology_version": (
                methodology.version if methodology else None
            ),
            "date": evaluation.date,
            "global_score": evaluation.global_score,
            "global_maturity_level": (
                global_level.name if global_level else None
            ),
            "global_maturity_color": (
                global_level.color if global_level else None
            ),
            "ambits": ambit_results
        }

    def get_evaluation_history(
        self,
        user_id: int,
        company_id: int | None = None,
    ):
        resolved_company_id = self._resolve_company_id(
            user_id=user_id,
            company_id=company_id,
        )

        evaluations = (
            self.db.query(Evaluation)
            .filter(
                Evaluation.company_id == resolved_company_id,
                Evaluation.status == EvaluationStatus.COMPLETED,
            )
            .order_by(Evaluation.id.asc())
            .all()
        )

        history = []
        ambit_accumulator = defaultdict(list)

        for ev in evaluations:
            ambits = (
                self.db.query(EvaluationAmbitScore)
                .filter(EvaluationAmbitScore.evaluation_id == ev.id)
                .all()
            )

            ambit_data = []

            for a in ambits:
                ambit_info = (self.db.query(Ambit).filter(Ambit.id == a.ambit_id).first())
                maturity_level = (
                    self.db.query(MaturityLevel)
                    .filter(
                        MaturityLevel.id == a.maturity_level_id,
                        MaturityLevel.methodology_id == ev.methodology_id,
                    )
                    .first()
                )
                ambit_data.append({
                    "ambit_name": ambit_info.name if ambit_info else None,
                    "ambit_color": maturity_level.color if maturity_level else None,
                    "ambit_id": a.ambit_id,
                    "score": a.score,
                    "date": ev.date
                })
                ambit_accumulator[a.ambit_id].append(a.score)

            history.append({
                "evaluation_id": ev.id,
                "date": ev.date,
                "global_score": ev.global_score,
                "ambits": ambit_data
            })

        ambit_averages = []

        for ambit_id, scores in ambit_accumulator.items():
            ambit_info = (self.db.query(Ambit).filter(Ambit.id == ambit_id).first())
            ambit_averages.append({
                "ambit_name": ambit_info.name,
                "ambit_id": ambit_id,
                "letter": ambit_info.letter,
                "ambit_color": ambit_info.color,
                "score": sum(scores) / len(scores)

            })

        global_average = (
            sum(ev.global_score for ev in evaluations) / len(evaluations)
            if evaluations else 0
        )

        return {
            "history": history,
            "averages": {
                "global_score": global_average,
                "ambits": ambit_averages
            }
        }

    @staticmethod
    def calculate_comparison_differences(
        first: dict,
        second: dict,
    ) -> dict:
        global_delta = (
            second["global_score"] - first["global_score"]
        )

        first_ambits = {
            ambit["ambit_id"]: ambit
            for ambit in first["ambits"]
        }

        second_ambits = {
            ambit["ambit_id"]: ambit
            for ambit in second["ambits"]
        }

        if first_ambits.keys() != second_ambits.keys():
            raise HTTPException(
                status_code=409,
                detail="Evaluation ambits are not compatible",
            )

        ambit_differences = []

        for ambit_id, first_ambit in first_ambits.items():
            second_ambit = second_ambits[ambit_id]

            ambit_differences.append({
                "ambit_id": ambit_id,
                "ambit_name": first_ambit["ambit_name"],
                "delta": (
                    second_ambit["score"] - first_ambit["score"]
                ),
            })

        return {
            "global_score": global_delta,
            "ambits": ambit_differences,
        }


    def get_comparison(
        self,
        evaluation_id_1: int,
        evaluation_id_2: int,
        user_id: int,
        company_id: int | None = None,
    ):
        if evaluation_id_1 == evaluation_id_2:
            raise HTTPException(
                status_code=400,
                detail="Two different evaluations are required",
            )

        resolved_company_id = self._resolve_company_id(
            user_id=user_id,
            company_id=company_id,
        )

        evaluations = (
            self.db.query(Evaluation)
            .filter(
                Evaluation.id.in_([
                    evaluation_id_1,
                    evaluation_id_2,
                ]),
                Evaluation.company_id == resolved_company_id,
                Evaluation.status == EvaluationStatus.COMPLETED,
            )
            .all()
        )

        if len(evaluations) != 2:
            raise HTTPException(
                status_code=404,
                detail="One or both evaluations were not found",
            )

        evaluations_by_id = {
            evaluation.id: evaluation
            for evaluation in evaluations
        }

        comparison_data = []

        for evaluation_id in (evaluation_id_1, evaluation_id_2):
            evaluation = evaluations_by_id[evaluation_id]

            methodology = (
                self.db.query(Methodology)
                .filter(Methodology.id == evaluation.methodology_id)
                .first()
            )

            if methodology is None:
                raise HTTPException(
                    status_code=409,
                    detail="Evaluation methodology is unavailable",
                )

            ambit_scores = (
                self.db.query(EvaluationAmbitScore)
                .filter(
                    EvaluationAmbitScore.evaluation_id == evaluation.id
                )
                .all()
            )

            ambits = []

            for ambit_score in ambit_scores:
                ambit = (
                    self.db.query(Ambit)
                    .filter(Ambit.id == ambit_score.ambit_id)
                    .first()
                )

                ambits.append({
                    "ambit_id": ambit_score.ambit_id,
                    "ambit_name": ambit.name if ambit else None,
                    "score": ambit_score.score,
                })

            comparison_data.append({
                "evaluation_id": evaluation.id,
                "date": evaluation.date,
                "methodology_id": evaluation.methodology_id,
                "methodology_version": methodology.version,
                "global_score": evaluation.global_score,
                "ambits": ambits,
            })


        comparable = (
            comparison_data[0]["methodology_id"]
            == comparison_data[1]["methodology_id"]
        )

        differences = (
            self.calculate_comparison_differences(
                comparison_data[0],
                comparison_data[1],
            )
            if comparable
            else None
        )

        return {
            "comparable": comparable,
            "warning": (
                None
                if comparable
                else "Evaluations use different methodology versions"
            ),
            "evaluations": comparison_data,
            "differences": differences,
        }

    def get_historical_dashboard(
        self,
        user_id: int,
        company_id: int | None = None,
    ):
        resolved_company_id = self._resolve_company_id(
            user_id=user_id,
            company_id=company_id,
        )

        evaluations = (
            self.db.query(Evaluation)
            .options(
                joinedload(Evaluation.methodology),
                selectinload(Evaluation.ambit_scores),
            )
            .filter(
                Evaluation.company_id == resolved_company_id,
                Evaluation.status == EvaluationStatus.COMPLETED,
            )
            .order_by(
                Evaluation.date.asc(),
                Evaluation.id.asc(),
            )
            .all()
        )

        ambit_ids = {
            score.ambit_id
            for evaluation in evaluations
            for score in evaluation.ambit_scores
        }

        ambits_by_id = {}

        if ambit_ids:
            ambits = (
                self.db.query(Ambit)
                .filter(Ambit.id.in_(ambit_ids))
                .all()
            )

            ambits_by_id = {
                ambit.id: ambit
                for ambit in ambits
            }

        history = []
        previous_by_methodology = {}

        for evaluation in evaluations:
            methodology = evaluation.methodology

            if methodology is None:
                raise HTTPException(
                    status_code=409,
                    detail="Evaluation methodology is unavailable",
                )

            ambit_data = []

            for score in evaluation.ambit_scores:
                ambit = ambits_by_id.get(score.ambit_id)

                ambit_data.append({
                    "ambit_id": score.ambit_id,
                    "ambit_name": ambit.name if ambit else None,
                    "score": score.score,
                    "delta": None,
                })

            ambit_data.sort(key=lambda item: item["ambit_id"])

            current = {
                "evaluation_id": evaluation.id,
                "date": evaluation.date,
                "methodology_id": evaluation.methodology_id,
                "methodology_version": methodology.version,
                "global_score": evaluation.global_score,
                "global_delta": None,
                "ambits": ambit_data,
            }

            previous = previous_by_methodology.get(
                evaluation.methodology_id
            )

            if previous is not None:
                current_ambits = {
                    ambit["ambit_id"]: ambit
                    for ambit in current["ambits"]
                }

                previous_ambits = {
                    ambit["ambit_id"]: ambit
                    for ambit in previous["ambits"]
                }

                compatible = (
                    current_ambits.keys() == previous_ambits.keys()
                    and current["global_score"] is not None
                    and previous["global_score"] is not None
                    and all(
                        ambit["score"] is not None
                        for ambit in current_ambits.values()
                    )
                    and all(
                        ambit["score"] is not None
                        for ambit in previous_ambits.values()
                    )
                )

                if compatible:
                    current["global_delta"] = (
                        current["global_score"]
                        - previous["global_score"]
                    )

                    for ambit in current["ambits"]:
                        previous_ambit = previous_ambits[
                            ambit["ambit_id"]
                        ]

                        ambit["delta"] = (
                            ambit["score"]
                            - previous_ambit["score"]
                        )

            history.append(current)

            previous_by_methodology[
                evaluation.methodology_id
            ] = current

        return {"history": history}

    def get_required_indicator_ids(
        self,
        methodology_id: int,
    ) -> set[int]:
        return {
            indicator_id
            for (indicator_id,) in (
                self.db.query(Indicator.id)
                .join(Ambit, Indicator.ambit_id == Ambit.id)
                .filter(Ambit.methodology_id == methodology_id)
                .all()
            )
        }

    def validate_duplicate_indicators(self, responses: list[dict]) -> None:
        seen_indicator_ids = set()
        duplicate_indicator_ids = set()

        for response in responses:
            indicator_id = response["indicator_id"]

            if indicator_id in seen_indicator_ids:
                duplicate_indicator_ids.add(indicator_id)
            else:
                seen_indicator_ids.add(indicator_id)

        if duplicate_indicator_ids:
            raise HTTPException(
                status_code=422,
                detail={
                    "message": "Duplicate indicators are not allowed",
                    "duplicate_indicator_ids": sorted(duplicate_indicator_ids)
                }
            )

    def get_indicator_answer_or_error(
        self,
        indicator_answer_id: int
    ) -> IndicatorAnswer:
        answer = self.db.query(IndicatorAnswer).get(indicator_answer_id)

        if not answer:
            raise HTTPException(
                status_code=422,
                detail={
                    "message": "Indicator answer not found",
                    "indicator_answer_id": indicator_answer_id
                }
            )

        return answer

    def get_indicator_or_error(
        self,
        indicator_id: int,
        methodology_id: int,
    ) -> Indicator:
        indicator = (
            self.db.query(Indicator)
            .join(Ambit, Indicator.ambit_id == Ambit.id)
            .filter(
                Indicator.id == indicator_id,
                Ambit.methodology_id == methodology_id,
            )
            .first()
        )

        if not indicator:
            raise HTTPException(
                status_code=422,
                detail={
                    "message": (
                        "Indicator not found in active methodology"
                    ),
                    "indicator_id": indicator_id,
                },
            )

        return indicator

    def validate_evaluation_completeness(
        self,
        responses: list[dict],
        methodology_id: int,
    ) -> None:
        required_indicator_ids = self.get_required_indicator_ids(
            methodology_id
        )

        submitted_indicator_ids = {
            response["indicator_id"]
            for response in responses
        }

        missing_indicator_ids = (
            required_indicator_ids - submitted_indicator_ids
        )

        unexpected_indicator_ids = (
            submitted_indicator_ids - required_indicator_ids
        )

        if missing_indicator_ids:
            raise HTTPException(
                status_code=422,
                detail={
                    "message": "Evaluation is incomplete",
                    "missing_indicator_ids": sorted(
                        missing_indicator_ids
                    ),
                },
            )

        if unexpected_indicator_ids:
            raise HTTPException(
                status_code=422,
                detail={
                    "message": (
                        "Evaluation indicators do not match methodology"
                    ),
                    "unexpected_indicator_ids": sorted(
                        unexpected_indicator_ids
                    ),
                },
            )

    def validate_answer_belongs_to_indicator(
        self,
        indicator: Indicator,
        answer: IndicatorAnswer
    ) -> None:
        if answer.indicator_id != indicator.id:
            raise HTTPException(
                status_code=422,
                detail={
                    "message": "Indicator answer does not belong to indicator",
                    "indicator_id": indicator.id,
                    "indicator_answer_id": answer.id
                }
            )

    def get_maturity_level_for_score(
        self,
        score: float,
        methodology_id: int,
    ) -> MaturityLevel:
        maturity_levels = (
            self.db.query(MaturityLevel)
            .filter(
                MaturityLevel.methodology_id == methodology_id
            )
            .order_by(MaturityLevel.min_score.asc())
            .all()
        )

        if not maturity_levels:
            raise HTTPException(
                status_code=500,
                detail="Maturity levels are not configured"
            )

        for index, maturity_level in enumerate(maturity_levels):
            is_last_level = index == len(maturity_levels) - 1

            if is_last_level:
                matches = (
                    maturity_level.min_score <= score
                    <= maturity_level.max_score
                )
            else:
                matches = (
                    maturity_level.min_score <= score
                    < maturity_level.max_score
                )

            if matches:
                return maturity_level

        raise HTTPException(
            status_code=500,
            detail=f"No maturity level configured for score {score}"
        )

    def get_maturity_level_or_error(
        self,
        maturity_level_id: int | None,
        indicator_answer_id: int,
        methodology_id: int,
    ) -> MaturityLevel:
        if maturity_level_id is None:
            raise HTTPException(
                status_code=422,
                detail={
                    "message": "Indicator answer has no maturity level",
                    "indicator_answer_id": indicator_answer_id
                }
            )

        maturity = (
            self.db.query(MaturityLevel)
            .filter(
                MaturityLevel.id == maturity_level_id,
                MaturityLevel.methodology_id == methodology_id,
            )
            .first()
        )

        if not maturity:
            raise HTTPException(
                status_code=422,
                detail={
                    "message": "Maturity level not found for indicator answer",
                    "indicator_answer_id": indicator_answer_id,
                    "maturity_level_id": maturity_level_id
                }
            )

        return maturity

    @staticmethod
    def calculate_ambit_score(scores: list[float]) -> float:
        if not scores:
            raise ValueError("Ambit scores cannot be empty")

        return sum(scores) / len(scores)


    @staticmethod
    def calculate_global_score(ambit_scores: list[float]) -> float:
        if not ambit_scores:
            raise ValueError("Global ambit scores cannot be empty")

        return sum(ambit_scores) / len(ambit_scores)
