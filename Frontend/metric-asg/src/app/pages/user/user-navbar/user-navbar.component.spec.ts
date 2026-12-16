import {
  ComponentFixture,
  TestBed,
  fakeAsync,
  flushMicrotasks
} from '@angular/core/testing';
import { AuthService } from '../../../services/auth.service';
import { SessionService } from '../../../shared/class/temporalStorage';
import { provideHttpClient, withXhr } from '@angular/common/http';
import { provideRouter, Router } from '@angular/router';
import { of, Subject, throwError } from 'rxjs';

import { UserNavbarComponent } from './user-navbar.component';
import { NotificationService } from '../../../services/notification.service';
import {
  NOTIFICATION_EVENT_TYPES,
  NotificationCenterItem
} from '../../../models/notification';
import { CompanyContextService } from '../../../services/company-context.service';

import { MatDialog } from '@angular/material/dialog';
import { AcceptInvitationComponent } from '../../modals/accept-invitation/accept-invitation.component';
import { CreateCompanyComponent } from '../../modals/create-company/create-company.component';

import { signal, computed } from '@angular/core';
import {
  CompanyRole,
  UserCompanyMembership
} from '../../../models/company_membership';

describe('UserNavbarComponent', () => {
  let component: UserNavbarComponent;
  let fixture: ComponentFixture<UserNavbarComponent>;
  let notificationService: jasmine.SpyObj<NotificationService>;
  let companyContext: jasmine.SpyObj<CompanyContextService>;
  let dialog: jasmine.SpyObj<MatDialog>;
  let dialogClosed$: Subject<any>;
  let authService: jasmine.SpyObj<AuthService>;

  const mockNotifications: NotificationCenterItem[] = [
    {
      id: 1,
      event_type: 'REEVALUATION_REMINDER',
      channel: 'IN_APP',
      status: 'SENT',
      title: 'Próxima evaluación ASG',
      message: 'Faltan 30 días para tu próxima evaluación.',
      company_id: 3,
      resource_type: 'evaluation',
      resource_id: null,
      created_at: '2027-04-05T09:00:00Z',
      read_at: null
    },
    {
      id: 2,
      event_type: 'IMPROVEMENT_ACTION_DUE',
      channel: 'IN_APP',
      status: 'SENT',
      title: 'Acción próxima a vencer',
      message: 'La acción vence en 3 días.',
      company_id: 3,
      resource_type: 'evaluation',
      resource_id: 12,
      created_at: '2027-04-28T09:00:00Z',
      read_at: null
    },
    {
      id: 3,
      event_type: 'COMPANY_INVITATION_CREATED',
      channel: 'IN_APP',
      status: 'SENT',
      title: 'Invitación empresarial',
      message: 'Tienes una nueva invitación.',
      company_id: null,
      resource_type: 'company_invitation',
      resource_id: 5,
      created_at: '2027-05-05T09:00:00Z',
      read_at: '2027-05-05T10:00:00Z'
    }
  ];

  beforeEach(async () => {
    SessionService.establishSession({ token: 'memory-jwt', id: 1, role: 'user' });

    authService = jasmine.createSpyObj<AuthService>(
      'AuthService',
      ['logout']
    );

    authService.logout.and.returnValue(
      of({ success: true })
    );

    notificationService = jasmine.createSpyObj<NotificationService>(
      'NotificationService',
      [
        'getNotificationCenter',
        'getUnreadCount',
        'markAsRead',
        'getMyEventPreferences',
        'updateMyEventPreference'
      ]
    );

    notificationService.getNotificationCenter.and.returnValue(of([]));
    notificationService.getUnreadCount.and.returnValue(of({ unread_count: 0 }));
    notificationService.markAsRead.and.returnValue(
      of({ ...mockNotifications[0], read_at: '2027-04-05T10:00:00Z' })
    );
    notificationService.getMyEventPreferences.and.returnValue(
      of(NOTIFICATION_EVENT_TYPES.map(event_type => ({
        event_type,
        in_app_enabled: true,
        email_enabled: true
      })))
    );
    notificationService.updateMyEventPreference.and.returnValue(
      of({
        event_type: 'REEVALUATION_REMINDER',
        in_app_enabled: false,
        email_enabled: true
      })
    );
    companyContext = jasmine.createSpyObj<CompanyContextService>(
      'CompanyContextService',
      ['loadMemberships', 'selectCompany', 'clear']
    );

    const memberships = signal<UserCompanyMembership[]>([]);

    const selectedCompanyId = signal<number | null>(null);

    const selectedMembership = computed(
      () => memberships().find(
        membership => membership.company_id === selectedCompanyId()
      ) ?? null
    );

    const selectedRole = computed<CompanyRole | null>(
      () => selectedMembership()?.role ?? null
    );

    Object.assign(companyContext, {
      memberships,
      selectedCompanyId,
      loading: signal(false),
      error: signal(false),
      selectedMembership,
      selectedRole
    });

    companyContext.selectCompany.and.callFake(companyId => {
      if (memberships().some(membership => membership.company_id === companyId)) {
        selectedCompanyId.set(companyId);
      }
    });
    dialogClosed$ = new Subject<any>();

    dialog = jasmine.createSpyObj<MatDialog>(
      'MatDialog',
      ['open']
    );

    dialog.open.and.returnValue({
      afterClosed: () => dialogClosed$.asObservable()
    } as any);

    await TestBed.configureTestingModule({
      imports: [UserNavbarComponent],
      providers: [
        provideHttpClient(withXhr()),
        provideRouter([]),
        {
          provide: NotificationService,
          useValue: notificationService
        },
        {
          provide: CompanyContextService,
          useValue: companyContext
        },
        {
          provide: MatDialog,
          useValue: dialog
        },
        {
          provide: AuthService,
          useValue: authService
        },
      ]
    }).compileComponents();

    fixture = TestBed.createComponent(UserNavbarComponent);
    component = fixture.componentInstance;
  });

  it('should create', () => {
    fixture.detectChanges();

    expect(component).toBeTruthy();
  });

  describe('Protected logout', () => {
    let router: Router;
    let navigateSpy: jasmine.Spy;
    let sessionLogoutSpy: jasmine.Spy;

    beforeEach(() => {
      router = TestBed.inject(Router);

      navigateSpy = spyOn(router, 'navigate');

      sessionLogoutSpy = spyOn(
        SessionService,
        'logout'
      ).and.stub();

      fixture.detectChanges();
    });

    it('should preserve the session while navigation authorization is pending', fakeAsync(() => {
      let resolveNavigation!: (allowed: boolean) => void;

      navigateSpy.and.returnValue(
        new Promise<boolean>(resolve => {
          resolveNavigation = resolve;
        })
      );

      component.cerrarSesion();

      expect(navigateSpy)
        .toHaveBeenCalledOnceWith(['/home']);

      expect(authService.logout)
        .not.toHaveBeenCalled();

      expect(companyContext.clear)
        .not.toHaveBeenCalled();

      expect(sessionLogoutSpy)
        .not.toHaveBeenCalled();

      resolveNavigation(false);

      flushMicrotasks();
    }));

    it('should preserve the session when navigation is rejected', fakeAsync(() => {
      navigateSpy.and.returnValue(
        Promise.resolve(false)
      );

      component.cerrarSesion();

      flushMicrotasks();

      expect(authService.logout)
        .not.toHaveBeenCalled();

      expect(companyContext.clear)
        .not.toHaveBeenCalled();

      expect(sessionLogoutSpy)
        .not.toHaveBeenCalled();
    }));

    it('should logout only after navigation is authorized', fakeAsync(() => {
      const pendingLogout = new Subject<{
        success: boolean;
      }>();

      authService.logout.and.returnValue(
        pendingLogout.asObservable()
      );

      navigateSpy.and.returnValue(
        Promise.resolve(true)
      );

      component.cerrarSesion();

      expect(authService.logout)
        .not.toHaveBeenCalled();

      flushMicrotasks();

      expect(navigateSpy)
        .toHaveBeenCalledOnceWith(['/home']);

      expect(authService.logout)
        .toHaveBeenCalledTimes(1);

      expect(companyContext.clear)
        .not.toHaveBeenCalled();

      expect(sessionLogoutSpy)
        .not.toHaveBeenCalled();

      pendingLogout.next({ success: true });
      pendingLogout.complete();

      expect(companyContext.clear)
        .toHaveBeenCalledTimes(1);

      expect(sessionLogoutSpy)
        .toHaveBeenCalledTimes(1);

      expect(navigateSpy)
        .toHaveBeenCalledTimes(1);
    }));

    it('should preserve the session when navigation fails', fakeAsync(() => {
      navigateSpy.and.callFake(() =>
        Promise.reject(
          new Error('Simulated navigation error')
        )
      );

      component.cerrarSesion();

      flushMicrotasks();

      expect(authService.logout)
        .not.toHaveBeenCalled();

      expect(companyContext.clear)
        .not.toHaveBeenCalled();

      expect(sessionLogoutSpy)
        .not.toHaveBeenCalled();
    }));

    it('should clear the local session when authorized logout fails', fakeAsync(() => {
      navigateSpy.and.returnValue(
        Promise.resolve(true)
      );

      authService.logout.and.returnValue(
        throwError(() => new Error('Logout error'))
      );

      component.cerrarSesion();

      expect(authService.logout)
        .not.toHaveBeenCalled();

      flushMicrotasks();

      expect(authService.logout)
        .toHaveBeenCalledTimes(1);

      expect(companyContext.clear)
        .toHaveBeenCalledTimes(1);

      expect(sessionLogoutSpy)
        .toHaveBeenCalledTimes(1);
    }));

    it('should prevent duplicate logout requests', fakeAsync(() => {
      const pendingLogout = new Subject<{
        success: boolean;
      }>();

      authService.logout.and.returnValue(
        pendingLogout.asObservable()
      );

      navigateSpy.and.returnValue(
        Promise.resolve(true)
      );

      component.cerrarSesion();
      component.cerrarSesion();

      flushMicrotasks();

      component.cerrarSesion();

      expect(navigateSpy)
        .toHaveBeenCalledTimes(1);

      expect(authService.logout)
        .toHaveBeenCalledTimes(1);

      pendingLogout.next({ success: true });
      pendingLogout.complete();

      expect(companyContext.clear)
        .toHaveBeenCalledTimes(1);

      expect(sessionLogoutSpy)
        .toHaveBeenCalledTimes(1);
    }));
    it('should disable the logout button while navigation is pending', fakeAsync(() => {
      let resolveNavigation!: (allowed: boolean) => void;

      navigateSpy.and.returnValue(
        new Promise<boolean>(resolve => {
          resolveNavigation = resolve;
        })
      );

      const logoutButton: HTMLButtonElement =
        fixture.nativeElement.querySelector(
          '.user-navbar__logout'
        );

      expect(logoutButton).not.toBeNull();
      expect(logoutButton.disabled).toBeFalse();

      component.cerrarSesion();
      fixture.detectChanges();

      expect(logoutButton.disabled).toBeTrue();

      resolveNavigation(false);
      flushMicrotasks();
      fixture.detectChanges();

      expect(logoutButton.disabled).toBeFalse();
    }));
    it('should allow retrying logout after navigation is rejected', fakeAsync(() => {
      navigateSpy.and.returnValues(
        Promise.resolve(false),
        Promise.resolve(true)
      );

      component.cerrarSesion();

      flushMicrotasks();

      expect(component.logoutInProgress).toBeFalse();
      expect(authService.logout).not.toHaveBeenCalled();

      component.cerrarSesion();

      flushMicrotasks();

      expect(navigateSpy).toHaveBeenCalledTimes(2);
      expect(authService.logout).toHaveBeenCalledTimes(1);
      expect(companyContext.clear).toHaveBeenCalledTimes(1);
      expect(sessionLogoutSpy).toHaveBeenCalledTimes(1);
      expect(component.logoutInProgress).toBeFalse();
    }));
    it('should allow retrying logout after a navigation error', fakeAsync(() => {
      navigateSpy.and.callFake(() =>
        Promise.reject(new Error('Navigation error'))
      );

      component.cerrarSesion();

      flushMicrotasks();

      expect(component.logoutInProgress).toBeFalse();
      expect(authService.logout).not.toHaveBeenCalled();
      expect(companyContext.clear).not.toHaveBeenCalled();

      navigateSpy.and.returnValue(
        Promise.resolve(true)
      );

      component.cerrarSesion();

      flushMicrotasks();

      expect(navigateSpy).toHaveBeenCalledTimes(2);
      expect(authService.logout).toHaveBeenCalledTimes(1);
      expect(sessionLogoutSpy).toHaveBeenCalledTimes(1);
      expect(component.logoutInProgress).toBeFalse();
    }));
  });

  it('should load notification center and unread count on initialization', () => {
    notificationService.getNotificationCenter.and.returnValue(of(mockNotifications));
    notificationService.getUnreadCount.and.returnValue(of({ unread_count: 14 }));

    fixture.detectChanges();

    expect(notificationService.getNotificationCenter).toHaveBeenCalledWith(10, 0);
    expect(notificationService.getUnreadCount).toHaveBeenCalledTimes(1);
    expect(component.notifications.length).toBe(3);
    expect(component.unreadCount).toBe(14);
    expect(component.notificationsError).toBeFalse();
  });

  it('should display an empty state', () => {
    fixture.detectChanges();

    const element: HTMLElement = fixture.nativeElement;
    expect(element.textContent).toContain('No tienes notificaciones por el momento.');
  });

  it('should display notification titles, messages, and read/unread state', () => {
    notificationService.getNotificationCenter.and.returnValue(of(mockNotifications));
    notificationService.getUnreadCount.and.returnValue(of({ unread_count: 2 }));

    fixture.detectChanges();

    const element: HTMLElement = fixture.nativeElement;
    expect(element.textContent).toContain('Próxima evaluación ASG');
    expect(element.textContent).toContain('Faltan 30 días');
    expect(element.textContent).toContain('Acción próxima a vencer');
    expect(element.textContent).toContain('Marcar como leída');
    expect(element.textContent).toContain('Leída');
  });

  it('should mark individual notification as read and update unread count coherently', () => {
    notificationService.getNotificationCenter.and.returnValue(of(mockNotifications));
    notificationService.getUnreadCount.and.returnValues(
      of({ unread_count: 2 }),
      of({ unread_count: 1 })
    );
    notificationService.markAsRead.and.returnValue(
      of({ ...mockNotifications[0], read_at: '2027-04-05T10:00:00Z' })
    );

    fixture.detectChanges();
    component.markNotificationAsRead(component.notifications[0]);

    expect(notificationService.markAsRead).toHaveBeenCalledOnceWith(1);
    expect(component.notifications[0].read_at).toBe('2027-04-05T10:00:00Z');
    expect(component.unreadCount).toBe(1);
  });

  it('should refresh on open and paginate notification center', () => {
    const fullPage = Array.from({ length: 10 }, (_, idx) => ({
      ...mockNotifications[0],
      id: idx + 1
    }));
    notificationService.getNotificationCenter.and.returnValue(of(fullPage));

    fixture.detectChanges();
    expect(component.hasNextPage).toBeTrue();

    component.goToNotificationPage(2);
    expect(notificationService.getNotificationCenter).toHaveBeenCalledWith(10, 10);

    component.onNotificationsOpened();
    expect(notificationService.getNotificationCenter).toHaveBeenCalledWith(10, 10);
    expect(notificationService.getUnreadCount).toHaveBeenCalled();
  });

  it('should load and update the 5 backend event preferences', () => {
    fixture.detectChanges();
    component.togglePreferencesView();

    expect(notificationService.getMyEventPreferences).toHaveBeenCalledTimes(1);
    expect(component.eventPreferences.length).toBe(5);

    component.toggleEventPreference(component.eventPreferences[0], 'in_app_enabled');
    expect(notificationService.updateMyEventPreference).toHaveBeenCalledWith(
      'REEVALUATION_REMINDER',
      { in_app_enabled: false, email_enabled: true }
    );
  });

  it('should navigate only to authorized internal routes', () => {
    const router = TestBed.inject(Router);
    const navSpy = spyOn(router, 'navigateByUrl');
    (companyContext.memberships as any).set([
      {
        membership_id: 10,
        company_id: 3,
        company_name: 'Empresa A',
        role: CompanyRole.COMPANY_ADMIN,
        joined_at: '2026-11-09T10:00:00'
      }
    ]);
    (companyContext.selectedCompanyId as any).set(3);

    fixture.detectChanges();

    component.onNotificationSelect(mockNotifications[1]);
    expect(navSpy).toHaveBeenCalledWith('/user/improvement/plan/12');

    navSpy.calls.reset();
    component.onNotificationSelect({
      ...mockNotifications[1],
      company_id: 999
    });
    expect(navSpy).toHaveBeenCalledWith('/user/home');

    navSpy.calls.reset();
    component.onNotificationSelect({
      ...mockNotifications[0],
      event_type: 'UNKNOWN_EXTERNAL_TYPE'
    });
    expect(navSpy).not.toHaveBeenCalled();
  });

  it('should ignore stale responses after session change or logout', () => {
    const pendingCenter = new Subject<NotificationCenterItem[]>();
    notificationService.getNotificationCenter.and.returnValue(pendingCenter.asObservable());

    fixture.detectChanges();
    expect(component.notificationsLoading).toBeTrue();

    SessionService.logout();
    pendingCenter.next(mockNotifications);
    pendingCenter.complete();

    expect(component.notifications).toEqual([]);
    expect(component.unreadCount).toBe(0);
  });

  it('should not let an earlier GET overwrite a newer PATCH read state or unread count', () => {
    const staleCenterGet$ = new Subject<NotificationCenterItem[]>();
    const staleUnreadGet$ = new Subject<{ unread_count: number }>();
    const patch$ = new Subject<NotificationCenterItem>();
    const freshUnreadGet$ = new Subject<{ unread_count: number }>();

    notificationService.getNotificationCenter.and.returnValues(
      of(mockNotifications),
      staleCenterGet$.asObservable()
    );
    notificationService.getUnreadCount.and.returnValues(
      of({ unread_count: 2 }),
      staleUnreadGet$.asObservable(),
      freshUnreadGet$.asObservable()
    );
    notificationService.markAsRead.and.returnValue(patch$.asObservable());

    fixture.detectChanges();
    component.loadNotifications();
    component.loadUnreadCount();

    component.markNotificationAsRead(component.notifications[0]);
    patch$.next({ ...mockNotifications[0], read_at: '2027-04-05T10:00:00Z' });
    patch$.complete();

    // Deliver stale GET responses that started before PATCH completed.
    staleCenterGet$.next(mockNotifications);
    staleCenterGet$.complete();
    staleUnreadGet$.next({ unread_count: 2 });
    staleUnreadGet$.complete();

    expect(component.notifications[0].read_at).toBe('2027-04-05T10:00:00Z');
    expect(component.unreadCount).toBe(1);

    freshUnreadGet$.next({ unread_count: 1 });
    freshUnreadGet$.complete();
    expect(component.unreadCount).toBe(1);
  });

  it('should keep unread count coherent across two concurrent individual mark-as-read calls', () => {
    const patch1$ = new Subject<NotificationCenterItem>();
    const patch2$ = new Subject<NotificationCenterItem>();
    const finalUnread$ = new Subject<{ unread_count: number }>();

    notificationService.getNotificationCenter.and.returnValue(of(mockNotifications));
    notificationService.getUnreadCount.and.returnValues(
      of({ unread_count: 2 }),
      finalUnread$.asObservable()
    );
    notificationService.markAsRead.and.returnValues(
      patch1$.asObservable(),
      patch2$.asObservable()
    );

    fixture.detectChanges();

    component.markNotificationAsRead(component.notifications[0]);
    component.markNotificationAsRead(component.notifications[1]);

    patch2$.next({ ...mockNotifications[1], read_at: '2027-04-28T10:00:00Z' });
    patch2$.complete();
    expect(component.unreadCount).toBe(1);

    patch1$.next({ ...mockNotifications[0], read_at: '2027-04-05T10:00:00Z' });
    patch1$.complete();
    expect(component.unreadCount).toBe(0);

    finalUnread$.next({ unread_count: 0 });
    finalUnread$.complete();
    expect(component.unreadCount).toBe(0);
    expect(component.markingIds.size).toBe(0);
  });

  it('should prevent pending callbacks from mutating state after account switch', () => {
    const patch$ = new Subject<NotificationCenterItem>();
    notificationService.getNotificationCenter.and.returnValue(of(mockNotifications));
    notificationService.getUnreadCount.and.returnValue(of({ unread_count: 2 }));
    notificationService.markAsRead.and.returnValue(patch$.asObservable());

    fixture.detectChanges();
    component.markNotificationAsRead(component.notifications[0]);
    expect(component.markingIds.has(1)).toBeTrue();

    // Switch to a different authenticated session.
    SessionService.establishSession({ token: 'other-jwt', id: 99, role: 'user' });
    component.unreadCount = 5;
    component.markingIds.clear();

    patch$.next({ ...mockNotifications[0], read_at: '2027-04-05T10:00:00Z' });
    patch$.complete();

    expect(component.unreadCount).toBe(5);
  });

  it('should handle notification loading errors', () => {
    notificationService.getNotificationCenter.and.returnValue(
      throwError(() => new Error('Network error'))
    );

    fixture.detectChanges();

    expect(component.notificationsError).toBeTrue();
    expect(component.notifications).toEqual([]);

    const element: HTMLElement = fixture.nativeElement;
    expect(element.textContent).toContain('No se pudieron cargar las notificaciones.');
  });

  it('should retry after a failed request', () => {
    notificationService.getNotificationCenter.and.returnValues(
      throwError(() => new Error('Network error')),
      of(mockNotifications)
    );

    fixture.detectChanges();
    expect(component.notificationsError).toBeTrue();

    component.loadNotifications();
    fixture.detectChanges();

    expect(component.notificationsError).toBeFalse();
    expect(component.notifications.length).toBe(3);
    expect(notificationService.getNotificationCenter).toHaveBeenCalledTimes(2);
  });

  it('should display loading state while request is pending', () => {
    const pendingRequest = new Subject<NotificationCenterItem[]>();

    notificationService.getNotificationCenter.and.returnValue(
      pendingRequest.asObservable()
    );

    fixture.detectChanges();
    expect(component.notificationsLoading).toBeTrue();

    const element: HTMLElement = fixture.nativeElement;
    expect(element.textContent).toContain('Cargando notificaciones...');

    pendingRequest.next(mockNotifications);
    pendingRequest.complete();

    fixture.detectChanges();
    expect(component.notificationsLoading).toBeFalse();
  });

  it('should load company memberships on initialization', () => {
    fixture.detectChanges();

    expect(companyContext.loadMemberships).toHaveBeenCalledTimes(1);
    expect(notificationService.getNotificationCenter).toHaveBeenCalledTimes(1);
  });

  it('should display memberships and allow changing the selected company', () => {
    const memberships: UserCompanyMembership[] = [
      {
        membership_id: 10,
        company_id: 3,
        company_name: 'Empresa A',
        role: CompanyRole.COMPANY_ADMIN,
        joined_at: '2026-11-09T10:00:00'
      },
      {
        membership_id: 18,
        company_id: 7,
        company_name: 'Empresa B',
        role: CompanyRole.COLLABORATOR,
        joined_at: '2026-11-09T10:30:00'
      }
    ];

    companyContext.memberships.set(memberships);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();

    const trigger: HTMLButtonElement =
      fixture.nativeElement.querySelector(
        '.company-context__trigger'
      );

    const options: NodeListOf<HTMLButtonElement> =
      fixture.nativeElement.querySelectorAll(
        '.company-context__option'
      );

    expect(trigger).not.toBeNull();
    expect(trigger.textContent).toContain('Empresa A');
    expect(trigger.textContent).toContain('Administrador empresarial');

    expect(options.length).toBe(2);

    expect(options[0].textContent).toContain('Empresa A');
    expect(options[0].textContent).toContain('Administrador empresarial');
    expect(options[0].getAttribute('aria-current')).toBe('true');

    expect(options[1].textContent).toContain('Empresa B');
    expect(options[1].textContent).toContain('Colaborador');

    options[1].click();
    fixture.detectChanges();

    expect(companyContext.selectCompany)
      .toHaveBeenCalledOnceWith(7);

    expect(companyContext.selectedCompanyId()).toBe(7);

    expect(trigger.textContent).toContain('Empresa B');
    expect(trigger.textContent).toContain('Colaborador');

    expect(options[1].getAttribute('aria-current')).toBe('true');
  });

  it('should prevent changing companies while evaluating', () => {
    const router = TestBed.inject(Router);

    spyOnProperty(router, 'url', 'get').and.returnValue(
      '/user/evaluation'
    );

    component.selectCompany(7);

    expect(component.companySelectionLocked).toBeTrue();

    expect(
      companyContext.selectCompany
    ).not.toHaveBeenCalled();
  });

  it('should allow changing companies outside the evaluation form', () => {
    const router = TestBed.inject(Router);

    spyOnProperty(router, 'url', 'get')
      .and.returnValue('/user/analysis/evolution');

    component.selectCompany(7);

    expect(component.companySelectionLocked).toBeFalse();

    expect(
      companyContext.selectCompany
    ).toHaveBeenCalledOnceWith(7);
  });

  it('should lock company actions on the evaluation route with query parameters', () => {
    const router = TestBed.inject(Router);

    spyOnProperty(router, 'url', 'get')
      .and.returnValue('/user/evaluation?draft=1');

    fixture.detectChanges();

    const obsoleteRoutes = [
      '/user/evaluation',
      '/user/results',
      '/user/history',
      '/user/benchmark',
      '/user/feedback'
    ];

    obsoleteRoutes.forEach(route => {

      expect(
        fixture.nativeElement.querySelector(
          `a[routerLink="${route}"]`
        )
      ).toBeNull();

    });


    expect(component.companySelectionLocked).toBeTrue();

    component.selectCompany(7);
    component.openCreateCompany();

    expect(companyContext.selectCompany)
      .not.toHaveBeenCalled();

    expect(dialog.open)
      .not.toHaveBeenCalled();
  });

  it('should lock company actions on the evaluation route with query parameters and fragments', () => {
    const router = TestBed.inject(Router);

    spyOnProperty(router, 'url', 'get')
      .and.returnValue('/user/evaluation?draft=1#question');

    fixture.detectChanges();

    expect(component.companySelectionLocked).toBeTrue();

    const trigger: HTMLButtonElement =
      fixture.nativeElement.querySelector(
        '.company-context__trigger'
      );

    const createButton: HTMLButtonElement =
      fixture.nativeElement.querySelector(
        '.company-context__create'
      );

    expect(trigger.disabled).toBeTrue();
    expect(createButton.disabled).toBeTrue();

    component.selectCompany(7);
    component.openCreateCompany();

    expect(companyContext.selectCompany)
      .not.toHaveBeenCalled();

    expect(dialog.open)
      .not.toHaveBeenCalled();
  });

  it('should unlock company actions after leaving the evaluation route', () => {
    const router = TestBed.inject(Router);

    const urlSpy = spyOnProperty(router, 'url', 'get')
      .and.returnValue('/user/evaluation');

    fixture.detectChanges();

    const trigger: HTMLButtonElement =
      fixture.nativeElement.querySelector(
        '.company-context__trigger'
      );

    const createButton: HTMLButtonElement =
      fixture.nativeElement.querySelector(
        '.company-context__create'
      );

    expect(component.companySelectionLocked).toBeTrue();
    expect(trigger.disabled).toBeTrue();
    expect(createButton.disabled).toBeTrue();

    // Simular la salida de la evaluación.
    urlSpy.and.returnValue('/user/home');

    fixture.detectChanges();

    expect(component.companySelectionLocked).toBeFalse();
    expect(trigger.disabled).toBeFalse();
    expect(createButton.disabled).toBeFalse();

    component.selectCompany(7);

    expect(companyContext.selectCompany)
      .toHaveBeenCalledOnceWith(7);

    component.openCreateCompany();

    expect(dialog.open).toHaveBeenCalledTimes(1);
  });

  it('should keep company management navigation available when switching company roles', () => {
    const memberships: UserCompanyMembership[] = [
      {
        membership_id: 10,
        company_id: 3,
        company_name: 'Empresa A',
        role: CompanyRole.COMPANY_ADMIN,
        joined_at: '2026-11-09T10:00:00'
      },
      {
        membership_id: 18,
        company_id: 7,
        company_name: 'Empresa B',
        role: CompanyRole.COLLABORATOR,
        joined_at: '2026-11-09T10:30:00'
      }
    ];

    companyContext.memberships.set(memberships);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();

    const getManagementLink = (): HTMLAnchorElement | null =>
      fixture.nativeElement.querySelector(
        'a[routerLink="/user/company-settings"]'
      );

    // El administrador puede acceder a Gestión empresarial.
    expect(component.canManageMembers).toBeTrue();
    expect(getManagementLink()).not.toBeNull();

    const expectedRoutes = [
      '/user/home',
      '/user/company-settings',
      '/user/analysis',
      '/user/improvement'
    ];

    const navigationLinks = Array.from(
      fixture.nativeElement.querySelectorAll(
        'a.nav-link[routerLink]'
      )
    ) as HTMLAnchorElement[];

    const actualRoutes = navigationLinks
      .map(link => link.getAttribute('routerLink'))
      .filter(route =>
        route !== null &&
        expectedRoutes.includes(route)
      );

    expect(actualRoutes).toEqual(expectedRoutes);

    const obsoleteRoutes = [
      '/user/evaluation',
      '/user/results',
      '/user/history',
      '/user/benchmark',
      '/user/feedback'
    ];

    obsoleteRoutes.forEach(route => {

      expect(
        fixture.nativeElement.querySelector(
          `a[routerLink="${route}"]`
        )
      ).toBeNull();

    });


    // Cambiar a la empresa donde es colaborador.
    component.selectCompany(7);

    fixture.detectChanges();

    expect(companyContext.selectedRole())
      .toBe(CompanyRole.COLLABORATOR);

    // Pierde permisos administrativos, pero conserva acceso de lectura.
    expect(component.canManageMembers).toBeFalse();
    expect(getManagementLink()).not.toBeNull();

    // Regresar a la empresa donde es administrador.
    component.selectCompany(3);

    fixture.detectChanges();

    expect(component.canManageMembers).toBeTrue();
    expect(getManagementLink()).not.toBeNull();
  });

  it('should hide members navigation for non-admin company roles', () => {
    const restrictedRoles = [
      CompanyRole.ASG_MANAGER,
      CompanyRole.COLLABORATOR,
      CompanyRole.AUDITOR
    ];


    for (const role of restrictedRoles) {
      companyContext.memberships.set([
        {
          membership_id: 10,
          company_id: 3,
          company_name: 'Empresa A',
          role,
          joined_at: '2026-11-09T10:00:00'
        }
      ]);

      companyContext.selectedCompanyId.set(3);

      fixture.detectChanges();

      const membersLink: HTMLAnchorElement | null =
        fixture.nativeElement.querySelector(
          'a[href="/user/members"]'
        );

      expect(companyContext.selectedRole()).toBe(role);
      expect(component.canManageMembers).toBeFalse();
      expect(membersLink).toBeNull();
    }
  });

  describe('HU-050 T02 - Accesibilidad del menú móvil', () => {
    it('should expose accessible attributes on the navbar toggler', () => {
      fixture.detectChanges();

      const toggler: HTMLButtonElement =
        fixture.nativeElement.querySelector('.navbar-toggler');

      const menu: HTMLElement =
        fixture.nativeElement.querySelector('#mainNavbar');

      expect(toggler).not.toBeNull();
      expect(menu).not.toBeNull();

      expect(toggler.getAttribute('aria-controls'))
        .toBe('mainNavbar');

      expect(toggler.getAttribute('aria-expanded'))
        .toBe('false');

      expect(toggler.getAttribute('aria-label'))
        .toBe('Abrir o cerrar menú de navegación');
    });

    it('should close an open menu on Escape and restore focus', () => {
      fixture.detectChanges();

      const toggler: HTMLButtonElement =
        fixture.nativeElement.querySelector('.navbar-toggler');

      const menu: HTMLElement =
        fixture.nativeElement.querySelector('#mainNavbar');

      // Simular el estado abierto sin depender de Bootstrap global.
      menu.classList.add('show');
      toggler.setAttribute('aria-expanded', 'true');

      const clickSpy = spyOn(toggler, 'click').and.callFake(() => {
        menu.classList.remove('show');
        toggler.setAttribute('aria-expanded', 'false');
      });

      component.onEscape();

      expect(clickSpy).toHaveBeenCalledTimes(1);
      expect(menu.classList.contains('show')).toBeFalse();
      expect(toggler.getAttribute('aria-expanded')).toBe('false');
      expect(document.activeElement).toBe(toggler);
    });

    it('should not toggle the menu on Escape when it is closed', () => {
      fixture.detectChanges();

      const toggler: HTMLButtonElement =
        fixture.nativeElement.querySelector('.navbar-toggler');

      const clickSpy = spyOn(toggler, 'click');

      component.onEscape();

      expect(clickSpy).not.toHaveBeenCalled();
    });
  });

  describe('HU-054 T06 - Creación empresarial', () => {

    it('should display the create company option without memberships', () => {
      fixture.detectChanges();

      const trigger: HTMLButtonElement =
        fixture.nativeElement.querySelector('.company-context__trigger');

      const button: HTMLButtonElement =
        fixture.nativeElement.querySelector('.company-context__create');

      expect(companyContext.memberships()).toEqual([]);
      expect(trigger).not.toBeNull();
      expect(trigger.textContent).toContain('Sin empresa');
      expect(button).not.toBeNull();
      expect(button.disabled).toBeFalse();
    });

    it('should open the invitation dialog from the company selector', () => {
      fixture.detectChanges();
      const button: HTMLButtonElement = fixture.nativeElement.querySelector('.company-context__invite');
      expect(button.disabled).toBeFalse();
      button.click();
      expect(dialog.open).toHaveBeenCalledOnceWith(AcceptInvitationComponent, jasmine.objectContaining({
        panelClass: 'asg-institutional-dialog', width: '560px'
      }));
    });

    it('should open the company creation dialog', () => {
      fixture.detectChanges();

      const button: HTMLButtonElement =
        fixture.nativeElement.querySelector('.company-context__create');

      button.click();

      expect(dialog.open).toHaveBeenCalledOnceWith(
        CreateCompanyComponent,
        jasmine.objectContaining({
          width: '560px',
        disableClose: false,
        panelClass: 'asg-institutional-dialog',
        backdropClass: 'asg-institutional-backdrop'
        })
      );
    });

    it('should refresh memberships and select the created company', () => {
      fixture.detectChanges();

      component.openCreateCompany();

      dialogClosed$.next({
        id: 25,
        name: 'Empresa Nueva',
        sector_id: null,
        size_id: null,
        active: true
      });

      dialogClosed$.complete();

      expect(companyContext.loadMemberships)
        .toHaveBeenCalledWith(25);
    });

    it('should not refresh memberships when creation is cancelled', () => {
      fixture.detectChanges();

      companyContext.loadMemberships.calls.reset();

      component.openCreateCompany();

      dialogClosed$.next(null);
      dialogClosed$.complete();

      expect(companyContext.loadMemberships)
        .not.toHaveBeenCalled();
    });

    it('should prevent opening the dialog during an evaluation', () => {
      const router = TestBed.inject(Router);

      spyOnProperty(router, 'url', 'get').and.returnValue(
        '/user/evaluation'
      );

      fixture.detectChanges();

      const trigger: HTMLButtonElement =
        fixture.nativeElement.querySelector('.company-context__trigger');

      const button: HTMLButtonElement =
        fixture.nativeElement.querySelector('.company-context__create');

      expect(trigger.disabled).toBeTrue();
      expect(button.disabled).toBeTrue();

      component.openCreateCompany();

      expect(dialog.open).not.toHaveBeenCalled();
    });

  });
  it('should distinguish membership loading errors from an empty company list', () => {
    companyContext.memberships.set([]);
    companyContext.error.set(true);

    fixture.detectChanges();

    const element: HTMLElement = fixture.nativeElement;

    expect(element.textContent).toContain(
      'No se pudieron cargar las empresas'
    );

    expect(
      element.querySelector('.company-context__trigger')
    ).toBeNull();

    expect(
      element.querySelector('.company-context__create')
    ).toBeNull();

    companyContext.error.set(false);
    fixture.detectChanges();

    const trigger: HTMLButtonElement | null =
      element.querySelector('.company-context__trigger');

    expect(trigger).not.toBeNull();
    expect(trigger?.textContent).toContain('Sin empresa');

    expect(
      element.querySelector('.company-context__create')
    ).not.toBeNull();
  });
  it('should show loading state without displaying company actions', () => {
    companyContext.memberships.set([]);
    companyContext.loading.set(true);

    fixture.detectChanges();

    const element: HTMLElement = fixture.nativeElement;

    expect(element.textContent).toContain('Cargando empresas...');

    expect(
      element.querySelector('.company-context__trigger')
    ).toBeNull();

    expect(
      element.querySelector('.company-context__create')
    ).toBeNull();

    companyContext.loading.set(false);
    fixture.detectChanges();

    const trigger: HTMLButtonElement | null =
      element.querySelector('.company-context__trigger');

    expect(trigger).not.toBeNull();
    expect(trigger?.textContent).toContain('Sin empresa');
  });
  it('should display three companies with their respective roles', () => {
    companyContext.memberships.set([
      {
        membership_id: 10,
        company_id: 3,
        company_name: 'Empresa A',
        role: CompanyRole.COMPANY_ADMIN,
        joined_at: '2026-11-09T10:00:00'
      },
      {
        membership_id: 18,
        company_id: 7,
        company_name: 'Empresa B',
        role: CompanyRole.COLLABORATOR,
        joined_at: '2026-11-09T10:30:00'
      },
      {
        membership_id: 22,
        company_id: 9,
        company_name: 'Empresa C',
        role: CompanyRole.AUDITOR,
        joined_at: '2026-11-09T11:00:00'
      }
    ]);

    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();

    const options: NodeListOf<HTMLButtonElement> =
      fixture.nativeElement.querySelectorAll(
        '.company-context__option'
      );

    expect(options.length).toBe(3);

    expect(options[0].textContent).toContain('Empresa A');
    expect(options[0].textContent).toContain('Administrador empresarial');

    expect(options[1].textContent).toContain('Empresa B');
    expect(options[1].textContent).toContain('Colaborador');

    expect(options[2].textContent).toContain('Empresa C');
    expect(options[2].textContent).toContain('Auditor');

    expect(options[0].getAttribute('aria-current')).toBe('true');
    expect(options[1].getAttribute('aria-current')).toBeNull();
    expect(options[2].getAttribute('aria-current')).toBeNull();
  });

  it('should render each protected navigation link once when a membership is selected', () => {
    const memberships = (companyContext as unknown as {
      memberships: { set: (value: UserCompanyMembership[]) => void };
      selectedCompanyId: { set: (value: number | null) => void };
    });

    memberships.memberships.set([
      {
        membership_id: 10,
        company_id: 3,
        company_name: 'Empresa A',
        role: CompanyRole.COLLABORATOR,
        joined_at: '2026-11-09T10:00:00'
      }
    ]);
    memberships.selectedCompanyId.set(3);
    fixture.detectChanges();

    const navLinks = Array.from(
      fixture.nativeElement.querySelectorAll('a.nav-link')
    ) as HTMLAnchorElement[];
    const labels = navLinks.map(link => link.textContent?.trim());

    expect(labels.filter(label => label?.includes('Inicio')).length).toBe(1);
    expect(labels.filter(label => label?.includes('Empresa')).length).toBe(1);
    expect(labels.filter(label => label?.includes('Análisis ASG')).length).toBe(1);
    expect(labels.filter(label => label?.includes('Mejora')).length).toBe(1);

    memberships.selectedCompanyId.set(null);
    fixture.detectChanges();

    const clearedLinks = fixture.nativeElement.querySelectorAll('a.nav-link');
    expect(clearedLinks.length).toBe(0);
  });
});
