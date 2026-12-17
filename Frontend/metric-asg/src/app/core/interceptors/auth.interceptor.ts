import { inject, InjectionToken } from '@angular/core';
import {
  HttpEvent,
  HttpHandlerFn,
  HttpInterceptorFn,
  HttpRequest
} from '@angular/common/http';
import {
  BehaviorSubject,
  catchError,
  filter,
  finalize,
  Observable,
  switchMap,
  take,
  throwError
} from 'rxjs';

import { SessionService } from '../../shared/class/temporalStorage';
import { AuthService } from '../../services/auth.service';
import { LogoutStateService } from '../../services/logout-state.service';
import {
  DEFAULT_API_ORIGIN,
  getEffectiveApiOrigin,
  isAuthorizedApiUrl,
  isAuthorizedAuthEndpoint
} from '../config/api-origin';

import { SKIP_AUTH_REFRESH } from './auth-refresh-context';

export const API_ORIGIN = new InjectionToken<string>('API_ORIGIN');

const CSRF_COOKIE_NAME = 'csrf_token';
const CSRF_HEADER_NAME = 'X-CSRF-Token';
const RETRIED_REQUESTS = new WeakSet<HttpRequest<unknown>>();

function getBrowserBaseOrigin(): string | undefined {
  if (
    typeof window !== 'undefined' &&
    window.location?.origin &&
    window.location.origin !== 'null'
  ) {
    return window.location.origin;
  }
  return undefined;
}

function readCsrfCookie(): string | null {
  if (typeof document === 'undefined' || !document.cookie) {
    return null;
  }
  const pairs = document.cookie.split(';');
  for (const pair of pairs) {
    const idx = pair.indexOf('=');
    if (idx === -1) {
      continue;
    }
    const name = pair.slice(0, idx).trim();
    if (name === CSRF_COOKIE_NAME) {
      return decodeURIComponent(pair.slice(idx + 1).trim());
    }
  }
  return null;
}

let isRefreshing = false;
let refreshSubject = new BehaviorSubject<string | null>(null);
let activeRefreshGeneration: number | null = null;

export const authInterceptor: HttpInterceptorFn = (
  req: HttpRequest<unknown>,
  next: HttpHandlerFn
): Observable<HttpEvent<unknown>> => {
  const auth = inject(AuthService);
  const logoutState = inject(LogoutStateService);
  const baseOrigin = getBrowserBaseOrigin();
  const configuredOrigin = inject(API_ORIGIN, { optional: true });
  const allowedOrigin = configuredOrigin ?? getEffectiveApiOrigin(baseOrigin);

  if (!isAuthorizedApiUrl(req.url, allowedOrigin, baseOrigin)) {
    return next(req);
  }

  const requestLogoutGeneration = logoutState.generation;
  const requestSessionGeneration = SessionService.sessionGeneration;
  const requestCredentialVersion = SessionService.credentialVersion;
  const requestUserId = SessionService.getSessionItem('id');

  req = req.clone({ redirect: 'error' });

  // Attach X-CSRF-Token only to authorized API requests when csrf_token cookie is present.
  const isMutatingOrAuthCookie =
    ['POST', 'PUT', 'PATCH', 'DELETE'].includes(req.method.toUpperCase()) ||
    isAuthorizedAuthEndpoint(req.url, '/api/auth/refresh-token', allowedOrigin, baseOrigin) ||
    isAuthorizedAuthEndpoint(req.url, '/api/auth/logout', allowedOrigin, baseOrigin);

  if (isMutatingOrAuthCookie && !req.headers.has(CSRF_HEADER_NAME)) {
    const csrfToken = readCsrfCookie();
    if (csrfToken) {
      req = req.clone({
        setHeaders: {
          [CSRF_HEADER_NAME]: csrfToken
        }
      });
    }
  }

  if (
    isAuthorizedAuthEndpoint(
      req.url,
      '/api/auth/refresh-token',
      allowedOrigin,
      baseOrigin
    )
  ) {
    return next(req);
  }

  const isLogoutEndpoint = isAuthorizedAuthEndpoint(
    req.url,
    '/api/auth/logout',
    allowedOrigin,
    baseOrigin
  );

  // Preserve explicit Authorization header already set by AuthService.logout()
  const token = SessionService.getSessionItem('token');
  if (token && !req.headers.has('Authorization') && !isLogoutEndpoint) {
    req = req.clone({
      setHeaders: {
        Authorization: `Bearer ${token}`
      }
    });
  } else if (token && !req.headers.has('Authorization') && isLogoutEndpoint) {
    req = req.clone({
      setHeaders: {
        Authorization: `Bearer ${token}`
      }
    });
  }

  return next(req).pipe(
    catchError(err => {
      const isNoRefreshAuthEndpoint =
        isLogoutEndpoint ||
        isAuthorizedAuthEndpoint(
          req.url,
          '/api/auth/login',
          allowedOrigin,
          baseOrigin
        ) ||
        isAuthorizedAuthEndpoint(
          req.url,
          '/api/auth/register',
          allowedOrigin,
          baseOrigin
        );

      if (
        err.status === 401 &&
        !isNoRefreshAuthEndpoint &&
        !req.context.get(SKIP_AUTH_REFRESH) &&
        !RETRIED_REQUESTS.has(req) &&
        !logoutState.isLoggingOut() &&
        !SessionService.explicitLogout &&
        requestLogoutGeneration === logoutState.generation &&
        requestSessionGeneration === SessionService.sessionGeneration
      ) {
        return handle401(
          req,
          next,
          auth,
          logoutState,
          requestLogoutGeneration,
          requestSessionGeneration,
          requestCredentialVersion,
          requestUserId,
          allowedOrigin,
          baseOrigin
        );
      }

      return throwError(() => err);
    })
  );
};

