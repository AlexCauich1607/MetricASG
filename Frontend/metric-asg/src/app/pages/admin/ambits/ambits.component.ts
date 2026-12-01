import {
  Component,
  ChangeDetectionStrategy,
  OnInit,
  OnDestroy
} from '@angular/core';

import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { MatDialog } from '@angular/material/dialog';
import { MatMenuModule } from '@angular/material/menu';
import { MethodologyFormComponent, MethodologyPayload } from '../../modals/methodology-form/methodology-form.component';

import {
  forkJoin,
  Subscription,
  Observable,
  finalize
} from 'rxjs';

import { SharedModule } from '../../../shared/shared.module';

import { Ambit } from '../../../models/ambit';
import { Indicator } from '../../../models/indicator';
import { MaturityLevel } from '../../../models/maturity_level';
import { Methodology } from '../../../models/methodology';

import {
  AmbitComponent,
  AmbitComponentCreate
} from '../../../models/ambit-component';

import { AmbitService } from '../../../services/ambit.service';
import { IndicatorService } from '../../../services/indicator.service';
import { MaturityLevelService } from '../../../services/maturity-level.service';
import { MethodologyService } from '../../../services/methodology.service';
import { AmbitComponentService } from '../../../services/ambit-component.service';

import { AmbitFormComponent } from '../../modals/ambit-form/ambit-form.component';
import { IndicatorsFormComponent } from '../../modals/indicators-form/indicators-form.component';
import { FeedbacksFormComponent } from '../../modals/feedbacks-form/feedbacks-form.component';

import {
  AmbitComponentFormComponent
} from '../../modals/ambit-component-form/ambit-component-form.component';


