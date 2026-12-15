import { Injectable, inject } from '@angular/core';
import {
  AdminRegister,
  AuthResponse,
  ChangePassword,
  PersonalUserRegister,
  RefreshToken,
  UserLogin
} from '../models/auth';
import { catchError, map, Observable, of, tap, throwError } from 'rxjs';
import { User } from '../models/user';
import { HttpClient, HttpHeaders } from '@angular/common/http';
import { SessionService } from '../shared/class/temporalStorage';
import { apiUrl } from '../core/config/api-origin';
import { MultiTabAuthService } from '../core/services/multi-tab-auth.service';

export interface LogoutResult {
  success: boolean;
  localCleared?: boolean;
  remoteRevoked?: boolean;
}

@Injectable({
  providedIn: 'root'
})
export class AuthService {
  private apiUrl = apiUrl('/api/auth/');
  private readonly multiTab = inject(MultiTabAuthService);

  constructor(protected http: HttpClient) {}

  createUser(data: PersonalUserRegister): Observable<User> {
    return this.http.post<User>(`${this.apiUrl}register`, data);
  }

  createAdmin(data: AdminRegister): Observable<User> {
    return this.http.post<User>(`${this.apiUrl}create-admin`, data);
  }

  login(data: UserLogin): Observable<AuthResponse> {
    const startGeneration = SessionService.sessionGeneration;
    return this.multiTab
      .runWithAuthLockObservable(() =>
        this.http.post<AuthResponse>(`${this.apiUrl}login`, data, {
          withCredentials: true
        })
      )
      .pipe(
        tap(res => {
          // If an explicit logout occurred after this login started, discard late response.
          if (SessionService.explicitLogout && SessionService.sessionGeneration > startGeneration) {
            return;
          }
          const previousId = SessionService.getSessionItem('id');
          SessionService.establishSession({
            token: res.access_token,
            id: res.user.id,
            role: res.user.role,
            user: res.user.name,
            photo: res.user.profile_photo
          });
          const eventType =
            previousId !== null && String(previousId) !== String(res.user.id)
              ? 'IDENTITY_CHANGED'
              : 'LOGIN';
          this.multiTab.broadcast(
            eventType,
            SessionService.sessionGeneration,
            res.user.id
          );
        })
      );
  }

  changePaassword(data: ChangePassword): Observable<User> {
    return this.http.post<User>(`${this.apiUrl}change-password`, data);
  }

  refreshToken(): Observable<RefreshToken> {
    const startGeneration = SessionService.sessionGeneration;
    return this.multiTab
      .runWithAuthLockObservable(() => {
        if (SessionService.sessionGeneration !== startGeneration) {
          return throwError(() => new Error('Session invalidated before refresh'));
        }
        return this.http.post<RefreshToken>(
          `${this.apiUrl}refresh-token`,
          {},
          { withCredentials: true }
        );
      })
      .pipe(
        tap(() => {
          if (
            !SessionService.explicitLogout &&
            SessionService.sessionGeneration === startGeneration
          ) {
            this.multiTab.broadcast(
              'REFRESHED',
              SessionService.sessionGeneration,
              SessionService.getSessionItem('id')
            );
          }
        })
      );
  }

  logout(): Observable<LogoutResult> {
    // Immediate local invalidation before acquiring the shared cookie lock.
    const capturedToken = SessionService.getSessionItem('token');
    const capturedUserId = SessionService.getSessionItem('id');

    SessionService.logout();
    this.multiTab.broadcast('LOGOUT', SessionService.sessionGeneration, capturedUserId);

    let headers = new HttpHeaders();
    if (capturedToken) {
      headers = headers.set('Authorization', `Bearer ${String(capturedToken)}`);
    }

    return this.multiTab
      .runWithAuthLockObservable(() =>
        this.http.post<{ success: boolean }>(
          `${this.apiUrl}logout`,
          {},
          { withCredentials: true, headers }
        )
      )
      .pipe(
        map(res => ({
          success: Boolean(res?.success),
          localCleared: true,
          remoteRevoked: Boolean(res?.success)
        })),
        catchError(() =>
          of({
            success: false,
            localCleared: true,
            remoteRevoked: false
          })
        )
      );
  }
}
