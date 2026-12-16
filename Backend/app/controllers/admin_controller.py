from ..services.token_service import get_current_user, require_admin
from ..models.user_model import User
from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy.orm import Session
from pydantic import BaseModel

from ..core.roles import UserRole
from ..database.database import get_db
from ..services.admin_service import AdminService
from ..services.admin_company_service import AdminCompanyService
from ..models.admin_company_response import (
    AdminCompanyCycleRequest,
    AdminCompanyDetailResponse,
    AdminCompanyDirectoryResponse,
    AdminCompanyOperationResponse,
    AdminCompanyStateRequest,
)
from ..models.admin_user_response import AdminUserDirectoryResponse, LegacyAdminUsersResponse
from ..models.audit_log_response import AuditLogsResponse
from datetime import datetime, timezone

from ..services.audit_service import AuditService

admin_service = AdminService()
admin_company_service = AdminCompanyService()


class AdminController:
    prefix = "admin"

    def __init__(self):
        self.router = APIRouter(
            prefix=f"/api/{self.prefix}",
            tags=["Admin"], 
            dependencies=[Depends(require_admin)]
        )
        
        @self.router.get("/summary")
        def get_dashboard_summary(db: Session = Depends(get_db)):
            return admin_service.get_summary(db)
        
        @self.router.get("/users", response_model=LegacyAdminUsersResponse)
        def get_all_users(db: Session = Depends(get_db)):
            return admin_service.getUsers(db)
          
        @self.router.get("/users/directory", response_model=AdminUserDirectoryResponse)
        def get_user_directory(
            limit: int = Query(default=50, ge=1, le=100),
            offset: int = Query(default=0, ge=0),
            search: str | None = Query(default=None, max_length=120),
            role: UserRole | None = Query(default=None),
            active: bool | None = Query(default=None),
            company_id: int | None = Query(default=None, ge=1),
            without_company: bool = Query(default=False),
            db: Session = Depends(get_db),
        ):
            return admin_service.get_user_directory(
                db,
                limit=limit,
                offset=offset,
                search=search,
                role=role,
                active=active,
                company_id=company_id,
                without_company=without_company,
            )

        @self.router.get(
            "/companies/directory",
            response_model=AdminCompanyDirectoryResponse,
        )
        def get_company_directory(
            limit: int = Query(default=20, ge=1, le=100),
            offset: int = Query(default=0, ge=0),
            search: str | None = Query(default=None, max_length=120),
            active: bool | None = Query(default=None),
            sector_id: int | None = Query(default=None, ge=1),
            size_id: int | None = Query(default=None, ge=1),
            db: Session = Depends(get_db),
        ):
            return admin_company_service.get_company_directory(
                db,
                limit=limit,
                offset=offset,
                search=search,
                active=active,
                sector_id=sector_id,
                size_id=size_id,
            )

        @self.router.get(
            "/companies/{company_id}",
            response_model=AdminCompanyDetailResponse,
        )
        def get_company_detail(
            company_id: int,
            members_limit: int = Query(default=50, ge=1, le=100),
            members_offset: int = Query(default=0, ge=0),
            evaluations_limit: int = Query(default=50, ge=1, le=100),
            evaluations_offset: int = Query(default=0, ge=0),
            db: Session = Depends(get_db),
        ):
            return admin_company_service.get_company_detail(
                db,
                company_id,
                members_limit=members_limit,
                members_offset=members_offset,
                evaluations_limit=evaluations_limit,
                evaluations_offset=evaluations_offset,
            )

        @self.router.patch(
            "/companies/{company_id}/state",
            response_model=AdminCompanyOperationResponse,
        )
        def change_company_state(
            company_id: int,
            payload: AdminCompanyStateRequest,
            db: Session = Depends(get_db),
            current_user: User = Depends(get_current_user),
        ):
            return admin_company_service.change_company_state(
                db,
                company_id=company_id,
                actor_id=current_user.id,
                desired_active=payload.active,
                reason=payload.reason,
            )

        @self.router.post(
            "/companies/{company_id}/enable-cycle",
            response_model=AdminCompanyOperationResponse,
        )
        def enable_company_new_cycle(
            company_id: int,
            payload: AdminCompanyCycleRequest,
            db: Session = Depends(get_db),
            current_user: User = Depends(get_current_user),
        ):
            return admin_company_service.enable_new_cycle(
                db,
                company_id=company_id,
                actor_id=current_user.id,
                reason=payload.reason,
            )

        @self.router.post("/change-user-state/{user_id}")
        def change_user_state(
            user_id: int,
            active: bool | None = Query(default=None),
            db: Session = Depends(get_db),
            current_user: User = Depends(get_current_user),
        ):
            return admin_service.change_user_state(
                user_id,
                db,
                actor_id=current_user.id,
                desired_active=active,
            )

        @self.router.get("/audit-logs", response_model=AuditLogsResponse)
        def get_audit_logs(
            actor_id: int | None = Query(default=None, ge=1),
            company_id: int | None = Query(default=None, ge=1),
            action: str | None = Query(default=None, min_length=1),
            resource_type: str | None = Query(
                default=None,
                min_length=1,
            ),
            resource_id: int | None = Query(default=None, ge=1),
            start_date: datetime | None = None,
            end_date: datetime | None = None,
            limit: int = Query(default=20, ge=1, le=100),
            offset: int = Query(default=0, ge=0),
            db: Session = Depends(get_db),
        ):
            if start_date is not None and (
                start_date.tzinfo is None
                or start_date.utcoffset() is None
            ):
                raise HTTPException(
                    status_code=422,
                    detail="start_date must include a timezone",
                )

            if end_date is not None and (
                end_date.tzinfo is None
                or end_date.utcoffset() is None
            ):
                raise HTTPException(
                    status_code=422,
                    detail="end_date must include a timezone",
                )

            if (
                start_date is not None
                and end_date is not None
                and start_date > end_date
            ):
                raise HTTPException(
                    status_code=422,
                    detail="start_date cannot be after end_date",
                )

            return AuditService.list_logs(
                db=db,
                actor_id=actor_id,
                company_id=company_id,
                action=action,
                resource_type=resource_type,
                resource_id=resource_id,
                start_date=start_date,
                end_date=end_date,
                limit=limit,
                offset=offset,
            )