@Component({
  selector: 'app-ambits',
  standalone: true,
  imports: [
    CommonModule,
    FormsModule,
    SharedModule,
    MatMenuModule
  ],
  templateUrl: './ambits.component.html',
  styleUrl: './ambits.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class AmbitsComponent implements OnInit, OnDestroy {

  methodologies: Methodology[] = [];
  methodology: Methodology | null = null;

  ambitos: Ambit[] = [];
  ambito: Ambit | null = null;

  components: AmbitComponent[] = [];
  indicadores: Indicator[] = [];
  niveles: MaturityLevel[] = [];

  loading = false;
  loadingDetails = false;
  saving = false;
  dialogOpen = false;

  error = '';
  success = '';

  section: 'components' | 'indicators' | 'feedback' = 'indicators';
  filtersOpen = false;
  indicatorSearch = '';
  componentSearch = '';

  componentFilter: number | 'all' | 'unassigned' = 'all';

  private methodologyRequest?: Subscription;
  private ambitRequest?: Subscription;
  private detailRequest?: Subscription;

  private readonly subscriptions = new Subscription();

  constructor(
    private ambitService: AmbitService,
    private levelService: MaturityLevelService,
    private indicatorService: IndicatorService,
    private dialog: MatDialog,
    private methodologyService: MethodologyService,
    private componentService: AmbitComponentService
  ) {}

  ngOnInit(): void {
    this.loadMethodologies();
  }

  ngOnDestroy(): void {
    this.methodologyRequest?.unsubscribe();
    this.ambitRequest?.unsubscribe();
    this.detailRequest?.unsubscribe();
    this.subscriptions.unsubscribe();
  }

  get editable(): boolean {
    return this.methodology?.status === 'DRAFT';
  }

  get busy(): boolean {
    return this.saving || this.dialogOpen;
  }

  get statusLabel(): string {
    switch (this.methodology?.status) {
      case 'DRAFT':
        return 'Borrador';

      case 'PUBLISHED':
        return 'Publicada';

      case 'ARCHIVED':
        return 'Archivada';

      default:
        return 'Sin seleccionar';
    }
  }

  get filteredComponents(): AmbitComponent[] {
    const search = this.normalize(this.componentSearch);

    return this.components.filter(component =>
      this.normalize(
        component.name + ' ' + (component.description ?? '')
      ).includes(search)
    );
  }

  get filteredIndicators(): Indicator[] {
    const search = this.normalize(this.indicatorSearch);

    return this.indicadores.filter(indicator => {

      const matchesSearch = this.normalize(
        (indicator.title ?? '') + ' ' +
        (indicator.question ?? '')
      ).includes(search);

      const matchesComponent =
        this.componentFilter === 'all' ||
        (
          this.componentFilter === 'unassigned' &&
          indicator.component_id == null
        ) ||
        indicator.component_id === this.componentFilter;

      return matchesSearch && matchesComponent;
    });
  }

  get allIndicatorsUnassigned(): boolean {
    return this.indicadores.length > 0 &&
      this.indicadores.every(indicator => indicator.component_id == null);
  }

  clearIndicatorFilters(): void {
    this.indicatorSearch = '';
    this.componentFilter = 'all';
    this.filtersOpen = false;
  }

  private normalize(value: string): string {
    return value
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .toLowerCase()
      .trim();
  }

  componentName(id?: number | null): string {
    return this.components.find(
      component => component.id === id
    )?.name ?? 'Sin componente';
  }

  componentCount(id: number): number {
    return this.indicadores.filter(
      indicator => indicator.component_id === id
    ).length;
  }

  loadMethodologies(): void {
    this.methodologyRequest?.unsubscribe();

    this.loading = true;
    this.error = '';

    this.methodologyRequest =
      this.methodologyService.getAll().subscribe({

        next: methodologies => {
          this.methodologies = methodologies;

          const selected =
            methodologies.find(
              item => item.id === this.methodology?.id
            ) ??
            methodologies.find(item => item.is_active) ??
            methodologies.find(item => item.status === 'DRAFT') ??
            methodologies[0];

          if (selected) {
            this.selectedMethodology(selected.id);
          } else {
            this.methodology = null;
            this.ambitos = [];
            this.clearDetails();
            this.loading = false;
          }
        },

        error: error => {
          this.loading = false;
          this.error = this.errorMessage(
            error,
            'No fue posible cargar las metodologias.'
          );
        }
      });
  }

  selectedMethodology(id: number): void {
    if (this.busy) {
      return;
    }

    this.ambitRequest?.unsubscribe();
    this.detailRequest?.unsubscribe();

    this.methodology = this.methodologies.find(
      item => item.id === id
    ) ?? null;

    this.ambitos = [];
    this.niveles = [];

    this.error = '';
    this.success = '';

    this.clearDetails();
    this.loadAmbits();
  }

  loadAmbits(): void {
    this.ambitRequest?.unsubscribe();
    this.detailRequest?.unsubscribe();

    if (!this.methodology) {
      this.loading = false;
      this.clearDetails();
      return;
    }

    const methodologyId = this.methodology.id;
    const previousAmbit = this.ambito?.id;

    this.loading = true;

    this.ambitRequest = forkJoin({

      ambits: this.ambitService.getAll({
        filters: {
          methodology_id: methodologyId
        },
        orderBy: 'id',
        orderDir: 'asc'
      }),

      levels: this.levelService.getAll({
        filters: {
          methodology_id: methodologyId
        },
        orderBy: 'value',
        orderDir: 'asc'
      })

    }).subscribe({

      next: result => {
        if (this.methodology?.id !== methodologyId) {
          return;
        }

        this.ambitos = result.ambits;
        this.niveles = result.levels;

        this.loading = false;

        const selected =
          result.ambits.find(
            item => item.id === previousAmbit
          ) ??
          result.ambits[0];

        if (selected) {
          this.selectedAmbit(selected.id);
        } else {
          this.clearDetails();
        }
      },

      error: error => {
        this.loading = false;
        this.clearDetails();

        this.error = this.errorMessage(
          error,
          'No fue posible cargar el catalogo metodologico.'
        );
      }
    });
  }

  selectedAmbit(id: number): void {
    if (this.busy) {
      return;
    }

    this.detailRequest?.unsubscribe();

    this.ambito = this.ambitos.find(
      item => item.id === id
    ) ?? null;

    this.filtersOpen = false;
    this.componentFilter = 'all';
    this.indicatorSearch = '';
    this.componentSearch = '';

    this.loadDetails();
  }

  private clearDetails(): void {
    this.ambito = null;
    this.components = [];
    this.indicadores = [];
    this.componentFilter = 'all';
    this.loadingDetails = false;
  }

  loadDetails(): void {
    this.detailRequest?.unsubscribe();

    this.components = [];
    this.indicadores = [];

    if (!this.ambito) {
      this.loadingDetails = false;
      return;
    }

    const ambitId = this.ambito.id;

    this.loadingDetails = true;

    this.detailRequest = forkJoin({

      components: this.componentService.getAll({
        filters: {
          ambit_id: ambitId
        }
      }),

      indicators: this.indicatorService.getAll({
        filters: {
          ambit_id: ambitId
        },
        orderBy: 'id',
        orderDir: 'asc'
      })

    }).subscribe({

      next: result => {
        if (this.ambito?.id !== ambitId) {
          return;
        }

        this.components = [...result.components].sort(
          (a, b) =>
            a.display_order - b.display_order ||
            a.id - b.id
        );

        this.indicadores = result.indicators;

        if (
          typeof this.componentFilter === 'number' &&
          !this.components.some(
            component =>
              component.id === this.componentFilter
          )
        ) {
          this.componentFilter = 'all';
        }

        this.loadingDetails = false;
      },

      error: error => {
        this.loadingDetails = false;

        this.error = this.errorMessage(
          error,
          'No fue posible cargar los componentes e indicadores.'
        );
      }
    });
  }

  private errorMessage(
    error: any,
    fallback: string
  ): string {

    const detail = error?.error?.detail;

    const messages: Record<string, string> = {
      'Methodology version already exists': 'Ya existe una metodología con esa versión.',
      'Only draft methodologies can be edited': 'Solo se pueden editar metodologías en borrador.',
      'Component name already exists in this ambit':
        'Ya existe un componente con ese nombre en el ambito.',

      'Component association conflicts with existing indicators':
        'El componente tiene indicadores asociados.',

      'Only catalogs from draft methodologies can be modified':
        'La metodologia ya no permite modificaciones.'
    };

    if (typeof detail === 'string' && messages[detail]) {
      return messages[detail];
    }

    if (error?.status === 409) {
      return 'La operacion presenta un conflicto con el catalogo.';
    }

    return fallback;
  }

  private mutate<T>(
    request: Observable<T>,
    message: string,
    refresh: (result: T) => void
  ): void {

    this.saving = true;
    this.error = '';
    this.success = '';

    const subscription = request.pipe(
      finalize(() => {
        this.saving = false;
      })
    ).subscribe({

      next: result => {
        this.saving = false;
        refresh(result);
        this.success = message;
      },

      error: error => {
        this.error = this.errorMessage(
          error,
          'No fue posible completar la operacion.'
        );
      }
    });

    this.subscriptions.add(subscription);
  }

  openMethodologyModal(editing = false): void {
    if (this.busy || this.loading || (editing && !this.editable)) {
      return;
    }
    const current = editing ? this.methodology : null;
    this.dialogOpen = true;
    const ref = this.dialog.open(MethodologyFormComponent, {
      width: '520px',
      maxWidth: 'calc(100vw - 32px)',
      data: current
    });
    this.subscriptions.add(ref.afterClosed().subscribe((payload?: MethodologyPayload) => {
      this.dialogOpen = false;
      if (!payload || (current && !this.editable)) return;
      const request = current
        ? this.methodologyService.update(current.id, payload)
        : this.methodologyService.create(payload);
      this.mutate(request, current ? 'Metodología actualizada.' : 'Metodología creada como borrador.', result => {
        this.methodologies = [...this.methodologies.filter(item => item.id !== result.id), result]
          .sort((a, b) => a.id - b.id);
        this.selectedMethodology(result.id);
      });
    }));
  }

  openComponentModal(component?: AmbitComponent): void {
    if (
      !this.editable ||
      !this.ambito ||
      this.busy ||
      this.loadingDetails
    ) {
      return;
    }

    const ambit = this.ambito;

    this.dialogOpen = true;

    const ref = this.dialog.open(
      AmbitComponentFormComponent,
      {
        width: '520px',
        maxWidth: 'calc(100vw - 32px)',
        data: {
          ambitId: ambit.id,
          ambitName: ambit.name,
          component
        }
      }
    );

    this.subscriptions.add(
      ref.afterClosed().subscribe(
        (payload?: AmbitComponentCreate) => {

          this.dialogOpen = false;

          if (!payload || !this.editable) {
            return;
          }

          if (component) {
            const {
              ambit_id,
              ...changes
            } = payload;

            this.mutate(
              this.componentService.update(
                component.id,
                changes
              ),
              'Componente actualizado correctamente.',
              () => this.loadDetails()
            );

          } else {
            this.mutate(
              this.componentService.create(payload),
              'Componente creado correctamente.',
              () => this.loadDetails()
            );
          }
        }
      )
    );
  }

  deleteComponent(component: AmbitComponent): void {
    if (
      !this.editable ||
      this.busy ||
      this.loadingDetails
    ) {
      return;
    }

    if (this.componentCount(component.id) > 0) {
      this.error =
        'Desasocia los indicadores antes de eliminar el componente.';

      return;
    }

    if (!confirm(
      `Deseas eliminar el componente "${component.name}"?`
    )) {
      return;
    }

    this.mutate(
      this.componentService.delete(component.id),
      'Componente eliminado correctamente.',
      () => this.loadDetails()
    );
  }

  openCreateModal(): void {
    if (
      !this.editable ||
      !this.methodology ||
      this.busy
    ) {
      return;
    }

    const methodologyId = this.methodology.id;

    this.dialogOpen = true;

    const ref = this.dialog.open(
      AmbitFormComponent,
      {
        width: '400px',
        maxWidth: 'calc(100vw - 32px)'
      }
    );

    this.subscriptions.add(
      ref.afterClosed().subscribe((result?: Ambit) => {
        this.dialogOpen = false;

        if (!result || !this.editable) {
          return;
        }

        this.mutate(
          this.ambitService.create({
            ...result,
            methodology_id: methodologyId
          }),
          'Ambito creado correctamente.',
          () => this.loadAmbits()
        );
      })
    );
  }

  openUpdateAmbitModal(id: number): void {
    const ambit = this.ambitos.find(
      item => item.id === id
    );

    if (!ambit || !this.editable || this.busy) {
      return;
    }

    this.dialogOpen = true;

    const ref = this.dialog.open(
      AmbitFormComponent,
      {
        data: ambit,
        width: '400px',
        maxWidth: 'calc(100vw - 32px)'
      }
    );

    this.subscriptions.add(
      ref.afterClosed().subscribe((result?: Ambit) => {
        this.dialogOpen = false;

        if (!result || !this.editable) {
          return;
        }

        this.mutate(
          this.ambitService.update(id, {
            name: result.name,
            letter: result.letter,
            color: result.color,
            description: ambit.description,
            is_removable: ambit.is_removable
          }),
          'Ambito actualizado correctamente.',
          () => this.loadAmbits()
        );
      })
    );
  }

  deleteAmbit(id: number): void {
    const ambit = this.ambitos.find(
      item => item.id === id
    );

    if (
      !ambit?.is_removable ||
      !this.editable ||
      this.busy
    ) {
      return;
    }

    if (!confirm(
      `Deseas eliminar el ambito "${ambit.name}" y su catalogo?`
    )) {
      return;
    }

    this.mutate(
      this.ambitService.delete(id),
      'Ambito eliminado correctamente.',
      () => this.loadAmbits()
    );
  }

  openIndicatorCreateModal(): void {
    this.openIndicatorModal();
  }

  openIndicatorEditModal(id: number): void {
    const indicator = this.indicadores.find(
      item => item.id === id
    );

    if (indicator) {
      this.openIndicatorModal(indicator);
    }
  }

  private openIndicatorModal(indicator?: Indicator): void {
    if (
      !this.editable ||
      !this.ambito ||
      this.busy ||
      this.loadingDetails
    ) {
      return;
    }

    this.dialogOpen = true;

    const ref = this.dialog.open(
      IndicatorsFormComponent,
      {
        width: '600px',
        maxWidth: 'calc(100vw - 32px)',
        data: {
          id: this.ambito.id,
          methodologyId: this.methodology?.id,
          components: [...this.components],
          indicator
        }
      }
    );

    this.subscriptions.add(
      ref.afterClosed().subscribe(() => {
        this.dialogOpen = false;
        this.loadDetails();
      })
    );
  }

  openFeedbackEditModal(
    id: number,
    name: string
  ): void {

    if (
      !this.ambito ||
      this.busy
    ) {
      return;
    }

    this.dialogOpen = true;

    const ref = this.dialog.open(
      FeedbacksFormComponent,
      {
        width: '500px',
        maxWidth: 'calc(100vw - 32px)',
        data: {
          id: this.ambito.id,
          nivel: id,
          name,
          readOnly: !this.editable
        }
      }
    );

    this.subscriptions.add(
      ref.afterClosed().subscribe(() => {
        this.dialogOpen = false;
      })
    );
  }
}
