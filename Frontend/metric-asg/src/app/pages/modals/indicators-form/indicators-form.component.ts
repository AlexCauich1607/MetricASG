import { CatalogDeleteConfirmationComponent } from '../../../shared/catalog-delete-confirmation/catalog-delete-confirmation.component';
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
  MatDialog,
  MatDialogModule
} from '@angular/material/dialog';

import {
  Observable,
  Subscription,
  forkJoin,
  of,
  switchMap,
  map,
  finalize
} from 'rxjs';

import { Indicator } from '../../../models/indicator';
import { IndicatorAnswer } from '../../../models/indicator_answer';
import { MaturityLevel } from '../../../models/maturity_level';
import { AmbitComponent } from '../../../models/ambit-component';

import { IndicatorService } from '../../../services/indicator.service';
import { IndicatorAnswerService } from '../../../services/indicator-answer.service';
import { MaturityLevelService } from '../../../services/maturity-level.service';
import { AmbitComponentService } from '../../../services/ambit-component.service';
import { AmbitService } from '../../../services/ambit.service';


export interface Respuestas {
  level_name: string;
  id_level: number;
  text: string;
}

export interface IndicatorFormData {
  id: number;
  methodologyId?: number;
  components?: AmbitComponent[];
  indicator?: Indicator;
  ambitName?: string;
  ambitLetter?: string;
  ambitColor?: string;
  readOnly?: boolean;
}

