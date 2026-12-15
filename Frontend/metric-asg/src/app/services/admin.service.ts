import { HttpClient } from '@angular/common/http';
import { Injectable } from '@angular/core';
import { apiUrl } from '../core/config/api-origin';
import { AllUsers, Sumary, AdminUserDirectoryResponse } from '../models/admin';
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

  getUserDirectory(): Observable<AdminUserDirectoryResponse> {
    return this.http.get<AdminUserDirectoryResponse>(`${this.apiUrl}/users/directory`);
  }

  changeUserState(id: number, active?: boolean): Observable<any> {
    const url = `${this.apiUrl}/change-user-state/${id}`;
    return this.http.post<any>(active === undefined ? url : `${url}?active=${active}`, null);
  }
}
