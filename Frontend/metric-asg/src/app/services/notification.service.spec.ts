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

  it('should request notification center with limit and offset', () => {
    let response: any[] | undefined;

    service.getNotificationCenter(10, 20).subscribe(res => {
      response = res;
    });

    const request = http.expectOne(
      req =>
        req.url === `${apiUrl}/me/center` &&
        req.params.get('limit') === '10' &&
        req.params.get('offset') === '20'
    );
    expect(request.request.method).toBe('GET');

    const mockItems = [
      {
        id: 11,
        event_type: 'IMPROVEMENT_ACTION_DUE',
        channel: 'IN_APP',
        status: 'SENT',
        title: 'Acción próxima',
        message: 'Vence pronto',
        company_id: 2,
        resource_type: 'evaluation',
        resource_id: 9,
        created_at: '2026-12-15T10:00:00Z',
        read_at: null
      }
    ];
    request.flush(mockItems);
    expect(response).toEqual(mockItems);
  });

  it('should fetch unread notification count', () => {
    let count: number | undefined;

    service.getUnreadCount().subscribe(res => {
      count = res.unread_count;
    });

    const request = http.expectOne(`${apiUrl}/me/unread-count`);
    expect(request.request.method).toBe('GET');
    request.flush({ unread_count: 7 });
    expect(count).toBe(7);
  });

  it('should mark a notification as read via PATCH', () => {
    const result: { readAt: string | null } = { readAt: null };

    service.markAsRead(42).subscribe(res => {
      result.readAt = res.read_at;
    });

    const request = http.expectOne(`${apiUrl}/me/42/read`);
    expect(request.request.method).toBe('PATCH');
    expect(request.request.body).toEqual({});
    request.flush({
      id: 42,
      event_type: 'COMPANY_INVITATION_CREATED',
      channel: 'IN_APP',
      status: 'SENT',
      title: 'Invitación',
      message: 'Nueva invitación',
      company_id: 1,
      resource_type: 'company_invitation',
      resource_id: 4,
      created_at: '2026-12-15T10:00:00Z',
      read_at: '2026-12-15T10:05:00Z'
    });
    expect(result.readAt).toBe('2026-12-15T10:05:00Z');
  });

  it('should fetch and update per-event notification preferences', () => {
    let listResult: any[] | undefined;
    service.getMyEventPreferences().subscribe(res => {
      listResult = res;
    });
    const getReq = http.expectOne(`${apiUrl}/preferences/me/events`);
    expect(getReq.request.method).toBe('GET');
    getReq.flush([
      {
        event_type: 'REEVALUATION_REMINDER',
        in_app_enabled: true,
        email_enabled: false
      }
    ]);
    expect(listResult?.length).toBe(1);

    let updated: any;
    service.updateMyEventPreference('IMPROVEMENT_ACTION_OVERDUE', {
      in_app_enabled: true,
      email_enabled: true
    }).subscribe(res => {
      updated = res;
    });
    const putReq = http.expectOne(
      `${apiUrl}/preferences/me/events/IMPROVEMENT_ACTION_OVERDUE`
    );
    expect(putReq.request.method).toBe('PUT');
    expect(putReq.request.body).toEqual({
      in_app_enabled: true,
      email_enabled: true
    });
    putReq.flush({
      event_type: 'IMPROVEMENT_ACTION_OVERDUE',
      in_app_enabled: true,
      email_enabled: true
    });
    expect(updated?.email_enabled).toBeTrue();
  });
});
