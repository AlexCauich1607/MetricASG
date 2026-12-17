
import { Injectable } from '@angular/core';
import { apiUrl } from '../core/config/api-origin';
import { HttpClient, HttpParams } from '@angular/common/http';
import { Observable } from 'rxjs';

import {
    CompanyInvitation,
    CompanyInvitationCreate,
    CompanyInvitationAccept,
    CompanyInvitationListQuery,
    CompanyInvitationListResponse
} from '../models/company_invitation';

@Injectable({
    providedIn: 'root'
})
export class CompanyInvitationService {
    private readonly apiUrl = apiUrl('/api/company-invitations');

    constructor(private http: HttpClient) { }

    createInvitation(
        payload: CompanyInvitationCreate
    ): Observable<CompanyInvitation> {
        return this.http.post<CompanyInvitation>(
            this.apiUrl,
            payload
        );
    }

    acceptInvitation(
        payload: CompanyInvitationAccept
    ): Observable<unknown> {
        return this.http.post<unknown>(
            `${this.apiUrl}/accept`,
            payload
        );
    }

    resendInvitation(
        invitationId: number
    ): Observable<CompanyInvitation> {
        return this.http.post<CompanyInvitation>(
            `${this.apiUrl}/${invitationId}/resend`,
            {}
        );
    }

    revokeInvitation(
        invitationId: number,
        reason: string
    ): Observable<CompanyInvitation> {
        return this.http.post<CompanyInvitation>(
            `${this.apiUrl}/${invitationId}/revoke`,
            { reason }
        );
    }

    listCompanyInvitations(
        companyId: number,
        query?: CompanyInvitationListQuery
    ): Observable<CompanyInvitationListResponse> {
        let params = new HttpParams();
        if (query) {
            if (query.limit !== undefined) params = params.set('limit', String(query.limit));
            if (query.offset !== undefined) params = params.set('offset', String(query.offset));
            if (query.status !== undefined) params = params.set('status', query.status);
            if (query.search?.trim()) params = params.set('search', query.search.trim());
        }
        return this.http.get<CompanyInvitationListResponse>(
            `${this.apiUrl}/company/${companyId}`,
            { params }
        );
    }
}
