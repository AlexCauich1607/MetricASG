import {
  HttpClient,
  HttpErrorResponse,
  provideHttpClient,
  withInterceptors
} from '@angular/common/http';
import {
  HttpTestingController,
  provideHttpClientTesting
} from '@angular/common/http/testing';
import { fakeAsync, flushMicrotasks, tick, TestBed } from '@angular/core/testing';
import { provideRouter } from '@angular/router';

import {
  API_ORIGIN,
  authInterceptor
} from '../interceptors/auth.interceptor';
import { AuthService } from '../../services/auth.service';
import { LogoutStateService } from '../../services/logout-state.service';
import {
  clearLegacyAuthStorage,
  SessionService
} from '../../shared/class/temporalStorage';
import { AuthSessionManager } from './auth-session-manager.service';
import {
  AUTH_COORDINATION_LOCK,
  MultiTabAuthService,
  PASSTHROUGH_AUTH_LOCK
} from './multi-tab-auth.service';

describe('GATE-R02-B2-B Angular Auth Security (IF12-43, GFR-01, CSRF, Logout SID)', () => {
  let http: HttpClient;
  let httpMock: HttpTestingController;
  let authService: AuthService;
  let sessionManager: AuthSessionManager;
  let multiTab: MultiTabAuthService;
  let logoutState: LogoutStateService;

  beforeEach(() => {
    SessionService.resetForTest();
    sessionStorage.clear();
    localStorage.clear();
    document.cookie = 'csrf_token=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=/';

    TestBed.configureTestingModule({
      providers: [
        provideRouter([]),
        provideHttpClient(withInterceptors([authInterceptor])),
        provideHttpClientTesting(),
        { provide: API_ORIGIN, useValue: 'http://localhost:8000' },
        { provide: AUTH_COORDINATION_LOCK, useValue: PASSTHROUGH_AUTH_LOCK }
      ]
    });

    http = TestBed.inject(HttpClient);
    httpMock = TestBed.inject(HttpTestingController);
    authService = TestBed.inject(AuthService);
    sessionManager = TestBed.inject(AuthSessionManager);
    multiTab = TestBed.inject(MultiTabAuthService);
    logoutState = TestBed.inject(LogoutStateService);
  });

  afterEach(() => {
    httpMock.verify();
    SessionService.resetForTest();
    sessionStorage.clear();
    localStorage.clear();
    document.cookie = 'csrf_token=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=/';
  });

  it('IF12-43: stores access JWT strictly in memory and selectively cleans legacy Web Storage', () => {
    sessionStorage.setItem('token', '"legacy-jwt"');
    sessionStorage.setItem('metricasg-selected-company-id', '42');
    localStorage.setItem('refresh_token', 'legacy-refresh');
    localStorage.setItem('ui-theme-pref', 'light');

    clearLegacyAuthStorage();

    expect(sessionStorage.getItem('token')).toBeNull();
    expect(localStorage.getItem('refresh_token')).toBeNull();
    expect(sessionStorage.getItem('metricasg-selected-company-id')).toBe('42');
    expect(localStorage.getItem('ui-theme-pref')).toBe('light');

    SessionService.establishSession({
      token: 'mem-jwt-1',
      id: 7,
      role: 'user',
      user: 'Alice'
    });

    expect(SessionService.getSessionItem('token')).toBe('mem-jwt-1');
    expect(sessionStorage.getItem('token')).toBeNull();
    expect(localStorage.getItem('token')).toBeNull();
    expect(SessionService.status()).toBe('authenticated');
  });

  it('IF12-43: restores session via HttpOnly refresh cookie and /profile/me on bootstrap', async () => {
    const initPromise = sessionManager.initialize();
    await new Promise(resolve => setTimeout(resolve, 10));

    const refreshReq = httpMock.expectOne('http://localhost:8000/api/auth/refresh-token');
    expect(refreshReq.request.withCredentials).toBeTrue();
    refreshReq.flush({ token: 'restored-jwt' });

    await new Promise(resolve => setTimeout(resolve, 10));
    const meReq = httpMock.expectOne('http://localhost:8000/api/users/profile/me');
    expect(meReq.request.headers.get('Authorization')).toBe('Bearer restored-jwt');
    meReq.flush({ id: 12, name: 'Bob', role: 'user', profile_photo: null });

    const ok = await initPromise;
    expect(ok).toBeTrue();
    expect(SessionService.status()).toBe('authenticated');
    expect(SessionService.getSessionItem('token')).toBe('restored-jwt');
    expect(SessionService.getSessionItem('id')).toBe(12);
  });

  it('IF12-43: marks transient_error on 500/network during restore without authenticating', async () => {
    const initPromise = sessionManager.initialize();
    await new Promise(resolve => setTimeout(resolve, 10));

    const refreshReq = httpMock.expectOne('http://localhost:8000/api/auth/refresh-token');
    refreshReq.flush('Server error', { status: 503, statusText: 'Service Unavailable' });

    const ok = await initPromise;
    expect(ok).toBeFalse();
    expect(SessionService.status()).toBe('transient_error');
    expect(SessionService.hasActiveSession()).toBeFalse();
  });

  it('GFR-01 / GF-02: late 401 across multiple refreshes reuses current credential without second refresh', () => {
    SessionService.establishSession({
      token: 'jwt-v1',
      id: 1,
      role: 'user'
    });

    let req1Result: unknown;
    let req2Result: unknown;

    // Request 1 sent with v1
    http.get('http://localhost:8000/api/data/1').subscribe(res => (req1Result = res));
    // Request 2 also sent with v1
    http.get('http://localhost:8000/api/data/2').subscribe(res => (req2Result = res));

    const r1 = httpMock.expectOne('http://localhost:8000/api/data/1');
    const r2 = httpMock.expectOne('http://localhost:8000/api/data/2');
    expect(r1.request.headers.get('Authorization')).toBe('Bearer jwt-v1');
    expect(r2.request.headers.get('Authorization')).toBe('Bearer jwt-v1');

    // Request 1 gets 401 -> triggers single-flight refresh -> jwt-v2
    r1.flush({}, { status: 401, statusText: 'Unauthorized' });
    const ref1 = httpMock.expectOne('http://localhost:8000/api/auth/refresh-token');
    ref1.flush({ token: 'jwt-v2' });

    // Simulate another subsequent refresh -> jwt-v3
    SessionService.advanceCredential('jwt-v3');

    const r1Retry = httpMock.expectOne('http://localhost:8000/api/data/1');
    expect(r1Retry.request.headers.get('Authorization')).toBe('Bearer jwt-v2');
    r1Retry.flush({ ok: 1 });

    // Late 401 arrives for Request 2 (which was sent at v1 < current v3) -> reuses jwt-v3 without refresh!
    r2.flush({}, { status: 401, statusText: 'Unauthorized' });
    httpMock.expectNone('http://localhost:8000/api/auth/refresh-token');

    const r2Retry = httpMock.expectOne('http://localhost:8000/api/data/2');
    expect(r2Retry.request.headers.get('Authorization')).toBe('Bearer jwt-v3');
    r2Retry.flush({ ok: 2 });

    expect(req1Result).toEqual({ ok: 1 });
    expect(req2Result).toEqual({ ok: 2 });
  });

  it('CSRF: attaches X-CSRF-Token only to authorized API URLs when csrf_token cookie exists', () => {
    document.cookie = 'csrf_token=csrf-abc-123; path=/';

    http.post('http://localhost:8000/api/auth/refresh-token', {}).subscribe();
    const apiReq = httpMock.expectOne('http://localhost:8000/api/auth/refresh-token');
    expect(apiReq.request.headers.get('X-CSRF-Token')).toBe('csrf-abc-123');
    apiReq.flush({ token: 't' });

    http.post('https://external.example.com/hook', {}).subscribe();
    const extReq = httpMock.expectOne('https://external.example.com/hook');
    expect(extReq.request.headers.has('X-CSRF-Token')).toBeFalse();
    extReq.flush({});
  });

  it('Logout SID: captures Bearer token before clearing local state and reports remoteRevoked=false on network error', () => {
    SessionService.establishSession({
      token: 'active-sid-jwt',
      id: 9,
      role: 'user'
    });
    document.cookie = 'csrf_token=csrf-logout-1; path=/';

    let result: any;
    authService.logout().subscribe(res => (result = res));

    // Local session is cleared immediately without waiting for network
    expect(SessionService.hasActiveSession()).toBeFalse();
    expect(SessionService.getSessionItem('token')).toBeNull();

    const logoutReq = httpMock.expectOne('http://localhost:8000/api/auth/logout');
    expect(logoutReq.request.headers.get('Authorization')).toBe('Bearer active-sid-jwt');
    expect(logoutReq.request.headers.get('X-CSRF-Token')).toBe('csrf-logout-1');
    logoutReq.error(new ProgressEvent('network'));

    expect(result).toEqual({
      success: false,
      localCleared: true,
      remoteRevoked: false
    });
  });

  it('MultiTab: broadcasts only minimal metadata (never tokens or secrets)', () => {
    const spy = spyOn<any>(multiTab, 'broadcast').and.callThrough();
    SessionService.establishSession({
      token: 'secret-jwt-should-not-broadcast',
      id: 5,
      role: 'user'
    });
    authService.logout().subscribe();
    httpMock.expectOne('http://localhost:8000/api/auth/logout').flush({ success: true });

    expect(spy).toHaveBeenCalledWith('LOGOUT', SessionService.sessionGeneration, 5);
  });

  it('OBS-R02-B2-03: obsolete initialization error does not wipe a newer established session', async () => {
    const initPromise = sessionManager.initialize();
    await new Promise(resolve => setTimeout(resolve, 10));

    const refreshReq = httpMock.expectOne('http://localhost:8000/api/auth/refresh-token');
    // Simulate another login establishing a newer session while restore is in flight
    SessionService.establishSession({
      token: 'newer-login-jwt',
      id: 99,
      role: 'user',
      user: 'Newer'
    });

    // Now the stale refresh fails with 401 -> must NOT call SessionService.logout()
    refreshReq.flush({}, { status: 401, statusText: 'Unauthorized' });

    const ok = await initPromise;
    expect(ok).toBeFalse();
    expect(SessionService.hasActiveSession()).toBeTrue();
    expect(SessionService.getSessionItem('token')).toBe('newer-login-jwt');
    expect(SessionService.getSessionItem('id')).toBe(99);
  });

  it('OBS-R02-B2-03: /profile/me failure during initialize does not leave provisional token in SessionService', async () => {
    const initPromise = sessionManager.initialize();
    await new Promise(resolve => setTimeout(resolve, 10));

    const refreshReq = httpMock.expectOne('http://localhost:8000/api/auth/refresh-token');
    refreshReq.flush({ token: 'provisional-jwt' });

    await new Promise(resolve => setTimeout(resolve, 10));
    const meReq = httpMock.expectOne('http://localhost:8000/api/users/profile/me');
    meReq.flush({}, { status: 500, statusText: 'Server Error' });

    const ok = await initPromise;
    expect(ok).toBeFalse();
    expect(SessionService.hasActiveSession()).toBeFalse();
    expect(SessionService.getSessionItem('token')).toBeNull();
    expect(SessionService.status()).toBe('transient_error');
  });

  it('R05-T12: cancels a stalled refresh and resolves bootstrap as transient', fakeAsync(() => {
    let result: boolean | undefined;
    sessionManager.initialize().then(value => result = value);
    const req = httpMock.expectOne('http://localhost:8000/api/auth/refresh-token');
    tick(10_000);
    expect(req.cancelled).toBeTrue();
    expect(result).toBeFalse();
    expect(SessionService.status()).toBe('transient_error');
    expect(SessionService.hasActiveSession()).toBeFalse();
  }));

  it('R05-T12: cancels a stalled profile without storing provisional token', fakeAsync(() => {
    let result: boolean | undefined;
    sessionManager.initialize().then(value => result = value);
    httpMock.expectOne('http://localhost:8000/api/auth/refresh-token').flush({ token: 'provisional' });
    flushMicrotasks();
    const req = httpMock.expectOne('http://localhost:8000/api/users/profile/me');
    tick(10_000);
    expect(req.cancelled).toBeTrue();
    expect(result).toBeFalse();
    expect(SessionService.getSessionItem('token')).toBeNull();
    expect(SessionService.status()).toBe('transient_error');
  }));

  it('R05-T12: profile 401 never starts a nested refresh', fakeAsync(() => {
    let result: boolean | undefined;
    sessionManager.initialize().then(value => result = value);
    httpMock.expectOne('http://localhost:8000/api/auth/refresh-token').flush({ token: 'provisional' });
    flushMicrotasks();
    httpMock.expectOne('http://localhost:8000/api/users/profile/me').flush({}, {status: 401, statusText: 'Unauthorized'});
    flushMicrotasks();
    httpMock.expectNone('http://localhost:8000/api/auth/refresh-token');
    expect(result).toBeFalse();
    expect(SessionService.hasActiveSession()).toBeFalse();
  }));

  it('R05-T12: lock timeout discards late acquisition without sending requests', fakeAsync(() => {
    let late!: () => Promise<boolean>;
    let signal: AbortSignal | undefined;
    spyOn(multiTab, 'runWithAuthLock').and.callFake((operation, abortSignal) => {
      late = operation as () => Promise<boolean>;
      signal = abortSignal;
      return new Promise<never>(() => {});
    });
    let result: boolean | undefined;
    sessionManager.initialize().then(value => result = value);
    tick(10_000);
    expect(signal?.aborted).toBeTrue();
    expect(result).toBeFalse();
    expect(SessionService.status()).toBe('transient_error');
    late();
    flushMicrotasks();
    httpMock.expectNone('http://localhost:8000/api/auth/refresh-token');
  }));

  it('R05-T12: timeout cannot invalidate a newer session', fakeAsync(() => {
    sessionManager.initialize();
    const req = httpMock.expectOne('http://localhost:8000/api/auth/refresh-token');
    SessionService.establishSession({ token: 'newer', id: 99, role: 'user' });
    tick(10_000);
    expect(req.cancelled).toBeTrue();
    expect(SessionService.getSessionItem('token')).toBe('newer');
    expect(SessionService.status()).toBe('authenticated');
  }));

});
