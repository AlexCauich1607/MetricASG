
from fastapi import APIRouter, Depends, status
from sqlalchemy.orm import Session
from app.models.company_create_request import (
    CompanyCreateRequest,
    CompanyCreateResponse,
    CompanyDetailResponse,
    CompanyUpdateRequest,
)
from app.database.database import get_db
from app.models.company_membership_response import (
    CompanyMemberResponse,
    CompanyMemberRoleUpdate,
    UserCompanyMembershipResponse,
)
from app.models.user_model import User
from app.services.company_membership_service import (
    CompanyMembershipService,
)
from app.services.token_service import get_current_user

class CompanyMembershipController:
    def __init__(self):
        self.router = APIRouter(
            prefix="/api/companies",
            tags=["Company Memberships"],
        )
        @self.router.post(
            "",
            response_model=CompanyCreateResponse,
            status_code=status.HTTP_201_CREATED,
        )

        def create_company(
            payload: CompanyCreateRequest,
            current_user: User = Depends(get_current_user),
            db: Session = Depends(get_db),
        ):
            return CompanyMembershipService().create_company(
                db=db,
                current_user_id=current_user.id,
                name=payload.name,
                sector_id=payload.sector_id,
                size_id=payload.size_id,
            )

        @self.router.get(
            "/me/memberships",
            response_model=list[UserCompanyMembershipResponse],
        )
        def list_my_memberships(
            current_user: User = Depends(get_current_user),
            db: Session = Depends(get_db),
        ):
            return CompanyMembershipService().list_user_memberships(
                db=db,
                current_user_id=current_user.id,
            )

        @self.router.get(
            "/{company_id}",
            response_model=CompanyDetailResponse,
        )
        def get_company(
            company_id: int,
            current_user: User = Depends(get_current_user),
            db: Session = Depends(get_db),
        ):
            return CompanyMembershipService().get_company(
                db=db,
                company_id=company_id,
                current_user_id=current_user.id,
            )

        @self.router.patch(
            "/{company_id}",
            response_model=CompanyDetailResponse,
        )
        def update_company(
            company_id: int,
            payload: CompanyUpdateRequest,
            current_user: User = Depends(get_current_user),
            db: Session = Depends(get_db),
        ):
            return CompanyMembershipService().update_company(
                db=db,
                company_id=company_id,
                current_user_id=current_user.id,
                payload=payload,
            )

        @self.router.get(
            "/{company_id}/members",
            response_model=list[CompanyMemberResponse],
        )
        def list_members(
            company_id: int,
            current_user: User = Depends(get_current_user),
            db: Session = Depends(get_db),
        ):
            return CompanyMembershipService().list_members(
                db=db,
                company_id=company_id,
                current_user_id=current_user.id,
            )

        @self.router.delete(
            "/{company_id}/members/{membership_id}",
            status_code=status.HTTP_204_NO_CONTENT,
        )
        def remove_member(
            company_id: int,
            membership_id: int,
            current_user: User = Depends(get_current_user),
            db: Session = Depends(get_db),
        ):
            try:
                CompanyMembershipService().remove_member(
                    db=db,
                    company_id=company_id,
                    membership_id=membership_id,
                    current_user_id=current_user.id,
                )

                db.commit()

            except Exception:
                db.rollback()
                raise

            return None

        @self.router.patch(
            "/{company_id}/members/{membership_id}/role",
            status_code=status.HTTP_204_NO_CONTENT,
        )
        def update_member_role(
            company_id: int, membership_id: int,
            payload: CompanyMemberRoleUpdate,
            current_user: User = Depends(get_current_user),
            db: Session = Depends(get_db),
        ):
            try:
                CompanyMembershipService().update_member_role(
                    db=db, company_id=company_id, membership_id=membership_id,
                    current_user_id=current_user.id, role=payload.role,
                )
                db.commit()
            except Exception:
                db.rollback()
                raise
            return None
