import { TestBed } from '@angular/core/testing';
import { provideHttpClient } from '@angular/common/http';
import {
  HttpTestingController,
  provideHttpClientTesting
} from '@angular/common/http/testing';

import { NotificationService } from './notification.service';
import {
  NotificationPreference,
  ReevaluationNotification
} from '../models/notification';

describe('NotificationService', () => {
  let service: NotificationService;
  let http: HttpTestingController;

  const apiUrl = 'http://localhost:8000/api/notifications';

  beforeEach(() => {
    TestBed.configureTestingModule({
      providers: [
        provideHttpClient(),
        provideHttpClientTesting()
      ]
    });

    service = TestBed.inject(NotificationService);
    http = TestBed.inject(HttpTestingController);
  });

  afterEach(() => {
    http.verify();
  });

  it('should retrieve the current user notifications', () => {
    const notifications: ReevaluationNotification[] = [
      {
        id: 1,
        target_date: '2027-05-05',
        reminder_type: 'FIRST',
        created_at: '2027-04-05T09:00:00'
      },
      {
        id: 2,
        target_date: '2027-05-05',
        reminder_type: 'SECOND',
        created_at: '2027-04-28T09:00:00'
      },
      {
        id: 3,
        target_date: '2027-05-05',
        reminder_type: 'DUE',
        created_at: '2027-05-05T09:00:00'
      }
    ];

    const next = jasmine.createSpy('next');

    service.getMyNotifications().subscribe({
      next,
      error: fail
    });

    const request = http.expectOne(`${apiUrl}/me`);

    expect(request.request.method).toBe('GET');

    request.flush(notifications);

    expect(next).toHaveBeenCalledOnceWith(notifications);
  });

  it('should return an empty notification list', () => {
    const next = jasmine.createSpy('next');

    service.getMyNotifications().subscribe({
      next,
      error: fail
    });

    const request = http.expectOne(`${apiUrl}/me`);

    expect(request.request.method).toBe('GET');

    request.flush([]);

    expect(next).toHaveBeenCalledOnceWith([]);
  });

  it('should retrieve the current user preferences', () => {
    const preferences: NotificationPreference = {
      in_app_enabled: true,
      email_enabled: false
    };

    const next = jasmine.createSpy('next');

    service.getMyPreferences().subscribe({
      next,
      error: fail
    });

    const request = http.expectOne(`${apiUrl}/preferences/me`);

    expect(request.request.method).toBe('GET');

    request.flush(preferences);

    expect(next).toHaveBeenCalledOnceWith(preferences);
  });

  it('should update the current user preferences', () => {
    const preferences: NotificationPreference = {
      in_app_enabled: false,
      email_enabled: true
    };

    const next = jasmine.createSpy('next');

    service.updateMyPreferences(preferences).subscribe({
      next,
      error: fail
    });

    const request = http.expectOne(`${apiUrl}/preferences/me`);

    expect(request.request.method).toBe('PUT');
    expect(request.request.body).toEqual(preferences);

    request.flush(preferences);

    expect(next).toHaveBeenCalledOnceWith(preferences);
  });

  it('should propagate notification retrieval errors', () => {
    const next = jasmine.createSpy('next');
    const error = jasmine.createSpy('error');

    service.getMyNotifications().subscribe({
      next,
      error
    });

    const request = http.expectOne(`${apiUrl}/me`);

    request.flush(
      { detail: 'Service unavailable' },
      {
        status: 503,
        statusText: 'Service Unavailable'
      }
    );

    expect(next).not.toHaveBeenCalled();
    expect(error).toHaveBeenCalledTimes(1);
    expect(error.calls.mostRecent().args[0].status).toBe(503);
  });

  it('should propagate preference update errors', () => {
    const next = jasmine.createSpy('next');
    const error = jasmine.createSpy('error');

    service.updateMyPreferences({
      in_app_enabled: true,
      email_enabled: false
    }).subscribe({
      next,
      error
    });

    const request = http.expectOne(`${apiUrl}/preferences/me`);

    request.flush(
      { detail: 'Unauthorized' },
      {
        status: 401,
        statusText: 'Unauthorized'
      }
    );

    expect(next).not.toHaveBeenCalled();
    expect(error).toHaveBeenCalledTimes(1);
    expect(error.calls.mostRecent().args[0].status).toBe(401);
  });
});
