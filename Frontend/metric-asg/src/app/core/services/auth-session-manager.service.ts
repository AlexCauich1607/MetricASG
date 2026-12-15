import { HttpClient, HttpErrorResponse } from '@angular/common/http';
import { Injectable } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import { Router } from '@angular/router';

import { apiUrl } from '../config/api-origin';
import { MultiTabAuthService } from './multi-tab-auth.service';
import { clearLegacyAuthStorage, SessionService } from '../../shared/class/temporalStorage';
import { RefreshToken } from '../../models/auth';
import { User } from '../../models/user';

@Injectable({
  providedIn: 'root'
})
export class AuthSessionManager {
  private initPromise: Promise<boolean> | null = null;
  private initialized = false;

  constructor(
    private http: HttpClient,
    private router: Router,
    private multiTab: MultiTabAuthService
  ) {
    clearLegacyAuthStorage();

    this.multiTab.events$.subscribe(event => {
      if (event.type === 'LOGOUT') {
        SessionService.logout();
        this.router.navigate(['/login']);
      } else if (event.type === 'IDENTITY_CHANGED' || event.type === 'LOGIN') {
        const currentId = SessionService.getSessionItem('id');
        if (currentId !== null && event.userId !== null && String(currentId) !== String(event.userId)) {
          SessionService.logout();
          this.router.navigate(['/login']);
        }
      }
    });
  }

  private isStaleGeneration(startGeneration: number): boolean {
    return SessionService.explicitLogout || SessionService.sessionGeneration !== startGeneration;
  }

  async initialize(): Promise<boolean> {
    if (this.initPromise) {
      return this.initPromise;
    }

    clearLegacyAuthStorage();

    if (SessionService.hasActiveSession()) {
      this.initialized = true;
      SessionService.setStatus('authenticated');
      return true;
    }

    SessionService.setStatus('restoring');
    const startGeneration = SessionService.sessionGeneration;

    this.initPromise = this.multiTab.runWithAuthLock(async () => {
      // Obsolete generation must discard itself without mutating a newer session.
      if (this.isStaleGeneration(startGeneration)) {
        return false;
      }

      try {
        const refreshRes = await firstValueFrom(
          this.http.post<RefreshToken>(
            apiUrl('/api/auth/refresh-token'),
            {},
            { withCredentials: true }
          )
        );

        if (this.isStaleGeneration(startGeneration)) {
          return false;
        }

        // Keep provisional token out of SessionService until /profile/me succeeds.
        const me = await firstValueFrom(
          this.http.get<User>(apiUrl('/api/users/profile/me'), {
            headers: { Authorization: `Bearer ${refreshRes.token}` }
          })
        );

        if (this.isStaleGeneration(startGeneration)) {
          return false;
        }

        SessionService.establishSession({
          token: refreshRes.token,
          id: me.id,
          role: me.role,
          user: me.name,
          photo: me.profile_photo ?? null
        });
        return true;
      } catch (err) {
        // OBS-R02-B2-03: never call SessionService.logout() if generation changed!
        if (this.isStaleGeneration(startGeneration)) {
          return false;
        }
        if (err instanceof HttpErrorResponse && (err.status === 0 || err.status >= 500)) {
          SessionService.setStatus('transient_error');
        } else {
          SessionService.logout();
        }
        return false;
      } finally {
        this.initialized = true;
      }
    });

    return this.initPromise;
  }

  async whenReady(): Promise<boolean> {
    if (SessionService.hasActiveSession()) {
      return true;
    }
    const status = SessionService.status();
    if (this.initialized && status !== 'initializing' && status !== 'restoring') {
      return status === 'authenticated';
    }
    if (this.initPromise) {
      return this.initPromise;
    }
    return false;
  }
}
