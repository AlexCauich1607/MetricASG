import { Component, Input, Output, EventEmitter, ChangeDetectionStrategy, DestroyRef, inject } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { User } from '../../../../models/user';
import { UserService } from '../../../../services/user.service';
import { SessionService } from '../../../../shared/class/temporalStorage';
import { UserAvatarComponent } from '../../../../shared/user-avatar/user-avatar.component';
@Component({ selector: 'app-user-settings', standalone: true, imports: [FormsModule, UserAvatarComponent], templateUrl: './user-settings.component.html', styleUrl: './user-settings.component.scss', changeDetection: ChangeDetectionStrategy.Eager })
export class UserSettingsComponent {
  @Input() user: User | null = null;
  @Input() mode: 'profile' | 'photo' = 'profile';
  @Input() blocked = false;
  @Output() readonly saved = new EventEmitter<User>();
  name = ''; lastname = ''; position = ''; photo = '';
  saving = false; reading = false; error = '';
  private reader?: FileReader;
  private readonly destroyRef = inject(DestroyRef);
  constructor(private userService: UserService) { this.destroyRef.onDestroy(() => { if (this.reader?.readyState === FileReader.LOADING) this.reader.abort(); }); }
  ngOnInit(): void { this.name = this.user?.name ?? ''; this.lastname = this.user?.lastname ?? ''; this.position = this.user?.position ?? ''; this.photo = this.user?.profile_photo ?? ''; }
  get busy(): boolean { return this.saving || this.reading; }
  get dirty(): boolean {
    return !!this.user && (this.mode === 'photo' ? this.photo !== (this.user.profile_photo ?? '') : this.name !== (this.user.name ?? '') || this.lastname !== (this.user.lastname ?? '') || (this.user.role !== 'admin' && this.position !== (this.user.position ?? '')));
  }
  get canSave(): boolean { return !!this.user && !this.blocked && !this.busy && this.dirty && (this.mode === 'photo' || (this.name.trim().length >= 3 && this.lastname.trim().length >= 3 && (this.user.role === 'admin' || this.position.trim().length >= 3))); }
  onFileSelected(event: Event): void {
    if (this.busy) return;
    const input = event.target as HTMLInputElement;
    const file = input.files?.[0]; input.value = '';
    if (!file) return;
    this.error = '';
    if (!file.type.startsWith('image/')) { this.error = 'Selecciona un archivo de imagen.'; return; }
    this.reading = true;
    const reader = this.reader = new FileReader();
    reader.onload = () => { const value = reader.result; if (typeof value === 'string' && value.includes(',')) this.photo = value.split(',')[1]; else this.error = 'No fue posible leer la imagen.'; this.reading = false; };
    reader.onerror = () => { this.error = 'No fue posible leer la imagen.'; this.reading = false; };
    reader.onabort = () => { this.reading = false; };
    reader.readAsDataURL(file);
  }
  deleteImg(): void { if (!this.busy) { this.photo = ''; this.error = ''; } }
  update(): void {
    if (!this.canSave || !this.user) return;
    const payload: Partial<User> = this.mode === 'photo' ? { profile_photo: this.photo } : { name: this.name.trim(), lastname: this.lastname.trim(), ...(this.user.role !== 'admin' ? { position: this.position.trim() } : {}) };
    this.saving = true; this.error = '';
    this.userService.updateMe(payload).pipe(takeUntilDestroyed(this.destroyRef)).subscribe({
      next: user => { this.saving = false; if (this.mode === 'photo') SessionService.setSessionItem('photo', user.profile_photo ?? ''); this.saved.emit(user); },
      error: () => { this.saving = false; this.error = 'No fue posible guardar los cambios. Intenta nuevamente.'; }
    });
  }
}
