import {
  ChangeDetectionStrategy,
  Component,
  input,
  output
} from '@angular/core';

import {
  AIRecommendation,
  AIRecommendationReviewRequest
} from '../../../../models/ai_recommendation';

import {
  AIRecommendationReviewComponent
} from './recommendation-review/recommendation-review.component';

interface AIReviewContextView {
  companyId: number;
  evaluationId: number;
}

interface AIReviewSubmission {
  context: AIReviewContextView;
  payload: AIRecommendationReviewRequest;
}

interface AIActionNavigationRequest {
  context: AIReviewContextView;
  recommendationId: number;
}

interface AIRecommendationSummary {
  total: number;
  pending: number;
  accepted: number;
  rejected: number;
}

interface AIGenerationFeedbackView {
  status: 'success' | 'error';
  message: string;
}

interface AIReviewFeedbackView extends AIGenerationFeedbackView {
  context: AIReviewContextView;
  recommendationId: number;
}

interface AIReviewFeedbackDismissal {
  context: AIReviewContextView;
  recommendationId: number;
}

type AIRecommendationLoadStatus =
  | 'idle'
  | 'loading'
  | 'ready'
  | 'empty'
  | 'error';

@Component({
  selector: 'app-ai-recommendations',
  standalone: true,
  imports: [AIRecommendationReviewComponent],
  templateUrl: './ai-recommendations.component.html',
  styleUrl: './ai-recommendations.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush
})
export class AIRecommendationsComponent {
  readonly status =
    input.required<AIRecommendationLoadStatus>();

  readonly aiRecommendations =
    input.required<AIRecommendation[]>();

  readonly aiSummary =
    input.required<AIRecommendationSummary>();

  readonly canGenerateRecommendations =
    input.required<boolean>();

  readonly isGeneratingRecommendations =
    input.required<boolean>();

  readonly generationFeedback =
    input.required<AIGenerationFeedbackView | null>();

  readonly reviewContext =
    input.required<AIReviewContextView | null>();

  readonly canReviewRecommendations = input.required<boolean>();

  readonly isReviewingRecommendations = input.required<boolean>();

  readonly reviewingRecommendationId =
    input.required<number | null>();

  readonly reviewFeedback =
    input.required<AIReviewFeedbackView | null>();

  readonly reviewFeedbackDismissed =
    output<AIReviewFeedbackDismissal>();

  reviewErrorFor(recommendationId: number): string | null {
    const feedback = this.reviewFeedback();

    return (
      feedback?.status === 'error' &&
      feedback.context === this.reviewContext() &&
      feedback.recommendationId === recommendationId
    ) ? feedback.message : null;
  }

  dismissReviewError(recommendationId: number): void {
    const context = this.reviewContext();

    if (context !== null) {
      this.reviewFeedbackDismissed.emit({
        context,
        recommendationId
      });
    }
  }

  readonly reviewRequested = output<AIReviewSubmission>();

  requestReview(payload: AIRecommendationReviewRequest): void {
    const context = this.reviewContext();

    if (
      context === null ||
      !this.canReviewRecommendations()
    ) {
      return;
    }

    this.reviewRequested.emit({
      context,
      payload
    });
  }

  readonly actionRequested =
    output<AIActionNavigationRequest>();

  canOpenRecommendationAction(
    recommendation: AIRecommendation
  ): boolean {
    const actionId = recommendation.improvement_action_id;

    return (
      this.status() === 'ready' &&
      this.reviewContext() !== null &&
      this.canReviewRecommendations() &&
      recommendation.status === 'ACCEPTED' &&
      Number.isSafeInteger(recommendation.id) &&
      recommendation.id > 0 &&
      actionId !== null &&
      Number.isSafeInteger(actionId) &&
      actionId > 0
    );
  }

  requestActionNavigation(
    recommendation: AIRecommendation
  ): void {
    const context = this.reviewContext();

    if (
      context === null ||
      !this.canOpenRecommendationAction(recommendation)
    ) {
      return;
    }

    const current = this.aiRecommendations().find(
      item => item.id === recommendation.id
    );

    if (
      current !== recommendation ||
      !this.canOpenRecommendationAction(current)
    ) {
      return;
    }

    this.actionRequested.emit({
      context,
      recommendationId: current.id
    });
  }

  readonly generateRequested = output<void>();

  readonly retryRequested = output<void>();
}
