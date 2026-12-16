
export type ReminderType = 'FIRST' | 'SECOND' | 'DUE';

export interface ReevaluationNotification {
  id: number;
  target_date: string;
  reminder_type: ReminderType;
  created_at: string;
}

export interface NotificationPreference {
  in_app_enabled: boolean;
  email_enabled: boolean;
}

export interface NotificationPreferenceUpdate {
  in_app_enabled: boolean;
  email_enabled: boolean;
}

export type NotificationEventType =
  | 'REEVALUATION_REMINDER'
  | 'COMPANY_INVITATION_CREATED'
  | 'COMPANY_INVITATION_RESENT'
  | 'IMPROVEMENT_ACTION_DUE'
  | 'IMPROVEMENT_ACTION_OVERDUE';

export const NOTIFICATION_EVENT_TYPES: readonly NotificationEventType[] = [
  'REEVALUATION_REMINDER',
  'COMPANY_INVITATION_CREATED',
  'COMPANY_INVITATION_RESENT',
  'IMPROVEMENT_ACTION_DUE',
  'IMPROVEMENT_ACTION_OVERDUE',
];

export type NotificationChannel = 'IN_APP' | 'EMAIL';

export type NotificationStatus = 'PENDING' | 'SENT' | 'FAILED';

export interface NotificationCenterItem {
  id: number;
  event_type: NotificationEventType | string;
  channel: NotificationChannel | string;
  status: NotificationStatus | string;
  title: string;
  message: string;
  company_id: number | null;
  resource_type: string | null;
  resource_id: number | null;
  created_at: string;
  read_at: string | null;
}

export interface NotificationUnreadCountResponse {
  unread_count: number;
}

export interface NotificationEventPreference {
  event_type: NotificationEventType;
  in_app_enabled: boolean;
  email_enabled: boolean;
}

export interface NotificationEventPreferenceUpdate {
  in_app_enabled: boolean;
  email_enabled: boolean;
}
