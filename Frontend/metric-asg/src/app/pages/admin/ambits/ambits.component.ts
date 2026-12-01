import { MethodologyPublishConfirmationComponent } from '../../modals/methodology-publish-confirmation/methodology-publish-confirmation.component';
import { CatalogDeleteConfirmationComponent } from '../../../shared/catalog-delete-confirmation/catalog-delete-confirmation.component';
import {
  Component,
  ChangeDetectionStrategy,
  OnInit,
  OnDestroy
} from '@angular/core';

import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { MatDialog } from '@angular/material/dialog';
import { CdkMenuModule } from '@angular/cdk/menu';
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
    CdkMenuModule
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
  publishing = false;
  dialogOpen = false;

  error = '';
  success = '';

  section: 'components' | 'indicators' | 'feedback' = 'indicators';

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
      'Only draft methodologies can be published': 'Solo se pueden publicar metodologías en borrador. Actualiza el catálogo.',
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

  openPublishMethodology(): void {
    const current = this.methodology;
    if (!current || current.status !== 'DRAFT' || this.busy || this.loading || this.loadingDetails) return;

    this.dialogOpen = true;
    const ref = this.dialog.open(MethodologyPublishConfirmationComponent, {
      width: '520px',
      maxWidth: 'calc(100vw - 24px)',
      maxHeight: 'calc(100dvh - 24px)',
      panelClass: 'asg-institutional-dialog',
      backdropClass: 'asg-institutional-backdrop',
      ariaLabelledBy: 'method-publish-title',
      ariaDescribedBy: 'method-publish-description',
      autoFocus: '#method-publish-cancel',
      data: current
    });
    this.subscriptions.add(ref.afterClosed().subscribe({
      next: confirmed => {
        this.dialogOpen = false;
        if (confirmed !== true || this.busy || this.loading ||
            this.methodology?.id !== current.id || !this.editable) return;
        this.publishing = true;
        this.mutate(this.methodologyService.publish(current.id).pipe(
          finalize(() => { this.publishing = false; })
        ),
          'Metodología publicada correctamente.', result => {
            this.methodologies = this.methodologies.map(item => item.id === result.id ? result : item);
            this.selectedMethodology(result.id);
          });
      },
      error: () => {
        this.dialogOpen = false;
        this.error = 'No fue posible confirmar la publicación.';
      }
    }));
  }

  openMethodologyModal(editing = false): void {
    if (this.busy || this.loading || (editing && !this.editable)) {
      return;
    }
    const current = editing ? this.methodology : null;
    this.dialogOpen = true;
    const ref = this.dialog.open(MethodologyFormComponent, {
      width: '520px',
      maxWidth: 'calc(100vw - 24px)',
        maxHeight: 'calc(100dvh - 24px)',
        panelClass: 'asg-institutional-dialog',
        backdropClass: 'asg-institutional-backdrop',
        ariaLabelledBy: 'method-form-title',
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

  openComponentModal(component?: AmbitComponent, readOnly = false): void {
    if (
      (readOnly ? !component : !this.editable) ||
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
        maxWidth: 'calc(100vw - 24px)',
        maxHeight: 'calc(100dvh - 24px)',
        panelClass: 'asg-institutional-dialog',
        backdropClass: 'asg-institutional-backdrop',
        ariaLabelledBy: 'component-form-title',
        data: {
          ambitId: ambit.id,
          ambitName: ambit.name,
          ambitLetter: ambit.letter,
          ambitColor: ambit.color,
          indicatorCount: component ? this.indicadores.filter(item => item.component_id === component.id).length : undefined,
          component,
          ...(readOnly ? { readOnly: true } : {})
        }
      }
    );

    this.subscriptions.add(
      ref.afterClosed().subscribe(
        (payload?: AmbitComponentCreate) => {

          this.dialogOpen = false;

          if (readOnly || !payload || !this.editable) {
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

    const ambitId = this.ambito?.id;
    this.dialogOpen = true;
    const confirmation = this.dialog.open(CatalogDeleteConfirmationComponent, { panelClass: 'asg-institutional-dialog', backdropClass: 'asg-institutional-backdrop', width: '480px', maxWidth: 'calc(100vw - 24px)', maxHeight: 'calc(100dvh - 24px)', ariaLabelledBy: 'catalog-delete-title', ariaDescribedBy: 'catalog-delete-description', autoFocus: '#catalog-delete-cancel',
      data: { title: 'Eliminar componente', name: component.name, warning: 'Esta operación elimina el componente. No se permite eliminar componentes con indicadores asociados.' } });
    this.subscriptions.add(confirmation.afterClosed().subscribe({
      next: confirmed => {
        this.dialogOpen = false;
        if (confirmed !== true || !this.editable || this.componentCount(component.id) > 0 || this.ambito?.id !== ambitId) return;
        this.mutate(
          this.componentService.delete(component.id),
          'Componente eliminado correctamente.',
          () => this.loadDetails()
        );
      },
      error: () => { this.dialogOpen = false; this.error = 'No fue posible confirmar la eliminación.'; }
    }));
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
        width: '520px',
        maxWidth: 'calc(100vw - 24px)',
        maxHeight: 'calc(100dvh - 24px)',
        panelClass: 'asg-institutional-dialog',
        backdropClass: 'asg-institutional-backdrop',
        ariaLabelledBy: 'ambit-form-title'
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
        width: '520px',
        maxWidth: 'calc(100vw - 24px)',
        maxHeight: 'calc(100dvh - 24px)',
        panelClass: 'asg-institutional-dialog',
        backdropClass: 'asg-institutional-backdrop',
        ariaLabelledBy: 'ambit-form-title'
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

    const methodologyId = this.methodology?.id;
    this.dialogOpen = true;
    const confirmation = this.dialog.open(CatalogDeleteConfirmationComponent, { panelClass: 'asg-institutional-dialog', backdropClass: 'asg-institutional-backdrop', width: '480px', maxWidth: 'calc(100vw - 24px)', maxHeight: 'calc(100dvh - 24px)', ariaLabelledBy: 'catalog-delete-title', ariaDescribedBy: 'catalog-delete-description', autoFocus: '#catalog-delete-cancel',
      data: { title: 'Eliminar ámbito', name: ambit.name, warning: 'Esta operación elimina el ámbito y su catálogo, según las restricciones existentes.' } });
    this.subscriptions.add(confirmation.afterClosed().subscribe({
      next: confirmed => {
        this.dialogOpen = false;
        if (confirmed !== true || !this.editable || this.methodology?.id !== methodologyId || !this.ambitos.find(item => item.id === id)?.is_removable) return;
        this.mutate(
          this.ambitService.delete(id),
          'Ambito eliminado correctamente.',
          () => this.loadAmbits()
        );
      },
      error: () => { this.dialogOpen = false; this.error = 'No fue posible confirmar la eliminación.'; }
    }));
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

  openIndicatorViewModal(id: number): void {
    const indicator = this.indicadores.find(item => item.id === id);
    if (indicator) this.openIndicatorModal(indicator, true);
  }

  private openIndicatorModal(indicator?: Indicator, readOnly = false): void {
    if (
      (readOnly ? !indicator : !this.editable) ||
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
        width: '760px',
        maxWidth: 'calc(100vw - 24px)',
        maxHeight: 'calc(100dvh - 24px)',
        panelClass: 'asg-institutional-dialog',
        backdropClass: 'asg-institutional-backdrop',
        ariaLabelledBy: 'indicator-form-title',
        data: {
          id: this.ambito.id,
          methodologyId: this.methodology?.id,
          ambitName: this.ambito.name,
          ambitLetter: this.ambito.letter,
          ambitColor: this.ambito.color,
          components: [...this.components],
          indicator,
          ...(readOnly ? { readOnly: true } : {})
        }
      }
    );

    this.subscriptions.add(
      ref.afterClosed().subscribe(() => {
        this.dialogOpen = false;
        if (!readOnly) this.loadDetails();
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
        width: '760px',
        maxWidth: 'calc(100vw - 24px)',
        maxHeight: 'calc(100dvh - 24px)',
        panelClass: 'asg-institutional-dialog',
        backdropClass: 'asg-institutional-backdrop',
        ariaLabelledBy: 'feedback-form-title',
        data: {
          id: this.ambito.id,
          nivel: id,
          name,
          ambitName: this.ambito.name,
          ambitLetter: this.ambito.letter,
          ambitColor: this.ambito.color,
          levelColor: this.niveles.find(level => level.id === id)?.color,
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
