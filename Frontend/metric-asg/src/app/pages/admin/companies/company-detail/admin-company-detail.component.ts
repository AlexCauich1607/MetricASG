import { CommonModule } from '@angular/common';
import { ChangeDetectionStrategy, Component, DestroyRef, computed, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormsModule } from '@angular/forms';
import { MAT_DIALOG_DATA, MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { finalize } from 'rxjs';
import { AdminCompanyDetailResponse, AdminCompanyMemberItem } from '../../../../models/admin';
import { CompanyRole } from '../../../../models/company_membership';
import { AdminService } from '../../../../services/admin.service';
import { UserAvatarComponent } from '../../../../shared/user-avatar/user-avatar.component';

type PendingOperation = 'deactivate' | 'reactivate' | 'enable_cycle' | null;

@Component({
  selector: 'app-admin-company-detail',
  standalone: true,
  imports: [CommonModule, FormsModule, MatDialogModule, UserAvatarComponent],
  templateUrl: './admin-company-detail.component.html',
  styleUrl: './admin-company-detail.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class AdminCompanyDetailComponent {
  private readonly destroyRef = inject(DestroyRef);
  private readonly adminService = inject(AdminService);
  private readonly dialogRef = inject(MatDialogRef<AdminCompanyDetailComponent>);
  readonly data = inject<{ companyId: number; companyName: string }>(MAT_DIALOG_DATA);

  readonly detail = signal<AdminCompanyDetailResponse | null>(null);
  readonly loading = signal(false);
  readonly error = signal(false);
  readonly busy = signal(false);
  readonly operationError = signal('');
  readonly operationSuccess = signal('');
  readonly pendingOperation = signal<PendingOperation>(null);
  readonly membersPage = signal(1);
  readonly evaluationsPage = signal(1);
  readonly membersPageSize = 10;
  readonly evaluationsPageSize = 10;
  private detailSeq = 0;
  reason = '';
  changed = false;

  readonly membersTotal = computed(() => this.detail()?.members_total ?? this.detail()?.members.length ?? 0);
  readonly membersPageCount = computed(() => Math.max(1, Math.ceil(this.membersTotal() / this.membersPageSize)));
  readonly evaluationsTotal = computed(() => this.detail()?.total_evaluations_count ?? this.detail()?.evaluations.length ?? 0);
  readonly evaluationsPageCount = computed(() => Math.max(1, Math.ceil(this.evaluationsTotal() / this.evaluationsPageSize)));

  readonly roleLabels: Record<CompanyRole, string> = {
    COMPANY_ADMIN: 'Administrador empresarial',
    ASG_MANAGER: 'Responsable ASG',
    COLLABORATOR: 'Colaborador',
    AUDITOR: 'Auditor'
  };

  constructor() {
    this.loadDetail();
  }

  loadDetail(): void {
    const seq = ++this.detailSeq;
    this.loading.set(true);
    this.error.set(false);
    this.adminService.getCompanyDetail(this.data.companyId, {
      members_limit: this.membersPageSize,
      members_offset: (this.membersPage() - 1) * this.membersPageSize,
      evaluations_limit: this.evaluationsPageSize,
      evaluations_offset: (this.evaluationsPage() - 1) * this.evaluationsPageSize
    }).pipe(
      takeUntilDestroyed(this.destroyRef),
      finalize(() => {
        if (seq === this.detailSeq) {
          this.loading.set(false);
        }
      })
    ).subscribe({
      next: res => {
        if (seq !== this.detailSeq) return;
        this.detail.set(res);
      },
      error: () => {
        if (seq !== this.detailSeq) return;
        this.detail.set(null);
        this.error.set(true);
      }
    });
  }

  goToMembersPage(page: number): void {
    const next = Math.max(1, Math.min(page, this.membersPageCount()));
    if (next === this.membersPage()) return;
    this.membersPage.set(next);
    this.loadDetail();
  }

  goToEvaluationsPage(page: number): void {
    const next = Math.max(1, Math.min(page, this.evaluationsPageCount()));
    if (next === this.evaluationsPage()) return;
    this.evaluationsPage.set(next);
    this.loadDetail();
  }

  memberName(member: AdminCompanyMemberItem): string {
    return [member.name, member.lastname].filter(Boolean).join(' ').trim() || member.email;
  }

  roleLabel(role: CompanyRole): string {
    return this.roleLabels[role] || role;
  }

  startOperation(op: Exclude<PendingOperation, null>): void {
    if (this.busy()) return;
    this.pendingOperation.set(op);
    this.reason = '';
    this.operationError.set('');
    this.operationSuccess.set('');
  }

  cancelOperation(): void {
    if (this.busy()) return;
    this.pendingOperation.set(null);
    this.reason = '';
    this.operationError.set('');
  }

  get canConfirmOperation(): boolean {
    return !this.busy() && this.reason.trim().length >= 5;
  }

  confirmOperation(): void {
    const op = this.pendingOperation();
    const trimmedReason = this.reason.trim();
    if (!op || this.busy() || trimmedReason.length < 5) {
      return;
    }

    this.busy.set(true);
    this.operationError.set('');
    this.operationSuccess.set('');

    const request$ = op === 'enable_cycle'
      ? this.adminService.enableCompanyCycle(this.data.companyId, trimmedReason)
      : this.adminService.changeCompanyState(this.data.companyId, op === 'reactivate', trimmedReason);

    request$.pipe(
      takeUntilDestroyed(this.destroyRef),
      finalize(() => this.busy.set(false))
    ).subscribe({
      next: res => {
        this.detail.set(res.company);
        this.pendingOperation.set(null);
        this.reason = '';
        this.changed = this.changed || res.changed;
        this.operationSuccess.set(
          op === 'deactivate'
            ? 'Empresa desactivada correctamente.'
            : op === 'reactivate'
              ? 'Empresa reactivada correctamente.'
              : 'Nuevo ciclo ASG habilitado correctamente.'
        );
        if (this.membersPage() > 1 || this.evaluationsPage() > 1) {
          this.loadDetail();
        }
      },
      error: err => {
        const msg = err?.error?.detail;
        this.operationError.set(
          typeof msg === 'string' && msg
            ? msg
            : 'No fue posible ejecutar la operación solicitada.'
        );
      }
    });
  }

  close(): void {
    this.dialogRef.close(this.changed);
  }
}
