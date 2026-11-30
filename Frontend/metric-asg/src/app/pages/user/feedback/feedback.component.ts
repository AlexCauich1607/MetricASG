
import {
  Component,
  ChangeDetectionStrategy,
  DestroyRef,
  computed,
  inject,
  signal
} from '@angular/core';

import {
  toObservable,
  takeUntilDestroyed
} from '@angular/core/rxjs-interop';

import { DatePipe } from '@angular/common';
import { Router } from '@angular/router';

import {
  catchError,
  combineLatest,
  finalize,
  map,
  of,
  startWith,
  switchMap
} from 'rxjs';

import { ResultEvaluation } from
  '../../../models/evaluation_result';

import { EvaluationService } from
  '../../../services/evaluation.service';

import { CompanyContextService } from
  '../../../services/company-context.service';

import { AIRecommendation } from
  '../../../models/ai_recommendation';

import { AIRecommendationService } from
  '../../../services/ai-recommendation.service';

import { AIRecommendationsComponent } from
  './ai-recommendations/ai-recommendations.component';

import {
  FeedbackComponent as FeedbackCardComponent
} from '../../../shared/feedback/feedback.component';

type FeedbackStatus =
  | 'loading'
  | 'ready'
  | 'empty'
  | 'error';

interface FeedbackState {
  companyId: number | null;
  status: FeedbackStatus;
  results: ResultEvaluation | null;
}

interface AIRecommendationContext {
  companyId: number;
  evaluationId: number;
}

type AIRecommendationLoadStatus =
  | 'idle'
  | 'loading'
  | 'ready'
  | 'empty'
  | 'error';

interface AIRecommendationState {
  context: AIRecommendationContext | null;
  status: AIRecommendationLoadStatus;
  recommendations: AIRecommendation[];
}

interface AIGenerationFeedback {
  context: AIRecommendationContext;
  status: 'success' | 'error';
  message: string;
}

@Component({
  selector: 'app-feedback',
  standalone: true,

  imports: [
    DatePipe,
    FeedbackCardComponent,
    AIRecommendationsComponent
  ],

  templateUrl: './feedback.component.html',
  styleUrl: './feedback.component.scss',

  changeDetection: ChangeDetectionStrategy.OnPush
})
export class FeedbackComponent {

  private readonly evaluationService =
    inject(EvaluationService);

  private readonly companyContext =
    inject(CompanyContextService);

  private readonly aiRecommendationService =
    inject(AIRecommendationService);

  private readonly router = inject(Router);

  private readonly destroyRef = inject(DestroyRef);

  private readonly retryVersion = signal(0);

  private readonly feedbackState =
    signal<FeedbackState>({
      companyId: null,
      status: 'loading',
      results: null
    });

  readonly state = computed<FeedbackState>(() => {

    const companyId =
      this.companyContext.selectedCompanyId();

    const currentState = this.feedbackState();

    if (currentState.companyId !== companyId) {

      return {
        companyId,
        status: companyId === null
          ? 'empty'
          : 'loading',
        results: null
      };

    }

    return currentState;

  });

  readonly results = computed(
    () => this.state().results
  );

  readonly canOpenPlan = computed(() => {

    const evaluationId =
      this.results()?.evaluation_id;

    return (
      this.state().status === 'ready' &&
      evaluationId !== undefined &&
      Number.isSafeInteger(evaluationId) &&
      evaluationId > 0
    );

  });

  readonly canAccessAIRecommendations = computed(() => {
    const role = this.companyContext.selectedRole();

    return role === 'COMPANY_ADMIN' ||
      role === 'ASG_MANAGER';
  });

  private readonly aiContext =
    computed<AIRecommendationContext | null>(() => {
      const companyId =
        this.companyContext.selectedCompanyId();

      const evaluationId =
        this.results()?.evaluation_id;

      if (
        !this.canAccessAIRecommendations() ||
        companyId === null ||
        this.state().status !== 'ready' ||
        evaluationId === undefined ||
        !Number.isSafeInteger(evaluationId) ||
        evaluationId <= 0
      ) {
        return null;
      }

      return {
        companyId,
        evaluationId
      };
    });

  private readonly aiRetryVersion = signal(0);

  private readonly storedAIState =
    signal<AIRecommendationState>({
      context: null,
      status: 'idle',
      recommendations: []
    });

  readonly aiState = computed<AIRecommendationState>(() => {
    const context = this.aiContext();

    if (context === null) {
      return {
        context: null,
        status: 'idle',
        recommendations: []
      };
    }

    const current = this.storedAIState();

    if (current.context !== context) {
      return {
        context,
        status: 'loading',
        recommendations: []
      };
    }

    return current;
  });

  readonly aiRecommendations = computed(
    () => this.aiState().recommendations
  );

  readonly aiSummary = computed(() => {
    const recommendations = this.aiRecommendations();

    return {
      total: recommendations.length,
      pending: recommendations.filter(
        item => item.status === 'PENDING'
      ).length,
      accepted: recommendations.filter(
        item => item.status === 'ACCEPTED'
      ).length,
      rejected: recommendations.filter(
        item => item.status === 'REJECTED'
      ).length
    };
  });

  private readonly activeGeneration =
    signal<AIRecommendationContext | null>(null);

  private readonly generationFeedbackState =
    signal<AIGenerationFeedback | null>(null);

