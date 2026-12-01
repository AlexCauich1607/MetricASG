import { Component, Inject, ChangeDetectionStrategy, OnDestroy } from '@angular/core';
import { FormBuilder, FormGroup, Validators, ReactiveFormsModule } from '@angular/forms';
import { MAT_DIALOG_DATA, MatDialog, MatDialogRef, MatDialogModule } from '@angular/material/dialog';
import { Subscription } from 'rxjs';
import { CompanySizeService } from '../../../services/company-size.service';
import { CompanySize } from '../../../models/company_size';
import { CatalogDeleteConfirmationComponent } from '../../../shared/catalog-delete-confirmation/catalog-delete-confirmation.component';

@Component({
  selector: 'app-size-form', standalone: true,
  imports: [ReactiveFormsModule, MatDialogModule],
  templateUrl: './size-form.component.html',
  styleUrl: './size-form.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class SizeFormComponent implements OnDestroy {
  readonly form: FormGroup;
  saving = false;
  confirming = false;
  error = '';
  private readonly subscriptions = new Subscription();

  constructor(fb: FormBuilder, private dialogRef: MatDialogRef<SizeFormComponent>,
              private sizeService: CompanySizeService,
              @Inject(MAT_DIALOG_DATA) public data: { size?: CompanySize },
              private dialog: MatDialog) {
    this.form = fb.group({
      name: [data?.size?.name ?? '', [Validators.required, Validators.minLength(3), Validators.maxLength(150)]]
    });
  }

  get editing(): boolean { return this.data?.size?.id != null; }
  get busy(): boolean { return this.saving || this.confirming; }
  get valid(): boolean {
    const name = String(this.form.getRawValue().name ?? '').trim();
    return this.form.valid && name.length >= 3 && name.length <= 150;
  }

  private begin(): void {
    this.saving = true; this.error = ''; this.form.disable(); this.dialogRef.disableClose = true;
  }
  private finish(): void {
    this.saving = false; this.form.enable(); this.dialogRef.disableClose = false;
  }
  save(): void {
    if (this.busy) return;
    this.form.markAllAsTouched();
    if (!this.valid) return;
    const payload: Partial<CompanySize> = { name: this.form.getRawValue().name.trim() };
    this.begin();
    const request = this.editing ? this.sizeService.update(this.data.size!.id, payload) : this.sizeService.create(payload);
    this.subscriptions.add(request.subscribe({
      next: saved => { this.finish(); this.dialogRef.close(saved || payload); },
      error: err => {
        this.finish();
        this.error = err?.status === 409 ? 'Existe un conflicto con el catálogo. Comprueba que el nombre no esté duplicado.' : 'No fue posible guardar el tamaño. Comprueba los datos e inténtalo nuevamente.';
      }
    }));
  }

  delete(): void {
    const item = this.data?.size;
    if (this.busy || !item || item.id == null) return;
    this.confirming = true;
    this.dialogRef.disableClose = true;
    const ref = this.dialog.open(CatalogDeleteConfirmationComponent, {
      width: '480px', maxWidth: 'calc(100vw - 24px)', maxHeight: 'calc(100dvh - 24px)',
      panelClass: 'asg-institutional-dialog', backdropClass: 'asg-institutional-backdrop',
      ariaLabelledBy: 'catalog-delete-title', ariaDescribedBy: 'catalog-delete-description',
      autoFocus: '#catalog-delete-cancel',
      data: { title: 'Eliminar tamaño', name: item.name, warning: 'Las empresas asociadas quedarán sin tamaño asignado. No se eliminarán sus evaluaciones, pero podrían perder acceso a las comparativas empresariales hasta actualizar su clasificación. Esta operación no se puede deshacer.' }
    });
    this.subscriptions.add(ref.afterClosed().subscribe({
      next: confirmed => {
        this.confirming = false; this.dialogRef.disableClose = false;
        if (confirmed !== true) return;
        this.begin();
        this.subscriptions.add(this.sizeService.delete(item.id).subscribe({
          next: () => { this.finish(); this.dialogRef.close(true); },
          error: () => { this.finish(); this.error = 'No fue posible eliminar el tamaño.'; }
        }));
      },
      error: () => { this.confirming = false; this.dialogRef.disableClose = false; this.error = 'No fue posible confirmar la eliminación.'; }
    }));
  }

  close(): void { if (!this.busy) this.dialogRef.close(null); }
  ngOnDestroy(): void { this.subscriptions.unsubscribe(); }
}
