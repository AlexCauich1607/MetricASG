import { ImprovementPriority } from './improvement_action';

export type AIRecommendationStatus =
  | 'PENDING'
  | 'ACCEPTED'
  | 'REJECTED';

export interface AIRecommendationProposal {
  id: number;
  indicator_id: number | null;
  gap_description: string;
  title: string;
  description: string;
  justification: string;
  priority: ImprovementPriority;
  status: AIRecommendationStatus;
}

export interface AIRecommendation
  extends AIRecommendationProposal {
  reviewed_by: number | null;
  reviewed_at: string | null;
  improvement_action_id: number | null;
}

export interface AIRecommendationGenerationResponse {
  evaluation_id: number;
  generated_by_ai: boolean;
  requires_human_approval: boolean;
  recommendations: AIRecommendationProposal[];
}

export interface AIRecommendationListResponse {
  evaluation_id: number;
  recommendations: AIRecommendation[];
}

export interface AIRecommendationAcceptRequest {
  decision: 'ACCEPT';
  recommendation_id: number;
  responsible: string;
  target_date: string;
  description?: string | null;
  priority?: ImprovementPriority | null;
}

export interface AIRecommendationRejectRequest {
  decision: 'REJECT';
  recommendation_id: number;
  description?: never;
  priority?: never;
  responsible?: never;
  target_date?: never;
}

export type AIRecommendationReviewRequest =
  | AIRecommendationAcceptRequest
  | AIRecommendationRejectRequest;

export interface AIRecommendationReviewResult {
  id: number;
  status: AIRecommendationStatus;
  reviewed_by: number | null;
  reviewed_at: string | null;
  improvement_action_id: number | null;
}

export interface AIRecommendationReviewResponse {
  evaluation_id: number;
  recommendation: AIRecommendationReviewResult;
}
