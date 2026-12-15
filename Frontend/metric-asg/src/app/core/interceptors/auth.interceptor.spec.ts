import { TestBed } from '@angular/core/testing';
import {
  HttpErrorResponse,
  HttpRequest,
  HttpResponse,
  HttpHandlerFn
} from '@angular/common/http';
import { AuthService } from '../../services/auth.service';
import { SessionService } from '../../shared/class/temporalStorage';
import { API_ORIGIN, authInterceptor } from './auth.interceptor';
import { DEFAULT_API_ORIGIN } from '../config/api-origin';
import { Observable, of, Subject, throwError } from 'rxjs';
import { LogoutStateService } from '../../services/logout-state.service';

describe('AuthInterceptor', () => {
  let authService: jasmine.SpyObj<AuthService>;
  let logoutState: LogoutStateService;

  beforeEach(() => {
    SessionService.resetForTest();
    sessionStorage.clear();

    authService = jasmine.createSpyObj<AuthService>(
      'AuthService',
      ['refreshToken']
    );

    TestBed.configureTestingModule({
      providers: [
        {
          provide: AuthService,
          useValue: authService
        },
        {
          provide: API_ORIGIN,
          useValue: window.location.origin
        }
      ]
    });

    logoutState = TestBed.inject(LogoutStateService);
  });

  afterEach(() => {
    SessionService.resetForTest();
    sessionStorage.clear();
  });

  function executeInterceptor(
    request: HttpRequest<any>,
    next: HttpHandlerFn
  ): Observable<any> {
    return TestBed.runInInjectionContext(() =>
      authInterceptor(request, next)
    );
  }

  it('should add authorization header when token exists', () => {
    SessionService.setSessionItem('token', 'test-token');

    const request = new HttpRequest('GET', '/api/test');

    const next = jasmine.createSpy('next').and.returnValue(
      of(new HttpResponse({ status: 200 }))
    );

    executeInterceptor(request, next).subscribe();

    expect(next).toHaveBeenCalled();

    const interceptedRequest = next.calls.mostRecent()
      .args[0] as HttpRequest<any>;

    expect(
      interceptedRequest.headers.get('Authorization')
    ).toBe('Bearer test-token');
  });

  it('should not add authorization header when token does not exist', () => {
    const request = new HttpRequest('GET', '/api/test');

    const next = jasmine.createSpy('next').and.returnValue(
      of(new HttpResponse({ status: 200 }))
    );

    executeInterceptor(request, next).subscribe();

    expect(next).toHaveBeenCalled();

    const interceptedRequest = next.calls.mostRecent()
      .args[0] as HttpRequest<any>;

    expect(
      interceptedRequest.headers.has('Authorization')
    ).toBeFalse();
  });

  it('should propagate errors different from 401', () => {
    const request = new HttpRequest('GET', '/api/test');

    const error = {
      status: 500,
      message: 'Internal server error'
    };

    const next = jasmine.createSpy('next').and.returnValue(
      throwError(() => error)
    );

    let receivedError: any;

    executeInterceptor(request, next).subscribe({
      error: err => {
        receivedError = err;
      }
    });

    expect(receivedError).toBe(error);
    expect(authService.refreshToken).not.toHaveBeenCalled();
  });

  it('should propagate 403 errors without refreshing the token', () => {
    SessionService.setSessionItem('token', 'test-token');

    const forbiddenError = {
      status: 403,
      message: 'Forbidden'
    };

    const request = new HttpRequest('GET', '/api/test');

    const next = jasmine.createSpy('next').and.returnValue(
      throwError(() => forbiddenError)
    );

    let receivedError: any;

    executeInterceptor(request, next).subscribe({
      error: error => {
        receivedError = error;
      }
    });

    expect(receivedError).toBe(forbiddenError);
    expect(authService.refreshToken).not.toHaveBeenCalled();
    expect(next).toHaveBeenCalledTimes(1);
  });

  it('should refresh token and retry request after 401', () => {
    SessionService.setSessionItem('token', 'old-token');

    authService.refreshToken.and.returnValue(
      of({ token: 'new-token' })
    );

    const request = new HttpRequest('GET', '/api/test');

    let requestCount = 0;

    const next = jasmine.createSpy('next').and.callFake(
      (req: HttpRequest<any>): Observable<any> => {
        requestCount++;

        if (requestCount === 1) {
          expect(
            req.headers.get('Authorization')
          ).toBe('Bearer old-token');

          return throwError(() => ({
            status: 401
          }));
        }

        expect(
          req.headers.get('Authorization')
        ).toBe('Bearer new-token');

        return of(
          new HttpResponse({
            status: 200,
            body: { success: true }
          })
        );
      }
    );

    let response: any;

    executeInterceptor(request, next).subscribe({
      next: value => {
        response = value;
      }
    });

    expect(authService.refreshToken).toHaveBeenCalledTimes(1);
    expect(SessionService.getSessionItem('token')).toBe('new-token');
    expect(next).toHaveBeenCalledTimes(2);
    expect(response.status).toBe(200);
  });

  it('should propagate refresh token errors', () => {
    SessionService.setSessionItem('token', 'old-token');

    const refreshError = {
      status: 401,
      message: 'Refresh token expired'
    };

    authService.refreshToken.and.returnValue(
      throwError(() => refreshError)
    );

    const request = new HttpRequest('GET', '/api/test');

    const next = jasmine.createSpy('next').and.returnValue(
      throwError(() => ({
        status: 401
      }))
    );

    let receivedError: any;

    executeInterceptor(request, next).subscribe({
      error: error => {
        receivedError = error;
      }
    });

    expect(authService.refreshToken).toHaveBeenCalledTimes(1);
    expect(receivedError).toBe(refreshError);
    expect(next).toHaveBeenCalledTimes(1);
  });

  it('should not refresh the token during authorized logout', () => {
    SessionService.setSessionItem('token', 'old-token');

    logoutState.beginAuthorization();
    logoutState.authorizeLogout();

    authService.refreshToken.and.returnValue(
      of({ token: 'new-token' })
    );

    const unauthorizedError = { status: 401 };

    const request = new HttpRequest('GET', '/api/test');

    const next = jasmine.createSpy('next').and.returnValue(
      throwError(() => unauthorizedError)
    );

    let receivedError: any;

    executeInterceptor(request, next).subscribe({
      error: error => {
        receivedError = error;
      }
    });

    expect(authService.refreshToken).not.toHaveBeenCalled();
    expect(next).toHaveBeenCalledTimes(1);
    expect(receivedError).toBe(unauthorizedError);

    expect(SessionService.getSessionItem('token'))
      .toBe('old-token');
  });

  it('should not refresh the token when logout returns 401', () => {
    SessionService.setSessionItem('token', 'old-token');

    authService.refreshToken.and.returnValue(
      of({ token: 'new-token' })
    );

    const unauthorizedError = { status: 401 };

    const request = new HttpRequest(
      'POST',
      '/api/auth/logout',
      {}
    );

    const next = jasmine.createSpy('next').and.returnValue(
      throwError(() => unauthorizedError)
    );

    let receivedError: any;

    executeInterceptor(request, next).subscribe({
      error: error => {
        receivedError = error;
      }
    });

    expect(authService.refreshToken).not.toHaveBeenCalled();
    expect(next).toHaveBeenCalledTimes(1);
    expect(receivedError).toBe(unauthorizedError);
  });
  it('should discard a refresh response received after logout', () => {
    SessionService.setSessionItem('token', 'old-token');

    const pendingRefresh = new Subject<{ token: string }>();

    authService.refreshToken.and.returnValue(
      pendingRefresh.asObservable()
    );

    const request = new HttpRequest('GET', '/api/test');

    const next = jasmine.createSpy('next').and.returnValues(
      throwError(() => ({ status: 401 })),
      of(new HttpResponse({ status: 200 }))
    );

    let receivedResponse: any;

    executeInterceptor(request, next).subscribe({
      next: response => {
        receivedResponse = response;
      },
      error: () => { }
    });

    expect(authService.refreshToken).toHaveBeenCalledTimes(1);

    logoutState.beginAuthorization();
    logoutState.authorizeLogout();

    SessionService.logout();

    logoutState.finishLogout();

    pendingRefresh.next({ token: 'late-token' });
    pendingRefresh.complete();

    expect(SessionService.getSessionItem('token')).toBeNull();
    expect(next).toHaveBeenCalledTimes(1);
    expect(receivedResponse).toBeUndefined();
  });
  it('should allow token refresh while logout authorization is pending', () => {
    SessionService.setSessionItem('token', 'old-token');

    logoutState.beginAuthorization();

    authService.refreshToken.and.returnValue(
      of({ token: 'new-token' })
    );

    const request = new HttpRequest('GET', '/api/test');

    const next = jasmine.createSpy('next').and.returnValues(
      throwError(() => ({ status: 401 })),
      of(new HttpResponse({ status: 200 }))
    );

    let receivedResponse: any;

    executeInterceptor(request, next).subscribe({
      next: response => {
        receivedResponse = response;
      }
    });

    expect(authService.refreshToken).toHaveBeenCalledTimes(1);
    expect(next).toHaveBeenCalledTimes(2);

    expect(SessionService.getSessionItem('token'))
      .toBe('new-token');

    expect(receivedResponse.status).toBe(200);
    expect(logoutState.phase()).toBe('authorizing');

    logoutState.cancelAuthorization();
  });
  it('should share one token refresh between concurrent requests', () => {
    SessionService.setSessionItem('token', 'old-token');

    const pendingRefresh = new Subject<{ token: string }>();

    authService.refreshToken.and.returnValue(
      pendingRefresh.asObservable()
    );

    const firstRequest = new HttpRequest('GET', '/api/first');
    const secondRequest = new HttpRequest('GET', '/api/second');

    const firstNext = jasmine.createSpy('firstNext').and.returnValues(
      throwError(() => ({ status: 401 })),
      of(new HttpResponse({ status: 200 }))
    );

    const secondNext = jasmine.createSpy('secondNext').and.returnValues(
      throwError(() => ({ status: 401 })),
      of(new HttpResponse({ status: 200 }))
    );

    const firstResponse = jasmine.createSpy('firstResponse');
    const secondResponse = jasmine.createSpy('secondResponse');

    executeInterceptor(firstRequest, firstNext).subscribe({
      next: firstResponse
    });

    executeInterceptor(secondRequest, secondNext).subscribe({
      next: secondResponse
    });

    expect(authService.refreshToken).toHaveBeenCalledTimes(1);
    expect(firstNext).toHaveBeenCalledTimes(1);
    expect(secondNext).toHaveBeenCalledTimes(1);

    pendingRefresh.next({ token: 'new-token' });
    pendingRefresh.complete();

    expect(firstNext).toHaveBeenCalledTimes(2);
    expect(secondNext).toHaveBeenCalledTimes(2);

    expect(firstResponse).toHaveBeenCalledTimes(1);
    expect(secondResponse).toHaveBeenCalledTimes(1);

    expect(SessionService.getSessionItem('token'))
      .toBe('new-token');
  });
  it('should invalidate concurrent refresh requests during logout', () => {
    SessionService.setSessionItem('token', 'old-token');

    const pendingRefresh = new Subject<{ token: string }>();

    authService.refreshToken.and.returnValue(
      pendingRefresh.asObservable()
    );

    const firstNext = jasmine.createSpy('firstNext').and.returnValues(
      throwError(() => ({ status: 401 })),
      of(new HttpResponse({ status: 200 }))
    );

    const secondNext = jasmine.createSpy('secondNext').and.returnValues(
      throwError(() => ({ status: 401 })),
      of(new HttpResponse({ status: 200 }))
    );

    const firstResponse = jasmine.createSpy('firstResponse');
    const secondResponse = jasmine.createSpy('secondResponse');

    const firstError = jasmine.createSpy('firstError');
    const secondError = jasmine.createSpy('secondError');

    executeInterceptor(
      new HttpRequest('GET', '/api/first'),
      firstNext
    ).subscribe({
      next: firstResponse,
      error: firstError
    });

    executeInterceptor(
      new HttpRequest('GET', '/api/second'),
      secondNext
    ).subscribe({
      next: secondResponse,
      error: secondError
    });

    expect(authService.refreshToken).toHaveBeenCalledTimes(1);

    logoutState.beginAuthorization();
    logoutState.authorizeLogout();

    pendingRefresh.next({ token: 'invalid-token' });
    pendingRefresh.complete();

    expect(firstNext).toHaveBeenCalledTimes(1);
    expect(secondNext).toHaveBeenCalledTimes(1);

    expect(firstResponse).not.toHaveBeenCalled();
    expect(secondResponse).not.toHaveBeenCalled();

    expect(firstError).toHaveBeenCalledTimes(1);
    expect(secondError).toHaveBeenCalledTimes(1);

    expect(SessionService.getSessionItem('token'))
      .toBe('old-token');

    SessionService.logout();
    logoutState.finishLogout();
  });
  it('should allow token refresh in a new session after logout', () => {
    SessionService.setSessionItem('token', 'old-token');

    const pendingRefresh = new Subject<{ token: string }>();

    authService.refreshToken.and.returnValue(
      pendingRefresh.asObservable()
    );

    const oldNext = jasmine.createSpy('oldNext').and.returnValue(
      throwError(() => ({ status: 401 }))
    );

    executeInterceptor(
      new HttpRequest('GET', '/api/old-session'),
      oldNext
    ).subscribe({
      error: () => { }
    });

    logoutState.beginAuthorization();
    logoutState.authorizeLogout();

    SessionService.logout();
    logoutState.finishLogout();

    pendingRefresh.next({ token: 'invalid-token' });
    pendingRefresh.complete();

    expect(SessionService.getSessionItem('token')).toBeNull();

    // Simular un nuevo inicio de sesión.
    SessionService.setSessionItem('token', 'new-session-token');

    authService.refreshToken.and.returnValue(
      of({ token: 'renewed-session-token' })
    );

    const newNext = jasmine.createSpy('newNext').and.returnValues(
      throwError(() => ({ status: 401 })),
      of(new HttpResponse({ status: 200 }))
    );

    const newResponse = jasmine.createSpy('newResponse');

    executeInterceptor(
      new HttpRequest('GET', '/api/new-session'),
      newNext
    ).subscribe({
      next: newResponse
    });

    expect(authService.refreshToken).toHaveBeenCalledTimes(2);
    expect(newNext).toHaveBeenCalledTimes(2);
    expect(newResponse).toHaveBeenCalledTimes(1);

    expect(SessionService.getSessionItem('token'))
      .toBe('renewed-session-token');
  });
  it('should allow a new refresh after the active refresh is cancelled', () => {
    SessionService.setSessionItem('token', 'old-token');

    const pendingRefresh = new Subject<{ token: string }>();

    authService.refreshToken.and.returnValue(
      pendingRefresh.asObservable()
    );

    const firstNext = jasmine.createSpy('firstNext').and.returnValue(
      throwError(() => ({ status: 401 }))
    );

    const firstSubscription = executeInterceptor(
      new HttpRequest('GET', '/api/first'),
      firstNext
    ).subscribe({
      error: () => { }
    });

    expect(authService.refreshToken).toHaveBeenCalledTimes(1);

    // Cancelar la solicitud antes de recibir el token.
    firstSubscription.unsubscribe();

    pendingRefresh.complete();

    // Una nueva solicitud debe poder iniciar otra renovación.
    authService.refreshToken.and.returnValue(
      of({ token: 'new-token' })
    );

    const secondNext = jasmine.createSpy('secondNext').and.returnValues(
      throwError(() => ({ status: 401 })),
      of(new HttpResponse({ status: 200 }))
    );

    const secondResponse = jasmine.createSpy('secondResponse');

    const secondSubscription = executeInterceptor(
      new HttpRequest('GET', '/api/second'),
      secondNext
    ).subscribe({
      next: secondResponse,
      error: () => { }
    });

    expect(authService.refreshToken).toHaveBeenCalledTimes(2);
    expect(secondNext).toHaveBeenCalledTimes(2);
    expect(secondResponse).toHaveBeenCalledTimes(1);

    expect(SessionService.getSessionItem('token'))
      .toBe('new-token');

    secondSubscription.unsubscribe();
  });
  it('should notify waiting requests when the active refresh is cancelled', () => {
    SessionService.setSessionItem('token', 'old-token');

    const pendingRefresh = new Subject<{ token: string }>();

    authService.refreshToken.and.returnValue(
      pendingRefresh.asObservable()
    );

    const firstNext = jasmine.createSpy('firstNext').and.returnValue(
      throwError(() => ({ status: 401 }))
    );

    const secondNext = jasmine.createSpy('secondNext').and.returnValue(
      throwError(() => ({ status: 401 }))
    );

    const secondResponse = jasmine.createSpy('secondResponse');
    const secondError = jasmine.createSpy('secondError');

    const firstSubscription = executeInterceptor(
      new HttpRequest('GET', '/api/first'),
      firstNext
    ).subscribe({
      error: () => { }
    });

    const secondSubscription = executeInterceptor(
      new HttpRequest('GET', '/api/second'),
      secondNext
    ).subscribe({
      next: secondResponse,
      error: secondError
    });

    // Ambas solicitudes comparten una renovación.
    expect(authService.refreshToken).toHaveBeenCalledTimes(1);
    expect(firstNext).toHaveBeenCalledTimes(1);
    expect(secondNext).toHaveBeenCalledTimes(1);
    expect(secondSubscription.closed).toBeFalse();

    // Cancelar la solicitud que inició la renovación.
    firstSubscription.unsubscribe();

    // La solicitud en espera debe recibir el error.
    expect(secondError).toHaveBeenCalledTimes(1);

    expect(secondError).toHaveBeenCalledWith(
      jasmine.any(Error)
    );

    expect(secondError.calls.mostRecent().args[0].message)
      .toBe('Token refresh cancelled');

    expect(secondResponse).not.toHaveBeenCalled();
    expect(secondNext).toHaveBeenCalledTimes(1);
    expect(secondSubscription.closed).toBeTrue();

    // No debe modificarse el token existente.
    expect(SessionService.getSessionItem('token'))
      .toBe('old-token');

    pendingRefresh.complete();
    secondSubscription.unsubscribe();
  });

  describe('Origin destination protection (HU-069-T03)', () => {
    beforeEach(() => {
      TestBed.resetTestingModule();
      TestBed.configureTestingModule({
        providers: [
          {
            provide: AuthService,
            useValue: authService
          },
          {
            provide: API_ORIGIN,
            useValue: DEFAULT_API_ORIGIN
          }
        ]
      });
      logoutState = TestBed.inject(LogoutStateService);
    });

    it('attaches Bearer token for authorized absolute URL (including case and normalized port)', () => {
      SessionService.setSessionItem('token', 'secret-jwt');

      for (const url of [
        'http://localhost:8000/api/users/profile/me',
        'http://LOCALHOST:8000/api/users/profile/me'
      ]) {
        let forwardedHeaders = '' as string | null;
        const next: HttpHandlerFn = req => {
          forwardedHeaders = req.headers.get('Authorization');
          return of(new HttpResponse({ status: 200, body: {} }));
        };

        executeInterceptor(new HttpRequest('GET', url), next).subscribe();
        expect(forwardedHeaders).toBe('Bearer secret-jwt');
      }
    });

    it('does not attach Authorization and does not trigger refresh on unauthorized external, similar-host, wrong-port, wrong-scheme, malformed, or credential-embedded URLs', () => {
      SessionService.setSessionItem('token', 'secret-jwt');
      authService.refreshToken.and.returnValue(of({ token: 'new-token' }));

      const unauthorizedUrls = [
        'https://evil.example.com/api/data',
        'http://localhost:8000.evil.com/api/data',
        'http://my-localhost:8000/api/data',
        'http://localhost:8001/api/data',
        'https://localhost:8000/api/data',
        'http://localhost/api/data',
        'ftp://localhost:8000/api/data',
        'http://user:pass@localhost:8000/api/data',
        '//evil.example.com/api/data',
        'http://[::1',
        '/api/relative-on-non-api-origin'
      ];

      for (const url of unauthorizedUrls) {
        let sawAuthHeader = false;
        const next: HttpHandlerFn = req => {
          sawAuthHeader = req.headers.has('Authorization');
          return throwError(() => new HttpErrorResponse({ status: 401, url }));
        };

        executeInterceptor(new HttpRequest('GET', url), next).subscribe({
          error: () => { }
        });

        expect(sawAuthHeader).toBeFalse();
        expect(authService.refreshToken).not.toHaveBeenCalled();
      }
    });

    it('matches refresh-token and logout only on authorized origin and exact pathname (including query strings)', () => {
      SessionService.setSessionItem('token', 'secret-jwt');
      authService.refreshToken.and.returnValue(of({ token: 'new-token' }));

      // Legitimate refresh-token with query string: should not attach Authorization
      let refreshSawAuth = true;
      executeInterceptor(
        new HttpRequest('POST', 'http://localhost:8000/api/auth/refresh-token?attempt=1', {}),
        req => {
          refreshSawAuth = req.headers.has('Authorization');
          return of(new HttpResponse({ status: 200, body: {} }));
        }
      ).subscribe();
      expect(refreshSawAuth).toBeFalse();

      // External /refresh-token must not be treated as authorized refresh endpoint and must not get Authorization
      let externalRefreshSawAuth = true;
      executeInterceptor(
        new HttpRequest('POST', 'https://evil.example.com/api/auth/refresh-token', {}),
        req => {
          externalRefreshSawAuth = req.headers.has('Authorization');
          return of(new HttpResponse({ status: 200, body: {} }));
        }
      ).subscribe();
      expect(externalRefreshSawAuth).toBeFalse();

      // Legitimate logout with query string returning 401 must not trigger refresh
      executeInterceptor(
        new HttpRequest('POST', 'http://localhost:8000/api/auth/logout?reason=manual', {}),
        () => throwError(() => new HttpErrorResponse({ status: 401 }))
      ).subscribe({
        error: () => { }
      });
      expect(authService.refreshToken).not.toHaveBeenCalled();
    });

    it('does not trigger refreshToken when /api/auth/login returns 401 (OBS-C01)', () => {
      authService.refreshToken.and.returnValue(of({ token: 'new-token' }));

      for (const loginUrl of [
        'http://localhost:8000/api/auth/login',
        'http://localhost:8000/api/auth/login?next=/user'
      ]) {
        const loginError = new HttpErrorResponse({
          status: 401,
          error: { detail: 'Invalid credentials' },
          url: loginUrl
        });
        let receivedError: unknown = null;

        executeInterceptor(
          new HttpRequest('POST', loginUrl, {
            email: 'u@test.local',
            password: 'WrongPassword1!'
          }),
          () => throwError(() => loginError)
        ).subscribe({
          error: err => {
            receivedError = err;
          }
        });

        expect(authService.refreshToken).not.toHaveBeenCalled();
        expect(receivedError).toBe(loginError);
      }
    });
  });

  describe('Redirect protection policy (R-02.2 / B2-T04)', () => {
    beforeEach(() => {
      TestBed.resetTestingModule();
      TestBed.configureTestingModule({
        providers: [
          {
            provide: AuthService,
            useValue: authService
          },
          {
            provide: API_ORIGIN,
            useValue: DEFAULT_API_ORIGIN
          }
        ]
      });
      logoutState = TestBed.inject(LogoutStateService);
    });

    it('applies redirect: "error" to all authorized API endpoints including auth, invitations, and Bearer/non-Bearer requests', () => {
      const endpoints = [
        { method: 'POST', url: 'http://localhost:8000/api/auth/login', body: { email: 'u@test.local', password: 'p' }, withCredentials: true, withToken: false },
        { method: 'POST', url: 'http://localhost:8000/api/auth/register', body: { email: 'u@test.local' }, withCredentials: false, withToken: false },
        { method: 'POST', url: 'http://localhost:8000/api/auth/create-admin', body: { email: 'a@test.local' }, withCredentials: false, withToken: true },
        { method: 'POST', url: 'http://localhost:8000/api/auth/change-password', body: { password: 'new' }, withCredentials: false, withToken: true },
        { method: 'POST', url: 'http://localhost:8000/api/auth/refresh-token', body: {}, withCredentials: true, withToken: false },
        { method: 'POST', url: 'http://localhost:8000/api/auth/logout', body: {}, withCredentials: true, withToken: true },
        { method: 'POST', url: 'http://localhost:8000/api/company-invitations', body: { email: 'i@test.local' }, withCredentials: false, withToken: true },
        { method: 'GET', url: 'http://LOCALHOST:8000/api/evaluations/1/evidences', body: null, withCredentials: false, withToken: true },
        { method: 'GET', url: 'http://localhost:8000/api/public-catalog', body: null, withCredentials: false, withToken: false }
      ];

      for (const ep of endpoints) {
        SessionService.resetForTest();
        sessionStorage.clear();
        if (ep.withToken) {
          SessionService.setSessionItem('token', 'jwt-r022');
        }

        let forwardedReq: HttpRequest<unknown> | null = null;
        const req = new HttpRequest(ep.method as 'GET' | 'POST', ep.url, ep.body, {
          withCredentials: ep.withCredentials
        }).clone({
          setHeaders: { 'X-Custom-Header': 'preserved' }
        });

        executeInterceptor(req, r => {
          forwardedReq = r;
          return of(new HttpResponse({ status: 200 }));
        }).subscribe();

        expect(forwardedReq).not.toBeNull();
        expect(forwardedReq!.redirect).withContext(ep.url).toBe('error');
        expect(forwardedReq!.withCredentials).withContext(ep.url).toBe(ep.withCredentials);
        expect(forwardedReq!.body).withContext(ep.url).toEqual(ep.body);
        expect(forwardedReq!.headers.get('X-Custom-Header')).toBe('preserved');

        if (ep.url.endsWith('/refresh-token')) {
          expect(forwardedReq!.headers.has('Authorization')).toBeFalse();
        } else if (ep.withToken) {
          expect(forwardedReq!.headers.get('Authorization')).toBe('Bearer jwt-r022');
        } else {
          expect(forwardedReq!.headers.has('Authorization')).toBeFalse();
        }
      }
    });

    it('does not alter redirect or attach credentials for unauthorized origins or relative URLs on non-API baseOrigin', () => {
      SessionService.setSessionItem('token', 'jwt-r022');

      const unauthorized = [
        'https://evil.example.com/api/auth/login',
        'http://localhost:8001/api/auth/login',
        'https://localhost:8000/api/auth/login',
        'http://localhost/api/auth/login',
        '/api/relative-on-app-origin'
      ];

      for (const url of unauthorized) {
        let forwardedReq: HttpRequest<unknown> | null = null;
        const req = new HttpRequest('POST', url, { secret: 'no-leak' });

        executeInterceptor(req, r => {
          forwardedReq = r;
          return of(new HttpResponse({ status: 200 }));
        }).subscribe();

        expect(forwardedReq).not.toBeNull();
        expect(forwardedReq!.redirect).not.toBe('error');
        expect(forwardedReq!.headers.has('Authorization')).toBeFalse();
      }
    });

    it('preserves redirect: "error" across 401 single-flight refresh and subsequent retries', () => {
      SessionService.setSessionItem('token', 'expired-jwt');
      const pendingRefresh = new Subject<{ token: string }>();
      authService.refreshToken.and.returnValue(pendingRefresh.asObservable());

      const seenRedirectsFirst: string[] = [];
      const seenRedirectsSecond: string[] = [];
      let call1 = 0;
      let call2 = 0;

      const next1: HttpHandlerFn = req => {
        call1++;
        seenRedirectsFirst.push(req.redirect);
        if (call1 === 1) {
          return throwError(() => new HttpErrorResponse({ status: 401 }));
        }
        return of(new HttpResponse({ status: 200 }));
      };

      const next2: HttpHandlerFn = req => {
        call2++;
        seenRedirectsSecond.push(req.redirect);
        if (call2 === 1) {
          return throwError(() => new HttpErrorResponse({ status: 401 }));
        }
        return of(new HttpResponse({ status: 200 }));
      };

      executeInterceptor(
        new HttpRequest('POST', 'http://localhost:8000/api/evaluations/1/evidences', { data: 1 }),
        next1
      ).subscribe();
      executeInterceptor(
        new HttpRequest('POST', 'http://localhost:8000/api/evaluations/1/evidences', { data: 2 }),
        next2
      ).subscribe();

      pendingRefresh.next({ token: 'fresh-jwt' });
      pendingRefresh.complete();

      expect(authService.refreshToken).toHaveBeenCalledTimes(1);
      expect(seenRedirectsFirst).toEqual(['error', 'error']);
      expect(seenRedirectsSecond).toEqual(['error', 'error']);
    });

    it('does not trigger recursive refresh or mutate session when redirect-blocked network error (status 0) occurs', () => {
      SessionService.setSessionItem('token', 'active-jwt');
      authService.refreshToken.and.returnValue(of({ token: 'should-not-happen' }));

      const networkError = new HttpErrorResponse({
        status: 0,
        statusText: 'Unknown Error',
        url: 'http://localhost:8000/api/evaluations/1/evidences'
      });

      let receivedError: unknown = null;
      executeInterceptor(
        new HttpRequest('POST', 'http://localhost:8000/api/evaluations/1/evidences', { data: 1 }),
        () => throwError(() => networkError)
      ).subscribe({
        error: err => {
          receivedError = err;
        }
      });

      expect(receivedError).toBe(networkError);
      expect(authService.refreshToken).not.toHaveBeenCalled();
      expect(SessionService.getSessionItem('token')).toBe('active-jwt');
    });
  });

  describe('Single-flight late 401 and session isolation (GF-02)', () => {
    it('reuses refreshed token without calling refreshToken again when a late 401 arrives after refresh completes', () => {
      SessionService.setSessionItem('token', 'old-token');
      SessionService.setSessionItem('id', 42);

      const pendingRefresh = new Subject<{ token: string }>();
      authService.refreshToken.and.returnValue(pendingRefresh.asObservable());

      const firstTrigger = new Subject<HttpResponse<unknown>>();
      const secondTrigger = new Subject<HttpResponse<unknown>>();

      let firstAttempts = 0;
      let secondAttempts = 0;
      const firstAuthHeaders: Array<string | null> = [];
      const secondAuthHeaders: Array<string | null> = [];

      const firstNext: HttpHandlerFn = req => {
        firstAttempts++;
        firstAuthHeaders.push(req.headers.get('Authorization'));
        if (firstAttempts === 1) {
          return firstTrigger.asObservable();
        }
        return of(new HttpResponse({ status: 200, body: { ok: 1 } }));
      };

      const secondNext: HttpHandlerFn = req => {
        secondAttempts++;
        secondAuthHeaders.push(req.headers.get('Authorization'));
        if (secondAttempts === 1) {
          return secondTrigger.asObservable();
        }
        return of(new HttpResponse({ status: 200, body: { ok: 2 } }));
      };

      const firstResponse = jasmine.createSpy('firstResponse');
      const secondResponse = jasmine.createSpy('secondResponse');

      executeInterceptor(new HttpRequest('GET', '/api/first'), firstNext).subscribe({
        next: firstResponse
      });
      executeInterceptor(new HttpRequest('GET', '/api/second'), secondNext).subscribe({
        next: secondResponse
      });

      // 1. First request fails with 401 and completes refresh before second request fails
      firstTrigger.error(new HttpErrorResponse({ status: 401 }));
      expect(authService.refreshToken).toHaveBeenCalledTimes(1);

      pendingRefresh.next({ token: 'new-token' });
      pendingRefresh.complete();

      expect(firstResponse).toHaveBeenCalledTimes(1);
      expect(SessionService.getSessionItem('token')).toBe('new-token');

      // 2. Second request receives its 401 *after* the first refresh already settled (isRefreshing === false)
      secondTrigger.error(new HttpErrorResponse({ status: 401 }));

      expect(authService.refreshToken).toHaveBeenCalledTimes(1);
      expect(secondAttempts).toBe(2);
      expect(firstAuthHeaders).toEqual(['Bearer old-token', 'Bearer new-token']);
      expect(secondAuthHeaders).toEqual(['Bearer old-token', 'Bearer new-token']);
      expect(secondResponse).toHaveBeenCalledTimes(1);
    });

    it('preserves single-retry limit when a late 401 retry still returns 401', () => {
      SessionService.setSessionItem('token', 'old-token');
      SessionService.setSessionItem('id', 42);

      authService.refreshToken.and.returnValue(of({ token: 'new-token' }));

      const firstNext: HttpHandlerFn = () =>
        firstCalls++ === 0
          ? throwError(() => new HttpErrorResponse({ status: 401 }))
          : of(new HttpResponse({ status: 200 }));
      let firstCalls = 0;

      const secondTrigger = new Subject<HttpResponse<unknown>>();
      let secondAttempts = 0;
      const retryError = new HttpErrorResponse({ status: 401 });
      const secondNext: HttpHandlerFn = () => {
        secondAttempts++;
        if (secondAttempts === 1) {
          return secondTrigger.asObservable();
        }
        return throwError(() => retryError);
      };

      const secondError = jasmine.createSpy('secondError');

      executeInterceptor(new HttpRequest('GET', '/api/second'), secondNext).subscribe({
        error: secondError
      });

      // Complete refresh on first request
      executeInterceptor(new HttpRequest('GET', '/api/first'), firstNext).subscribe();
      expect(authService.refreshToken).toHaveBeenCalledTimes(1);

      // Late 401 on second request retries once with new-token and propagates the retry 401 without looping
      secondTrigger.error(new HttpErrorResponse({ status: 401 }));

      expect(authService.refreshToken).toHaveBeenCalledTimes(1);
      expect(secondAttempts).toBe(2);
      expect(secondError).toHaveBeenCalledWith(retryError);
    });

    it('rejects late 401 without reusing token when session user identity changes', () => {
      SessionService.setSessionItem('token', 'user-a-token');
      SessionService.setSessionItem('id', 101);

      const trigger = new Subject<HttpResponse<unknown>>();
      const next = jasmine.createSpy('next').and.returnValue(trigger.asObservable());
      const onError = jasmine.createSpy('onError');

      executeInterceptor(new HttpRequest('GET', '/api/profile'), next).subscribe({
        error: onError
      });

      // Simulate session switch to another user without LogoutStateService
      SessionService.setSessionItem('id', 202);
      SessionService.setSessionItem('token', 'user-b-token');

      trigger.error(new HttpErrorResponse({ status: 401 }));

      expect(authService.refreshToken).not.toHaveBeenCalled();
      expect(next).toHaveBeenCalledTimes(1);
      expect(onError).toHaveBeenCalledTimes(1);
      expect(SessionService.getSessionItem('token')).toBe('user-b-token');
    });

    it('does not reuse a token replaced externally by a new login instead of refreshToken', () => {
      SessionService.setSessionItem('token', 'session-a-token');

      const trigger = new Subject<HttpResponse<unknown>>();
      let attempts = 0;
      const next: HttpHandlerFn = req => {
        attempts++;
        if (attempts === 1) {
          return trigger.asObservable();
        }
        expect(req.headers.get('Authorization')).not.toBe('Bearer external-login-token');
        return of(new HttpResponse({ status: 200 }));
      };

      authService.refreshToken.and.returnValue(of({ token: 'refreshed-from-cookie' }));

      executeInterceptor(new HttpRequest('GET', '/api/data'), next).subscribe();

      // Token changes in storage externally (not via refreshToken)
      SessionService.setSessionItem('token', 'external-login-token');

      trigger.error(new HttpErrorResponse({ status: 401 }));

      expect(authService.refreshToken).toHaveBeenCalledTimes(1);
      expect(attempts).toBe(2);
    });

    it('rejects late 401 when logout generation incremented even if a new session later refreshed', () => {
      SessionService.setSessionItem('token', 'old-session-token');
      SessionService.setSessionItem('id', 1);

      const staleTrigger = new Subject<HttpResponse<unknown>>();
      const staleNext = jasmine.createSpy('staleNext').and.returnValue(staleTrigger.asObservable());
      const staleError = jasmine.createSpy('staleError');

      executeInterceptor(new HttpRequest('GET', '/api/stale'), staleNext).subscribe({
        error: staleError
      });

      // Logout increments generation
      logoutState.beginAuthorization();
      logoutState.authorizeLogout();
      SessionService.logout();
      logoutState.finishLogout();

      // New session logs in with same user id and refreshes token
      SessionService.setSessionItem('token', 'new-session-token');
      SessionService.setSessionItem('id', 1);
      authService.refreshToken.and.returnValue(of({ token: 'new-session-refreshed' }));

      let newCalls = 0;
      executeInterceptor(new HttpRequest('GET', '/api/new'), () =>
        newCalls++ === 0
          ? throwError(() => new HttpErrorResponse({ status: 401 }))
          : of(new HttpResponse({ status: 200 }))
      ).subscribe();

      expect(authService.refreshToken).toHaveBeenCalledTimes(1);

      // Stale request from old generation arrives with 401
      staleTrigger.error(new HttpErrorResponse({ status: 401 }));

      expect(authService.refreshToken).toHaveBeenCalledTimes(1);
      expect(staleNext).toHaveBeenCalledTimes(1);
      expect(staleError).toHaveBeenCalledTimes(1);
    });
  });

});
