import {
  Component,
  Inject,
  ChangeDetectionStrategy
} from '@angular/core';

import {
  FormBuilder,
  FormGroup,
  Validators,
  ReactiveFormsModule
} from '@angular/forms';

import {
  MAT_DIALOG_DATA,
  MatDialogRef,
  MatDialogModule
} from '@angular/material/dialog';

import {
  AmbitComponent,
  AmbitComponentCreate
} from '../../../models/ambit-component';

export interface AmbitComponentFormData {
  ambitId: number;
  ambitName: string;
  ambitLetter?: string;
  ambitColor?: string;
  indicatorCount?: number;
  component?: AmbitComponent;
  readOnly?: boolean;
}

@Component({
  selector: 'app-ambit-component-form',
  standalone: true,
  imports: [
    ReactiveFormsModule,
    MatDialogModule
  ],
  templateUrl: './ambit-component-form.component.html',
  styleUrl: './ambit-component-form.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class AmbitComponentFormComponent {

  readonly form: FormGroup;

  constructor(
    fb: FormBuilder,
    private dialogRef: MatDialogRef<
      AmbitComponentFormComponent
    >,
    @Inject(MAT_DIALOG_DATA)
    public data: AmbitComponentFormData
  ) {
    this.form = fb.group({
      name: [
        data.component?.name ?? '',
        [
          Validators.required,
          Validators.maxLength(150),
          Validators.pattern(/.*\S.*/)
        ]
      ],
      description: [
        data.component?.description ?? ''
      ],
      display_order: [
        data.component?.display_order ?? 0,
        [
          Validators.required,
          Validators.min(0),
          Validators.max(2147483647),
          Validators.pattern(/^\d+$/)
        ]
      ]
    });
    if (this.readOnly) this.form.disable();
  }

  get editing(): boolean {
    return !!this.data.component;
  }

  get readOnly(): boolean { return this.data.readOnly === true; }

  save(): void {
    if (this.readOnly) return;
    this.form.markAllAsTouched();

    if (this.form.invalid) {
      return;
    }

    const value = this.form.getRawValue();

    const name = String(value.name).trim();
    const order = Number(value.display_order);

    if (
      !name ||
      !Number.isInteger(order) ||
      order < 0 ||
      order > 2147483647
    ) {
      return;
    }

    const payload: AmbitComponentCreate = {
      ambit_id: this.data.ambitId,
      name,
      description:
        String(value.description ?? '').trim() || null,
      display_order: order
    };

    this.dialogRef.close(payload);
  }

  close(): void {
    this.dialogRef.close(null);
  }
}
