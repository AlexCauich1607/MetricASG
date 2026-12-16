import { CompanyRole } from '../../../models/company_membership';
import {
  Component,
  ChangeDetectionStrategy,
  DestroyRef,
  OnInit,
  inject
} from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';

import {
  RouterLink,
  RouterLinkActive,
  Router
} from '@angular/router';

import { MatDialog } from '@angular/material/dialog';
import { finalize } from 'rxjs';

import { SessionService } from '../../../shared/class/temporalStorage';
import { SidebarComponent } from '../../modals/settings/sidebar/sidebar.component';
import { AuthService } from '../../../services/auth.service';
import { NotificationService } from '../../../services/notification.service';
import { CompanyContextService } from '../../../services/company-context.service';
import {
  NOTIFICATION_EVENT_TYPES,
  NotificationCenterItem,
  NotificationEventPreference,
  NotificationEventType
} from '../../../models/notification';

import { AcceptInvitationComponent } from '../../modals/accept-invitation/accept-invitation.component';
import { CreateCompanyComponent } from '../../modals/create-company/create-company.component';
import { CompanyCreateResponse } from '../../../models/company_membership';

import {
  ElementRef,
  HostListener,
  ViewChild
} from '@angular/core';

import { LogoutStateService } from '../../../services/logout-state.service';
import { NotificationMenuComponent } from './notification-menu/notification-menu.component';

@Component({
  selector: 'app-user-navbar',
  standalone: true,
  imports: [
    RouterLink,
    RouterLinkActive,
    NotificationMenuComponent
  ],
  templateUrl: './user-navbar.component.html',
  changeDetection: ChangeDetectionStrategy.Eager,
  styleUrl: './user-navbar.component.scss'
})
export class UserNavbarComponent implements OnInit {

  private readonly destroyRef = inject(DestroyRef);
  readonly pageSize = 10;

  photo = SessionService.getSessionItem('photo');

  notifications: NotificationCenterItem[] = [];
  notificationsLoading = false;
  notificationsError = false;
  unreadCount = 0;
  currentPage = 1;
  hasNextPage = false;
  markingIds = new Set<number>();

  showPreferences = false;
  eventPreferences: NotificationEventPreference[] = [];
  preferencesLoading = false;
  preferencesError = false;
  savingPreferenceTypes = new Set<NotificationEventType>();

  private centerRequestSeq = 0;
  private unreadRequestSeq = 0;
  private preferencesRequestSeq = 0;
  private locallyReadAtById = new Map<number, string>();

  get logoutInProgress(): boolean {
    return this.logoutState.inProgress();
  }

  constructor(
    private router: Router,
    private dialog: MatDialog,
    private authService: AuthService,
    private notificationService: NotificationService,
    public companyContext: CompanyContextService,
    private logoutState: LogoutStateService
  ) { }

  ngOnInit(): void {
    this.loadUnreadCount();
    this.loadNotifications();
    this.companyContext.loadMemberships();
  }
  get canManageMembers(): boolean {
    return this.companyContext.selectedRole() === CompanyRole.COMPANY_ADMIN;
  }
  getCompanyRoleLabel(): string {
    switch (this.companyContext.selectedRole()) {
      case CompanyRole.COMPANY_ADMIN:
        return 'Administrador empresarial';

      case CompanyRole.ASG_MANAGER:
        return 'Responsable ASG';

      case CompanyRole.COLLABORATOR:
        return 'Colaborador';

      case CompanyRole.AUDITOR:
        return 'Auditor';

      default:
        return '';
    }
  }
  getRoleLabel(role: CompanyRole): string {
    switch (role) {
      case CompanyRole.COMPANY_ADMIN:
        return 'Administrador empresarial';

      case CompanyRole.ASG_MANAGER:
        return 'Responsable ASG';

      case CompanyRole.COLLABORATOR:
        return 'Colaborador';

      case CompanyRole.AUDITOR:
        return 'Auditor';

      default:
        return 'Rol no disponible';
    }
  }
  private isCurrentSession(generation: number): boolean {
    return (
      !SessionService.explicitLogout &&
      SessionService.sessionGeneration === generation &&
      SessionService.hasActiveSession()
    );
  }

