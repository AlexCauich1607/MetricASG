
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

@Component({
  selector: 'app-feedback',
  standalone: true,

  imports: [
    DatePipe,
    FeedbackCardComponent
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
