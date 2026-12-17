
from fastapi import HTTPException, status
from sqlalchemy.orm import Session, joinedload

from ..models.company_model import Company
from ..models.company_membership_model import (
    CompanyMembership,
    CompanyMembershipStatus,
)
from ..models.company_membership_response import (
    CompanyMemberResponse,
    UserCompanyMembershipResponse,
)
from ..models.user_model import User
from app.core.company_permissions import require_company_role
from app.core.photo_thumbnail import build_profile_photo_thumbnail
from app.core.roles import CompanyRole
from app.services.audit_service import AuditService
from .account_membership_lock import lock_account_membership_changes
from app.models.company_create_request import CompanyUpdateRequest
from app.models.company_sector_model import CompanySector
from app.models.company_sizes_model import CompanySize

class CompanyMembershipService:

    def create_company(
        self,
        db: Session,
        current_user_id: int,
        name: str,
        sector_id: int | None = None,
        size_id: int | None = None,
    ) -> Company:
        try:
            lock_account_membership_changes(db)
            current_user = db.get(User, current_user_id, populate_existing=True)

            if current_user is None or not current_user.active:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="Active user account required",
                )

            if sector_id is not None:
                sector = db.get(CompanySector, sector_id)

                if sector is None:
                    raise HTTPException(
                        status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                        detail="Company sector not found",
                    )

            if size_id is not None:
                company_size = db.get(CompanySize, size_id)

                if company_size is None:
                    raise HTTPException(
                        status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                        detail="Company size not found",
                    )

            company = Company(
                name=name,
                sector_id=sector_id,
                size_id=size_id,
                active=True,
            )

            db.add(company)
            db.flush()

            membership = CompanyMembership(
                user_id=current_user.id,
                company_id=company.id,
                role=CompanyRole.COMPANY_ADMIN,
                status=CompanyMembershipStatus.ACTIVE,
            )

            db.add(membership)
            db.flush()

            AuditService.record(
                db=db,
                action="company.created",
                resource_type="company",
                resource_id=company.id,
                actor_id=current_user.id,
                company_id=company.id,
                context={
                    "creator_membership_id": membership.id,
                    "creator_role": CompanyRole.COMPANY_ADMIN.value,
                },
            )

            db.commit()
            db.refresh(company)

            return company

        except Exception:
            db.rollback()
            raise

    def update_company(
        self,
        db: Session,
        company_id: int,
        current_user_id: int,
        payload: CompanyUpdateRequest,
    ) -> Company:
        try:
            company = (
                db.query(Company)
                .filter(Company.id == company_id)
                .with_for_update()
                .first()
            )

            if company is None or not company.active:
                raise HTTPException(
                    status_code=status.HTTP_404_NOT_FOUND,
                    detail="Company not found",
                )

            current_user = db.get(User, current_user_id)

            if current_user is None:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="Active company membership required",
                )

            require_company_role(
                db,
                current_user,
                company_id,
                CompanyRole.COMPANY_ADMIN,
            )

            changes = payload.model_dump(exclude_unset=True)

            if not changes:
                raise HTTPException(
                    status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                    detail="At least one field must be provided",
                )

            if "name" in changes:
                name = changes["name"]

                if name is None or not name.strip():
                    raise HTTPException(
                        status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                        detail="Company name cannot be empty",
                    )

                changes["name"] = name.strip()

            if "sector_id" in changes and changes["sector_id"] is not None:
                sector = db.get(CompanySector, changes["sector_id"])

                if sector is None:
                    raise HTTPException(
                        status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                        detail="Company sector not found",
                    )

            if "size_id" in changes and changes["size_id"] is not None:
                company_size = db.get(CompanySize, changes["size_id"])

                if company_size is None:
                    raise HTTPException(
                        status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                        detail="Company size not found",
                    )

            previous_values = {
                field: getattr(company, field)
                for field in changes
            }

            for field, value in changes.items():
                setattr(company, field, value)

            db.flush()

            AuditService.record(
                db=db,
                action="company.updated",
                resource_type="company",
                resource_id=company.id,
                actor_id=current_user.id,
                company_id=company.id,
                context={
                    "previous_values": previous_values,
                    "new_values": changes,
                },
            )

            db.commit()
            db.refresh(company)

            return company

        except Exception:
            db.rollback()
            raise

    def get_company(
        self,
        db: Session,
        company_id: int,
        current_user_id: int,
    ) -> Company:
        company = (
            db.query(Company)
            .filter(
                Company.id == company_id,
                Company.active.is_(True),
            )
            .first()
        )

        if company is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Company not found",
            )

        current_user = db.get(User, current_user_id)

        if current_user is None:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Active company membership required",
            )

        require_company_role(
            db,
            current_user,
            company_id,
            *list(CompanyRole),
        )

        return company

    def list_user_memberships(
        self,
        db: Session,
        current_user_id: int,
    ) -> list[UserCompanyMembershipResponse]:

        current_user = db.get(User, current_user_id)

        if current_user is None or not current_user.active:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Active user required",
            )

        memberships = (
            db.query(CompanyMembership)
            .join(
                Company,
                Company.id == CompanyMembership.company_id,
            )
            .filter(
                CompanyMembership.user_id == current_user_id,
                CompanyMembership.status == CompanyMembershipStatus.ACTIVE,
                Company.active.is_(True),
            )
            .order_by(CompanyMembership.id.asc())
            .all()
        )

        return [
            UserCompanyMembershipResponse(
                membership_id=membership.id,
                company_id=membership.company_id,
                company_name=membership.company.name,
                role=membership.role,
                joined_at=membership.joined_at,
            )
            for membership in memberships
        ]

    def list_members(
        self,
        db: Session,
        company_id: int,
        current_user_id: int,
    ) -> list[CompanyMemberResponse]:

        company = (
            db.query(Company)
            .filter(
                Company.id == company_id,
                Company.active.is_(True),
            )
            .first()
        )

        if company is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Company not found",
            )

        requester = db.get(User, current_user_id)

        if requester is None:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Active company membership required",
            )

        require_company_role(
            db,
            requester,
            company_id,
            *list(CompanyRole),
        )

        memberships = (
            db.query(CompanyMembership)
            .join(User, User.id == CompanyMembership.user_id)
            .options(joinedload(CompanyMembership.user))
            .filter(
                CompanyMembership.company_id == company_id,
            )
            .order_by(CompanyMembership.id.asc())
            .all()
        )

        return [
            CompanyMemberResponse(
                membership_id=membership.id,
                user_id=membership.user_id,
                name=membership.user.name,
                lastname=membership.user.lastname,
                email=membership.user.email,
                position=membership.user.position,
                profile_photo_thumbnail=build_profile_photo_thumbnail(
                    membership.user.profile_photo
                ),
                role=membership.role,
                status=membership.status,
                user_active=membership.user.active,
                joined_at=membership.joined_at,
            )
            for membership in memberships
        ]


    def remove_member(
        self,
        db: Session,
        company_id: int,
        membership_id: int,
        current_user_id: int,
    ) -> CompanyMembership:

        lock_account_membership_changes(db)
        company = (
            db.query(Company)
            .filter(Company.id == company_id)
            .with_for_update()
            .first()
        )

        if company is None or not company.active:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Company not found",
            )

        requester = db.get(User, current_user_id, populate_existing=True)

        if requester is None:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Active company membership required",
            )

        requester_membership = require_company_role(
            db,
            requester,
            company_id,
            *list(CompanyRole),
        )

        membership = (
            db.query(CompanyMembership)
            .filter(
                CompanyMembership.id == membership_id,
                CompanyMembership.company_id == company_id,
            )
            .first()
        )

        if membership is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Company membership not found",
            )

        if (
            membership.user_id != current_user_id
            and requester_membership.role
            != CompanyRole.COMPANY_ADMIN
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Insufficient company permissions",
            )

        if membership.status != CompanyMembershipStatus.ACTIVE:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Company membership is already inactive",
            )

        active_members_count = (
            db.query(CompanyMembership)
            .filter(
                CompanyMembership.company_id == company_id,
                CompanyMembership.status
                == CompanyMembershipStatus.ACTIVE,
            )
            .count()
        )

        if active_members_count <= 1:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Cannot remove the last active company member",
            )

        if membership.role == CompanyRole.COMPANY_ADMIN:
            active_admins_count = (
                db.query(CompanyMembership)
                .join(
                    User,
                    User.id == CompanyMembership.user_id,
                )
                .filter(
                    CompanyMembership.company_id == company_id,
                    CompanyMembership.role == CompanyRole.COMPANY_ADMIN,
                    CompanyMembership.status
                    == CompanyMembershipStatus.ACTIVE,
                    User.active.is_(True),
                )
                .count()
            )

            if active_admins_count <= 1:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="Cannot remove the last active company administrator",
                )

        membership.status = CompanyMembershipStatus.INACTIVE

        AuditService.record(
            db=db,
            action="company_member.removed",
            resource_type="company_membership",
            resource_id=membership.id,
            actor_id=current_user_id,
            company_id=company_id,
            context={
                "user_id": membership.user_id,
                "previous_status": CompanyMembershipStatus.ACTIVE.value,
                "new_status": CompanyMembershipStatus.INACTIVE.value,
                "role": membership.role.value,
            },
        )

        db.flush()

        return membership

    def update_member_role(
        self, db: Session, company_id: int, membership_id: int,
        current_user_id: int, role: CompanyRole,
    ) -> CompanyMembership:
        # Same transaction-scoped lock as removal and account deactivation.
        lock_account_membership_changes(db)
        company = (db.query(Company).filter(Company.id == company_id)
                   .populate_existing().with_for_update().first())
        if company is None or not company.active:
            raise HTTPException(status_code=404, detail="Company not found")
        requester = db.get(User, current_user_id, populate_existing=True)
        if requester is None or not requester.active:
            raise HTTPException(status_code=403, detail="Active user account required")
        # Refresh authorization after acquiring the shared lock, even if the
        # request session previously loaded the membership into its identity map.
        actor_membership = (db.query(CompanyMembership).filter(
            CompanyMembership.company_id == company_id,
            CompanyMembership.user_id == current_user_id,
            CompanyMembership.status == CompanyMembershipStatus.ACTIVE,
        ).populate_existing().first())
        if actor_membership is None or actor_membership.role != CompanyRole.COMPANY_ADMIN:
            raise HTTPException(status_code=403, detail="Insufficient company permissions")
        member = (db.query(CompanyMembership).filter(
            CompanyMembership.id == membership_id,
            CompanyMembership.company_id == company_id,
        ).populate_existing().with_for_update().first())
        if member is None:
            raise HTTPException(status_code=404, detail="Company membership not found")
        if member.user_id == current_user_id:
            raise HTTPException(status_code=403, detail="Cannot change own company role")
        target_user = db.get(User, member.user_id, populate_existing=True)
        if (member.status != CompanyMembershipStatus.ACTIVE or
                target_user is None or not target_user.active):
            raise HTTPException(status_code=409, detail="Active company member required")
        if member.role == role:
            return member
        # An active administrator other than the target is already required
        # above. The shared lock keeps that administrator active throughout
        # the transaction, including concurrent removal and demotion.
        previous_role = member.role
        member.role = role
        AuditService.record(
            db=db, action="company_member.role_updated",
            resource_type="company_membership", resource_id=member.id,
            actor_id=current_user_id, company_id=company_id,
            context={"user_id": member.user_id,
                     "previous_role": previous_role.value,
                     "new_role": role.value},
        )
        db.flush()
        return member