  private resetNotificationState(): void {
    this.centerRequestSeq++;
    this.unreadRequestSeq++;
    this.preferencesRequestSeq++;
    this.notifications = [];
    this.notificationsLoading = false;
    this.notificationsError = false;
    this.unreadCount = 0;
    this.currentPage = 1;
    this.hasNextPage = false;
    this.markingIds.clear();
    this.locallyReadAtById.clear();
    this.showPreferences = false;
    this.eventPreferences = [];
    this.preferencesLoading = false;
    this.preferencesError = false;
    this.savingPreferenceTypes.clear();
  }

  onNotificationsOpened(): void {
    this.showPreferences = false;
    this.loadUnreadCount();
    this.loadNotifications(this.currentPage);
  }

  loadUnreadCount(): void {
    const generation = SessionService.sessionGeneration;
    const seq = ++this.unreadRequestSeq;

    this.notificationService.getUnreadCount()
      .pipe(takeUntilDestroyed(this.destroyRef))
      .subscribe({
        next: (res) => {
          if (!this.isCurrentSession(generation) || seq !== this.unreadRequestSeq) {
            return;
          }
          this.unreadCount = Math.max(0, Number(res?.unread_count ?? 0));
        },
        error: () => {
          // Keep existing badge count on transient unread-count errors.
        }
      });
  }

  loadNotifications(page: number = this.currentPage): void {
    const targetPage = Math.max(1, page);
    const offset = (targetPage - 1) * this.pageSize;
    const generation = SessionService.sessionGeneration;
    const seq = ++this.centerRequestSeq;

    this.currentPage = targetPage;
    this.notificationsLoading = true;
    this.notificationsError = false;

    this.notificationService.getNotificationCenter(this.pageSize, offset)
      .pipe(
        takeUntilDestroyed(this.destroyRef),
        finalize(() => {
          if (this.isCurrentSession(generation) && seq === this.centerRequestSeq) {
            this.notificationsLoading = false;
          }
        })
      )
      .subscribe({
        next: (items) => {
          if (!this.isCurrentSession(generation) || seq !== this.centerRequestSeq) {
            return;
          }
          this.notifications = items.map(item => {
            if (item.read_at === null) {
              const knownReadAt = this.locallyReadAtById.get(item.id);
              if (knownReadAt) {
                return { ...item, read_at: knownReadAt };
              }
            }
            return item;
          });
          this.hasNextPage = items.length === this.pageSize;
        },
        error: () => {
          if (!this.isCurrentSession(generation) || seq !== this.centerRequestSeq) {
            return;
          }
          this.notifications = [];
          this.hasNextPage = false;
          this.notificationsError = true;
        }
      });
  }

  goToNotificationPage(page: number): void {
    if (page < 1 || this.notificationsLoading) {
      return;
    }
    this.loadNotifications(page);
  }

  markNotificationAsRead(notification: NotificationCenterItem, event?: Event): void {
    event?.stopPropagation();
    if (notification.read_at !== null || this.markingIds.has(notification.id)) {
      return;
    }

    const generation = SessionService.sessionGeneration;
    this.markingIds.add(notification.id);

    this.notificationService.markAsRead(notification.id)
      .pipe(
        takeUntilDestroyed(this.destroyRef),
        finalize(() => {
          if (this.isCurrentSession(generation)) {
            this.markingIds.delete(notification.id);
          }
        })
      )
      .subscribe({
        next: (updated) => {
          if (!this.isCurrentSession(generation)) {
            return;
          }
          // Invalidate any earlier in-flight GET /center or GET /unread-count responses.
          this.centerRequestSeq++;
          this.unreadRequestSeq++;

          const currentItem = this.notifications.find(item => item.id === notification.id);
          const wasUnread =
            (currentItem ? currentItem.read_at === null : notification.read_at === null) &&
            !this.locallyReadAtById.has(notification.id);

          if (updated.read_at !== null) {
            this.locallyReadAtById.set(notification.id, updated.read_at);
          }

          this.notifications = this.notifications.map(item =>
            item.id === notification.id ? updated : item
          );
          if (wasUnread && updated.read_at !== null) {
            this.unreadCount = Math.max(0, this.unreadCount - 1);
          }

          this.markingIds.delete(notification.id);
          if (this.markingIds.size === 0) {
            this.loadUnreadCount();
          }
        },
        error: () => {
          // Leave unread state unchanged if PATCH fails.
        }
      });
  }

