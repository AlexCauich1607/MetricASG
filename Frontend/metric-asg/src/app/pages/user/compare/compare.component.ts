import {
  Component,
  OnInit,
  ChangeDetectorRef,
  DestroyRef,
  Injector
} from '@angular/core';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { EvaluationService } from '../../../services/evaluation.service';
import { EvaluationComparison } from '../../../models/evaluation_comparison';
import { DatePipe } from '@angular/common';
import { Subscription } from 'rxjs';
import { takeUntilDestroyed, toObservable } from '@angular/core/rxjs-interop';
import { CompanyContextService } from '../../../services/company-context.service';
import { AdvancedExportService } from '../../../services/advanced-export.service';

@Component({
  selector: 'app-compare',
  standalone: true,
  imports: [DatePipe, RouterLink],
  templateUrl: './compare.component.html',
  styleUrl: './compare.component.scss'
})
export class CompareComponent implements OnInit {
  comparison: EvaluationComparison | null = null;
  loading = false;
  error: string | null = null;
  private comparisonRequest?: Subscription;
  private initialCompanyId: number | null = null;
  private comparisonInvalidated = false;

  constructor(
    private route: ActivatedRoute,
    private evaluationService: EvaluationService,
    private cdr: ChangeDetectorRef,
    private companyContext: CompanyContextService,
    private destroyRef: DestroyRef,
    private injector: Injector,
    private advancedExportService: AdvancedExportService
  ) { }

  ngOnInit(): void {
    const evaluationId1 = Number(
      this.route.snapshot.queryParamMap.get('evaluation_id_1')
    );

    const evaluationId2 = Number(
      this.route.snapshot.queryParamMap.get('evaluation_id_2')
    );

    if (
      !Number.isSafeInteger(evaluationId1) ||
      !Number.isSafeInteger(evaluationId2) ||
      evaluationId1 <= 0 ||
      evaluationId2 <= 0 ||
      evaluationId1 === evaluationId2
    ) {
      this.error = 'Selecciona dos evaluaciones diferentes para compararlas.';
      return;
    }

    toObservable(this.companyContext.selectedCompanyId, {
      injector: this.injector
    })
      .pipe(takeUntilDestroyed(this.destroyRef))

      .subscribe(companyId => {
        if (this.comparisonInvalidated) {
          return;
        }

        // Esperar a que exista un contexto empresarial.
        if (this.initialCompanyId === null) {
          if (companyId === null) {
            return;
          }

          this.initialCompanyId = companyId;
          this.loadComparison(evaluationId1, evaluationId2);
          return;
        }

        // Cualquier cambio respecto a la empresa inicial
        // invalida permanentemente esta comparación.
        if (companyId !== this.initialCompanyId) {
          this.comparisonInvalidated = true;

          this.clearComparisonState();

          this.error =
            'La empresa seleccionada cambió. Selecciona nuevamente las evaluaciones desde el historial.';

          this.cdr.markForCheck();
        }
      });
  }


  private clearComparisonState(): void {
    // Cancelar una consulta pendiente.
    this.comparisonRequest?.unsubscribe();
    this.exportError = null;
    // Eliminar los resultados anteriores.
    this.comparison = null;
    this.loading = false;
    this.error = null;
  }


  loadComparison(evaluationId1: number, evaluationId2: number): void {
    this.comparisonRequest?.unsubscribe();

    this.loading = true;
    this.error = null;
    this.comparison = null;
    this.exportError = null;

    this.comparisonRequest = this.evaluationService.getEvaluationComparison(
      evaluationId1,
      evaluationId2
    ).pipe(
      takeUntilDestroyed(this.destroyRef)
    ).subscribe({
      next: (response) => {
        this.comparison = response;
        this.loading = false;
        this.cdr.detectChanges();
      },
      error: () => {
        this.error = 'No fue posible obtener la comparación de evaluaciones.';
        this.loading = false;
        this.cdr.detectChanges();
      }
    });
  }

  /* HU-060-T02.2 - Comparison presentation */

  formatScore(value: number | null | undefined): string {
    return typeof value === 'number' && Number.isFinite(value)
      ? value.toFixed(1)
      : 'N/D';
  }

