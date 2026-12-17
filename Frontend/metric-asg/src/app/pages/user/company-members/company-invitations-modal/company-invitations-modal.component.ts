import { A11yModule } from '@angular/cdk/a11y';
import { DatePipe } from '@angular/common';
import { ChangeDetectionStrategy, Component, EventEmitter, Input, OnDestroy, Output } from '@angular/core';
import { CompanyInvitation, CompanyInvitationStatus } from '../../../../models/company_invitation';
import { CompanyRole } from '../../../../models/company_membership';

@Component({
  selector: 'app-company-invitations-modal',
  standalone: true,
  imports: [A11yModule, DatePipe],
  templateUrl: './company-invitations-modal.component.html',
  styleUrl: './company-invitations-modal.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class CompanyInvitationsModalComponent implements OnDestroy {
  @Input() invitations: CompanyInvitation[] = [];
  @Input() total = 0;
  @Input() page = 1;
  @Input() pageCount = 1;
  @Input() statusFilter: 'all' | CompanyInvitationStatus = 'all';
  @Input() search = '';
  @Input() loading = false;
  @Input() error: string | null = null;
  @Input() resendingId: number | null = null;
  @Input() revokingId: number | null = null;
  @Input() revokeTargetId: number | null = null;
  @Input() revokeReason = '';

  @Output() readonly searchChanged = new EventEmitter<string>();
  @Output() readonly closed = new EventEmitter<void>();
  @Output() readonly statusFilterChanged = new EventEmitter<string>();
  @Output() readonly pageChanged = new EventEmitter<number>();
  @Output() readonly resendRequested = new EventEmitter<number>();
  @Output() readonly revokeStarted = new EventEmitter<number>();
  @Output() readonly revokeCancelled = new EventEmitter<void>();
  @Output() readonly revokeReasonChanged = new EventEmitter<string>();
  @Output() readonly revokeConfirmed = new EventEmitter<number>();

  private searchTimer: ReturnType<typeof setTimeout> | undefined;

  queueSearch(value: string): void {
    clearTimeout(this.searchTimer);
    this.searchTimer = setTimeout(() => this.commitSearch(value), 300);
  }

  commitSearch(value: string): void {
    clearTimeout(this.searchTimer);
    this.searchTimer = undefined;
    if (this.resendingId !== null || this.revokingId !== null) return;
    if (value.trim() !== this.search) this.searchChanged.emit(value);
  }

  ngOnDestroy(): void {
    clearTimeout(this.searchTimer);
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
}
