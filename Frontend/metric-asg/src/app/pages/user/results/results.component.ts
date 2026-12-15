import {
  EMPTY,
  firstValueFrom,
  takeUntil,
  switchMap,
  tap,
  catchError,
  Subscription,
  Subject,
  merge,
  defer,
  defaultIfEmpty,
  map,
  filter
} from 'rxjs';

import { toObservable, takeUntilDestroyed } from '@angular/core/rxjs-interop';
import {
  Component,
  ChangeDetectionStrategy,
  ChangeDetectorRef,
  DestroyRef
} from '@angular/core';
import { ResultEvaluation } from '../../../models/evaluation_result';
import { EvaluationService } from '../../../services/evaluation.service';
import { SessionService } from '../../../shared/class/temporalStorage';

import { EvidenceService } from '../../../services/evidence.service';
import { EvaluationEvidence } from '../../../models/evaluation_evidence';
import { Router } from '@angular/router';
import { AsgReportService } from '../../../services/asg-report.service';
import { CompanyContextService } from '../../../services/company-context.service';
import { ResultsAiComponent } from './results-ai/results-ai.component';
import {
  ResultsEvidencesComponent
} from './results-evidences/results-evidences.component';
import {
  ResultsPerformanceComponent
} from './results-performance/results-performance.component';

import {
  isValidAsgScore
} from '../../../shared/utils/asg-score.utils';

import { HttpErrorResponse } from '@angular/common/http';

import { ResultsSkeletonComponent } from
  './results-skeleton/results-skeleton.component';

export type ResultsLoadState =
  | 'idle'
  | 'loading'
  | 'success'
  | 'empty'
  | 'error';

@Component({
  selector: 'app-results',
  standalone: true,
  imports: [
    ResultsAiComponent,
    ResultsEvidencesComponent,
    ResultsPerformanceComponent,
    ResultsSkeletonComponent
  ],
  templateUrl: './results.component.html',
  changeDetection: ChangeDetectionStrategy.Eager,
  styleUrl: './results.component.scss'
})
export class ResultsComponent {
  id_user: number = SessionService.getSessionItem('id') ?? 0;
  name = '';
  mesActual = '';
  anioActual = '';
  mesAnterior = '';
  anioAnterior = '';

  results: ResultEvaluation | null = null;
  resultsLoadState: ResultsLoadState = 'idle';

  resultsLoadError: string | null = null;

  private readonly resultsReloadRequest =
    new Subject<number | null>();
  private lastRequestedCompanyId:
    number | null | undefined = undefined;
  evidences: EvaluationEvidence[] = [];
  loadingEvidences = false;
  evidencesError = false;

  downloadingEvidenceId: number | null = null;
  evidenceDownloadError: string | null = null;

  generatingAsgReport = false;

  asgReportError: string | null = null;

  private evidenceRequest?: Subscription;
  private evidenceDownloadRequest?: Subscription;


  aiExplanation: string | null = null;

  generatingAIExplanation = false;

  aiExplanationError: string | null = null;

  aiExplanationUnavailable = false;

  private aiExplanationRequest?: Subscription;

  private reportContextVersion = 0;
  private readonly cancelReport$ = new Subject<void>();

  private componentDestroyed = false;

  private handleResultsLoadError(error: unknown): void {

    this.results = null;

    this.evidences = [];
    this.loadingEvidences = false;
    this.evidencesError = false;

    if (
      error instanceof HttpErrorResponse &&
      error.status === 404 &&
      error.error?.detail === 'No evaluations found'
    ) {
      this.resultsLoadState = 'empty';
      this.resultsLoadError = null;

      this.cdr.markForCheck();

      return;
    }

    this.resultsLoadState = 'error';

    if (error instanceof HttpErrorResponse) {

      switch (error.status) {

        case 0:
          this.resultsLoadError =
            'No fue posible conectar con el servidor. Verifica tu conexión e inténtalo nuevamente.';
          break;

        case 401:
          this.resultsLoadError =
            'Tu sesión no es válida o ha expirado.';
          break;

        case 403:
          this.resultsLoadError =
            'No tienes permisos para consultar los resultados de esta empresa.';
          break;

        default:
          this.resultsLoadError =
            'No fue posible cargar los resultados ASG. Inténtalo nuevamente.';
      }

    } else {

      this.resultsLoadError =
        'No fue posible cargar los resultados ASG. Inténtalo nuevamente.';

    }

    this.cdr.markForCheck();
  }

