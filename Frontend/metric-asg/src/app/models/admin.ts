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
  role: 'admin' | 'user';
  active: boolean;
  joined: string | null;
  last_login: string | null;
  company_count: number;
  memberships: AdminDirectoryMembership[];
}

export interface AdminDirectorySummary {
  total: number;
  administrators: number;
  active: number;
  without_company: number;
}

export interface AdminUserDirectoryResponse {
  summary: AdminDirectorySummary;
  users: AdminDirectoryUser[];
}
