import { Component, Input, Output, EventEmitter, ChangeDetectionStrategy, DestroyRef, inject } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { User } from '../../../../models/user';
import { UserService } from '../../../../services/user.service';
import { AuthService } from '../../../../services/auth.service';
import { ChangePassword } from '../../../../models/auth';
import { phoneValidate } from '../../../../shared/class/validators';
import { isValidNewPasswordLength } from '../../../../shared/class/password-policy';
@Component({ selector: 'app-contact-settings', standalone: true, imports: [FormsModule], templateUrl: './contact-settings.component.html', styleUrl: './contact-settings.component.scss', changeDetection: ChangeDetectionStrategy.Eager })
export class ContactSettingsComponent {
  @Input() user: User | null = null;
  @Input() mode: 'contact' | 'security' = 'contact';
  @Input() blocked = false;
  @Output() readonly saved = new EventEmitter<User>();
  phone = ''; password = ''; bf_password = ''; saving = false; error = '';
  showCurrent = false; showNew = false;
  private readonly destroyRef = inject(DestroyRef);
  constructor(private userService: UserService, private authService: AuthService) {}
  ngOnInit(): void { this.phone = this.user?.phone ?? ''; }
  get busy(): boolean { return this.saving; }
  get dirty(): boolean { return this.mode === 'security' ? !!(this.password || this.bf_password) : this.phone !== (this.user?.phone ?? ''); }
  get validPhone(): boolean { return !this.phone || phoneValidate(this.phone); }
  get canSave(): boolean { return !!this.user && !this.blocked && !this.busy && this.dirty && (this.mode === 'security' ? !!this.user.id && isValidNewPasswordLength(this.password) && this.bf_password.length > 0 : this.validPhone); }
  update(): void {
    if (!this.canSave || !this.user) return;
    const user = this.user;
    this.saving = true; this.error = '';
    if (this.mode === 'contact') {
      this.userService.updateMe({ phone: this.phone }).pipe(takeUntilDestroyed(this.destroyRef)).subscribe({
        next: updated => { this.saving = false; this.saved.emit(updated); },
        error: () => { this.saving = false; this.error = 'No fue posible actualizar el teléfono.'; }
      });
    } else {
      const request: ChangePassword = { id_user: user.id ?? 0, new_password: this.password, bf_password: this.bf_password };
      this.authService.changePaassword(request).pipe(takeUntilDestroyed(this.destroyRef)).subscribe({
        next: () => { this.saving = false; this.password = ''; this.bf_password = ''; this.saved.emit(user); },
        error: () => { this.saving = false; this.error = 'No fue posible cambiar la contraseña. Verifica tu contraseña actual.'; }
      });
    }
  }
}
