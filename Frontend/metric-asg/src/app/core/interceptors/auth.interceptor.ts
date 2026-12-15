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
  isAuthorizedApiUrl,
  isAuthorizedAuthEndpoint
} from '../config/api-origin';

export const API_ORIGIN = new InjectionToken<string>('API_ORIGIN');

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

interface RefreshRecord {
  logoutState: LogoutStateService;
  generation: number;
  userId: unknown;
  toToken: string;
  fromTokens: Set<string>;
}

let isRefreshing = false;
let refreshSubject = new BehaviorSubject<string | null>(null);
let lastRefresh: RefreshRecord | null = null;

export const authInterceptor: HttpInterceptorFn = (
  req: HttpRequest<unknown>,
  next: HttpHandlerFn
): Observable<HttpEvent<unknown>> => {
  const auth = inject(AuthService);
  const logoutState = inject(LogoutStateService);
  const allowedOrigin = inject(API_ORIGIN, { optional: true }) ?? DEFAULT_API_ORIGIN;

  const requestGeneration = logoutState.generation;
  const requestUserId = SessionService.getSessionItem('id');
  const baseOrigin = getBrowserBaseOrigin();

  if (!isAuthorizedApiUrl(req.url, allowedOrigin, baseOrigin)) {
    return next(req);
  }

  req = req.clone({ redirect: 'error' });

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

  const token = SessionService.getSessionItem('token');

  if (token) {
    req = req.clone({
      setHeaders: {
        Authorization: `Bearer ${token}`
      }
    });
  }

  return next(req).pipe(
    catchError(err => {
      const isNoRefreshAuthEndpoint =
        isAuthorizedAuthEndpoint(
          req.url,
          '/api/auth/logout',
          allowedOrigin,
          baseOrigin
        ) ||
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
        !logoutState.isLoggingOut() &&
        requestGeneration === logoutState.generation
      ) {
        return handle401(
          req,
          next,
          auth,
          logoutState,
          requestGeneration,
          requestUserId,
          token ? String(token) : null,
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
  requestGeneration: number,
  requestUserId: unknown,
  sentToken: string | null,
  allowedOrigin: string,
  baseOrigin?: string
): Observable<HttpEvent<unknown>> {
  if (!isAuthorizedApiUrl(req.url, allowedOrigin, baseOrigin)) {
    return next(req);
  }

  const isRequestInvalidated = (): boolean =>
    logoutState.isLoggingOut() ||
    requestGeneration !== logoutState.generation ||
    requestUserId !== SessionService.getSessionItem('id');

  if (isRequestInvalidated()) {
    return throwError(
      () => new Error('Session invalidated by logout')
    );
  }

  const currentTokenRaw = SessionService.getSessionItem('token');
  const currentToken = currentTokenRaw ? String(currentTokenRaw) : null;

  if (
    !isRefreshing &&
    sentToken &&
    currentToken &&
    currentToken !== sentToken &&
    lastRefresh !== null &&
    lastRefresh.logoutState === logoutState &&
    lastRefresh.generation === requestGeneration &&
    lastRefresh.userId === requestUserId &&
    lastRefresh.toToken === currentToken &&
    lastRefresh.fromTokens.has(sentToken)
  ) {
    return next(
      req.clone({
        setHeaders: {
          Authorization: `Bearer ${currentToken}`
        }
      })
    );
  }

  if (!isRefreshing) {
    isRefreshing = true;

    const currentRefreshSubject =
      new BehaviorSubject<string | null>(null);

    refreshSubject = currentRefreshSubject;

    let refreshSettled = false;

    return auth.refreshToken().pipe(
      switchMap(res => {
        if (isRequestInvalidated()) {
          return throwError(
            () => new Error('Session invalidated by logout')
          );
        }

        SessionService.setSessionItem('token', res.token);

        if (sentToken) {
          const fromTokens =
            lastRefresh &&
            lastRefresh.logoutState === logoutState &&
            lastRefresh.generation === requestGeneration &&
            lastRefresh.userId === requestUserId &&
            lastRefresh.toToken === sentToken
              ? new Set(lastRefresh.fromTokens).add(sentToken)
              : new Set([sentToken]);

          lastRefresh = {
            logoutState,
            generation: requestGeneration,
            userId: requestUserId,
            toToken: res.token,
            fromTokens
          };
        } else {
          lastRefresh = null;
        }

        refreshSettled = true;
        isRefreshing = false;

        currentRefreshSubject.next(res.token);
        currentRefreshSubject.complete();

        return next(
          req.clone({
            setHeaders: {
              Authorization: `Bearer ${res.token}`
            }
          })
        );
      }),
      catchError(err => {
        if (!refreshSettled) {
          refreshSettled = true;
          isRefreshing = false;
          lastRefresh = null;

          currentRefreshSubject.error(err);
        }

        return throwError(() => err);
      }),
      finalize(() => {
        if (!refreshSettled) {
          refreshSettled = true;
          isRefreshing = false;
          lastRefresh = null;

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

      return next(
        req.clone({
          setHeaders: {
            Authorization: `Bearer ${token}`
          }
        })
      );
    })
  );
}
