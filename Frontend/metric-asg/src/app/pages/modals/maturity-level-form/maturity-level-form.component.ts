import { Component, Inject, ChangeDetectionStrategy, OnDestroy } from '@angular/core';
import { FormBuilder, FormGroup, Validators, ReactiveFormsModule } from '@angular/forms';
import { MAT_DIALOG_DATA, MatDialogRef, MatDialogModule } from '@angular/material/dialog';
import { Subscription } from 'rxjs';
import { MaturityLevel } from '../../../models/maturity_level';
import { Methodology } from '../../../models/methodology';
import { MaturityLevelService } from '../../../services/maturity-level.service';

export interface MaturityLevelFormData { methodology: Methodology; level?: MaturityLevel; }
@Component({ selector: 'app-maturity-level-form', standalone: true,
  imports: [ReactiveFormsModule, MatDialogModule], templateUrl: './maturity-level-form.component.html',
  styleUrl: './maturity-level-form.component.scss', changeDetection: ChangeDetectionStrategy.Eager })
export class MaturityLevelFormComponent implements OnDestroy {
  readonly form: FormGroup;
  saving = false;
  error = '';
  private request?: Subscription;
  constructor(fb: FormBuilder, private dialogRef: MatDialogRef<MaturityLevelFormComponent>,
              private levelService: MaturityLevelService, @Inject(MAT_DIALOG_DATA) public data: MaturityLevelFormData) {
    const level = data?.level;
    this.form = fb.group({
      name: [level?.name ?? '', [Validators.required, Validators.minLength(3), Validators.maxLength(150)]],
      value: [level?.value ?? null, Validators.required],
      min_score: [level?.min_score ?? null, Validators.required],
      max_score: [level?.max_score ?? null, Validators.required],
      color: [level?.color || '#00245d', [Validators.required, Validators.pattern(/^#[0-9a-fA-F]{6}$/)]]
    });
  }
  get editing(): boolean { return this.data?.level?.id != null; }
  get valid(): boolean {
    const v = this.form.getRawValue();
    return this.form.valid && String(v.name).trim().length >= 3 && Number.isInteger(v.value) &&
      Number.isFinite(v.min_score) && Number.isFinite(v.max_score) && v.min_score < v.max_score;
  }
  fieldError(field: string): string {
    const control = this.form.get(field);

    if (!control || !control.touched || this.saving) {
      return '';
    }

    const value = control.value;

    if (control.hasError('required')) {
      return 'Este campo es obligatorio.';
    }

    switch (field) {
      case 'name':
        if (String(value ?? '').trim().length < 3) {
          return 'Introduce al menos 3 caracteres.';
        }

        if (control.hasError('maxlength')) {
          return 'El nombre no puede superar los 150 caracteres.';
        }

        break;

      case 'value':
        if (!Number.isInteger(value)) {
          return 'El valor debe ser un número entero.';
        }

        break;

      case 'min_score':
      case 'max_score':
        if (!Number.isFinite(value)) {
          return 'Introduce una puntuación válida.';
        }

        break;

      case 'color':
        if (control.hasError('pattern')) {
          return 'Selecciona un color hexadecimal válido.';
        }

        break;
    }

    return '';
  }

  get rangeError(): string {
    if (this.saving) {
      return '';
    }

    const min = this.form.get('min_score');
    const max = this.form.get('max_score');

    if (!min?.touched || !max?.touched) {
      return '';
    }

    if (
      Number.isFinite(min.value) &&
      Number.isFinite(max.value) &&
      min.value >= max.value
    ) {
      return 'La puntuación mínima debe ser menor que la máxima.';
    }

    return '';
  }

  save(): void {
    if (this.saving || this.data?.methodology?.status !== 'DRAFT' || !this.data.methodology.id) return;
    this.form.markAllAsTouched();
    if (!this.valid) { this.error = 'Completa los campos con valores válidos. El mínimo debe ser menor que el máximo.'; return; }
    if (this.editing && this.data.level?.methodology_id !== this.data.methodology.id) return;
    const v = this.form.getRawValue();
    const payload = { ...v, name: v.name.trim() };
    this.saving = true;
    this.error = '';
    this.form.disable();
    this.dialogRef.disableClose = true;
    const request = this.editing ? this.levelService.update(this.data.level!.id!, payload) :
      this.levelService.create({ ...payload, methodology_id: this.data.methodology.id, is_removable: true });
    this.request = request.subscribe({
      next: saved => { this.saving = false; this.dialogRef.disableClose = false; this.dialogRef.close(saved); },
      error: err => { this.saving = false; this.form.enable(); this.dialogRef.disableClose = false;
        this.error = err?.status === 409 ? 'La metodología ya no permite modificaciones o existe un conflicto.' : 'No fue posible guardar el nivel.'; }
    });
  }
  close(): void { if (!this.saving) this.dialogRef.close(null); }
  ngOnDestroy(): void { this.request?.unsubscribe(); }
}