  onNotificationSelect(notification: NotificationCenterItem): void {
    if (notification.read_at === null) {
      this.markNotificationAsRead(notification);
    }
    const targetRoute = this.getAuthorizedNotificationRoute(notification);
    if (targetRoute) {
      this.router.navigateByUrl(targetRoute);
    }
  }

  getAuthorizedNotificationRoute(notification: NotificationCenterItem): string | null {
    if (!SessionService.hasActiveSession()) {
      return null;
    }

    const memberships = this.companyContext.memberships();
    let hasAuthorizedCompany = this.companyContext.selectedMembership() !== null;

    if (notification.company_id !== null) {
      const targetMembership = memberships.find(
        m => m.company_id === notification.company_id
      );
      if (!targetMembership) {
        return '/user/home';
      }
      hasAuthorizedCompany = true;
      if (this.companyContext.selectedCompanyId() !== notification.company_id) {
        if (this.companySelectionLocked) {
          return null;
        }
        this.companyContext.selectCompany(notification.company_id);
      }
    }

    switch (notification.event_type) {
      case 'REEVALUATION_REMINDER':
        return hasAuthorizedCompany ? '/user/evaluation' : '/user/home';

      case 'IMPROVEMENT_ACTION_DUE':
      case 'IMPROVEMENT_ACTION_OVERDUE':
        if (!hasAuthorizedCompany) {
          return '/user/home';
        }
        if (
          notification.resource_type === 'evaluation' &&
          typeof notification.resource_id === 'number' &&
          notification.resource_id > 0
        ) {
          return `/user/improvement/plan/${notification.resource_id}`;
        }
        return '/user/improvement/plan';

      case 'COMPANY_INVITATION_CREATED':
      case 'COMPANY_INVITATION_RESENT':
        return '/user/home';

      default:
        return null;
    }
  }

  togglePreferencesView(): void {
    this.showPreferences = !this.showPreferences;
    if (this.showPreferences && this.eventPreferences.length === 0) {
      this.loadEventPreferences();
    }
  }

  loadEventPreferences(): void {
    const generation = SessionService.sessionGeneration;
    const seq = ++this.preferencesRequestSeq;

    this.preferencesLoading = true;
    this.preferencesError = false;

    this.notificationService.getMyEventPreferences()
      .pipe(
        takeUntilDestroyed(this.destroyRef),
        finalize(() => {
          if (this.isCurrentSession(generation) && seq === this.preferencesRequestSeq) {
            this.preferencesLoading = false;
          }
        })
      )
      .subscribe({
        next: (prefs) => {
          if (!this.isCurrentSession(generation) || seq !== this.preferencesRequestSeq) {
            return;
          }
          const byType = new Map(prefs.map(p => [p.event_type, p]));
          this.eventPreferences = NOTIFICATION_EVENT_TYPES.map(eventType =>
            byType.get(eventType) ?? {
              event_type: eventType,
              in_app_enabled: true,
              email_enabled: true
            }
          );
        },
        error: () => {
          if (!this.isCurrentSession(generation) || seq !== this.preferencesRequestSeq) {
            return;
          }
          this.preferencesError = true;
        }
      });
  }

  toggleEventPreference(
    pref: NotificationEventPreference,
    channel: 'in_app_enabled' | 'email_enabled'
  ): void {
    if (this.savingPreferenceTypes.has(pref.event_type)) {
      return;
    }

    const generation = SessionService.sessionGeneration;
    const updatedPayload = {
      in_app_enabled: channel === 'in_app_enabled' ? !pref.in_app_enabled : pref.in_app_enabled,
      email_enabled: channel === 'email_enabled' ? !pref.email_enabled : pref.email_enabled
    };

    this.savingPreferenceTypes.add(pref.event_type);

    this.notificationService.updateMyEventPreference(pref.event_type, updatedPayload)
      .pipe(
        takeUntilDestroyed(this.destroyRef),
        finalize(() => {
          if (this.isCurrentSession(generation)) {
            this.savingPreferenceTypes.delete(pref.event_type);
          }
        })
      )
      .subscribe({
        next: (saved) => {
          if (!this.isCurrentSession(generation)) {
            return;
          }
          this.eventPreferences = this.eventPreferences.map(item =>
            item.event_type === pref.event_type ? saved : item
          );
        },
        error: () => {
          if (!this.isCurrentSession(generation)) {
            return;
          }
          this.preferencesError = true;
        }
      });
  }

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


