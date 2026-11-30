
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

import {
  AIRecommendation,
  AIRecommendationReviewRequest
} from '../../../models/ai_recommendation';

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

interface AIReviewOperation {
  context: AIRecommendationContext;
  recommendationId: number;
}

interface AIReviewFeedback {
  context: AIRecommendationContext;
  recommendationId: number;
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
      !this.isReviewingRecommendations() &&
      (status === 'ready' || status === 'empty')
    );
  });

  private readonly activeReview =
    signal<AIReviewOperation | null>(null);

  private readonly reviewFeedbackState =
    signal<AIReviewFeedback | null>(null);

  readonly isReviewingRecommendations = computed(
    () => this.activeReview() !== null
  );

  readonly reviewingRecommendationId = computed(() => {
    const review = this.activeReview();

    return review?.context === this.aiContext()
      ? review.recommendationId
      : null;
  });

  readonly reviewFeedback = computed(() => {
    const feedback = this.reviewFeedbackState();

    return feedback !== null &&
      feedback.context === this.aiContext()
      ? feedback
      : null;
  });

  dismissReviewFeedback(
    recommendationId: number,
    context: AIRecommendationContext
  ): void {
    const feedback = this.reviewFeedbackState();

    if (
      this.aiContext() === context &&
      feedback?.context === context &&
      feedback.recommendationId === recommendationId &&
      feedback.status === 'error' &&
      !this.isReviewingRecommendations()
    ) {
      this.reviewFeedbackState.set(null);
    }
  }

  readonly canReviewRecommendations = computed(() =>
    this.aiContext() !== null &&
    this.aiState().status === 'ready' &&
    !this.isGeneratingRecommendations() &&
    !this.isReviewingRecommendations()
  );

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

  private isValidReviewDate(value: string): boolean {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) {
      return false;
    }

    if (value.startsWith('0000-')) {
      return false;
    }

    const date = new Date(`${value}T00:00:00Z`);

    return !Number.isNaN(date.getTime()) &&
      date.toISOString().slice(0, 10) === value;
  }

  reviewRecommendation(
    payload: AIRecommendationReviewRequest,
    expectedContext: AIRecommendationContext | null =
      this.aiContext()
  ): void {
    const context = this.aiContext();

    if (
      context === null ||
      context !== expectedContext ||
      !this.canReviewRecommendations()
    ) {
      return;
    }

    const recommendation = this.aiRecommendations().find(
      item =>
        item.id === payload.recommendation_id &&
        item.status === 'PENDING'
    );

    if (
      !recommendation ||
      !Number.isSafeInteger(recommendation.id) ||
      recommendation.id <= 0
    ) {
      return;
    }

    const setFeedback = (
      status: 'success' | 'error',
      message: string
    ): void => {
      if (this.aiContext() !== context) {
        return;
      }

      this.reviewFeedbackState.set({
        context,
        recommendationId: recommendation.id,
        status,
        message
      });
    };

    let request: AIRecommendationReviewRequest;

    if (payload.decision === 'ACCEPT') {
      const description =
        (payload.description ?? recommendation.description).trim();

      const responsible =
        (payload.responsible ?? '').trim();

      const priority =
        payload.priority ?? recommendation.priority;

      const targetDate =
        (payload.target_date ?? '').trim();

      if (
        !description ||
        Array.from(description).length > 2000 ||
        !responsible ||
        Array.from(responsible).length > 150 ||
        !['LOW', 'MEDIUM', 'HIGH'].includes(priority) ||
        !this.isValidReviewDate(targetDate)
      ) {
        setFeedback(
          'error',
          'Verifica la descripción, prioridad, responsable y fecha objetivo.'
        );

        return;
      }

      request = {
        decision: 'ACCEPT',
        recommendation_id: recommendation.id,
        description,
        priority,
        responsible,
        target_date: targetDate
      };
    } else if (payload.decision === 'REJECT') {
      request = {
        decision: 'REJECT',
        recommendation_id: recommendation.id
      };
    } else {
      return;
    }

    this.reviewFeedbackState.set(null);

    this.activeReview.set({
      context,
      recommendationId: recommendation.id
    });

    const refreshCurrentContext = (): void => {
      const current = this.aiContext();

      if (
        current === null ||
        current.companyId !== context.companyId ||
        current.evaluationId !== context.evaluationId
      ) {
        return;
      }

      this.storedAIState.set({
        context: current,
        status: 'loading',
        recommendations: []
      });

      this.retryAIRecommendations();
    };

    this.aiRecommendationService
      .reviewRecommendation(context.evaluationId, request)
      .pipe(
        takeUntilDestroyed(this.destroyRef),
        finalize(() => this.activeReview.set(null))
      )
      .subscribe({
        next: response => {
          const result = response.recommendation;

          const expectedStatus =
            request.decision === 'ACCEPT'
              ? 'ACCEPTED'
              : 'REJECTED';

          const validActionLink =
            request.decision === 'ACCEPT'
              ? result?.improvement_action_id != null &&
                Number.isSafeInteger(result.improvement_action_id) &&
                result.improvement_action_id > 0
              : result?.improvement_action_id === null;

          if (
            response.evaluation_id !== context.evaluationId ||
            result?.id !== recommendation.id ||
            result.status !== expectedStatus ||
            !validActionLink
          ) {
            setFeedback(
              'error',
              'No fue posible verificar el resultado de la revisión. Se actualizarán las recomendaciones.'
            );

            refreshCurrentContext();
            return;
          }

          setFeedback(
            'success',
            request.decision === 'ACCEPT'
              ? 'Recomendación aceptada e incorporada al plan de mejora.'
              : 'La recomendación fue rechazada correctamente.'
          );

          refreshCurrentContext();
        },

        error: error => {
          let message =
            'No pudimos confirmar la revisión. Inténtalo nuevamente.';

          switch (error.status) {
            case 403:
              message =
                'No tienes permisos para revisar esta recomendación.';
              break;

            case 404:
              message =
                'La recomendación o evaluación ya no está disponible.';
              break;

            case 409:
              message =
                'Esta recomendación ya fue revisada. Se actualizará su estado.';
              break;

            case 422:
              message =
                'Los datos de revisión no son válidos. Verifica los campos.';
              break;
          }

          setFeedback('error', message);

          if (
            error.status === 409 ||
            error.status === 404 ||
            error.status === 403
          ) {
            refreshCurrentContext();
          }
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

  openRecommendationAction(
    recommendationId: number,
    expectedContext: AIRecommendationContext | null
  ): void {
    const context = this.aiContext();

    if (
      context === null ||
      context !== expectedContext ||
      !this.canReviewRecommendations() ||
      !Number.isSafeInteger(recommendationId) ||
      recommendationId <= 0
    ) {
      return;
    }

    const recommendation = this.aiRecommendations().find(
      item => item.id === recommendationId
    );

    if (
      !recommendation ||
      recommendation.status !== 'ACCEPTED'
    ) {
      return;
    }

    const actionId = recommendation.improvement_action_id;

    if (
      actionId === null ||
      !Number.isSafeInteger(actionId) ||
      actionId <= 0
    ) {
      return;
    }

    void this.router.navigate(
      [
        '/user/improvement/plan',
        context.evaluationId
      ],
      {
        queryParams: { actionId }
      }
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
