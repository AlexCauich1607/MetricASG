import { Component, inject } from '@angular/core';
import { MAT_DIALOG_DATA, MatDialogModule, MatDialogRef } from '@angular/material/dialog';

@Component({
  selector: 'app-user-state-confirmation',
  standalone: true,
  imports: [MatDialogModule],
  templateUrl: './user-state-confirmation.component.html',
  styleUrl: './user-state-confirmation.component.scss',
})
export class UserStateConfirmationComponent {
  readonly data = inject<{ name: string; active: boolean }>(MAT_DIALOG_DATA);
  readonly dialog = inject(MatDialogRef<UserStateConfirmationComponent, boolean>);
}
