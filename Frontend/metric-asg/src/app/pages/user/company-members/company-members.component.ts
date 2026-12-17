import { A11yModule } from '@angular/cdk/a11y';
import { CompanyInvitationsModalComponent } from './company-invitations-modal/company-invitations-modal.component';
import { UserAvatarComponent } from '../../../shared/user-avatar/user-avatar.component';
import {
  Component,
  ChangeDetectionStrategy,
  DestroyRef,
  ElementRef,
  Injector,
  ViewChild,
  computed,
  inject,
  OnInit,
  signal
} from '@angular/core';
import { Router } from '@angular/router';
import { HttpErrorResponse } from '@angular/common/http';
import { toObservable, takeUntilDestroyed } from '@angular/core/rxjs-interop';
import {
  Subject,
  distinctUntilChanged,
  switchMap,
  catchError,
  of,
  startWith,
  takeUntil,
  finalize
} from 'rxjs';

import { CompanyContextService } from '../../../services/company-context.service';
import { CompanyMembershipService } from '../../../services/company-membership.service';
import {
  CompanyMember,
  CompanyRole,
  UserCompanyMembership
} from '../../../models/company_membership';
import { CompanyInvitationService } from '../../../services/company-invitation.service';
import { CompanyInvitation, CompanyInvitationStatus } from '../../../models/company_invitation';

