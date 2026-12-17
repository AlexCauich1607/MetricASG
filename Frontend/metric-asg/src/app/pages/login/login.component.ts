import { Component, ChangeDetectionStrategy } from '@angular/core';
import { HttpErrorResponse } from '@angular/common/http';
import { AuthService } from '../../services/auth.service';
import { Router } from '@angular/router';
import { FormBuilder, FormGroup, ReactiveFormsModule, Validators } from '@angular/forms';
import { finalize } from 'rxjs';

@Component({
  selector: 'app-login',
  standalone: true,
  imports: [ReactiveFormsModule],
  templateUrl: './login.component.html',
  changeDetection: ChangeDetectionStrategy.Eager,
  styleUrl: './login.component.scss'
})
export class LoginComponent {
  showPassword = false;
  submitting = false;
  loginError = '';
  form: FormGroup;

  constructor(private authService: AuthService, private router: Router, fb: FormBuilder) {
    this.form = fb.group({
      email: ['', [Validators.email, Validators.required]],
      password: ['', [Validators.required]]
    });
  }

  togglePassword(): void {
    this.showPassword = !this.showPassword;
  }

  fieldInvalid(name: string): boolean {
    const control = this.form.get(name);
    return !!control && control.invalid && (control.dirty || control.touched);
  }

  login(): void {
    if (this.submitting) return;
    this.loginError = '';
    this.form.markAllAsTouched();
    if (this.form.invalid) return;

    this.submitting = true;
    const request = { ...this.form.value };
    this.authService.login(request).pipe(
      finalize(() => { this.submitting = false; })
    ).subscribe({
      next: (value) => {
        const response = value.user;
        if (response.role === 'user') {
          void this.router.navigate(['/user']);
        } else if (response.role === 'admin') {
          void this.router.navigate(['/admin']);
        }
      },
      error: (err: unknown) => {
        const status = err instanceof HttpErrorResponse ? err.status : undefined;
        switch (status) {
          case 400:
          case 401:
          case 403:
            this.loginError = 'El correo electrónico o la contraseña son incorrectos.';
            break;
          case 429:
            this.loginError = 'Demasiados intentos. Inténtalo más tarde.';
            break;
          case 0:
            this.loginError = 'No se pudo conectar con el servidor. Inténtalo nuevamente.';
            break;
          default:
            this.loginError = 'No fue posible iniciar sesión. Inténtalo nuevamente.';
        }
      }
    });
  }
}