function handle401(
  req: HttpRequest<unknown>,
  next: HttpHandlerFn,
  auth: AuthService,
  logoutState: LogoutStateService,
  requestLogoutGeneration: number,
  requestSessionGeneration: number,
  requestCredentialVersion: number,
  requestUserId: unknown,
  allowedOrigin: string,
  baseOrigin?: string
): Observable<HttpEvent<unknown>> {
  if (!isAuthorizedApiUrl(req.url, allowedOrigin, baseOrigin)) {
    return next(req);
  }

  const isRequestInvalidated = (): boolean =>
    logoutState.isLoggingOut() ||
    SessionService.explicitLogout ||
    requestLogoutGeneration !== logoutState.generation ||
    requestSessionGeneration !== SessionService.sessionGeneration ||
    requestUserId !== SessionService.getSessionItem('id');

  if (isRequestInvalidated()) {
    return throwError(
      () => new Error('Session invalidated by logout')
    );
  }

  const currentTokenRaw = SessionService.getSessionItem('token');
  const currentToken = currentTokenRaw ? String(currentTokenRaw) : null;

  // GF-02 (GFR-01): bounded credentialVersion check replaces unbounded fromTokens.
  if (
    !isRefreshing &&
    currentToken &&
    requestCredentialVersion < SessionService.credentialVersion
  ) {
    const retried = req.clone({
      setHeaders: {
        Authorization: `Bearer ${currentToken}`
      }
    });
    RETRIED_REQUESTS.add(retried);
    return next(retried);
  }

  if (!isRefreshing) {
    isRefreshing = true;
    activeRefreshGeneration = requestSessionGeneration;

    const currentRefreshSubject =
      new BehaviorSubject<string | null>(null);

    refreshSubject = currentRefreshSubject;

    let refreshSettled = false;

    return auth.refreshToken().pipe(
      switchMap(res => {
        if (
          isRequestInvalidated() ||
          activeRefreshGeneration !== SessionService.sessionGeneration
        ) {
          return throwError(
            () => new Error('Session invalidated by logout')
          );
        }

        SessionService.advanceCredential(res.token);

        refreshSettled = true;
        isRefreshing = false;
        activeRefreshGeneration = null;

        currentRefreshSubject.next(res.token);
        currentRefreshSubject.complete();

        const retried = req.clone({
          setHeaders: {
            Authorization: `Bearer ${res.token}`
          }
        });
        RETRIED_REQUESTS.add(retried);
        return next(retried);
      }),
      catchError(err => {
        if (!refreshSettled) {
          refreshSettled = true;
          isRefreshing = false;
          activeRefreshGeneration = null;
          currentRefreshSubject.error(err);
        }

        return throwError(() => err);
      }),
      finalize(() => {
        if (!refreshSettled) {
          refreshSettled = true;
          isRefreshing = false;
          activeRefreshGeneration = null;
          currentRefreshSubject.error(
            new Error('Token refresh cancelled')
          );
        }
      })
    );
  }

  return refreshSubject.pipe(
    filter(token => token !== null),
    take(1),
    switchMap(token => {
      if (isRequestInvalidated()) {
        return throwError(
          () => new Error('Session invalidated by logout')
        );
      }

      const retried = req.clone({
        setHeaders: {
          Authorization: `Bearer ${token}`
        }
      });
      RETRIED_REQUESTS.add(retried);
      return next(retried);
    })
  );
}