@Component({
  selector: 'app-company-members',
  standalone: true,
  imports: [A11yModule, UserAvatarComponent, CompanyInvitationsModalComponent],
  templateUrl: './company-members.component.html',
  styleUrl: './company-members.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class CompanyMembersComponent implements OnInit {
  private readonly destroyRef = inject(DestroyRef);
  private readonly injector = inject(Injector);

  private readonly membersState =
    signal<CompanyMember[]>([]);

  private readonly loadingState =
    signal(false);

  private readonly errorState =
    signal(false);

  private readonly loadedContextKey =
    signal<string | null>(null);


  private getContextKey(
    membership: UserCompanyMembership | null
  ): string | null {

    if (!membership) {
      return null;
    }

    return [
      membership.company_id,
      membership.membership_id,
      membership.role
    ].join(':');

  }


  private readonly currentContextKey = computed(() =>

    this.getContextKey(
      this.companyContext.selectedMembership()
    )

  );


  readonly hasCurrentContext = computed(() =>

    this.currentContextKey() !== null &&

    this.loadedContextKey() ===
    this.currentContextKey()

  );


  readonly members = computed(() =>

    this.hasCurrentContext()
      ? this.membersState()
      : []

  );


  readonly loading = computed(() =>

    this.currentContextKey() !== null &&

    (
      !this.hasCurrentContext() ||
      this.loadingState()
    )

  );


  readonly error = computed(() =>

    this.hasCurrentContext() &&
    this.errorState()

  );

  private readonly retryRequests$ = new Subject<void>();
  readonly removingMemberId = signal<number | null>(null);
  readonly roleTarget = signal<CompanyMember | null>(null);
  readonly newRole = signal<CompanyRole>(CompanyRole.COLLABORATOR);
  readonly savingRole = signal(false);
  readonly roleError = signal<string | null>(null);
  readonly roleWarning = computed(() => this.newRole() === CompanyRole.COMPANY_ADMIN);
  private readonly cancelRole$ = new Subject<void>();
  private roleOperationKey: string | null = null;

  readonly removeError = signal(false);
  readonly removeErrorMessage = signal<string | null>(null);
  private readonly cancelRemoval$ = new Subject<void>();
  private readonly router = inject(Router);
  readonly invitationEmail = signal('');
  readonly invitationRole = signal<CompanyRole>(
    CompanyRole.COLLABORATOR
  );

  readonly sendingInvitation = signal(false);
  readonly invitationSuccess = signal(false);
  readonly invitationErrorMessage = signal<string | null>(null);

  readonly companyRoles = [
    CompanyRole.COMPANY_ADMIN,
    CompanyRole.ASG_MANAGER,
    CompanyRole.COLLABORATOR,
    CompanyRole.AUDITOR
  ];

  private readonly cancelInvitation$ = new Subject<void>();

  constructor(
    public companyContext: CompanyContextService,
    private membershipService: CompanyMembershipService,
    private invitationService: CompanyInvitationService
  ) { }


  ngOnInit(): void {

    toObservable(
      this.companyContext.selectedMembership,
      {
        injector: this.injector
      }
    )
      .pipe(

        distinctUntilChanged(
          (previous, current) =>
            this.getContextKey(previous) ===
            this.getContextKey(current)
        ),

        switchMap(membership => {

          this.cancelRemoval$.next();
          this.cancelRole$.next();
          this.roleTarget.set(null);
          this.roleError.set(null);
          this.savingRole.set(false);


          this.cancelInvitation$.next();

          this.sendingInvitation.set(false);

          this.invitationEmail.set('');

          this.invitationRole.set(
            CompanyRole.COLLABORATOR
          );

          this.invitationSuccess.set(false);

          this.invitationErrorMessage.set(null);

          this.invitationsSeq++;
          this.invitationsList.set([]);
          this.invitationsTotal.set(0);
          this.invitationsPage.set(1);
          this.invitationsSearch.set('');
          this.invitationsVisible.set(false);
          this.invitationsLoading.set(false);
          this.invitationsError.set(null);
          this.revokeTargetId.set(null);
          this.revokeReason.set('');

          this.removingMemberId.set(null);

          this.removeError.set(false);

          this.removeErrorMessage.set(null);


          this.membersState.set([]);

          this.errorState.set(false);

          this.loadingState.set(
            membership !== null
          );

          this.loadedContextKey.set(
            this.getContextKey(membership)
          );


          if (!membership) {

            return of(null);

          }


          return this.retryRequests$.pipe(

            startWith(void 0),

            switchMap(() => {

              this.membersState.set([]);

              this.errorState.set(false);

              this.loadingState.set(true);

              return this.membershipService

                .getMembers(membership.company_id)

                .pipe(

                  catchError(() => {

                    if (this.hasCurrentContext()) {

                      this.errorState.set(true);

                    }

                    return of(null);

                  })

                );

            })

          );

        }),

        takeUntilDestroyed(this.destroyRef)

      )
      .subscribe(members => {

        if (!this.hasCurrentContext()) {

          return;

        }

        if (members !== null) {

          this.membersState.set(members);

        }

        this.loadingState.set(false);

      });

  }


  retryLoadMembers(): void {

    if (!this.hasCurrentContext()) {

      return;

    }

    this.retryRequests$.next();

  }


  canRemoveMember(member: CompanyMember): boolean {
    const current = this.companyContext.selectedMembership();
    if (!current || !this.hasCurrentContext() || member.status !== 'ACTIVE') return false;
    if (member.membership_id !== current.membership_id) return current.role === CompanyRole.COMPANY_ADMIN;
    const others = this.members().filter(item => item.membership_id !== current.membership_id && item.status === 'ACTIVE');
    if (current.role === CompanyRole.COMPANY_ADMIN) {
      return others.some(item => item.role === CompanyRole.COMPANY_ADMIN && item.user_active === true);
    }
    return others.length > 0;
  }

  canChangeRole(member: CompanyMember): boolean {
    const current = this.companyContext.selectedMembership();
    return !!current && this.hasCurrentContext() && current.role === CompanyRole.COMPANY_ADMIN &&
      member.membership_id !== current.membership_id && member.status === 'ACTIVE' && member.user_active === true;
  }

  openRoleModal(member: CompanyMember): void {
    if (!this.canChangeRole(member) || this.removingMemberId() !== null || this.savingRole()) return;
    this.roleOperationKey = this.currentContextKey();
    this.roleTarget.set(member);
    this.newRole.set(member.role);
    this.roleError.set(null);
  }

  closeRoleModal(): void {
    if (!this.savingRole()) this.roleTarget.set(null);
  }

  selectNewRole(value: string): void {
    const role = this.companyRoles.find(item => item === value);
    if (role) this.newRole.set(role);
  }

  saveRole(): void {
    const target = this.roleTarget();
    const current = this.companyContext.selectedMembership();
    const role = this.newRole();
    const key = this.roleOperationKey;
    if (!target || !current || key !== this.currentContextKey() || !this.canChangeRole(target) ||
        this.savingRole() || this.removingMemberId() !== null || role === target.role || !this.companyRoles.includes(role)) return;
    this.savingRole.set(true);
    this.roleError.set(null);
    this.membershipService.updateMemberRole(current.company_id, target.membership_id, role).pipe(
      takeUntil(this.cancelRole$), takeUntilDestroyed(this.destroyRef),
      finalize(() => this.savingRole.set(false))
    ).subscribe({
      next: () => {
        if (key !== this.currentContextKey()) return;
        this.membersState.update(items => items.map(item => item.membership_id === target.membership_id ? { ...item, role } : item));
        this.roleTarget.set(null);
      },
      error: (err: HttpErrorResponse) => {
        if (key !== this.currentContextKey()) return;
        this.roleError.set(err.status === 403 ? 'Ya no tienes permisos para cambiar este rol.' :
          err.status === 409 ? 'La membresía o cuenta ya no está activa.' : 'No fue posible cambiar el rol. Inténtalo nuevamente.');
      }
    });
  }

  removeMember(member: CompanyMember): void {
    const membership = this.companyContext.selectedMembership();

    if (
      !membership ||
      !this.hasCurrentContext() ||
      !this.canRemoveMember(member) || this.savingRole() ||
      (member.membership_id !== membership.membership_id &&
        membership.role !== CompanyRole.COMPANY_ADMIN) ||
      this.removingMemberId() !== null ||
      !this.members().some(
        item => item.membership_id === member.membership_id
      )
    ) {
      return;
    }

    const companyId = membership.company_id;

    const operationContextKey =
      this.getContextKey(membership);

    const isCurrentOperation = (): boolean =>

      this.hasCurrentContext() &&

      this.currentContextKey() === operationContextKey;

    const isLeaving = member.membership_id === membership.membership_id;
    const confirmed = window.confirm(
      isLeaving
        ? `¿Deseas salir de ${membership.company_name}? Perderás el acceso a esta empresa.`
        : `¿Deseas eliminar a ${member.email} de esta empresa?`
    );

    if (!confirmed) {
      return;
    }

    // Evitar operaciones sobre una empresa diferente.
    if (
      !isCurrentOperation() ||
      !this.canRemoveMember(member) ||
      this.companyContext.selectedCompanyId() !== companyId ||
      (!isLeaving && this.companyContext.selectedRole() !== CompanyRole.COMPANY_ADMIN) ||
      !this.members().some(
        item => item.membership_id === member.membership_id
      )
    ) {
      return;
    }

    this.removeError.set(false);
    this.removeErrorMessage.set(null);
    this.removingMemberId.set(member.membership_id);

    this.membershipService
      .removeMember(companyId, member.membership_id)
      .pipe(
        takeUntil(this.cancelRemoval$),
        takeUntilDestroyed(this.destroyRef),
        finalize(() => {
          this.removingMemberId.set(null);
        })
      )
      .subscribe({
        next: () => {

          if (!isCurrentOperation()) {
            return;
          }

          this.membersState.update(current =>
            current.filter(
              item => item.membership_id !== member.membership_id
            )
          );

          if (member.membership_id === membership.membership_id) {
            const remainingMemberships =
              this.companyContext.memberships().filter(
                item => item.membership_id !== member.membership_id
              );

            this.companyContext.memberships.set(remainingMemberships);

            if (remainingMemberships.length) {
              this.companyContext.selectCompany(remainingMemberships[0].company_id);
            } else {
              this.companyContext.clearSelectedCompany();
            }

            void this.router.navigate(['/user/home']);
          }
        },
        error: (err: HttpErrorResponse) => {

          if (!isCurrentOperation()) {
            return;
          }

          this.removeError.set(true);

          if (
            err.status === 409 &&
            err.error?.detail ===
            'Cannot remove the last active company administrator'
          ) {
            this.removeErrorMessage.set(
              isLeaving
                ? 'No puedes salir de la empresa porque eres su último administrador activo.'
                : 'No puedes eliminar al último administrador activo de la empresa.'
            );
          } else if (
            err.status === 409 &&
            err.error?.detail ===
            'Cannot remove the last active company member'
          ) {
            this.removeErrorMessage.set(
              isLeaving
                ? 'No puedes salir de la empresa porque eres su último integrante activo.'
                : 'No puedes eliminar al último integrante activo de la empresa.'
            );
          } else {
            this.removeErrorMessage.set(
              isLeaving
                ? 'No fue posible salir de la empresa. Inténtalo nuevamente.'
                : 'No fue posible eliminar al miembro. Inténtalo nuevamente.'
            );
          }
        }

      });
  }


  sendInvitation(): void {
    const membership = this.companyContext.selectedMembership();
    const email = this.invitationEmail().trim();
    const role = this.invitationRole();
    const validEmail = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);

    if (
      !membership ||
      !this.hasCurrentContext() ||
      membership.role !== CompanyRole.COMPANY_ADMIN ||
      this.sendingInvitation() ||
      !validEmail ||
      !this.companyRoles.includes(role)
    ) {
      return;
    }

    const companyId = membership.company_id;

    const operationContextKey =
      this.getContextKey(membership);

    const isCurrentOperation = (): boolean =>

      this.hasCurrentContext() &&

      this.currentContextKey() === operationContextKey;

    this.invitationSuccess.set(false);
    this.invitationErrorMessage.set(null);
    this.sendingInvitation.set(true);

    this.invitationService
      .createInvitation({
        company_id: companyId,
        email,
        role
      })
      .pipe(
        takeUntil(this.cancelInvitation$),
        takeUntilDestroyed(this.destroyRef),
        finalize(() => {
          this.sendingInvitation.set(false);
        })
      )
      .subscribe({
        next: () => {

          if (!isCurrentOperation()) {
            return;
          }

          this.invitationSuccess.set(true);
          this.invitationEmail.set('');
          this.invitationRole.set(CompanyRole.COLLABORATOR);
          if (this.invitationsVisible() && typeof this.invitationService.listCompanyInvitations === 'function') {
            this.loadCompanyInvitations(1);
          }
        },
        error: (err: HttpErrorResponse) => {

          if (!isCurrentOperation()) {
            return;
          }
          if (err.status === 409) {
            this.invitationErrorMessage.set(
              'No se pudo crear la invitación porque existe un conflicto con el usuario o una invitación pendiente.'
            );
          } else if (err.status === 403) {
            this.invitationErrorMessage.set(
              'No tienes permisos para enviar invitaciones a esta empresa.'
            );
          } else if (err.status === 404) {
            this.invitationErrorMessage.set(
              'No se encontró la empresa o el usuario indicado.'
            );
          } else {
            this.invitationErrorMessage.set(
              'No fue posible enviar la invitación. Inténtalo nuevamente.'
            );
          }
        }
      });
  }

  readonly invitationsList = signal<CompanyInvitation[]>([]);
  readonly invitationsTotal = signal(0);
  readonly invitationsPage = signal(1);
  readonly invitationsPageSize = 10;
  readonly invitationsStatusFilter = signal<'all' | CompanyInvitationStatus>('all');
  readonly invitationsSearch = signal('');
  readonly invitationsVisible = signal(false);
  readonly invitationsLoading = signal(false);
  readonly invitationsError = signal<string | null>(null);
  readonly resendingInvitationId = signal<number | null>(null);
  readonly revokingInvitationId = signal<number | null>(null);
  readonly revokeTargetId = signal<number | null>(null);
  readonly revokeReason = signal('');
  private invitationsSeq = 0;

  @ViewChild('manageInvitationsBtn')
  private manageInvitationsBtn?: ElementRef<HTMLButtonElement>;

  readonly invitationsPageCount = computed(() =>
    Math.max(1, Math.ceil(this.invitationsTotal() / this.invitationsPageSize))
  );

  deliveryStatusLabel(status: string | null | undefined): string {
    switch (status) {
      case 'SENT':
        return 'Aceptada por SMTP';
      case 'PENDING':
      case 'RETRY_PENDING':
      case 'PROCESSING':
        return 'Entrega pendiente';
      case 'FAILED_PERMANENT':
        return 'Fallo de entrega';
      case 'CANCELLED':
        return 'Entrega cancelada';
      default:
        return 'Invitación creada';
    }
  }

  roleLabel(role: CompanyRole | string): string {
    switch (role) {
      case CompanyRole.COMPANY_ADMIN:
        return 'Administrador empresarial';
      case CompanyRole.ASG_MANAGER:
        return 'Responsable ASG';
      case CompanyRole.COLLABORATOR:
        return 'Colaborador';
      case CompanyRole.AUDITOR:
        return 'Auditor';
      default:
        return role;
    }
  }

  invitationStatusLabel(status: CompanyInvitationStatus | string): string {
    switch (status) {
      case 'PENDING':
        return 'Pendiente';
      case 'ACCEPTED':
        return 'Aceptada';
      case 'REVOKED':
        return 'Revocada';
      case 'EXPIRED':
        return 'Vencida';
      default:
        return status;
    }
  }

  openInvitationsModal(): void {
    this.invitationsVisible.set(true);
    this.revokeTargetId.set(null);
    this.revokeReason.set('');
    this.loadCompanyInvitations(1);
  }

  closeInvitationsModal(): void {
    if (!this.invitationsVisible()) {
      return;
    }
    this.invitationsVisible.set(false);
    this.revokeTargetId.set(null);
    this.revokeReason.set('');
    setTimeout(() => {
      this.manageInvitationsBtn?.nativeElement.focus();
    });
  }

  toggleInvitationsPanel(): void {
    if (this.invitationsVisible()) {
      this.closeInvitationsModal();
    } else {
      this.openInvitationsModal();
    }
  }

  setInvitationsSearch(value: string): void {
    if (this.resendingInvitationId() !== null || this.revokingInvitationId() !== null) return;
    this.invitationsSearch.set(value.trim().slice(0, 255));
    this.cancelRevokeInvitation();
    this.loadCompanyInvitations(1);
  }

  setInvitationsStatusFilter(value: string): void {
    if (
      value === 'all' ||
      value === 'PENDING' ||
      value === 'ACCEPTED' ||
      value === 'REVOKED' ||
      value === 'EXPIRED'
    ) {
      this.invitationsStatusFilter.set(value);
      this.loadCompanyInvitations(1);
    }
  }

  goToInvitationsPage(page: number): void {
    const nextPage = Math.max(1, Math.min(page, this.invitationsPageCount()));
    if (nextPage === this.invitationsPage()) {
      return;
    }
    this.loadCompanyInvitations(nextPage);
  }

  loadCompanyInvitations(page: number = this.invitationsPage()): void {
    const membership = this.companyContext.selectedMembership();
    if (!membership || !this.hasCurrentContext() || membership.role !== CompanyRole.COMPANY_ADMIN) {
      return;
    }
    const targetPage = Math.max(1, page);
    const offset = (targetPage - 1) * this.invitationsPageSize;
    const statusFilter = this.invitationsStatusFilter();
    const seq = ++this.invitationsSeq;
    const expectedKey = this.getContextKey(membership);

    this.invitationsPage.set(targetPage);
    this.invitationsLoading.set(true);
    this.invitationsError.set(null);

    this.invitationService.listCompanyInvitations(membership.company_id, {
      limit: this.invitationsPageSize,
      offset,
      ...(statusFilter !== 'all' ? { status: statusFilter } : {}),
      ...(this.invitationsSearch() ? { search: this.invitationsSearch() } : {})
    })
      .pipe(
        takeUntil(this.cancelInvitation$),
        takeUntilDestroyed(this.destroyRef),
        finalize(() => {
          if (seq === this.invitationsSeq) {
            this.invitationsLoading.set(false);
          }
        })
      )
      .subscribe({
        next: res => {
          if (seq !== this.invitationsSeq || this.currentContextKey() !== expectedKey) {
            return;
          }
          this.invitationsList.set(res.invitations);
          this.invitationsTotal.set(res.total);
        },
        error: () => {
          if (seq !== this.invitationsSeq || this.currentContextKey() !== expectedKey) {
            return;
          }
          this.invitationsError.set('No fue posible cargar las invitaciones.');
        }
      });
  }

  resendInvitation(invitationId: number): void {
    if (this.resendingInvitationId() !== null || this.revokingInvitationId() !== null) {
      return;
    }
    const seq = this.invitationsSeq;
    this.resendingInvitationId.set(invitationId);
    this.invitationsError.set(null);
    this.invitationService.resendInvitation(invitationId)
      .pipe(
        takeUntil(this.cancelInvitation$),
        takeUntilDestroyed(this.destroyRef),
        finalize(() => this.resendingInvitationId.set(null))
      )
      .subscribe({
        next: updated => {
          if (seq !== this.invitationsSeq) return;
          this.invitationsList.set(
            this.invitationsList().map(item => (item.id === updated.id ? updated : item))
          );
        },
        error: () => {
          if (seq !== this.invitationsSeq) return;
          this.invitationsError.set('No fue posible reenviar la invitación.');
        }
      });
  }

  startRevokeInvitation(invitationId: number): void {
    this.revokeTargetId.set(invitationId);
    this.revokeReason.set('');
    this.invitationsError.set(null);
  }

  cancelRevokeInvitation(): void {
    this.revokeTargetId.set(null);
    this.revokeReason.set('');
  }

  confirmRevokeInvitation(invitationId: number): void {
    const reason = this.revokeReason().trim();
    if (reason.length < 5 || this.revokingInvitationId() !== null) {
      return;
    }
    const seq = this.invitationsSeq;
    this.revokingInvitationId.set(invitationId);
    this.invitationsError.set(null);
    this.invitationService.revokeInvitation(invitationId, reason)
      .pipe(
        takeUntil(this.cancelInvitation$),
        takeUntilDestroyed(this.destroyRef),
        finalize(() => this.revokingInvitationId.set(null))
      )
      .subscribe({
        next: updated => {
          if (seq !== this.invitationsSeq) return;
          this.invitationsList.set(
            this.invitationsList().map(item => (item.id === updated.id ? updated : item))
          );
          this.revokeTargetId.set(null);
          this.revokeReason.set('');
        },
        error: () => {
          if (seq !== this.invitationsSeq) return;
          this.invitationsError.set('No fue posible revocar la invitación.');
        }
      });
  }
}