  formatDelta(value: number | null | undefined): string {
    if (typeof value !== 'number' || !Number.isFinite(value)) {
      return 'N/D';
    }

    return `${value > 0 ? '+' : ''}${value.toFixed(1)}`;
  }

  getDeltaState(
    value: number | null | undefined
  ): 'positive' | 'negative' | 'neutral' | 'unavailable' {
    if (typeof value !== 'number' || !Number.isFinite(value)) {
      return 'unavailable';
    }

    if (value > 0) {
      return 'positive';
    }

    if (value < 0) {
      return 'negative';
    }

    return 'neutral';
  }

  getDeltaIcon(value: number | null | undefined): string {
    switch (this.getDeltaState(value)) {
      case 'positive':
        return 'bi bi-graph-up-arrow';

      case 'negative':
        return 'bi bi-graph-down-arrow';

      case 'neutral':
        return 'bi bi-dash-lg';

      default:
        return 'bi bi-info-circle';
    }
  }

  getDeltaTitle(value: number | null | undefined): string {
    switch (this.getDeltaState(value)) {
      case 'positive':
        return 'Mejora en el desempeño global';

      case 'negative':
        return 'Disminución en el desempeño global';

      case 'neutral':
        return 'El desempeño global se mantiene';

      default:
        return 'Diferencia global no disponible';
    }
  }

  getDeltaDescription(
    value: number | null | undefined
  ): string {
    switch (this.getDeltaState(value)) {
      case 'positive':
        return 'La puntuación ASG aumentó respecto a la evaluación inicial.';

      case 'negative':
        return 'La puntuación ASG disminuyó respecto a la evaluación inicial.';

      case 'neutral':
        return 'No se registraron cambios en la puntuación global.';

      default:
        return 'No existe una diferencia global válida para estas evaluaciones.';
    }
  }

  getScorePercentage(
    value: number | null | undefined
  ): number {
    if (typeof value !== 'number' || !Number.isFinite(value)) {
      return 0;
    }

    return Math.min(100, Math.max(0, value * 10));
  }

  private normalizeAmbitName(
    name: string | null | undefined
  ): string {
    return (name ?? '')
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .trim()
      .toLowerCase();
  }

  getAmbitColor(name: string | null | undefined): string {
    switch (this.normalizeAmbitName(name)) {
      case 'ambiental':
        return '#32A344';

      case 'social':
        return '#1464BC';

      case 'gobernanza':
        return '#442398';

      default:
        return '#64748B';
    }
  }

  getAmbitIcon(name: string | null | undefined): string {
    switch (this.normalizeAmbitName(name)) {
      case 'ambiental':
        return 'bi bi-tree';

      case 'social':
        return 'bi bi-people';

      case 'gobernanza':
        return 'bi bi-bank';

      default:
        return 'bi bi-bar-chart';
    }
  }

  getAmbitScore(
    evaluationIndex: number,
    ambitId: number
  ): number | null {
    const evaluation = this.comparison?.evaluations[evaluationIndex];

    if (!evaluation) {
      return null;
    }

    return evaluation.ambits.find(
      ambit => ambit.ambit_id === ambitId
    )?.score ?? null;
  }


  exportError: string | null = null;

  get canExportComparison(): boolean {
    return (
      this.comparison !== null &&
      !this.loading &&
      !this.comparisonInvalidated &&
      this.initialCompanyId !== null &&
      this.companyContext.selectedCompanyId() === this.initialCompanyId
    );
  }

  exportComparison(format: 'csv' | 'xlsx'): void {
    if (!this.canExportComparison || !this.comparison) {
      return;
    }

    this.exportError = null;

    try {
      const table = this.advancedExportService.buildComparisonTable(
        this.comparison
      );

      const [first, second] = this.comparison.evaluations;

      if (!first || !second) {
        throw new Error('La comparación está incompleta.');
      }

      this.advancedExportService.downloadTable(
        table,
        format,
        `comparacion-asg-${first.evaluation_id}-${second.evaluation_id}`
      );
    } catch (error) {
      console.error('Error al exportar la comparación ASG', error);

      this.exportError =
        'No fue posible exportar la comparación. Inténtalo nuevamente.';

      this.cdr.detectChanges();
    }
  }

}
