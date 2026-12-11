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

let isRefreshing = false;
let refreshSubject = new BehaviorSubject<string | null>(null);

export const authInterceptor: HttpInterceptorFn = (
  req: HttpRequest<unknown>,
  next: HttpHandlerFn
): Observable<HttpEvent<unknown>> => {
  const auth = inject(AuthService);
  const logoutState = inject(LogoutStateService);
  const allowedOrigin = inject(API_ORIGIN, { optional: true }) ?? DEFAULT_API_ORIGIN;

  const requestGeneration = logoutState.generation;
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
  allowedOrigin: string,
  baseOrigin?: string
): Observable<HttpEvent<unknown>> {
  if (!isAuthorizedApiUrl(req.url, allowedOrigin, baseOrigin)) {
    return next(req);
  }

  const isRequestInvalidated = (): boolean =>
    logoutState.isLoggingOut() ||
    requestGeneration !== logoutState.generation;

  if (isRequestInvalidated()) {
    return throwError(
      () => new Error('Session invalidated by logout')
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

          currentRefreshSubject.error(err);
        }

        return throwError(() => err);
      }),
      finalize(() => {
        if (!refreshSettled) {
          refreshSettled = true;
          isRefreshing = false;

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
