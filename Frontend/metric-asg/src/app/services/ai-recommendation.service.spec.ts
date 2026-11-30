import { TestBed } from '@angular/core/testing';
import {
  provideHttpClient,
  withInterceptorsFromDi,
  HttpErrorResponse
} from '@angular/common/http';
import {
  HttpTestingController,
  provideHttpClientTesting
} from '@angular/common/http/testing';

import {
  AIRecommendation,
  AIRecommendationProposal,
  AIRecommendationAcceptRequest,
  AIRecommendationRejectRequest,
  AIRecommendationGenerationResponse,
  AIRecommendationListResponse,
  AIRecommendationReviewResult
} from '../models/ai_recommendation';

import {
  AIRecommendationService
} from './ai-recommendation.service';

describe('AIRecommendationService', () => {
  let service: AIRecommendationService;
  let httpMock: HttpTestingController;

  const evaluationId = 10;

  const baseUrl =
    `http://localhost:8000/api/evaluations/${evaluationId}/ai-recommendations`;

  const proposal: AIRecommendationProposal = {
    id: 25,
    indicator_id: 8,
    gap_description: 'Elevated energy consumption',
    title: 'Energy monitoring',
    description: 'Register monthly consumption',
    justification: 'Addresses an environmental gap',
    priority: 'HIGH',
    status: 'PENDING'
  };

  const recommendation: AIRecommendation = {
    ...proposal,
    reviewed_by: null,
    reviewed_at: null,
    improvement_action_id: null
  };

  beforeEach(() => {
    TestBed.configureTestingModule({
      providers: [
        AIRecommendationService,
        provideHttpClient(withInterceptorsFromDi()),
        provideHttpClientTesting()
      ]
    });

    service = TestBed.inject(AIRecommendationService);
    httpMock = TestBed.inject(HttpTestingController);
  });

  afterEach(() => {
    httpMock.verify();
  });

  it('should create the service', () => {
    expect(service).toBeTruthy();
  });

  it('should list persisted recommendations', () => {
    const response: AIRecommendationListResponse = {
      evaluation_id: evaluationId,
      recommendations: [recommendation]
    };

    service.getRecommendations(evaluationId)
      .subscribe(result => {
        expect(result).toEqual(response);
      });

    const request = httpMock.expectOne(baseUrl);

    expect(request.request.method).toBe('GET');

    request.flush(response);
  });

  it('should handle an empty recommendation list', () => {
    service.getRecommendations(evaluationId)
      .subscribe(result => {
        expect(result.recommendations).toEqual([]);
      });

    const request = httpMock.expectOne(baseUrl);

    request.flush({
      evaluation_id: evaluationId,
      recommendations: []
    });
  });

  it('should generate recommendations without a client context', () => {
    const response: AIRecommendationGenerationResponse = {
      evaluation_id: evaluationId,
      generated_by_ai: true,
      requires_human_approval: true,
      recommendations: [proposal]
    };

    service.generateRecommendations(evaluationId)
      .subscribe(result => {
        expect(result).toEqual(response);
        expect(result.recommendations[0].status).toBe('PENDING');
      });

    const request = httpMock.expectOne(baseUrl);

    expect(request.request.method).toBe('POST');
    expect(request.request.body).toBeNull();

    request.flush(response);
  });

  it('should accept a recommendation with human edits', () => {
    const payload: AIRecommendationAcceptRequest = {
      decision: 'ACCEPT',
      recommendation_id: recommendation.id,
      description: 'Register weekly consumption',
      priority: 'MEDIUM',
      responsible: 'ASG Coordinator',
      target_date: '2026-12-15'
    };

    const accepted: AIRecommendationReviewResult = {
      id: recommendation.id,
      status: 'ACCEPTED',
      reviewed_by: 5,
      reviewed_at: '2026-11-29T12:00:00Z',
      improvement_action_id: 42
    };

    service.reviewRecommendation(evaluationId, payload)
      .subscribe(result => {
        expect(result.evaluation_id).toBe(evaluationId);
        expect(result.recommendation).toEqual(accepted);
        expect(result.recommendation.improvement_action_id).toBe(42);
      });

    const request = httpMock.expectOne(`${baseUrl}/review`);

    expect(request.request.method).toBe('POST');
    expect(request.request.body).toEqual(payload);

    request.flush({
      evaluation_id: evaluationId,
      recommendation: accepted
    });
  });

  it('should reject a recommendation without action fields', () => {
    const payload: AIRecommendationRejectRequest = {
      decision: 'REJECT',
      recommendation_id: recommendation.id
    };

    service.reviewRecommendation(evaluationId, payload)
      .subscribe(result => {
        expect(result.evaluation_id).toBe(evaluationId);
        expect(result.recommendation.id).toBe(recommendation.id);
        expect(result.recommendation.status).toBe('REJECTED');
        expect(result.recommendation.improvement_action_id).toBeNull();
      });

    const request = httpMock.expectOne(`${baseUrl}/review`);

    expect(request.request.method).toBe('POST');
    expect(request.request.body).toEqual(payload);

    request.flush({
      evaluation_id: evaluationId,
      recommendation: {
        id: recommendation.id,
        status: 'REJECTED',
        reviewed_by: 5,
        reviewed_at: '2026-11-29T12:00:00Z',
        improvement_action_id: null
      }
    });
  });

  it('should propagate forbidden access errors', () => {
    service.getRecommendations(evaluationId)
      .subscribe({
        next: () => fail('Expected an HTTP error'),
        error: (error: HttpErrorResponse) => {
          expect(error.status).toBe(403);
        }
      });

    const request = httpMock.expectOne(baseUrl);

    request.flush(
      { detail: 'Forbidden' },
      { status: 403, statusText: 'Forbidden' }
    );
  });

  it('should propagate unavailable AI generation errors', () => {
    service.generateRecommendations(evaluationId)
      .subscribe({
        next: () => fail('Expected an HTTP error'),
        error: (error: HttpErrorResponse) => {
          expect(error.status).toBe(503);
          expect(error.error.detail)
            .toBe('AI recommendations are not available');
        }
      });

    const request = httpMock.expectOne(baseUrl);

    request.flush(
      { detail: 'AI recommendations are not available' },
      { status: 503, statusText: 'Service Unavailable' }
    );
  });

  it('should propagate invalid AI response errors', () => {
    service.generateRecommendations(evaluationId)
      .subscribe({
        next: () => fail('Expected an HTTP error'),
        error: (error: HttpErrorResponse) => {
          expect(error.status).toBe(422);
        }
      });

    const request = httpMock.expectOne(baseUrl);

    request.flush(
      { detail: 'Invalid AI recommendation response' },
      { status: 422, statusText: 'Unprocessable Entity' }
    );
  });

  it('should propagate duplicate review conflicts', () => {
    service.reviewRecommendation(evaluationId, {
      decision: 'REJECT',
      recommendation_id: recommendation.id
    }).subscribe({
      next: () => fail('Expected an HTTP error'),
      error: (error: HttpErrorResponse) => {
        expect(error.status).toBe(409);
        expect(error.error.detail)
          .toBe('AI recommendation already reviewed');
      }
    });

    const request = httpMock.expectOne(`${baseUrl}/review`);

    request.flush(
      { detail: 'AI recommendation already reviewed' },
      { status: 409, statusText: 'Conflict' }
    );
  });

  it('should scope recommendations to the supplied evaluation', () => {
    const anotherEvaluationId = 99;

    service.getRecommendations(anotherEvaluationId)
      .subscribe(result => {
        expect(result.evaluation_id).toBe(anotherEvaluationId);
      });

    const request = httpMock.expectOne(
      `http://localhost:8000/api/evaluations/${anotherEvaluationId}/ai-recommendations`
    );

    expect(request.request.method).toBe('GET');

    request.flush({
      evaluation_id: anotherEvaluationId,
      recommendations: []
    });
  });
});
