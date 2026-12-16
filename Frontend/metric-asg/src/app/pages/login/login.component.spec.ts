import { ComponentFixture, TestBed } from '@angular/core/testing';
import { provideHttpClient, withXhr } from '@angular/common/http';
import { ReactiveFormsModule } from '@angular/forms';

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
});
