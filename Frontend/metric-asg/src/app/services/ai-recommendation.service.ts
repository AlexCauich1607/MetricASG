import { HttpClient } from '@angular/common/http';
import { Injectable } from '@angular/core';
import { Observable } from 'rxjs';

import {
  AIRecommendationGenerationResponse,
  AIRecommendationListResponse,
  AIRecommendationReviewRequest,
  AIRecommendationReviewResponse
} from '../models/ai_recommendation';

@Injectable({
  providedIn: 'root'
})
export class AIRecommendationService {
  private readonly baseUrl =
    'http://localhost:8000/api/evaluations';

  constructor(private http: HttpClient) { }

  private recommendationsUrl(evaluationId: number): string {
    return `${this.baseUrl}/${evaluationId}/ai-recommendations`;
  }

  getRecommendations(
    evaluationId: number
  ): Observable<AIRecommendationListResponse> {
    return this.http.get<AIRecommendationListResponse>(
      this.recommendationsUrl(evaluationId)
    );
  }

  generateRecommendations(
    evaluationId: number
  ): Observable<AIRecommendationGenerationResponse> {
    return this.http.post<AIRecommendationGenerationResponse>(
      this.recommendationsUrl(evaluationId),
      null
    );
  }

  reviewRecommendation(
    evaluationId: number,
    payload: AIRecommendationReviewRequest
  ): Observable<AIRecommendationReviewResponse> {
    return this.http.post<AIRecommendationReviewResponse>(
      `${this.recommendationsUrl(evaluationId)}/review`,
      payload
    );
  }
}
