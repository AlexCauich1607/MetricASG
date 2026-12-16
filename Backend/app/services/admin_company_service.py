from datetime import date
import re

from fastapi import HTTPException
from sqlalchemy import and_, case, func, or_
from sqlalchemy.orm import Session

from ..core.photo_thumbnail import build_profile_photo_thumbnail
from ..core.roles import UserRole
from ..models.admin_company_response import (
    AdminCompanyDetailResponse,
    AdminCompanyDirectoryResponse,
    AdminCompanyEvaluationItem,
    AdminCompanyListItem,
    AdminCompanyMemberItem,
    AdminCompanyOperationResponse,
    AdminCompanyOperations,
    AdminCompanyOption,
    AdminCompanySummary,
)
from ..models.company_membership_model import (
    CompanyMembership,
    CompanyMembershipStatus,
)
from ..models.company_model import Company
from ..models.company_sector_model import CompanySector
from ..models.company_sizes_model import CompanySize
from ..models.evaluation_model import Evaluation, EvaluationStatus
from ..models.maturity_level_model import MaturityLevel
from ..models.methodology_model import Methodology
from ..models.user_model import User
from ..services.audit_service import AuditService

_CONTROL_CHARS_RE = re.compile(r"[\x00-\x1f\x7f]+")


class AdminCompanyService:
    @staticmethod
    def _escape_like(term: str) -> str:
        return term.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")

    @staticmethod
    def _sanitize_reason(reason: str) -> str:
        cleaned = _CONTROL_CHARS_RE.sub(" ", reason).strip()
        cleaned = " ".join(cleaned.split())
        if len(cleaned) < 5:
            raise HTTPException(
                status_code=422,
                detail="Reason must contain at least 5 non-whitespace characters",
            )
        if len(cleaned) > 500:
            cleaned = cleaned[:500]
        return cleaned

    @staticmethod
    def _is_cycle_eligible(
        active: bool,
        biannual_evaluation: bool,
        next_evaluation,
        today: date,
    ) -> bool:
        if not active:
            return False
        if not biannual_evaluation:
            return True
        if next_evaluation is None:
            return False
        return next_evaluation.date() <= today

    @staticmethod
    def _require_active_admin(db: Session, actor_id: int) -> User:
        actor = (
            db.query(User)
            .filter(User.id == actor_id)
            .populate_existing()
            .first()
        )
        if actor is None or not actor.active or actor.role != UserRole.ADMIN:
            raise HTTPException(
                status_code=403,
                detail="Administrator is no longer active or authorized",
            )
        return actor

    def get_company_directory(
        self,
        db: Session,
        limit: int = 20,
        offset: int = 0,
        search: str | None = None,
        active: bool | None = None,
        sector_id: int | None = None,
        size_id: int | None = None,
    ) -> AdminCompanyDirectoryResponse:
        bounded_limit = max(1, min(limit, 100))
        bounded_offset = max(0, offset)
        today = date.today()

        summary_row = db.query(
            func.count(Company.id).label("total"),
            func.coalesce(
                func.sum(case((Company.active.is_(True), 1), else_=0)),
                0,
            ).label("active"),
            func.coalesce(
                func.sum(case((Company.active.is_(False), 1), else_=0)),
                0,
            ).label("inactive"),
            func.coalesce(
                func.sum(
                    case(
                        (
                            and_(
                                Company.active.is_(True),
                                or_(
                                    Company.biannual_evaluation.is_(False),
                                    and_(
                                        Company.next_evaluation.isnot(None),
                                        func.date(Company.next_evaluation) <= today,
                                    ),
                                ),
                            ),
                            1,
                        ),
                        else_=0,
                    )
                ),
                0,
            ).label("cycle_eligible"),
        ).one()

        sectors = [
            AdminCompanyOption(id=row.id, name=row.name)
            for row in db.query(CompanySector.id, CompanySector.name)
            .order_by(CompanySector.name.asc(), CompanySector.id.asc())
            .all()
        ]
        sizes = [
            AdminCompanyOption(id=row.id, name=row.name)
            for row in db.query(CompanySize.id, CompanySize.name)
            .order_by(CompanySize.name.asc(), CompanySize.id.asc())
            .all()
        ]

        filtered = db.query(Company.id)
        if active is not None:
            filtered = filtered.filter(Company.active.is_(active))
        if sector_id is not None:
            filtered = filtered.filter(Company.sector_id == sector_id)
        if size_id is not None:
            filtered = filtered.filter(Company.size_id == size_id)
        if search and search.strip():
            for raw_term in search.strip().split():
                pattern = f"%{self._escape_like(raw_term)}%"
                filtered = filtered.filter(Company.name.ilike(pattern, escape="\\"))

        filtered_total = filtered.count()

        company_rows = (
            filtered.outerjoin(CompanySector, CompanySector.id == Company.sector_id)
            .outerjoin(CompanySize, CompanySize.id == Company.size_id)
            .with_entities(
                Company.id,
                Company.name,
                Company.sector_id,
                CompanySector.name.label("sector_name"),
                Company.size_id,
                CompanySize.name.label("size_name"),
                Company.active,
                Company.created_at,
                Company.biannual_evaluation,
                Company.next_evaluation,
            )
            .order_by(Company.id.asc())
            .offset(bounded_offset)
            .limit(bounded_limit)
            .all()
        )

        company_ids = [row.id for row in company_rows]
        members_count_by_company: dict[int, int] = {}
        eval_stats_by_company: dict[int, tuple[int, int, bool]] = {}

        if company_ids:
            member_counts = (
                db.query(
                    CompanyMembership.company_id,
                    func.count(CompanyMembership.id).label("cnt"),
                )
                .join(User, User.id == CompanyMembership.user_id)
                .filter(
                    CompanyMembership.company_id.in_(company_ids),
                    CompanyMembership.status == CompanyMembershipStatus.ACTIVE,
                    User.active.is_(True),
                )
                .group_by(CompanyMembership.company_id)
                .all()
            )
            members_count_by_company = {
                row.company_id: int(row.cnt or 0) for row in member_counts
            }

            eval_rows = (
                db.query(
                    Evaluation.company_id,
                    func.count(Evaluation.id).label("total"),
                    func.coalesce(
                        func.sum(
                            case(
                                (Evaluation.status == EvaluationStatus.COMPLETED, 1),
                                else_=0,
                            )
                        ),
                        0,
                    ).label("completed"),
                    func.coalesce(
                        func.sum(
                            case(
                                (Evaluation.status == EvaluationStatus.DRAFT, 1),
                                else_=0,
                            )
                        ),
                        0,
                    ).label("drafts"),
                )
                .filter(Evaluation.company_id.in_(company_ids))
                .group_by(Evaluation.company_id)
                .all()
            )
            eval_stats_by_company = {
                row.company_id: (
                    int(row.total or 0),
                    int(row.completed or 0),
                    int(row.drafts or 0) > 0,
                )
                for row in eval_rows
            }

        companies = []
        for row in company_rows:
            total_evals, completed_evals, has_draft = eval_stats_by_company.get(
                row.id, (0, 0, False)
            )
            companies.append(
                AdminCompanyListItem(
                    id=row.id,
                    name=row.name,
                    sector_id=row.sector_id,
                    sector_name=row.sector_name,
                    size_id=row.size_id,
                    size_name=row.size_name,
                    active=bool(row.active),
                    created_at=row.created_at,
                    active_members_count=members_count_by_company.get(row.id, 0),
                    total_evaluations_count=total_evals,
                    completed_evaluations_count=completed_evals,
                    has_draft_evaluation=has_draft,
                    biannual_evaluation=bool(row.biannual_evaluation),
                    next_evaluation=row.next_evaluation,
                    cycle_eligible=self._is_cycle_eligible(
                        bool(row.active),
                        bool(row.biannual_evaluation),
                        row.next_evaluation,
                        today,
                    ),
                )
            )

        return AdminCompanyDirectoryResponse(
            summary=AdminCompanySummary(
                total=int(summary_row.total or 0),
                active=int(summary_row.active or 0),
                inactive=int(summary_row.inactive or 0),
                cycle_eligible=int(summary_row.cycle_eligible or 0),
            ),
            total=int(filtered_total),
            limit=bounded_limit,
            offset=bounded_offset,
            sectors=sectors,
            sizes=sizes,
            companies=companies,
        )

    def get_company_detail(
        self,
        db: Session,
        company_id: int,
        members_limit: int = 50,
        members_offset: int = 0,
        evaluations_limit: int = 50,
        evaluations_offset: int = 0,
    ) -> AdminCompanyDetailResponse:
        bounded_members_limit = max(1, min(members_limit, 100))
        bounded_members_offset = max(0, members_offset)
        bounded_evals_limit = max(1, min(evaluations_limit, 100))
        bounded_evals_offset = max(0, evaluations_offset)
        row = (
            db.query(
                Company.id,
                Company.name,
                Company.sector_id,
                CompanySector.name.label("sector_name"),
                Company.size_id,
                CompanySize.name.label("size_name"),
                Company.active,
                Company.created_at,
                Company.biannual_evaluation,
                Company.next_evaluation,
            )
            .outerjoin(CompanySector, CompanySector.id == Company.sector_id)
            .outerjoin(CompanySize, CompanySize.id == Company.size_id)
            .filter(Company.id == company_id)
            .first()
        )
        if row is None:
            raise HTTPException(status_code=404, detail="Company not found")

        members_base = (
            db.query(CompanyMembership.id)
            .join(User, User.id == CompanyMembership.user_id)
            .filter(CompanyMembership.company_id == company_id)
        )
        members_total = int(members_base.count())
        active_members_count = int(
            members_base.filter(
                CompanyMembership.status == CompanyMembershipStatus.ACTIVE,
                User.active.is_(True),
            ).count()
        )

        member_rows = (
            db.query(
                CompanyMembership.id.label("membership_id"),
                CompanyMembership.user_id,
                User.name,
                User.lastname,
                User.email,
                User.position,
                User.profile_photo,
                User.active.label("user_active"),
                CompanyMembership.role,
                CompanyMembership.status,
                CompanyMembership.joined_at,
            )
            .join(User, User.id == CompanyMembership.user_id)
            .filter(CompanyMembership.company_id == company_id)
            .order_by(CompanyMembership.id.asc())
            .offset(bounded_members_offset)
            .limit(bounded_members_limit)
            .all()
        )
        members = [
            AdminCompanyMemberItem(
                membership_id=m.membership_id,
                user_id=m.user_id,
                name=m.name,
                lastname=m.lastname,
                email=m.email,
                position=m.position,
                profile_photo_thumbnail=build_profile_photo_thumbnail(m.profile_photo),
                user_active=bool(m.user_active),
                role=m.role,
                status=m.status,
                joined_at=m.joined_at,
            )
            for m in member_rows
        ]

        eval_counts = (
            db.query(
                func.count(Evaluation.id).label("total"),
                func.coalesce(
                    func.sum(
                        case(
                            (Evaluation.status == EvaluationStatus.COMPLETED, 1),
                            else_=0,
                        )
                    ),
                    0,
                ).label("completed"),
                func.coalesce(
                    func.sum(
                        case(
                            (Evaluation.status == EvaluationStatus.DRAFT, 1),
                            else_=0,
                        )
                    ),
                    0,
                ).label("drafts"),
            )
            .filter(Evaluation.company_id == company_id)
            .one()
        )
        total_evals = int(eval_counts.total or 0)
        completed_evals = int(eval_counts.completed or 0)
        has_draft = int(eval_counts.drafts or 0) > 0

        eval_rows = (
            db.query(
                Evaluation.id,
                Evaluation.date,
                Evaluation.status,
                Evaluation.global_score,
                Evaluation.methodology_id,
                Methodology.name.label("methodology_name"),
                MaturityLevel.name.label("maturity_level_name"),
            )
            .outerjoin(Methodology, Methodology.id == Evaluation.methodology_id)
            .outerjoin(
                MaturityLevel,
                MaturityLevel.id == Evaluation.global_maturity_level_id,
            )
            .filter(Evaluation.company_id == company_id)
            .order_by(Evaluation.date.desc(), Evaluation.id.desc())
            .offset(bounded_evals_offset)
            .limit(bounded_evals_limit)
            .all()
        )
        evaluations = [
            AdminCompanyEvaluationItem(
                id=e.id,
                date=e.date,
                status=e.status,
                global_score=e.global_score,
                methodology_id=e.methodology_id,
                methodology_name=e.methodology_name,
                maturity_level_name=e.maturity_level_name,
            )
            for e in eval_rows
        ]

        today = date.today()
        active = bool(row.active)
        biannual = bool(row.biannual_evaluation)
        cycle_eligible = self._is_cycle_eligible(
            active, biannual, row.next_evaluation, today
        )

        cycle_block_reason: str | None = None
        if not active:
            cycle_block_reason = "La empresa debe estar activa para habilitar un nuevo ciclo."
        elif has_draft:
            cycle_block_reason = "Existe una evaluación en borrador en curso."
        elif cycle_eligible:
            cycle_block_reason = "La empresa ya está habilitada para iniciar una evaluación."

        return AdminCompanyDetailResponse(
            id=row.id,
            name=row.name,
            sector_id=row.sector_id,
            sector_name=row.sector_name,
            size_id=row.size_id,
            size_name=row.size_name,
            active=active,
            created_at=row.created_at,
            biannual_evaluation=biannual,
            next_evaluation=row.next_evaluation,
            cycle_eligible=cycle_eligible,
            has_draft_evaluation=has_draft,
            active_members_count=active_members_count,
            members_total=members_total,
            members_limit=bounded_members_limit,
            members_offset=bounded_members_offset,
            total_evaluations_count=total_evals,
            completed_evaluations_count=completed_evals,
            evaluations_limit=bounded_evals_limit,
            evaluations_offset=bounded_evals_offset,
            operations=AdminCompanyOperations(
                can_deactivate=active,
                can_reactivate=not active,
                can_enable_new_cycle=cycle_block_reason is None,
                cycle_block_reason=cycle_block_reason,
            ),
            members=members,
            evaluations=evaluations,
        )

    def change_company_state(
        self,
        db: Session,
        company_id: int,
        actor_id: int,
        desired_active: bool,
        reason: str,
    ) -> AdminCompanyOperationResponse:
        sanitized_reason = self._sanitize_reason(reason)
        try:
            self._require_active_admin(db, actor_id)
            company = (
                db.query(Company)
                .filter(Company.id == company_id)
                .with_for_update()
                .first()
            )
            if company is None:
                raise HTTPException(status_code=404, detail="Company not found")

            previous_active = bool(company.active)
            if previous_active == desired_active:
                db.commit()
                detail = self.get_company_detail(db, company_id)
                return AdminCompanyOperationResponse(
                    message=(
                        "Company is already active"
                        if desired_active
                        else "Company is already inactive"
                    ),
                    changed=False,
                    company=detail,
                )

            company.active = desired_active
            AuditService.record(
                db=db,
                action=(
                    "company.reactivated" if desired_active else "company.deactivated"
                ),
                resource_type="company",
                resource_id=company.id,
                actor_id=actor_id,
                context={
                    "previous_active": previous_active,
                    "new_active": desired_active,
                    "reason": sanitized_reason,
                },
            )
            db.commit()
        except Exception:
            db.rollback()
            raise

        detail = self.get_company_detail(db, company_id)
        return AdminCompanyOperationResponse(
            message=(
                "Company reactivated successfully"
                if desired_active
                else "Company deactivated successfully"
            ),
            changed=True,
            company=detail,
        )

    def enable_new_cycle(
        self,
        db: Session,
        company_id: int,
        actor_id: int,
        reason: str,
    ) -> AdminCompanyOperationResponse:
        sanitized_reason = self._sanitize_reason(reason)
        today = date.today()
        try:
            self._require_active_admin(db, actor_id)
            company = (
                db.query(Company)
                .filter(Company.id == company_id)
                .with_for_update()
                .first()
            )
            if company is None:
                raise HTTPException(status_code=404, detail="Company not found")

            if not company.active:
                raise HTTPException(
                    status_code=409,
                    detail="Cannot enable a new evaluation cycle for an inactive company",
                )

            has_draft = (
                db.query(Evaluation.id)
                .filter(
                    Evaluation.company_id == company_id,
                    Evaluation.status == EvaluationStatus.DRAFT,
                )
                .first()
                is not None
            )
            if has_draft:
                raise HTTPException(
                    status_code=409,
                    detail="Company already has an active draft evaluation",
                )

            if self._is_cycle_eligible(
                True,
                bool(company.biannual_evaluation),
                company.next_evaluation,
                today,
            ):
                raise HTTPException(
                    status_code=409,
                    detail="Company is already eligible for a new evaluation cycle",
                )

            previous_biannual = bool(company.biannual_evaluation)
            company.biannual_evaluation = False
            AuditService.record(
                db=db,
                action="company.evaluation_cycle_enabled",
                resource_type="company",
                resource_id=company.id,
                actor_id=actor_id,
                context={
                    "previous_biannual_evaluation": previous_biannual,
                    "new_biannual_evaluation": False,
                    "reason": sanitized_reason,
                },
            )
            db.commit()
        except Exception:
            db.rollback()
            raise

        detail = self.get_company_detail(db, company_id)
        return AdminCompanyOperationResponse(
            message="New evaluation cycle enabled successfully",
            changed=True,
            company=detail,
        )