@Component({
  selector: 'app-indicators-form',
  standalone: true,
  imports: [
    ReactiveFormsModule,
    MatDialogModule
  ],
  templateUrl: './indicators-form.component.html',
  styleUrl: './indicators-form.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class IndicatorsFormComponent
  implements OnInit, OnDestroy {

  readonly form: FormGroup;

  components: AmbitComponent[] = [];
  niveles: MaturityLevel[] = [];
  preguntas: Respuestas[] = [];

  loading = false;
  saving = false;
  loaded = false;

  error = '';
  step: 1 | 2 = 1;

  get completedAnswers(): number {
    return this.preguntas.filter(answer => !!answer.text.trim()).length;
  }

  get componentName(): string {
    return this.components.find(item => item.id === this.form.get('component_id')?.value)?.name ?? 'Sin componente';
  }

  levelValue(id: number): number | undefined {
    return this.niveles.find(level => level.id === id)?.value;
  }

  levelColor(id: number): string | undefined {
    return this.niveles.find(level => level.id === id)?.color;
  }

  goToStep(step: 1 | 2): void {
    if (this.readOnly || this.saving || !this.loaded || this.loading) return;
    if (step === 2) {
      this.form.markAllAsTouched();
      if (this.form.invalid) return;
    }
    this.step = step;
  }

  submitStep(): void {
    if (this.readOnly) return;
    if (this.editing) this.save();
    else if (this.step === 1) this.goToStep(2);
    else this.save();
  }

  private persistedIndicatorId: number | null = null;

  private readonly subscriptions = new Subscription();

  constructor(
    private fb: FormBuilder,
    private dialogRef: MatDialogRef<IndicatorsFormComponent>,
    private indicatorService: IndicatorService,
    private levelService: MaturityLevelService,
    private indicatorAService: IndicatorAnswerService,
    private componentService: AmbitComponentService,
    private ambitService: AmbitService,
    @Inject(MAT_DIALOG_DATA)
    public data: IndicatorFormData,
    private confirmationDialog: MatDialog
  ) {

    this.persistedIndicatorId = data.indicator?.id ?? null;

    this.form = this.fb.group({

      title: [
        data.indicator?.title ?? '',
        Validators.maxLength(255)
      ],

      component_id: [
        data.indicator?.component_id ?? null
      ],

      question: [
        data.indicator?.question ?? '',
        [
          Validators.required,
          Validators.pattern(/[\s\S]*\S[\s\S]*/)
        ]
      ]

    });

  }

  get readOnly(): boolean { return this.data.readOnly === true; }

  get editing(): boolean {
    return this.persistedIndicatorId !== null;
  }

  get canSave(): boolean {
    return (
      !this.readOnly &&
      this.loaded &&
      !this.loading &&
      !this.saving
    );
  }

  ngOnInit(): void {
    if (this.readOnly) this.form.disable();
    this.loadCatalog();
  }

  ngOnDestroy(): void {
    this.subscriptions.unsubscribe();
  }

  private getMethodologyId(): Observable<number> {

    if (
      typeof this.data.methodologyId === 'number' &&
      this.data.methodologyId > 0
    ) {
      return of(this.data.methodologyId);
    }

    return this.ambitService.getById(this.data.id).pipe(
      map(ambit => {

        if (!ambit.methodology_id) {
          throw new Error(
            'No methodology associated with the ambit'
          );
        }

        return ambit.methodology_id;

      })
    );

  }

  loadCatalog(): void {

    if (this.loading || this.saving) {
      return;
    }

    this.loading = true;
    this.loaded = false;
    this.error = '';

    const componentRequest =
      this.data.components !== undefined
        ? of(this.data.components)
        : this.componentService.getAll({
            filters: {
              ambit_id: this.data.id
            }
          });

    const indicatorId = this.persistedIndicatorId;

    const answerRequest: Observable<IndicatorAnswer[]> =
      indicatorId !== null
        ? this.indicatorAService.getAll({
            filters: {
              indicator_id: indicatorId
            }
          })
        : of([]);

    const subscription = this.getMethodologyId().pipe(

      switchMap(methodologyId =>
        forkJoin({

          components: componentRequest,

          levels: this.levelService.getAll({
            filters: {
              methodology_id: methodologyId
            },
            orderBy: 'value',
            orderDir: 'asc'
          }),

          answers: answerRequest

        })
      ),

      finalize(() => {
        this.loading = false;
      })

    ).subscribe({

      next: result => {

        this.components = result.components
          .filter(item => item.ambit_id === this.data.id)
          .sort((a, b) =>
            a.display_order - b.display_order ||
            a.id - b.id
          );

        this.niveles = result.levels;

        const selectedComponent =
          this.form.get('component_id')?.value;

        if (
          selectedComponent !== null &&
          !this.components.some(
            item => item.id === selectedComponent
          )
        ) {
          this.error =
            'El componente asociado no pertenece al catálogo disponible.';

          return;
        }

        if (
          this.niveles.length === 0 ||
          this.niveles.some(
            level => typeof level.id !== 'number'
          )
        ) {
          this.error =
            'No hay niveles de madurez válidos para esta metodología.';

          return;
        }

        if (
          indicatorId !== null &&
          !this.niveles.every(level =>
            result.answers.filter(
              answer => answer.maturity_level_id === level.id
            ).length === 1
          )
        ) {
          this.error =
            'El indicador no tiene las respuestas metodológicas esperadas.';

          return;
        }

        this.preguntas = this.niveles.map(level => ({

          level_name: level.name,

          id_level: level.id!,

          text: result.answers.find(
            answer =>
              answer.maturity_level_id === level.id
          )?.text ?? ''

        }));

        this.loaded = true;

      },

      error: () => {

        this.error =
          'No fue posible cargar el catálogo del indicador.';

      }

    });

    this.subscriptions.add(subscription);

  }

  getValue(name: string) {
    return this.form.get(name);
  }

  setAnswer(index: number, event: Event): void {

    if (!this.readOnly && !this.saving && this.preguntas[index]) {

      this.preguntas[index].text =
        (event.target as HTMLTextAreaElement).value;

    }

  }

  save(): void {

    if (!this.canSave) {
      return;
    }

    this.error = '';

    this.form.markAllAsTouched();

    if (this.form.invalid) {
      return;
    }

    if (
      this.preguntas.length === 0 ||
      this.preguntas.some(
        answer => !answer.text.trim()
      )
    ) {

      this.error =
        'Completa las respuestas de todos los niveles de madurez.';

      return;

    }

    const value = this.form.getRawValue();

    const componentId: number | null =
      value.component_id ?? null;

    if (
      componentId !== null &&
      !this.components.some(
        item => item.id === componentId
      )
    ) {

      this.error = 'Selecciona un componente válido.';

      return;

    }

    const payload: Partial<Indicator> = {

      title:
        String(value.title ?? '').trim() || null,

      component_id: componentId,

      question:
        String(value.question ?? '').trim()

    };

    const previousId = this.persistedIndicatorId;

    const request =
      previousId !== null
        ? this.indicatorService.update(
            previousId,
            payload
          )
        : this.indicatorService.create({
            ...payload,
            ambit_id: this.data.id
          });

    this.saving = true;
    this.form.disable();

    this.dialogRef.disableClose = true;

    const subscription = request.pipe(

      switchMap(indicator => {

        // Remember the identifier even if saving answers fails.
        // A retry will update the same indicator.

        this.persistedIndicatorId = indicator.id;

        return this.saveAnswers(indicator.id).pipe(
          map(() => indicator)
        );

      }),

      finalize(() => {

        this.saving = false;
        this.form.enable();
        this.dialogRef.disableClose = false;

      })

    ).subscribe({

      next: indicator => {

        this.dialogRef.close(indicator);

      },

      error: error => {

        if (error?.status === 409) {

          this.error =
            'El catálogo presenta un conflicto o ya no permite modificaciones.';

        } else if (this.persistedIndicatorId !== null) {

          this.error =
            'No se completaron todos los cambios. Algunos datos pueden haberse guardado. Puedes reintentar sin duplicar el indicador.';

        } else {

          this.error =
            'No fue posible guardar el indicador.';

        }

      }

    });

    this.subscriptions.add(subscription);

  }

  private saveAnswers(
    indicatorId: number
  ): Observable<unknown> {

    return this.indicatorAService.getAll({

      filters: {
        indicator_id: indicatorId
      }

    }).pipe(

      switchMap(answers => {

        const expectedLevels = new Set(
          this.preguntas.map(
            answer => answer.id_level
          )
        );

        if (
          answers.length !== expectedLevels.size ||
          answers.some(
            answer =>
              !expectedLevels.has(
                answer.maturity_level_id
              )
          ) ||
          new Set(
            answers.map(
              answer => answer.maturity_level_id
            )
          ).size !== expectedLevels.size
        ) {

          throw new Error(
            'Unexpected indicator answer structure'
          );

        }

        const desired = new Map(
          this.preguntas.map(answer => [
            answer.id_level,
            answer.text.trim()
          ])
        );

        const updates = answers

          .filter(answer =>
            answer.text !== desired.get(
              answer.maturity_level_id
            )
          )

          .map(answer =>

            this.indicatorAService.update(
              answer.id,
              {
                text: desired.get(
                  answer.maturity_level_id
                )!
              }
            )

          );

        return updates.length > 0
          ? forkJoin(updates)
          : of([]);

      })

    );

  }

  delete(): void {
    if (this.readOnly) return;

    const indicatorId = this.persistedIndicatorId;

    if (
      indicatorId === null ||
      this.saving ||
      this.loading
    ) {
      return;
    }

    this.saving = true;
    this.dialogRef.disableClose = true;
    const confirmation = this.confirmationDialog.open(CatalogDeleteConfirmationComponent, { panelClass: 'asg-institutional-dialog', backdropClass: 'asg-institutional-backdrop', width: '480px', maxWidth: 'calc(100vw - 24px)', maxHeight: 'calc(100dvh - 24px)', ariaLabelledBy: 'catalog-delete-title', ariaDescribedBy: 'catalog-delete-description', autoFocus: '#catalog-delete-cancel',
      data: { title: 'Eliminar indicador', name: this.form.get('title')?.value || this.form.get('question')?.value || 'Indicador', warning: 'Se eliminará el indicador y sus respuestas asociadas según las restricciones existentes.' } });
    this.subscriptions.add(confirmation.afterClosed().subscribe({
      next: confirmed => {
        this.saving = false;
        this.dialogRef.disableClose = false;
        if (confirmed !== true || this.persistedIndicatorId !== indicatorId) return;
        this.error = '';
        this.saving = true;
        this.dialogRef.disableClose = true;

        const subscription =
          this.indicatorService.delete(indicatorId).pipe(

            finalize(() => {

              this.saving = false;
              this.dialogRef.disableClose = false;

            })

          ).subscribe({

            next: () => {

              this.dialogRef.close({
                deleted: true,
                id: indicatorId
              });

            },

            error: () => {

              this.error =
                'No fue posible eliminar el indicador.';

            }

          });

        this.subscriptions.add(subscription);
      },
      error: () => { this.saving = false; this.dialogRef.disableClose = false; this.error = 'No fue posible confirmar la eliminación.'; }
    }));
  }

  close(): void {

    if (!this.saving) {
      this.dialogRef.close(null);
    }

  }

}