  get highestScoringAmbits() {

    const ambits = (this.results?.ambits ?? [])
      .filter(ambit => isValidAsgScore(ambit.score));

    if (!ambits.length) {
      return [];
    }

    const highestScore = Math.max(
      ...ambits.map(ambit => ambit.score)
    );

    return ambits.filter(
      ambit => ambit.score === highestScore
    );

  }

  get lowestScoringAmbits() {

    const ambits = (this.results?.ambits ?? [])
      .filter(ambit => isValidAsgScore(ambit.score));

    if (!ambits.length) {
      return [];
    }

    const lowestScore = Math.min(
      ...ambits.map(ambit => ambit.score)
    );

    return ambits.filter(
      ambit => ambit.score === lowestScore
    );

  }

  constructor(
    private resultService: EvaluationService,
    private evidenceService: EvidenceService,
    private router: Router,
    private asgReportService: AsgReportService,
    private cdr: ChangeDetectorRef,
    private companyContext: CompanyContextService,
    private destroyRef: DestroyRef
  ) {

    this.destroyRef.onDestroy(() => {
      this.componentDestroyed = true;
      this.reportContextVersion++;
      this.cancelReport$.next();
      this.cancelReport$.complete();
      this.generatingAsgReport = false;
    });

    const companyChanges$ = toObservable(
      this.companyContext.selectedCompanyId
    ).pipe(
      map(companyId => ({
        companyId,
        source: 'context' as const
      }))
    );

    const manualReloads$ =
      this.resultsReloadRequest.pipe(
        map(companyId => ({
          companyId,
          source: 'manual' as const
        }))
      );

    merge(
      companyChanges$,
      manualReloads$
    )
      .pipe(

        // Ignorar emisiones que ya no corresponden
        // al contexto empresarial vigente.
        filter(({ companyId }) =>
          !this.componentDestroyed &&
          companyId ===
          this.companyContext.selectedCompanyId()
        ),

        // Ignorar emisiones automáticas redundantes,
        // pero permitir siempre los reintentos manuales.
        filter(({ companyId, source }) =>
          source === 'manual' ||
          companyId !== this.lastRequestedCompanyId
        ),

        tap(({ companyId }) => {
          this.lastRequestedCompanyId = companyId;
        }),

        switchMap(({ companyId }) => {

          this.resetResultsContext();

          this.name =
            this.companyContext.selectedMembership()
              ?.company_name ?? '';

          if (companyId === null) {

            this.resultsLoadState = 'idle';

            this.cdr.markForCheck();

            return EMPTY;
          }

          this.resultsLoadState = 'loading';

          this.cdr.markForCheck();

          const contextVersion =
            this.reportContextVersion;

          const isCurrentContext = (): boolean =>
            !this.componentDestroyed &&
            this.reportContextVersion === contextVersion &&
            this.companyContext.selectedCompanyId() === companyId;

          return defer(() =>
            this.resultService.getLastEvaluationResult()
          ).pipe(

            defaultIfEmpty(null),

            tap(data => {

              if (!isCurrentContext()) {
                return;
              }

              if (data === null) {

                this.handleResultsLoadError(
                  new Error(
                    'El servidor no devolvió resultados.'
                  )
                );

                return;
              }

              this.results = data;

              this.resultsLoadState = 'success';

              this.resultsLoadError = null;

              this.getPeriodo(data.date);

              this.loadEvidences(data.evaluation_id);

              this.cdr.markForCheck();

            }),

            catchError(error => {

              if (isCurrentContext()) {
                this.handleResultsLoadError(error);
              }

              return EMPTY;
            })

          );

        }),

        takeUntilDestroyed(this.destroyRef)

      )
      .subscribe();

  }

  openEvaluation(): void {

    if (
      this.componentDestroyed ||
      this.resultsLoadState !== 'empty' ||
      this.companyContext.selectedCompanyId() === null
    ) {
      return;
    }

    void this.router.navigate([
      '/user/evaluation'
    ]);

  }

  openRecommendations(): void {

    if (
      !this.results ||
      this.companyContext.selectedCompanyId() === null
    ) {
      return;
    }

    void this.router.navigate([
      '/user/improvement/recommendations'
    ]);

  }