  readonly isGeneratingRecommendations = computed(
    () => this.activeGeneration() !== null
  );

  readonly generationFeedback = computed(() => {
    const feedback = this.generationFeedbackState();
    const context = this.aiContext();

    if (
      context === null ||
      feedback === null ||
      feedback.context !== context
    ) {
      return null;
    }

    return feedback;
  });

  readonly canGenerateRecommendations = computed(() => {
    const status = this.aiState().status;

    return (
      this.aiContext() !== null &&
      !this.isGeneratingRecommendations() &&
      (status === 'ready' || status === 'empty')
    );
  });

  constructor() {

    combineLatest([
      toObservable(
        this.companyContext.selectedCompanyId
      ),
      toObservable(this.retryVersion)
    ]).pipe(

      switchMap(([companyId]) => {

        if (companyId === null) {

          return of<FeedbackState>({
            companyId,
            status: 'empty',
            results: null
          });

        }

        return this.evaluationService
          .getLastEvaluationResult()
          .pipe(

            map((results): FeedbackState => ({
              companyId,
              status: results ? 'ready' : 'empty',
              results: results ?? null
            })),

            startWith<FeedbackState>({
              companyId,
              status: 'loading',
              results: null
            }),

            catchError(error => {

              if (error.status !== 404) {
                console.error(
                  'Error al cargar recomendaciones:',
                  error
                );
              }

              return of<FeedbackState>({
                companyId,
                status: error.status === 404
                  ? 'empty'
                  : 'error',
                results: null
              });

            })

          );

      }),

      takeUntilDestroyed(this.destroyRef)

    ).subscribe(state => {

      this.feedbackState.set(state);

    });

    combineLatest([
      toObservable(this.aiContext),
      toObservable(this.aiRetryVersion)
    ]).pipe(
      switchMap(([context]) => {
        if (context === null) {
          return of<AIRecommendationState>({
            context: null,
            status: 'idle',
            recommendations: []
          });
        }

        return this.aiRecommendationService
          .getRecommendations(context.evaluationId)
          .pipe(
            map((response): AIRecommendationState => {
              if (response.evaluation_id !== context.evaluationId) {
                throw new Error('Unexpected recommendation evaluation');
              }

              return {
                context,
                status: response.recommendations.length > 0
                  ? 'ready'
                  : 'empty',
                recommendations: response.recommendations
              };
            }),

            startWith<AIRecommendationState>({
              context,
              status: 'loading',
              recommendations: []
            }),

            catchError(() =>
              of<AIRecommendationState>({
                context,
                status: 'error',
                recommendations: []
              })
            )
          );
      }),

      takeUntilDestroyed(this.destroyRef)

    ).subscribe(state => {
      this.storedAIState.set(state);
    });

  }

  generateRecommendations(): void {
    const context = this.aiContext();

    if (
      context === null ||
      !this.canGenerateRecommendations()
    ) {
      return;
    }

    this.activeGeneration.set(context);
    this.generationFeedbackState.set(null);

    this.aiRecommendationService
      .generateRecommendations(context.evaluationId)
      .pipe(
        takeUntilDestroyed(this.destroyRef),

        finalize(() => {
          this.activeGeneration.set(null);
        })
      )
      .subscribe({
        next: response => {
          const current = this.aiContext();

          if (
            response.evaluation_id !== context.evaluationId
          ) {
            if (current === context) {
              this.generationFeedbackState.set({
                context,
                status: 'error',
                message: 'La respuesta no corresponde a esta evaluación.'
              });
            }

            return;
          }

          if (
            current === null ||
            current.companyId !== context.companyId ||
            current.evaluationId !== context.evaluationId
          ) {
            return;
          }

          if (current === context) {
            const count = response.recommendations.length;

            this.generationFeedbackState.set({
              context,
              status: 'success',
              message: count === 0
                ? 'No se generaron nuevas recomendaciones.'
                : 'Las recomendaciones IA se generaron correctamente.'
            });
          }

          this.storedAIState.set({
            context: current,
            status: 'loading',
            recommendations: []
          });

          this.retryAIRecommendations();
        },

        error: error => {
          if (this.aiContext() !== context) {
            return;
          }

          let message =
            'No pudimos generar las recomendaciones IA. Inténtalo nuevamente.';

          switch (error.status) {
            case 403:
              message =
                'No tienes permisos para generar recomendaciones IA.';
              break;

            case 404:
              message =
                'La evaluación ya no está disponible.';
              break;

            case 422:
              message =
                'No fue posible validar las recomendaciones generadas.';
              break;

            case 503:
              message =
                'El servicio de IA no está disponible en este momento.';
              break;
          }

          this.generationFeedbackState.set({
            context,
            status: 'error',
            message
          });
        }
      });
  }

  retryAIRecommendations(): void {
    if (this.aiContext() === null) {
      return;
    }

    this.aiRetryVersion.update(version => version + 1);
  }

  retry(): void {

    this.retryVersion.update(
      version => version + 1
    );

  }

  openPlan(): void {

    const evaluationId =
      this.results()?.evaluation_id;

    if (
      !this.canOpenPlan() ||
      evaluationId === undefined
    ) {
      return;
    }

    void this.router.navigate([
      '/user/improvement/plan',
      evaluationId
    ]);

  }

  goToHome(): void {

    void this.router.navigate([
      '/user/home'
    ]);

  }

}
