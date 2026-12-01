import { Component, Inject, ChangeDetectionStrategy } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { MAT_DIALOG_DATA, MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { Methodology } from '../../../models/methodology';

export type MethodologyPayload = Pick<Methodology, 'name' | 'version'>;

@Component({
  selector: 'app-methodology-form',
  standalone: true,
  imports: [ReactiveFormsModule, MatDialogModule],
  changeDetection: ChangeDetectionStrategy.Eager,
  templateUrl: './methodology-form.component.html',
  styleUrl: './methodology-form.component.scss'
})
export class MethodologyFormComponent {
  readonly form;
  constructor(
    fb: FormBuilder,
    public dialogRef: MatDialogRef<MethodologyFormComponent, MethodologyPayload>,
    @Inject(MAT_DIALOG_DATA) public data: Methodology | null
  ) {
    this.form = fb.nonNullable.group({
      name: [data?.name ?? '', [Validators.required, Validators.maxLength(150), Validators.pattern(/.*\S.*/)]],
      version: [data?.version ?? '', [Validators.required, Validators.maxLength(50), Validators.pattern(/.*\S.*/)]]
    });
  }

  save(): void {
    this.form.markAllAsTouched();
    if (this.form.invalid) return;
    const { name, version } = this.form.getRawValue();
    this.dialogRef.close({ name: name.trim(), version: version.trim() });
  }
}