  openImprovementPlan(): void {
    const evaluationId = this.results?.evaluation_id;

    if (
      evaluationId === undefined ||
      !Number.isSafeInteger(evaluationId) ||
      evaluationId <= 0
    ) {
      return;
    }

    void this.router.navigate([
      '/user/improvement/plan',
      evaluationId
    ]);
  }


  generateAIExplanation(): void {

    const evaluationId = this.results?.evaluation_id;

    if (
      this.componentDestroyed ||
      evaluationId === undefined ||
      !Number.isSafeInteger(evaluationId) ||
      evaluationId <= 0 ||
      this.generatingAIExplanation
    ) {
      return;
    }

    this.aiExplanationRequest?.unsubscribe();

    this.aiExplanation = null;
    this.aiExplanationError = null;
    this.aiExplanationUnavailable = false;
    this.generatingAIExplanation = true;

    const companyId =
      this.companyContext.selectedCompanyId();

    const contextVersion =
      this.reportContextVersion;

    const isCurrentContext = (): boolean =>
      !this.componentDestroyed &&
      this.reportContextVersion === contextVersion &&
      this.companyContext.selectedCompanyId() === companyId &&
      this.results?.evaluation_id === evaluationId;

    this.aiExplanationRequest = defer(() =>
      this.resultService.generateAIExplanation(evaluationId)
    )
      .pipe(
        defaultIfEmpty(null),
        takeUntilDestroyed(this.destroyRef)
      )
      .subscribe({

        next: response => {

          if (!isCurrentContext()) {
            return;
          }

          if (
            response === null ||
            response.evaluation_id !== evaluationId ||
            response.generated_by_ai !== true ||
            typeof response.explanation !== 'string' ||
            !response.explanation.trim()
          ) {

            this.aiExplanationError =
              'No se recibió una explicación válida.';

          } else {

            this.aiExplanation = response.explanation;

          }

          this.generatingAIExplanation = false;

          this.cdr.markForCheck();

        },

        error: (error: unknown) => {

          if (!isCurrentContext()) {
            return;
          }

          this.aiExplanationUnavailable =
            error instanceof HttpErrorResponse &&
            error.status === 503;

          if (this.aiExplanationUnavailable) {

            this.aiExplanationError =
              'La interpretación inteligente no está disponible en este momento. Inténtalo más tarde.';

          } else {

            this.aiExplanationError =
              'No fue posible generar la explicación. Inténtalo nuevamente.';

          }

          this.generatingAIExplanation = false;

          this.cdr.markForCheck();

        }

      });

  }

  loadEvidences(evaluationId: number): void {
    this.evidenceRequest?.unsubscribe();

    this.loadingEvidences = true;
    this.evidencesError = false;
    this.evidences = [];

    this.evidenceRequest = this.evidenceService
      .getEvidences(evaluationId)
      .pipe(takeUntilDestroyed(this.destroyRef))
      .subscribe({
        next: evidences => {
          this.evidences = evidences;
          this.loadingEvidences = false;
        },
        error: () => {
          this.evidencesError = true;
          this.loadingEvidences = false;
        }
      });
  }

  downloadEvidence(evidence: EvaluationEvidence): void {
    if (
      !this.results ||
      evidence.type !== 'FILE' ||
      this.downloadingEvidenceId !== null
    ) {
      return;
    }

    const evaluationId = this.results.evaluation_id;

    this.downloadingEvidenceId = evidence.id;
    this.evidenceDownloadError = null;

    this.evidenceDownloadRequest = this.evidenceService.downloadEvidence(
      evaluationId,
      evidence.id
    ).pipe(
      takeUntilDestroyed(this.destroyRef)
    ).subscribe({
      next: (blob) => {
        this.downloadingEvidenceId = null;

        const objectUrl = URL.createObjectURL(blob);
        const anchor = document.createElement('a');

        anchor.href = objectUrl;
        anchor.download =
          evidence.original_filename || 'evidencia';

        document.body.appendChild(anchor);
        anchor.click();
        anchor.remove();

        setTimeout(() => {
          URL.revokeObjectURL(objectUrl);
        }, 1000);
      },
      error: () => {
        this.downloadingEvidenceId = null;
        this.evidenceDownloadError =
          'No se pudo descargar el archivo. Inténtalo nuevamente.';
      }
    });
  }

