import {
  ChangeDetectionStrategy,
  Component,
  input,
  output
} from '@angular/core';

import { AIRecommendation } from
  '../../../../models/ai_recommendation';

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

type AIRecommendationLoadStatus =
  | 'idle'
  | 'loading'
  | 'ready'
  | 'empty'
  | 'error';

@Component({
  selector: 'app-ai-recommendations',
  standalone: true,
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

  readonly generateRequested = output<void>();

  readonly retryRequested = output<void>();
}
