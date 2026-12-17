import { Component, ChangeDetectionStrategy, DestroyRef, inject } from '@angular/core';
import { FormBuilder, Validators, ReactiveFormsModule } from '@angular/forms';
import { MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { finalize } from 'rxjs';
import { AuthService } from '../../../services/auth.service';
import { newPasswordCompositionValidator } from '../../../shared/class/password-validators';

@Component({
  selector: 'app-user-form', standalone: true,
  imports: [ReactiveFormsModule, MatDialogModule],
  templateUrl: './user-form.component.html',
  styleUrl: './user-form.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class UserFormComponent {
  private readonly fb = inject(FormBuilder);
  private readonly dialogRef = inject(MatDialogRef<UserFormComponent, boolean>);
  private readonly authService = inject(AuthService);
  private readonly destroyRef = inject(DestroyRef);
  readonly form = this.fb.nonNullable.group({
    name: ['', [Validators.required, Validators.minLength(3), Validators.pattern(/.*\S.*/)]],
    lastname: ['', [Validators.required, Validators.minLength(3), Validators.pattern(/.*\S.*/)]],
    email: ['', [Validators.required, Validators.email]],
    password: ['', [Validators.required, newPasswordCompositionValidator()]],
    confirmation: ['', Validators.required]
  });
  saving = false;
  error = '';
  getValue(name: string) { return this.form.get(name); }
  validatePassword(): boolean { return this.form.controls.password.value === this.form.controls.confirmation.value; }
  save(): void {
    if (this.saving) return;
    const { name, lastname, email, password } = this.form.getRawValue();
    if (this.form.invalid || !this.validatePassword() || name.trim().length < 3 || lastname.trim().length < 3) {
      this.form.markAllAsTouched(); return;
    }
    this.saving = true;
    this.error = '';
    this.dialogRef.disableClose = true;
    this.authService.createAdmin({ name: name.trim(), lastname: lastname.trim(), email: email.trim(), password }).pipe(
      takeUntilDestroyed(this.destroyRef), finalize(() => { this.saving = false; this.dialogRef.disableClose = false; })
    ).subscribe({
      next: () => this.dialogRef.close(true),
      error: err => { this.error = err?.error?.detail === 'Email already registered' ? 'El correo electrónico ya está registrado.' : 'No fue posible crear el administrador. Intenta nuevamente.'; }
    });
  }
  close(): void { if (!this.saving) this.dialogRef.close(false); }
}
