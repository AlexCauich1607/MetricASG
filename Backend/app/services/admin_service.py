from datetime import datetime, timedelta

from ..models.ambit_model import Ambit
from ..models.maturity_level_model import MaturityLevel
from ..models.evaluation_ambit_score_model import EvaluationAmbitScore
from fastapi import HTTPException
from sqlalchemy.orm import Session
from sqlalchemy import and_, case, exists, extract, func, or_

from ..core.photo_thumbnail import build_profile_photo_thumbnail

from ..models.auth_session_model import AuthSession
from ..models.refresh_session_model import RefreshSession
from ..models.user_model import User
from ..models.evaluation_model import Evaluation
from ..services.audit_service import AuditService
from ..models.company_model import Company
from ..core.roles import UserRole, CompanyRole
from .account_membership_lock import lock_account_membership_changes
from ..models.company_membership_model import CompanyMembership, CompanyMembershipStatus
from ..models.admin_user_response import (
    AdminDirectoryCompanyOption,
    AdminDirectoryMembership, AdminDirectorySummary,
    AdminDirectoryUser, AdminUserDirectoryResponse,
)
from ..models.evaluation_model import EvaluationStatus

class AdminService:
    

    def change_user_state(
        self,
        id: int,
        db: Session,
        actor_id: int,
        desired_active: bool | None = None,
    ):
        try:
            lock_account_membership_changes(db)
            actor = db.query(User).filter(User.id == actor_id).populate_existing().first()
            if actor is None or not actor.active or actor.role != UserRole.ADMIN:
                raise HTTPException(403, "Administrator is no longer active or authorized")
            user = db.query(User).filter(User.id == id).populate_existing().first()
            if user is None:
                raise HTTPException(404, "User not found")
            previous_state = user.active
            next_state = not previous_state if desired_active is None else desired_active
            if next_state == previous_state:
                db.commit()
                return {"message": "User update success"}
            if not next_state:
                if id == actor_id:
                    raise HTTPException(409, "Cannot deactivate your own account")
                if user.role == UserRole.ADMIN and not db.query(User.id).filter(
                    User.id != id, User.role == UserRole.ADMIN, User.active.is_(True)
                ).first():
                    raise HTTPException(409, "Cannot deactivate the last active global administrator")
                companies = db.query(Company.id, Company.name).join(
                    CompanyMembership, CompanyMembership.company_id == Company.id
                ).filter(
                    Company.active.is_(True), CompanyMembership.user_id == id,
                    CompanyMembership.role == CompanyRole.COMPANY_ADMIN,
                    CompanyMembership.status == CompanyMembershipStatus.ACTIVE,
                ).order_by(Company.id).all()
                for company in companies:
                    remaining = db.query(CompanyMembership.id).join(
                        User, User.id == CompanyMembership.user_id
                    ).filter(
                        CompanyMembership.company_id == company.id,
                        CompanyMembership.user_id != id,
                        CompanyMembership.role == CompanyRole.COMPANY_ADMIN,
                        CompanyMembership.status == CompanyMembershipStatus.ACTIVE,
                        User.active.is_(True),
                    ).first()
                    if remaining is None:
                        raise HTTPException(409, f"Cannot deactivate the last active company administrator: {company.name}")
            user.active = next_state
            if not next_state:
                revoked_at = datetime.utcnow()
                (
                    db.query(AuthSession)
                    .filter(
                        AuthSession.user_id == user.id,
                        AuthSession.revoked_at.is_(None),
                    )
                    .update(
                        {AuthSession.revoked_at: revoked_at},
                        synchronize_session="fetch",
                    )
                )
                (
                    db.query(RefreshSession)
                    .filter(
                        RefreshSession.user_id == user.id,
                        RefreshSession.revoked_at.is_(None),
                    )
                    .update(
                        {RefreshSession.revoked_at: revoked_at},
                        synchronize_session="fetch",
                    )
                )
            AuditService.record(
                db=db, action="user.state_changed", resource_type="user",
                resource_id=user.id, actor_id=actor_id,
                context={"previous_active": previous_state, "current_active": next_state},
            )
            db.commit()
            return {"message": "User update success"}
        except Exception:
            db.rollback()
            raise

    def get_summary(self, db: Session):

        total_users = db.query(User)\
            .filter(User.role == "user")\
            .count()

        # Las cuentas personales y las empresas son entidades distintas.
        total_companies = (
            db.query(Company)
            .filter(Company.active.is_(True))
            .count()
        )

        completed = (
            db.query(func.count(func.distinct(Evaluation.company_id)))
            .join(Company, Company.id == Evaluation.company_id)
            .filter(
                Company.active.is_(True),
                Evaluation.status == EvaluationStatus.COMPLETED,
            )
            .scalar()
        ) or 0

        pending = total_companies - completed

        # Identificar la última evaluación completada por empresa.
        # La fecha determina la más reciente; el ID rompe empates.
        ranked_evaluations = (
            db.query(
                Evaluation.id.label("evaluation_id"),
                func.row_number().over(
                    partition_by=Evaluation.company_id,
                    order_by=(
                        Evaluation.date.desc().nullslast(),
                        Evaluation.id.desc(),
                    ),
                ).label("row_number"),
            )
            .filter(
                Evaluation.status == EvaluationStatus.COMPLETED,
                Evaluation.company_id.isnot(None),
            )
            .subquery()
        )

        latest_evaluations = (
            db.query(ranked_evaluations.c.evaluation_id)
            .filter(ranked_evaluations.c.row_number == 1)
            .subquery()
        )

        global_avg = (
            db.query(func.avg(Evaluation.global_score))
            .join(Company, Company.id == Evaluation.company_id)
            .filter(
                Company.active.is_(True),
                Evaluation.id.in_(
                    db.query(latest_evaluations.c.evaluation_id)
                ),
            )
            .scalar()
        )

        ambit_rows = (
            db.query(
                EvaluationAmbitScore.ambit_id,
                EvaluationAmbitScore.maturity_level_id,
                func.count(
                    func.distinct(Evaluation.company_id)
                ).label("company_count"),
            )
            .join(
                Evaluation,
                Evaluation.id
                == EvaluationAmbitScore.evaluation_id,
            )
            .join(
                Company,
                Company.id == Evaluation.company_id,
            )
            .filter(
                Company.active.is_(True),
                Evaluation.id.in_(
                    db.query(latest_evaluations.c.evaluation_id)
                ),
            )
            .group_by(
                EvaluationAmbitScore.ambit_id,
                EvaluationAmbitScore.maturity_level_id,
            )
            .all()
        )

        users_by_month = (
            db.query(
                func.to_char(User.joined, 'YYYY-MM').label("month"),
                func.count(User.id).label("count")
            )
            .filter(User.role == "user")
            .group_by("month")
            .order_by("month")
            .all()
        )
        
      
        ambits = {
            a.id: a for a in db.query(Ambit).all()
        }

        maturity_levels = {
            ml.id: ml for ml in db.query(MaturityLevel).order_by(MaturityLevel.value).all()
        }

        
        result = {}

        for ambit_id, maturity_id, count in ambit_rows:

            ambit = ambits[ambit_id]

            if ambit_id not in result:
                result[ambit_id] = {
                    "id": ambit.id,
                    "name": ambit.name,
                    "letter": ambit.letter,
                    "color": ambit.color,
                    "maturity_levels": [
                        {
                            "id": level.id,
                            "name": level.name,
                            "color": level.color,
                            "user_count": 0
                        }
                        for level in maturity_levels.values()
                    ]
                }

     
            for level in result[ambit_id]["maturity_levels"]:
                if level["id"] == maturity_id:
                    level["user_count"] = count
                    break
        


        return {
            "users": {
                "total": total_users,
            },
            "companies": {
                "total": total_companies,
                "completed_evaluation": completed,
                "pending_evaluation": pending,
            },
            "asg": {
                "global_average": round(global_avg, 2) if global_avg else 0
            },
            "users_by_month": [
                {
                    "month": row.month,
                    "count": row.count
                }
                for row in users_by_month
            ],
            "ambits": list(result.values())
        }
        
    @staticmethod
    def _active_company_membership_exists(company_id: int | None = None):
        conditions = [
            CompanyMembership.user_id == User.id,
            CompanyMembership.status == CompanyMembershipStatus.ACTIVE,
            Company.id == CompanyMembership.company_id,
            Company.active.is_(True),
        ]
        if company_id is not None:
            conditions.append(CompanyMembership.company_id == company_id)
        return exists().where(and_(*conditions))

    @staticmethod
    def _escape_like(term: str) -> str:
        return term.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")

    def get_user_directory(
        self,
        db: Session,
        limit: int = 50,
        offset: int = 0,
        search: str | None = None,
        role: UserRole | None = None,
        active: bool | None = None,
        company_id: int | None = None,
        without_company: bool = False,
    ) -> AdminUserDirectoryResponse:
        bounded_limit = max(1, min(limit, 100))
        bounded_offset = max(0, offset)

        # Global statistics remain independent of active filters and pagination.
        summary_row = db.query(
            func.count(User.id).label("total"),
            func.coalesce(
                func.sum(case((User.role == UserRole.ADMIN, 1), else_=0)),
                0,
            ).label("administrators"),
            func.coalesce(
                func.sum(case((User.active.is_(True), 1), else_=0)),
                0,
            ).label("active"),
        ).one()

        without_company_total = (
            db.query(func.count(User.id))
            .filter(
                User.role == UserRole.USER,
                ~self._active_company_membership_exists(),
            )
            .scalar()
            or 0
        )

        company_rows = (
            db.query(Company.id, Company.name)
            .filter(Company.active.is_(True))
            .order_by(Company.name.asc(), Company.id.asc())
            .all()
        )
        companies = [
            AdminDirectoryCompanyOption(id=row.id, name=row.name)
            for row in company_rows
        ]

        filtered = db.query(User.id)
        if role is not None:
            filtered = filtered.filter(User.role == role)
        if active is not None:
            filtered = filtered.filter(User.active.is_(active))
        if without_company:
            filtered = filtered.filter(
                User.role == UserRole.USER,
                ~self._active_company_membership_exists(),
            )
        elif company_id is not None:
            filtered = filtered.filter(
                self._active_company_membership_exists(company_id)
            )

        if search and search.strip():
            for raw_term in search.strip().split():
                pattern = f"%{self._escape_like(raw_term)}%"
                filtered = filtered.filter(
                    or_(
                        User.name.ilike(pattern, escape="\\"),
                        User.lastname.ilike(pattern, escape="\\"),
                        User.email.ilike(pattern, escape="\\"),
                    )
                )

        filtered_total = filtered.count()

        # Explicit projections: never load credentials; load profile_photo only for this page.
        accounts = (
            filtered.with_entities(
                User.id, User.name, User.lastname, User.email, User.position,
                User.role, User.active, User.joined, User.last_login,
                User.profile_photo,
            )
            .order_by(User.id.asc())
            .offset(bounded_offset)
            .limit(bounded_limit)
            .all()
        )

        user_ids = [account.id for account in accounts]
        memberships_by_user: dict[int, list[AdminDirectoryMembership]] = {}
        if user_ids:
            memberships = (
                db.query(
                    CompanyMembership.user_id,
                    CompanyMembership.id.label("membership_id"),
                    CompanyMembership.company_id,
                    Company.name.label("company_name"),
                    Company.active.label("company_active"),
                    CompanyMembership.role, CompanyMembership.status,
                    CompanyMembership.joined_at,
                )
                .join(Company, Company.id == CompanyMembership.company_id)
                .filter(CompanyMembership.user_id.in_(user_ids))
                .order_by(CompanyMembership.id.asc())
                .all()
            )
            for membership in memberships:
                values = dict(membership._mapping)
                user_id = values.pop("user_id")
                memberships_by_user.setdefault(user_id, []).append(
                    AdminDirectoryMembership(**values)
                )

        users = []
        for account in accounts:
            account_data = dict(account._mapping)
            raw_photo = account_data.pop("profile_photo", None)
            links = memberships_by_user.get(account.id, [])
            company_count = sum(
                link.status == CompanyMembershipStatus.ACTIVE
                and link.company_active for link in links
            )
            users.append(AdminDirectoryUser(
                **account_data,
                profile_photo_thumbnail=build_profile_photo_thumbnail(raw_photo),
                company_count=company_count,
                memberships=links,
            ))

        return AdminUserDirectoryResponse(
            summary=AdminDirectorySummary(
                total=int(summary_row.total or 0),
                administrators=int(summary_row.administrators or 0),
                active=int(summary_row.active or 0),
                without_company=int(without_company_total),
            ),
            total=int(filtered_total),
            limit=bounded_limit,
            offset=bounded_offset,
            companies=companies,
            users=users,
        )

    def getUsers(self, db:Session):
        users = db.query(User)\
            .filter(User.role == "user")\
            .all()
            
        admin = db.query(User)\
            .filter(User.role == "admin")\
            .all()
        return {
            "users": users,
            "admin": admin
        }
