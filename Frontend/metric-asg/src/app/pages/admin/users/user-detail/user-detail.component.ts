import { Component, inject } from '@angular/core';
import { CommonModule } from '@angular/common';
import { MAT_DIALOG_DATA, MatDialogModule } from '@angular/material/dialog';
import { UserAvatarComponent } from '../../../../shared/user-avatar/user-avatar.component';
import { AdminDirectoryUser } from '../../../../models/admin';
import { CompanyRole } from '../../../../models/company_membership';

@Component({
  selector: 'app-user-detail', standalone: true,
  imports: [CommonModule, MatDialogModule, UserAvatarComponent],
  styleUrl: './user-detail.component.scss',
  templateUrl: './user-detail.component.html'
})
export class UserDetailComponent {
  readonly data = inject<{ user: AdminDirectoryUser; name: string; roleLabels: Record<CompanyRole,string> }>(MAT_DIALOG_DATA);
  readonly user = this.data.user;
}
