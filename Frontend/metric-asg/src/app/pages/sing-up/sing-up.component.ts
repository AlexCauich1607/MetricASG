import { Component, ChangeDetectionStrategy, TemplateRef, ViewChild } from '@angular/core';
import { HttpErrorResponse } from '@angular/common/http';
import { AuthService } from '../../services/auth.service';
import { Router } from '@angular/router';
import { PersonalUserRegister } from '../../models/auth';
import {
  FormBuilder,
  FormGroup,
  FormsModule,
  ReactiveFormsModule,
  Validators
} from '@angular/forms';

import { MatStepperModule } from '@angular/material/stepper';
import { MatDialog, MatDialogModule } from '@angular/material/dialog';
import { MatButtonModule } from '@angular/material/button';
import { phoneValidate } from '../../shared/class/validators';
import { newPasswordCompositionValidator } from '../../shared/class/password-validators';
import { newPasswordRequirements } from '../../shared/class/password-policy';

@Component({
  selector: 'app-sing-up',
  standalone: true,
  imports: [
    FormsModule,
    ReactiveFormsModule,
    MatStepperModule,
    MatButtonModule,
    MatDialogModule
  ],
  templateUrl: './sing-up.component.html',
  changeDetection: ChangeDetectionStrategy.Eager,
  styleUrl: './sing-up.component.scss'
})
export class SingUpComponent {

  name: string | null = null;
  lastname: string | null = null;
  position: string | null = null;

  email: string | null = null;
  phone: string | null = null;

  password: string | null = null;
  r_password: string = "";

  showPassword = false;
  showPassword2 = false;
  hasValue = false;
  registerError = '';
  registrationAttempted = false;
  registrationCompleted = false;
  @ViewChild('registrationSuccess', { static: true }) registrationSuccess!: TemplateRef<unknown>;


  touched = [false, false];

  form: FormGroup;

  constructor(
    private authService: AuthService,
    private router: Router,
    private dialog: MatDialog,
    private fb: FormBuilder
  ) {
    this.form = fb.group({
      name: ['', [Validators.minLength(3), Validators.required]],
      lastname: ['', [Validators.minLength(3), Validators.required]],
      position: ['', [Validators.minLength(3), Validators.required]],
      email: ['', [Validators.email, Validators.required]],
      phone: ['', [Validators.required]],
      password: ['', [Validators.required, newPasswordCompositionValidator()]],
    });
  }

  togglePassword() {
    this.showPassword = !this.showPassword;
  }

  togglePasswordConfirmation(): void {
    this.showPassword2 = !this.showPassword2;
  }

  onInput(event: Event) {
    const input = event.target as HTMLInputElement;
    this.hasValue = input.value.length > 0;
  }

  isTouched(ix: number) {
    this.touched[ix] = true;
  }

  getValue(name: string) {
    return this.form.get(name);
  }

  validatePhone(): boolean {
    return phoneValidate(this.getValue("phone")?.value);
  }

  get passwordRequirements() {
    return newPasswordRequirements(this.getValue('password')?.value);
  }

  validatePassword(): boolean {
    const password = this.getValue('password')?.value ?? '';

    if (password.length === 0) {
      return this.r_password === '';
    }

    return password === this.r_password;
  }

  confirmationInvalid(): boolean {
    return !this.validatePassword() && (this.registrationAttempted || this.r_password.length > 0);
  }

  register(): void {
    if (this.registrationCompleted) return;
    this.registerError = '';
    this.registrationAttempted = true;
    if (this.form.invalid) {
      this.form.markAllAsTouched();
      this.registerError = 'Revisa los campos obligatorios antes de continuar.';
      return;
    }

    if (!this.validatePassword()) {
      this.registerError = 'Las contraseñas no coinciden.';
      return;
    }

    if (!this.validatePhone()) {
      this.registerError = 'Ingresa un teléfono válido.';
      return;
    }

    const request: PersonalUserRegister = {
      name: this.getValue('name')?.value,
      lastname: this.getValue('lastname')?.value,
      position: this.getValue('position')?.value,
      email: this.getValue('email')?.value,
      phone: this.getValue('phone')?.value,
      password: this.getValue('password')?.value,
    };

    this.authService.createUser(request).subscribe({
      next: () => {
        this.registrationCompleted = true;
        this.form.reset();
        this.r_password = '';
        this.showPassword = false;
        this.showPassword2 = false;
        const ref = this.dialog.open(this.registrationSuccess, {
          width: '440px',
          maxWidth: 'calc(100vw - 32px)',
          disableClose: true,
          ariaLabelledBy: 'registration-success-title',
          ariaDescribedBy: 'registration-success-description',
          autoFocus: 'first-tabbable'
        });
        ref.afterClosed().subscribe(() => {
          void this.router.navigate(['/login']);
        });
      },
      error: (err: unknown) => {
        const status = err instanceof HttpErrorResponse ? err.status : undefined;
        switch (status) {
          case 400:
          case 409:
          case 422:
            this.registerError = 'No fue posible completar el registro con estos datos. Revisa la información e inténtalo nuevamente.';
            break;
          case 429:
            this.registerError = 'Demasiados intentos. Inténtalo más tarde.';
            break;
          case 0:
            this.registerError = 'No se pudo conectar con el servidor. Inténtalo nuevamente.';
            break;
          default:
            this.registerError = 'No fue posible completar el registro. Inténtalo nuevamente.';
        }
      },
    });
  }
}
