import { HttpClient, HttpParams } from '@angular/common/http';
import { Injectable } from '@angular/core';
import { apiUrl } from '../core/config/api-origin';
import {
  AllUsers,
  Sumary,
  AdminUserDirectoryResponse,
  AdminUserDirectoryQuery,
  AdminCompanyDirectoryResponse,
  AdminCompanyDirectoryQuery,
  AdminCompanyDetailResponse,
  AdminCompanyDetailQuery,
  AdminCompanyOperationResponse
} from '../models/admin';
import { Observable } from 'rxjs';

@Injectable({
  providedIn: 'root'
})
export class AdminService {

   private apiUrl = apiUrl('/api/admin');

  constructor(protected http: HttpClient) { }

  getSummary(): Observable<Sumary> {
    return this.http.get<Sumary>(`${this.apiUrl}/summary`);
  }
  getAllUsers(): Observable<AllUsers> {
    return this.http.get<AllUsers>(`${this.apiUrl}/users`);
  }

  getUserDirectory(query?: AdminUserDirectoryQuery): Observable<AdminUserDirectoryResponse> {
    let params = new HttpParams();
    if (query) {
      if (query.limit !== undefined) params = params.set('limit', String(query.limit));
      if (query.offset !== undefined) params = params.set('offset', String(query.offset));
      if (query.search?.trim()) params = params.set('search', query.search.trim());
      if (query.role !== undefined) params = params.set('role', query.role);
      if (query.active !== undefined) params = params.set('active', String(query.active));
      if (query.company_id !== undefined) params = params.set('company_id', String(query.company_id));
      if (query.without_company) params = params.set('without_company', 'true');
    }
    return this.http.get<AdminUserDirectoryResponse>(`${this.apiUrl}/users/directory`, { params });
  }

  changeUserState(id: number, active?: boolean): Observable<any> {
    const url = `${this.apiUrl}/change-user-state/${id}`;
    return this.http.post<any>(active === undefined ? url : `${url}?active=${active}`, null);
  }

  getCompanyDirectory(query?: AdminCompanyDirectoryQuery): Observable<AdminCompanyDirectoryResponse> {
    let params = new HttpParams();
    if (query) {
      if (query.limit !== undefined) params = params.set('limit', String(query.limit));
      if (query.offset !== undefined) params = params.set('offset', String(query.offset));
      if (query.search?.trim()) params = params.set('search', query.search.trim());
      if (query.active !== undefined) params = params.set('active', String(query.active));
      if (query.sector_id !== undefined) params = params.set('sector_id', String(query.sector_id));
      if (query.size_id !== undefined) params = params.set('size_id', String(query.size_id));
    }
    return this.http.get<AdminCompanyDirectoryResponse>(`${this.apiUrl}/companies/directory`, { params });
  }

  getCompanyDetail(companyId: number, query?: AdminCompanyDetailQuery): Observable<AdminCompanyDetailResponse> {
    let params = new HttpParams();
    if (query) {
      if (query.members_limit !== undefined) params = params.set('members_limit', String(query.members_limit));
      if (query.members_offset !== undefined) params = params.set('members_offset', String(query.members_offset));
      if (query.evaluations_limit !== undefined) params = params.set('evaluations_limit', String(query.evaluations_limit));
      if (query.evaluations_offset !== undefined) params = params.set('evaluations_offset', String(query.evaluations_offset));
    }
    return this.http.get<AdminCompanyDetailResponse>(`${this.apiUrl}/companies/${companyId}`, { params });
  }

  changeCompanyState(
    companyId: number,
    active: boolean,
    reason: string
  ): Observable<AdminCompanyOperationResponse> {
    return this.http.patch<AdminCompanyOperationResponse>(
      `${this.apiUrl}/companies/${companyId}/state`,
      { active, reason }
    );
  }

  enableCompanyCycle(
    companyId: number,
    reason: string
  ): Observable<AdminCompanyOperationResponse> {
    return this.http.post<AdminCompanyOperationResponse>(
      `${this.apiUrl}/companies/${companyId}/enable-cycle`,
      { reason }
    );
  }
}
