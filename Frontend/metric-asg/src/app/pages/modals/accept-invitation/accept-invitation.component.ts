import { Component } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { finalize } from 'rxjs';
import { CompanyInvitationService } from '../../../services/company-invitation.service';
import { CompanyContextService } from '../../../services/company-context.service';

@Component({
  selector: 'app-accept-invitation',
  standalone: true,
  imports: [FormsModule, MatDialogModule],
  templateUrl: './accept-invitation.component.html',
  styleUrl: './accept-invitation.component.scss'
})
export class AcceptInvitationComponent {
  token = '';
  busy = false;
  accepted = false;
  error = '';
  private previousCompanyId: number | undefined;

  constructor(private dialogRef: MatDialogRef<AcceptInvitationComponent>,
    private invitations: CompanyInvitationService,
    private context: CompanyContextService) {}

  submit(): void {
    if (this.busy) return;
    if (this.accepted) { this.sync(); return; }
    const token = this.token.trim();
    if (!token) return;
    this.previousCompanyId = this.context.selectedCompanyId() ?? undefined;
    this.busy = true;
    this.dialogRef.disableClose = true;
    this.error = '';
    this.invitations.acceptInvitation({ token }).subscribe({
      next: () => {
        this.accepted = true;
        this.token = '';
        this.busy = false;
        this.sync();
      },
      error: () => {
        this.error = 'No fue posible aceptar la invitación. Verifica el token e inténtalo nuevamente.';
        this.busy = false;
        this.dialogRef.disableClose = false;
      }
    });
  }

  private sync(): void {
    this.busy = true;
    this.dialogRef.disableClose = true;
    this.error = '';
    this.context.refreshMemberships(this.previousCompanyId).pipe(finalize(() => {
      this.busy = false;
      this.dialogRef.disableClose = this.accepted;
    })).subscribe({
      next: memberships => {
        if (this.context.error() || !memberships.length) {
          this.error = 'La invitación fue aceptada, pero no pudimos actualizar tus empresas. Intenta sincronizarlas nuevamente.';
        } else {
          this.dialogRef.close(true);
        }
      },
      error: () => {
        this.error = 'La invitación fue aceptada. Intenta sincronizar tus empresas nuevamente.';
      }
    });
  }

  close(): void {
    if (!this.busy) this.dialogRef.close(this.accepted);
  }
}
