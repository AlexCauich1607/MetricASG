import { Component, inject } from '@angular/core';
import { MAT_DIALOG_DATA, MatDialogModule, MatDialogRef } from '@angular/material/dialog';

export interface CatalogDeleteData { title: string; name: string; warning: string; }
@Component({ selector: 'app-catalog-delete-confirmation', standalone: true,
  imports: [MatDialogModule], templateUrl: './catalog-delete-confirmation.component.html',
  styleUrl: './catalog-delete-confirmation.component.scss' })
export class CatalogDeleteConfirmationComponent {
  readonly data = inject<CatalogDeleteData>(MAT_DIALOG_DATA);
  readonly dialog = inject(MatDialogRef<CatalogDeleteConfirmationComponent, boolean>);
}
