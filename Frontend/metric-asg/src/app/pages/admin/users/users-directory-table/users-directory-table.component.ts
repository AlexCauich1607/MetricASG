import { ChangeDetectionStrategy, Component, input, output } from '@angular/core';
import { CommonModule } from '@angular/common';
import { UserAvatarComponent } from '../../../../shared/user-avatar/user-avatar.component';
import { AdminDirectoryUser } from '../../../../models/admin';

@Component({
  selector: 'app-users-directory-table',
  standalone: true,
  imports: [CommonModule, UserAvatarComponent],
  templateUrl: './users-directory-table.component.html',
  styleUrl: './users-directory-table.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush
})
export class UsersDirectoryTableComponent {
  readonly rows = input.required<AdminDirectoryUser[]>();
  readonly changingId = input<number | null>(null);
  readonly detailRequested = output<AdminDirectoryUser>();
  readonly stateRequested = output<AdminDirectoryUser>();

  fullName(user: AdminDirectoryUser): string {
    return [user.name, user.lastname].filter(Boolean).join(' ').trim() || user.email;
  }
}