  private resetResultsContext(): void {

    // Invalidar exportaciones PDF anteriores.
    this.reportContextVersion++;
    this.cancelReport$.next();
    this.generatingAsgReport = false;

    // Cancelar solicitudes relacionadas con
    // la evaluación anterior.
    this.evidenceRequest?.unsubscribe();
    this.evidenceDownloadRequest?.unsubscribe();
    this.aiExplanationRequest?.unsubscribe();

    this.evidenceRequest = undefined;
    this.evidenceDownloadRequest = undefined;
    this.aiExplanationRequest = undefined;

    this.clearResultsState();

    this.resultsLoadState = 'idle';
    this.resultsLoadError = null;

    this.cdr.markForCheck();
  }

  private clearResultsState(): void {

    // Resultados
    this.results = null;

    // Periodos de evaluación
    this.mesActual = '';
    this.anioActual = '';
    this.mesAnterior = '';
    this.anioAnterior = '';

    // Evidencias
    this.evidences = [];
    this.loadingEvidences = false;
    this.evidencesError = false;

    this.downloadingEvidenceId = null;
    this.evidenceDownloadError = null;

    // Explicaciones IA
    this.aiExplanation = null;
    this.generatingAIExplanation = false;
    this.aiExplanationError = null;
    this.aiExplanationUnavailable = false;

    // Reporte ASG
    this.asgReportError = null;

  }

  loadResults(): void {

    if (this.componentDestroyed) {
      return;
    }

    this.resultsReloadRequest.next(
      this.companyContext.selectedCompanyId()
    );

  }


  capitalizar(texto: string): string {
    if (!texto) return texto;
    return texto.charAt(0).toUpperCase() + texto.slice(1);
  }

  getPeriodo(fecha: string) {
    const hoy = new Date(fecha);
    this.mesActual = hoy.toLocaleString('es-ES', { month: 'long' });
    this.mesActual = this.capitalizar(this.mesActual);
    this.anioActual = hoy.toLocaleString('es-ES', { year: 'numeric' });
    const futura = new Date(hoy);
    futura.setMonth(hoy.getMonth() - 6);
    this.mesAnterior = futura.toLocaleString('es-ES', { month: 'long' })
    this.mesAnterior = this.capitalizar(this.mesAnterior);
    this.anioAnterior = futura.toLocaleString('es-ES', { year: 'numeric' });

  }

  async downloadAsgReport(): Promise<void> {
    const evaluationId = this.results?.evaluation_id;
    const companyId = this.companyContext.selectedCompanyId();

    if (
      this.componentDestroyed ||
      evaluationId === undefined ||
      companyId === null ||
      !Number.isSafeInteger(evaluationId) ||
      evaluationId <= 0 ||
      this.generatingAsgReport
    ) {
      return;
    }

    const contextVersion = this.reportContextVersion;

    const shouldContinue = (): boolean => (
      !this.componentDestroyed &&
      this.reportContextVersion === contextVersion &&
      this.companyContext.selectedCompanyId() === companyId &&
      this.results?.evaluation_id === evaluationId
    );

    this.generatingAsgReport = true;
    this.asgReportError = null;

    try {
      const pdf = await firstValueFrom(
        this.asgReportService.downloadPdf(evaluationId).pipe(
          takeUntil(this.cancelReport$)
        ),
        { defaultValue: null }
      );

      if (!shouldContinue()) {
        return;
      }

      if (!pdf || pdf.type !== 'application/pdf' || pdf.size === 0) {
        throw new Error('El servidor no devolvió un PDF válido.');
      }

      const url = URL.createObjectURL(pdf);
      const link = document.createElement('a');

      try {
        link.href = url;
        link.download = `reporte-asg-${evaluationId}.pdf`;
        document.body.appendChild(link);
        link.click();
      } finally {
        link.remove();
        setTimeout(() => URL.revokeObjectURL(url), 1000);
      }

    } catch (error) {
      if (shouldContinue()) {
        console.error('Error al generar el reporte ASG:', error);

        this.asgReportError =
          'No se pudo generar el reporte ASG. Inténtalo nuevamente.';
      }
    } finally {
      if (this.reportContextVersion === contextVersion && !this.componentDestroyed) {
        this.generatingAsgReport = false;
        this.cdr.markForCheck();
      }
    }
  }
}
