import { ComponentFixture, TestBed } from '@angular/core/testing';
import { HttpErrorResponse, provideHttpClient, withXhr } from '@angular/common/http';
import { ReactiveFormsModule } from '@angular/forms';

import { AuthService } from '../../services/auth.service';
import { Subject, throwError } from 'rxjs';
import { AuthResponse } from '../../models/auth';
import { LoginComponent } from './login.component';

describe('LoginComponent', () => {
  let component: LoginComponent;
  let fixture: ComponentFixture<LoginComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [
        LoginComponent,
        ReactiveFormsModule
      ],
      providers: [
        provideHttpClient(withXhr())
      ]
    })
      .compileComponents();

    fixture = TestBed.createComponent(LoginComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('should create', () => {
    expect(component).toBeTruthy();
  });

  it('should render password toggle with decorative aria-hidden icon and dynamic aria-label', () => {
    const button: HTMLButtonElement = fixture.nativeElement.querySelector('.toggle-password');
    const icon: HTMLElement | null = button.querySelector('.material-icons');

    expect(button).toBeTruthy();
    expect(button.type).toBe('button');
    expect(button.getAttribute('aria-label')).toBe('Mostrar contraseña');
    expect(icon?.getAttribute('aria-hidden')).toBe('true');

    button.click();
    fixture.detectChanges();

    expect(button.getAttribute('aria-label')).toBe('Ocultar contraseña');
  });

  it('shows field errors after an invalid submit without sending a request', () => {
    const login = spyOn(TestBed.inject(AuthService), 'login');
    expect(fixture.nativeElement.querySelector('#email-error')).toBeNull();
    fixture.nativeElement.querySelector('button[type="submit"]').click();
    fixture.detectChanges();
    expect(login).not.toHaveBeenCalled();
    expect(fixture.nativeElement.querySelector('#email-error').textContent).toContain('Ingresa tu correo');
    expect(fixture.nativeElement.querySelector('#password-error')).toBeTruthy();
  });

  it('blocks duplicate submissions and recovers from an authentication failure', () => {
    const response = new Subject<AuthResponse>();
    const login = spyOn(TestBed.inject(AuthService), 'login').and.returnValue(response);
    component.form.setValue({ email: 'test@example.com', password: 'example' });
    component.login();
    component.login();
    fixture.detectChanges();
    expect(login).toHaveBeenCalledTimes(1);
    expect(fixture.nativeElement.querySelector('button[type="submit"]').disabled).toBeTrue();
    response.error(new HttpErrorResponse({ status: 401, error: { detail: 'internal' } }));
    fixture.detectChanges();
    expect(component.submitting).toBeFalse();
    expect(fixture.nativeElement.querySelector('[role="alert"]').textContent).toContain('son incorrectos');
    expect(fixture.nativeElement.querySelector('[role="alert"]').textContent).not.toContain('internal');
    expect(fixture.nativeElement.querySelector('button[type="submit"]').disabled).toBeFalse();
  });

  for (const [status, message] of [[0, 'No se pudo conectar'], [429, 'Demasiados intentos'], [500, 'No fue posible iniciar sesión']] as const) {
    it(`renders a safe error for HTTP ${status}`, () => {
      spyOn(TestBed.inject(AuthService), 'login').and.returnValue(throwError(() => new HttpErrorResponse({ status })));
      component.form.setValue({ email: 'test@example.com', password: 'example' });
      component.login();
      fixture.detectChanges();
      expect(fixture.nativeElement.querySelector('[role="alert"]').textContent).toContain(message);
      expect(component.submitting).toBeFalse();
    });
  }
});
