import { TestBed } from '@angular/core/testing';
import {
  HttpTestingController,
  provideHttpClientTesting
} from '@angular/common/http/testing';
import { provideHttpClient, withXhr } from '@angular/common/http';

import { AuthService } from './auth.service';
import { SessionService } from '../shared/class/temporalStorage';
import {
  AUTH_COORDINATION_LOCK,
  PASSTHROUGH_AUTH_LOCK
} from '../core/services/multi-tab-auth.service';

describe('AuthService', () => {
  let service: AuthService;
  let httpTestingController: HttpTestingController;

  const apiUrl = 'http://localhost:8000/api/auth/';

  beforeEach(() => {
    SessionService.resetForTest();
    sessionStorage.clear();

    TestBed.configureTestingModule({
      providers: [
        AuthService,
        provideHttpClient(withXhr()),
        provideHttpClientTesting(),
        { provide: AUTH_COORDINATION_LOCK, useValue: PASSTHROUGH_AUTH_LOCK }
      ]
    });

    service = TestBed.inject(AuthService);
    httpTestingController = TestBed.inject(HttpTestingController);
  });

  afterEach(() => {
    httpTestingController.verify();
    sessionStorage.clear();
  });

  it('should be created', () => {
    expect(service).toBeTruthy();
  });
  it('should register a personal account without company data', () => {
    const personalData = {
      name: 'Alex',
      lastname: 'Cauich',
      position: 'Developer',
      email: 'personal@test.com',
      phone: '9999999999',
      password: 'Password123!'
    };

    service.createUser(personalData).subscribe(response => {
      expect(response.id).toBe(10);
      expect(Object.prototype.hasOwnProperty.call(response, 'company_name'))
        .toBeFalse();
    });

    const request = httpTestingController.expectOne(
      `${apiUrl}register`
    );

    expect(request.request.method).toBe('POST');
    expect(request.request.body).toEqual(personalData);

    expect(request.request.body.company_name).toBeUndefined();
    expect(request.request.body.company_sector_id).toBeUndefined();
    expect(request.request.body.company_size_id).toBeUndefined();

    request.flush({
      id: 10,
      name: personalData.name,
      lastname: personalData.lastname,
      position: personalData.position,
      email: personalData.email,
      phone: personalData.phone,
      role: 'USER',
      active: true
    });
  });

  it('should propagate personal registration errors', () => {
    const personalData = {
      name: 'Alex',
      lastname: 'Cauich',
      position: 'Developer',
      email: 'existing@test.com',
      phone: '9999999999',
      password: 'Password123!'
    };

    let errorStatus: number | undefined;

    service.createUser(personalData).subscribe({
      next: () => fail('Expected registration to fail'),
      error: error => {
        errorStatus = error.status;
      }
    });

    const request = httpTestingController.expectOne(
      `${apiUrl}register`
    );

    request.flush(
      { detail: 'Email already registered' },
      {
        status: 409,
        statusText: 'Conflict'
      }
    );

    expect(errorStatus).toBe(409);
  });
  it('should login successfully and store session data', () => {
    const loginData = {
      email: 'user@test.com',
      password: 'password123'
    };

    const authResponse = {
      access_token: 'test-access-token',
      token_type: 'bearer',
      user: {
        id: 1,
        name: 'Alex',
        profile_photo: 'photo.jpg',
        role: 'USER',
        email: 'user@test.com',
        last_login: '2026-10-01T16:00:00'
      }
    };

    service.login(loginData as any).subscribe(response => {
      expect(response).toEqual(authResponse);
    });

    const request = httpTestingController.expectOne(
      `${apiUrl}login`
    );

    expect(request.request.method).toBe('POST');
    expect(request.request.body).toEqual(loginData);
    expect(request.request.withCredentials).toBeTrue();

    request.flush(authResponse);

    expect(SessionService.getSessionItem('user'))
      .toBe('Alex');

    expect(SessionService.getSessionItem('role'))
      .toBe('USER');

    expect(SessionService.getSessionItem('token'))
      .toBe('test-access-token');

    expect(sessionStorage.getItem('token')).toBeNull();
    expect(sessionStorage.getItem('company')).toBeNull();

    expect(SessionService.getSessionItem('id'))
      .toBe(1);

    expect(SessionService.getSessionItem('photo'))
      .toBe('photo.jpg');
  });

  it('should propagate login errors', () => {
    const loginData = {
      email: 'user@test.com',
      password: 'wrong-password'
    };

    let errorResponse: any;

    service.login(loginData as any).subscribe({
      next: () => fail('Expected login to fail'),
      error: error => {
        errorResponse = error;
      }
    });

    const request = httpTestingController.expectOne(
      `${apiUrl}login`
    );

    expect(request.request.method).toBe('POST');
    expect(request.request.withCredentials).toBeTrue();

    request.flush(
      {
        detail: 'Incorrect email or password'
      },
      {
        status: 401,
        statusText: 'Unauthorized'
      }
    );

    expect(errorResponse.status).toBe(401);
  });

  it('should refresh the token successfully', () => {
    const refreshResponse = {
      token: 'new-access-token'
    };

    service.refreshToken().subscribe(response => {
      expect(response).toEqual(refreshResponse);
    });

    const request = httpTestingController.expectOne(
      `${apiUrl}refresh-token`
    );

    expect(request.request.method).toBe('POST');
    expect(request.request.body).toEqual({});
    expect(request.request.withCredentials).toBeTrue();

    request.flush(refreshResponse);
  });

  it('should propagate refresh token errors', () => {
    let errorResponse: any;

    service.refreshToken().subscribe({
      next: () => fail('Expected refresh token to fail'),
      error: error => {
        errorResponse = error;
      }
    });

    const request = httpTestingController.expectOne(
      `${apiUrl}refresh-token`
    );

    request.flush(
      {
        detail: 'Refresh token expired'
      },
      {
        status: 401,
        statusText: 'Unauthorized'
      }
    );

    expect(errorResponse.status).toBe(401);
  });

  it('should logout successfully', () => {
    const logoutResponse = {
      success: true
    };

    service.logout().subscribe(response => {
      expect(response).toEqual(jasmine.objectContaining(logoutResponse));
    });

    const request = httpTestingController.expectOne(
      `${apiUrl}logout`
    );

    expect(request.request.method).toBe('POST');
    expect(request.request.body).toEqual({});
    expect(request.request.withCredentials).toBeTrue();

    request.flush(logoutResponse);
  });

  it('should handle logout errors safely by clearing local state and reporting remoteRevoked=false', () => {
    let result: any;

    service.logout().subscribe({
      next: res => {
        result = res;
      }
    });

    const request = httpTestingController.expectOne(
      `${apiUrl}logout`
    );

    request.flush(
      {
        detail: 'Logout failed'
      },
      {
        status: 500,
        statusText: 'Internal Server Error'
      }
    );

    expect(result).toEqual({
      success: false,
      localCleared: true,
      remoteRevoked: false
    });
  });
  it('should login a personal user without a company', () => {
    const loginData = {
      email: 'personal@test.com',
      password: 'Password123!'
    };

    const authResponse = {
      access_token: 'personal-access-token',
      token_type: 'bearer',
      user: {
        id: 15,
        name: 'Personal',
        profile_photo: null,
        role: 'USER',
        email: 'personal@test.com',
        last_login: '2026-11-21T10:00:00'
      }
    };

    service.login(loginData).subscribe(response => {
      expect(response).toEqual(authResponse);
    });

    const request = httpTestingController.expectOne(
      `${apiUrl}login`
    );

    expect(request.request.method).toBe('POST');
    expect(request.request.body).toEqual(loginData);
    expect(request.request.withCredentials).toBeTrue();

    request.flush(authResponse);

    expect(SessionService.getSessionItem('user'))
      .toBe('Personal');

    expect(SessionService.getSessionItem('token'))
      .toBe('personal-access-token');

    expect(sessionStorage.getItem('token')).toBeNull();
    expect(sessionStorage.getItem('company')).toBeNull();

    expect(SessionService.getSessionItem('id'))
      .toBe(15);
  });
});