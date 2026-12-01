from datetime import datetime

from pydantic import BaseModel

from ..core.roles import CompanyRole, UserRole
from .company_membership_model import CompanyMembershipStatus
from .user_response_model import UserResponse


class LegacyAdminUsersResponse(BaseModel):
    users: list[UserResponse]
    admin: list[UserResponse]


class AdminDirectoryMembership(BaseModel):
    membership_id: int
    company_id: int
    company_name: str
    company_active: bool
    role: CompanyRole
    status: CompanyMembershipStatus
    joined_at: datetime


class AdminDirectoryUser(BaseModel):
    id: int
    name: str | None = None
    lastname: str | None = None
    email: str
    position: str | None = None
    role: UserRole
    active: bool
    joined: datetime | None = None
    last_login: datetime | None = None
    company_count: int
    memberships: list[AdminDirectoryMembership]


class AdminDirectorySummary(BaseModel):
    total: int
    administrators: int
    active: int
    without_company: int


class AdminUserDirectoryResponse(BaseModel):
    summary: AdminDirectorySummary
    users: list[AdminDirectoryUser]
