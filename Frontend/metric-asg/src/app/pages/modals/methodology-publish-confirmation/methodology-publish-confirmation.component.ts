import { Component, inject } from '@angular/core';
import { MAT_DIALOG_DATA, MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { Methodology } from '../../../models/methodology';

@Component({
  selector: 'app-methodology-publish-confirmation',
  standalone: true,
  imports: [MatDialogModule],
  templateUrl: './methodology-publish-confirmation.component.html',
  styleUrl: './methodology-publish-confirmation.component.scss'
})
export class MethodologyPublishConfirmationComponent {
  readonly data = inject<Methodology>(MAT_DIALOG_DATA);
  readonly dialogRef = inject(MatDialogRef<MethodologyPublishConfirmationComponent, boolean>);
}
