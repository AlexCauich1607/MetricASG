from datetime import datetime

from pydantic import BaseModel, Field

from ..core.roles import CompanyRole
from .company_membership_model import CompanyMembershipStatus
from .evaluation_model import EvaluationStatus


class AdminCompanyOption(BaseModel):
    id: int
    name: str


class AdminCompanySummary(BaseModel):
    total: int
    active: int
    inactive: int
    cycle_eligible: int


class AdminCompanyListItem(BaseModel):
    id: int
    name: str
    sector_id: int | None = None
    sector_name: str | None = None
    size_id: int | None = None
    size_name: str | None = None
    active: bool
    created_at: datetime | None = None
    active_members_count: int
    total_evaluations_count: int
    completed_evaluations_count: int
    has_draft_evaluation: bool
    biannual_evaluation: bool
    next_evaluation: datetime | None = None
    cycle_eligible: bool


class AdminCompanyDirectoryResponse(BaseModel):
    summary: AdminCompanySummary
    total: int = 0
    limit: int = 20
    offset: int = 0
    sectors: list[AdminCompanyOption] = []
    sizes: list[AdminCompanyOption] = []
    companies: list[AdminCompanyListItem]


class AdminCompanyMemberItem(BaseModel):
    membership_id: int
    user_id: int
    name: str | None = None
    lastname: str | None = None
    email: str
    position: str | None = None
    profile_photo_thumbnail: str | None = None
    user_active: bool
    role: CompanyRole
    status: CompanyMembershipStatus
    joined_at: datetime


class AdminCompanyEvaluationItem(BaseModel):
    id: int
    date: datetime | None = None
    status: EvaluationStatus
    global_score: float | None = None
    methodology_id: int
    methodology_name: str | None = None
    maturity_level_name: str | None = None


class AdminCompanyOperations(BaseModel):
    can_deactivate: bool
    can_reactivate: bool
    can_enable_new_cycle: bool
    cycle_block_reason: str | None = None


class AdminCompanyDetailResponse(BaseModel):
    id: int
    name: str
    sector_id: int | None = None
    sector_name: str | None = None
    size_id: int | None = None
    size_name: str | None = None
    active: bool
    created_at: datetime | None = None
    biannual_evaluation: bool
    next_evaluation: datetime | None = None
    cycle_eligible: bool
    has_draft_evaluation: bool
    active_members_count: int
    members_total: int = 0
    members_limit: int = 50
    members_offset: int = 0
    total_evaluations_count: int
    completed_evaluations_count: int
    evaluations_limit: int = 50
    evaluations_offset: int = 0
    operations: AdminCompanyOperations
    members: list[AdminCompanyMemberItem]
    evaluations: list[AdminCompanyEvaluationItem]


class AdminCompanyStateRequest(BaseModel):
    active: bool
    reason: str = Field(..., min_length=5, max_length=500)


class AdminCompanyCycleRequest(BaseModel):
    reason: str = Field(..., min_length=5, max_length=500)


class AdminCompanyOperationResponse(BaseModel):
    message: str
    changed: bool = True
    company: AdminCompanyDetailResponse
