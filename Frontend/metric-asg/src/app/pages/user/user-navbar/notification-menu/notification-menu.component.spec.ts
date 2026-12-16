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
});
