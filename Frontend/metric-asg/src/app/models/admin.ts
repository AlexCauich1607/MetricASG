import { User } from "./user"
import { CompanyRole, CompanyMembershipStatus } from "./company_membership";

export interface UserSumary {
  total: number;
}

export interface CompanySumary {
  total: number;
  completed_evaluation: number;
  pending_evaluation: number;
}

export interface ASGSumary {
    global_average: number
}
export interface UserByMonth {
    month: string,
    count: number
}
export interface SumaryLevel {
    id: number,
    name: string,
    color: string,
    user_count: number
}
export interface SumaryAmbit {
    id: number,
    name: string,
    letter: string,
    color: string,
    maturity_levels:SumaryLevel []
}

export interface Sumary {
  users: UserSumary;
  companies: CompanySumary;
  asg: ASGSumary;
  users_by_month: UserByMonth[];
  ambits: SumaryAmbit[];
}

export interface AllUsers{
    users: User [],
    admin: User []
}

export interface AdminDirectoryMembership {
  membership_id: number;
  company_id: number;
  company_name: string;
  company_active: boolean;
  role: CompanyRole;
  status: CompanyMembershipStatus;
  joined_at: string;
}

export interface AdminDirectoryUser {
  id: number;
  name: string | null;
  lastname: string | null;
  email: string;
  position: string | null;
  profile_photo_thumbnail?: string | null;
  role: 'admin' | 'user';
  active: boolean;
  joined: string | null;
  last_login: string | null;
  company_count: number;
  memberships: AdminDirectoryMembership[];
}

export interface AdminDirectoryCompanyOption {
  id: number;
  name: string;
}

export interface AdminDirectorySummary {
  total: number;
  administrators: number;
  active: number;
  without_company: number;
}

export interface AdminUserDirectoryResponse {
  summary: AdminDirectorySummary;
  total?: number;
  limit?: number;
  offset?: number;
  companies?: AdminDirectoryCompanyOption[];
  users: AdminDirectoryUser[];
}

export interface AdminUserDirectoryQuery {
  limit?: number;
  offset?: number;
  search?: string;
  role?: 'admin' | 'user';
  active?: boolean;
  company_id?: number;
  without_company?: boolean;
}

export interface AdminCompanyOption {
  id: number;
  name: string;
}

export interface AdminCompanySummary {
  total: number;
  active: number;
  inactive: number;
  cycle_eligible: number;
}

export interface AdminCompanyListItem {
  id: number;
  name: string;
  sector_id: number | null;
  sector_name: string | null;
  size_id: number | null;
  size_name: string | null;
  active: boolean;
  created_at: string | null;
  active_members_count: number;
  total_evaluations_count: number;
  completed_evaluations_count: number;
  has_draft_evaluation: boolean;
  biannual_evaluation: boolean;
  next_evaluation: string | null;
  cycle_eligible: boolean;
}

export interface AdminCompanyDirectoryResponse {
  summary: AdminCompanySummary;
  total: number;
  limit: number;
  offset: number;
  sectors: AdminCompanyOption[];
  sizes: AdminCompanyOption[];
  companies: AdminCompanyListItem[];
}

export interface AdminCompanyDirectoryQuery {
  limit?: number;
  offset?: number;
  search?: string;
  active?: boolean;
  sector_id?: number;
  size_id?: number;
}

export interface AdminCompanyMemberItem {
  membership_id: number;
  user_id: number;
  name: string | null;
  lastname: string | null;
  email: string;
  position: string | null;
  profile_photo_thumbnail?: string | null;
  user_active: boolean;
  role: CompanyRole;
  status: CompanyMembershipStatus;
  joined_at: string;
}

export interface AdminCompanyEvaluationItem {
  id: number;
  date: string | null;
  status: 'DRAFT' | 'COMPLETED';
  global_score: number | null;
  methodology_id: number;
  methodology_name: string | null;
  maturity_level_name: string | null;
}

export interface AdminCompanyOperations {
  can_deactivate: boolean;
  can_reactivate: boolean;
  can_enable_new_cycle: boolean;
  cycle_block_reason: string | null;
}

export interface AdminCompanyDetailResponse {
  id: number;
  name: string;
  sector_id: number | null;
  sector_name: string | null;
  size_id: number | null;
  size_name: string | null;
  active: boolean;
  created_at: string | null;
  biannual_evaluation: boolean;
  next_evaluation: string | null;
  cycle_eligible: boolean;
  has_draft_evaluation: boolean;
  active_members_count: number;
  members_total?: number;
  members_limit?: number;
  members_offset?: number;
  total_evaluations_count: number;
  completed_evaluations_count: number;
  evaluations_limit?: number;
  evaluations_offset?: number;
  operations: AdminCompanyOperations;
  members: AdminCompanyMemberItem[];
  evaluations: AdminCompanyEvaluationItem[];
}

export interface AdminCompanyDetailQuery {
  members_limit?: number;
  members_offset?: number;
  evaluations_limit?: number;
  evaluations_offset?: number;
}

export interface AdminCompanyOperationResponse {
  message: string;
  changed: boolean;
  company: AdminCompanyDetailResponse;
}
