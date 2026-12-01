import { Component, ChangeDetectionStrategy, DestroyRef, ElementRef, ViewChild, inject } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { UserService } from '../../../../services/user.service';
import { User } from '../../../../models/user';
import { MatDialogRef } from '@angular/material/dialog';
import { UserSettingsComponent } from '../user-settings/user-settings.component';
import { ContactSettingsComponent } from '../contact-settings/contact-settings.component';
import { UserAvatarComponent } from '../../../../shared/user-avatar/user-avatar.component';
import { UiStateComponent } from '../../../../shared/ui-state/ui-state.component';

type AccountView = 'home' | 'profile' | 'photo' | 'contact' | 'security';
@Component({
  selector: 'app-sidebar-settings', standalone: true,
  imports: [UserSettingsComponent, ContactSettingsComponent, UserAvatarComponent, UiStateComponent],
  templateUrl: './sidebar.component.html', styleUrl: './sidebar.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class SidebarComponent {
  view: AccountView = 'home';
  user: User | null = null;
  loadingUser = false;
  userError = false;
  notice = '';
  pendingExit: 'home' | 'close' | null = null;
  private readonly destroyRef = inject(DestroyRef);
  @ViewChild(UserSettingsComponent) personal?: UserSettingsComponent;
  @ViewChild(ContactSettingsComponent) contact?: ContactSettingsComponent;
  @ViewChild('heading') heading?: ElementRef<HTMLElement>;
  @ViewChild('body') body?: ElementRef<HTMLElement>;
  readonly sections = [
    { view: 'profile' as const, title: 'Información personal', description: 'Nombre, apellidos y puesto.', icon: 'bi-person' },
    { view: 'contact' as const, title: 'Información de contacto', description: 'Correo electrónico y teléfono.', icon: 'bi-envelope' },
    { view: 'security' as const, title: 'Seguridad de la cuenta', description: 'Contraseña de acceso.', icon: 'bi-shield-lock' }
  ];
  constructor(private userService: UserService, private dialogRef: MatDialogRef<SidebarComponent>) {}
  ngOnInit(): void {
    this.dialogRef.disableClose = true;
    this.dialogRef.keydownEvents().pipe(takeUntilDestroyed(this.destroyRef)).subscribe(event => {
      if (event.key === 'Escape') { event.preventDefault(); event.stopPropagation(); if (this.pendingExit) this.pendingExit = null; else this.requestExit(this.view === 'home' ? 'close' : 'home'); }
    });
    this.loadUser();
  }
  get title(): string { return this.view === 'home' ? 'Configuración de cuenta' : this.view === 'photo' ? 'Fotografía de perfil' : this.sections.find(s => s.view === this.view)?.title || ''; }
  get icon(): string { return this.view === 'home' ? 'bi-gear' : this.view === 'photo' ? 'bi-camera' : this.sections.find(s => s.view === this.view)?.icon || 'bi-person'; }
  get editor(): UserSettingsComponent | ContactSettingsComponent | undefined { return this.view === 'profile' || this.view === 'photo' ? this.personal : this.view === 'contact' || this.view === 'security' ? this.contact : undefined; }
  get busy(): boolean { return !!this.editor?.busy; }
  get canSave(): boolean { return !!this.editor?.canSave && !this.pendingExit; }
  loadUser(): void {
    this.loadingUser = true; this.userError = false; this.user = null;
    this.userService.getMe().pipe(takeUntilDestroyed(this.destroyRef)).subscribe({
      next: user => { this.user = user; this.loadingUser = false; },
      error: () => { this.userError = true; this.loadingUser = false; }
    });
  }
  openView(view: AccountView): void {
    if (!this.user || this.busy) return;
    this.notice = ''; this.pendingExit = null; this.view = view; if (this.body) this.body.nativeElement.scrollTop = 0; this.heading?.nativeElement.focus();
  }
  requestExit(target: 'home' | 'close'): void {
    if (this.busy) return;
    if (this.editor?.dirty) { this.pendingExit = target; return; }
    this.exit(target);
  }
  discard(): void { if (this.pendingExit) this.exit(this.pendingExit); }
  private exit(target: 'home' | 'close'): void {
    this.pendingExit = null;
    if (target === 'close') this.dialogRef.close(null);
    else this.openView('home');
  }
  save(): void { if (this.canSave) this.editor?.update(); }
  saved(user: User): void {
    const view = this.view;
    this.user = user; this.openView('home');
    this.notice = view === 'security' ? 'Contraseña actualizada correctamente.' : 'Cambios guardados correctamente.';
  }
}
