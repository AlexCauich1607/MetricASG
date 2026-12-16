
import { Injectable } from '@angular/core';
import { apiUrl } from '../core/config/api-origin';
import { HttpClient, HttpParams } from '@angular/common/http';
import { Observable } from 'rxjs';

import {
  ReevaluationNotification,
  NotificationPreference,
  NotificationPreferenceUpdate,
  NotificationCenterItem,
  NotificationUnreadCountResponse,
  NotificationEventType,
  NotificationEventPreference,
  NotificationEventPreferenceUpdate
} from '../models/notification';

@Injectable({
  providedIn: 'root'
})
export class NotificationService {

  private readonly apiUrl =
    apiUrl('/api/notifications');

  constructor(private http: HttpClient) {}

  getMyNotifications(): Observable<ReevaluationNotification[]> {
    return this.http.get<ReevaluationNotification[]>(
      `${this.apiUrl}/me`
    );
  }

  getNotificationCenter(
    limit = 20,
    offset = 0
  ): Observable<NotificationCenterItem[]> {
    const params = new HttpParams()
      .set('limit', String(limit))
      .set('offset', String(offset));

    return this.http.get<NotificationCenterItem[]>(
      `${this.apiUrl}/me/center`,
      { params }
    );
  }

  getUnreadCount(): Observable<NotificationUnreadCountResponse> {
    return this.http.get<NotificationUnreadCountResponse>(
      `${this.apiUrl}/me/unread-count`
    );
  }

  markAsRead(notificationId: number): Observable<NotificationCenterItem> {
    return this.http.patch<NotificationCenterItem>(
      `${this.apiUrl}/me/${notificationId}/read`,
      {}
    );
  }

  getMyPreferences(): Observable<NotificationPreference> {
    return this.http.get<NotificationPreference>(
      `${this.apiUrl}/preferences/me`
    );
  }

  updateMyPreferences(
    preferences: NotificationPreferenceUpdate
  ): Observable<NotificationPreference> {
    return this.http.put<NotificationPreference>(
      `${this.apiUrl}/preferences/me`,
      preferences
    );
  }

  getMyEventPreferences(): Observable<NotificationEventPreference[]> {
    return this.http.get<NotificationEventPreference[]>(
      `${this.apiUrl}/preferences/me/events`
    );
  }

  updateMyEventPreference(
    eventType: NotificationEventType,
    preferences: NotificationEventPreferenceUpdate
  ): Observable<NotificationEventPreference> {
    return this.http.put<NotificationEventPreference>(
      `${this.apiUrl}/preferences/me/events/${eventType}`,
      preferences
    );
  }
}