  cerrarSesion(): void {
    if (!this.logoutState.beginAuthorization()) {
      return;
    }

    this.router.navigate(['/home'])
      .then(navigationAllowed => {
        if (!navigationAllowed) {
          this.logoutState.cancelAuthorization();
          return;
        }

        if (!this.logoutState.authorizeLogout()) {
          return;
        }

        this.resetNotificationState();

        this.authService.logout()
          .pipe(
            finalize(() => {
              this.resetNotificationState();
              this.companyContext.clear();
              SessionService.logout();
              this.logoutState.finishLogout();
            })
          )
          .subscribe({
            error: () => { }
          });
      })
      .catch(() => {
        this.logoutState.cancelAuthorization();
      });
  }

  selectCompany(companyId: number): void {
    if (this.companySelectionLocked) {
      return;
    }

    this.companyContext.selectCompany(companyId);
  }
  getImage(): string {
    return 'data:image/jpeg;base64,' + this.photo;
  }

  openConfiguration(): void {
    const dialogRef = this.dialog.open(
      SidebarComponent,
      {
        width: '760px',
        maxWidth: 'calc(100vw - 24px)',
        maxHeight: 'calc(100dvh - 24px)',
        panelClass: 'asg-institutional-dialog',
        backdropClass: 'asg-institutional-backdrop',
        ariaLabelledBy: 'account-settings-title',
        autoFocus: 'dialog',
        restoreFocus: true,
        disableClose: true
      }
    );

    dialogRef.afterClosed().subscribe(() => { this.photo = SessionService.getSessionItem('photo'); });
  }

  get companySelectionLocked(): boolean {
    return this.router.url.split('?')[0].split('#')[0] === '/user/evaluation';
  }
  @ViewChild('navbarToggler')
  private navbarToggler?: ElementRef<HTMLButtonElement>;

  @ViewChild('navbarCollapse')
  private navbarCollapse?: ElementRef<HTMLElement>;

  @HostListener('document:keydown.escape')
  onEscape(): void {
    if (this.dialog.openDialogs?.length) return;
    const menu = this.navbarCollapse?.nativeElement;
    const toggler = this.navbarToggler?.nativeElement;

    if (!menu || !toggler || !menu.classList.contains('show')) {
      return;
    }

    // Bootstrap gestiona el cierre y actualiza aria-expanded.
    toggler.click();

    // Devolver el foco al botón hamburguesa.
    toggler.focus();
  }
  openInvitation(): void {
    if (this.companySelectionLocked) return;

    this.dialog.open(AcceptInvitationComponent, {
      width: '560px',
      maxWidth: 'calc(100vw - 24px)',
      maxHeight: 'calc(100dvh - 24px)',
      panelClass: 'asg-institutional-dialog',
      backdropClass: 'asg-institutional-backdrop',
      ariaLabelledBy: 'accept-invitation-title',
      autoFocus: '#navbar-invitation-token',
      restoreFocus: true,
      disableClose: false
    });
  }

  openCreateCompany(): void {
    if (this.companySelectionLocked) {
      return;
    }

    const dialogRef = this.dialog.open(
      CreateCompanyComponent,
      {
        width: '560px',
        maxWidth: 'calc(100vw - 24px)',
        maxHeight: 'calc(100dvh - 24px)',
        panelClass: 'asg-institutional-dialog',
        backdropClass: 'asg-institutional-backdrop',
        ariaLabelledBy: 'create-company-title',
        autoFocus: '#company-name',
        restoreFocus: true,
        disableClose: false
      }
    );

    dialogRef.afterClosed().subscribe(
      (company: CompanyCreateResponse | null | undefined) => {
        if (!company) {
          return;
        }

        this.companyContext.loadMemberships(company.id);
      }
    );
  }
}
