import {
  Component,
  Inject,
  OnInit,
  OnDestroy,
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

import { Subscription, finalize } from 'rxjs';

import {
  FeedbackAmbitService
} from '../../../services/feedback-ambit.service';

export interface FeedbackFormData {
  id: number;
  nivel: number;
  name: string;
  ambitName?: string;
  ambitLetter?: string;
  ambitColor?: string;
  levelColor?: string;
  readOnly?: boolean;
}

@Component({
  selector: 'app-feedbacks-form',
  standalone: true,
  imports: [
    ReactiveFormsModule,
    MatDialogModule
  ],
  templateUrl: './feedbacks-form.component.html',
  styleUrl: './feedbacks-form.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class FeedbacksFormComponent
  implements OnInit, OnDestroy {

  readonly form: FormGroup;

  saving = false;
  loading = false;
  loaded = false;
  error = '';
  feedback_id = 0;

  private readonly subscriptions = new Subscription();

  constructor(
    fb: FormBuilder,
    private dialogRef: MatDialogRef<FeedbacksFormComponent>,
    private feedbackService: FeedbackAmbitService,
    @Inject(MAT_DIALOG_DATA)
    public data: FeedbackFormData
  ) {
    this.form = fb.group({
      text: ['', Validators.required]
    });
  }

  get readOnly(): boolean {
    return this.data.readOnly === true;
  }

  ngOnInit(): void {
    this.loadFeedback();
  }

  ngOnDestroy(): void {
    this.subscriptions.unsubscribe();
  }

  loadFeedback(): void {

    if (this.loading || this.saving) {
      return;
    }

    this.loading = true;
    this.loaded = false;
    this.feedback_id = 0;
    this.error = '';

    this.subscriptions.add(

      this.feedbackService.getAll({
        filters: {
          ambit_id: this.data.id,
          maturity_level_id: this.data.nivel
        }
      }).pipe(

        finalize(() => {
          this.loading = false;
        })

      ).subscribe({

        next: data => {

          if (data.length !== 1) {
            this.error =
              'No existe una retroalimentación válida para este nivel.';
            return;
          }

          this.feedback_id = data[0].id;

          this.form.patchValue({
            text: data[0].text ?? ''
          });

          if (this.readOnly) {
            this.form.disable();
          }

          this.loaded = true;

        },

        error: () => {
          this.error =
            'No fue posible cargar la retroalimentación.';
        }

      })

    );

  }

  save(): void {

    if (
      this.readOnly ||
      !this.loaded ||
      this.saving ||
      this.loading ||
      this.feedback_id <= 0
    ) {
      return;
    }

    this.form.markAllAsTouched();

    const value = String(
      this.form.getRawValue().text ?? ''
    ).trim();

    if (this.form.invalid || !value) {
      return;
    }

    this.error = '';
    this.saving = true;

    this.form.disable();

    this.dialogRef.disableClose = true;

    this.subscriptions.add(

      this.feedbackService.update(
        this.feedback_id,
        { text: value }
      ).pipe(

        finalize(() => {

          this.saving = false;
          this.dialogRef.disableClose = false;

          if (!this.readOnly) {
            this.form.enable();
          }

        })

      ).subscribe({

        next: result => {
          this.dialogRef.close(result);
        },

        error: () => {
          this.error =
            'No fue posible guardar la retroalimentación.';
        }

      })

    );

  }

  close(): void {
    if (!this.saving) {
      this.dialogRef.close(null);
    }
  }
}
