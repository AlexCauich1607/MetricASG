import { ChangeDetectionStrategy, Component, EventEmitter, Input, Output } from '@angular/core';
import {
  NotificationCenterItem,
  NotificationEventPreference,
  NotificationEventType
} from '../../../../models/notification';

@Component({
  selector: 'app-notification-menu',
  standalone: true,
  templateUrl: './notification-menu.component.html',
  styleUrl: './notification-menu.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class NotificationMenuComponent {
  @Input() notifications: NotificationCenterItem[] = [];
  @Input() notificationsLoading = false;
  @Input() notificationsError = false;
  @Input() unreadCount = 0;
  @Input() currentPage = 1;
  @Input() hasNextPage = false;
  @Input() markingIds = new Set<number>();

  @Input() showPreferences = false;
  @Input() eventPreferences: NotificationEventPreference[] = [];
  @Input() preferencesLoading = false;
  @Input() preferencesError = false;
  @Input() savingPreferenceTypes = new Set<NotificationEventType>();

  @Output() readonly opened = new EventEmitter<void>();
  @Output() readonly togglePreferences = new EventEmitter<void>();
  @Output() readonly reloadNotifications = new EventEmitter<number>();
  @Output() readonly pageChange = new EventEmitter<number>();
  @Output() readonly notificationSelected = new EventEmitter<NotificationCenterItem>();
  @Output() readonly markReadRequested = new EventEmitter<{ notification: NotificationCenterItem; event: Event }>();
  @Output() readonly reloadPreferences = new EventEmitter<void>();
  @Output() readonly preferenceToggled = new EventEmitter<{
    pref: NotificationEventPreference;
    channel: 'in_app_enabled' | 'email_enabled';
  }>();

  getEventTypeLabel(eventType: string): string {
    switch (eventType) {
      case 'REEVALUATION_REMINDER':
        return 'Recordatorio de reevaluación';
      case 'COMPANY_INVITATION_CREATED':
        return 'Invitación a empresa';
      case 'COMPANY_INVITATION_RESENT':
        return 'Invitación reenviada';
      case 'IMPROVEMENT_ACTION_DUE':
        return 'Acción de mejora próxima';
      case 'IMPROVEMENT_ACTION_OVERDUE':
        return 'Acción de mejora vencida';
      default:
        return 'Notificación';
    }
  }

  getNotificationIcon(eventType: string): string {
    switch (eventType) {
      case 'REEVALUATION_REMINDER':
        return 'bi-calendar-event';
      case 'COMPANY_INVITATION_CREATED':
      case 'COMPANY_INVITATION_RESENT':
        return 'bi-envelope-paper';
      case 'IMPROVEMENT_ACTION_DUE':
      case 'IMPROVEMENT_ACTION_OVERDUE':
        return 'bi-clipboard-check';
      default:
        return 'bi-bell';
    }
  }

  formatNotificationDate(dateStr: string): string {
    const parsed = new Date(dateStr);
    if (Number.isNaN(parsed.getTime())) {
      return dateStr;
    }
    return parsed.toLocaleString('es-MX', {
      day: '2-digit',
      month: '2-digit',
      year: 'numeric',
      hour: '2-digit',
      minute: '2-digit'
    });
  }
}
