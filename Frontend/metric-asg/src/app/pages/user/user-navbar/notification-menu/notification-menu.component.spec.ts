import { ComponentFixture, TestBed } from '@angular/core/testing';
import { NotificationMenuComponent } from './notification-menu.component';

describe('NotificationMenuComponent', () => {
  let fixture: ComponentFixture<NotificationMenuComponent>;
  let component: NotificationMenuComponent;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [NotificationMenuComponent]
    }).compileComponents();

    fixture = TestBed.createComponent(NotificationMenuComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('renders unread badge and emits opened on trigger click', () => {
    const spy = spyOn(component.opened, 'emit');
    component.unreadCount = 3;
    fixture.detectChanges();

    const trigger: HTMLButtonElement = fixture.nativeElement.querySelector('.notification-trigger');
    expect(trigger.getAttribute('aria-label')).toContain('3 sin leer');
    trigger.click();
    expect(spy).toHaveBeenCalledTimes(1);
  });

  it('emits togglePreferences and preferenceToggled', () => {
    const toggleSpy = spyOn(component.togglePreferences, 'emit');
    const prefSpy = spyOn(component.preferenceToggled, 'emit');
    component.showPreferences = true;
    component.eventPreferences = [
      { event_type: 'REEVALUATION_REMINDER', in_app_enabled: true, email_enabled: false }
    ];
    fixture.detectChanges();

    fixture.nativeElement.querySelector('.notification-pref-toggle').click();
    expect(toggleSpy).toHaveBeenCalledTimes(1);

    const checkbox: HTMLInputElement = fixture.nativeElement.querySelector('.form-check-input');
    checkbox.dispatchEvent(new Event('change'));
    expect(prefSpy).toHaveBeenCalledWith({
      pref: component.eventPreferences[0],
      channel: 'in_app_enabled'
    });
  });

  it('renders unread/read states, contextual icons, and emits selection and mark-read events', () => {
    const selectSpy = spyOn(component.notificationSelected, 'emit');
    const readSpy = spyOn(component.markReadRequested, 'emit');
    component.notifications = [
      {
        id: 1,
        event_type: 'REEVALUATION_REMINDER',
        title: 'Reevaluación próxima',
        message: 'Tu ciclo inicia pronto.',
        read_at: null,
        created_at: '2026-12-01T10:00:00Z',
        action_url: '/user/evaluation'
      } as any,
      {
        id: 2,
        event_type: 'COMPANY_INVITATION_CREATED',
        title: 'Invitación enviada',
        message: 'Se invitó a un colaborador.',
        read_at: '2026-12-01T11:00:00Z',
        created_at: '2026-12-01T09:00:00Z',
        action_url: '/user/company'
      } as any
    ];
    fixture.detectChanges();

    const items = fixture.nativeElement.querySelectorAll('.notification-item');
    expect(items.length).toBe(2);
    expect(items[0].classList.contains('notification-item--unread')).toBeTrue();
    expect(items[1].classList.contains('notification-item--unread')).toBeFalse();
    expect(items[0].querySelector('.notification-item-icon i').className).toContain('bi-calendar-event');
    expect(items[1].querySelector('.notification-item-icon i').className).toContain('bi-envelope-paper');
    expect(items[1].querySelector('.notification-read-label').textContent.trim()).toBe('Leída');

    items[0].querySelector('.notification-item-link').click();
    expect(selectSpy).toHaveBeenCalledWith(component.notifications[0]);

    items[0].querySelector('.notification-mark-read').click();
    expect(readSpy).toHaveBeenCalled();
  });

  it('renders loading, empty, and error states for notifications', () => {
    component.notificationsLoading = true;
    fixture.detectChanges();
    expect(fixture.nativeElement.textContent).toContain('Cargando notificaciones');

    component.notificationsLoading = false;
    component.notificationsError = true;
    fixture.detectChanges();
    expect(fixture.nativeElement.textContent).toContain('No se pudieron cargar las notificaciones');

    component.notificationsError = false;
    component.notifications = [];
    fixture.detectChanges();
    expect(fixture.nativeElement.textContent).toContain('No tienes notificaciones por el momento');
  });
});
