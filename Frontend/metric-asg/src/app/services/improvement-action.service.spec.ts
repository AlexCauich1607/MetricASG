
import { TestBed } from '@angular/core/testing';
import {
  provideHttpClient,
  withInterceptorsFromDi
} from '@angular/common/http';
import {
  HttpTestingController,
  provideHttpClientTesting
} from '@angular/common/http/testing';
import { ImprovementProgress } from '../models/improvement_progress';
import { ImprovementActionService } from './improvement-action.service';
import {
  ImprovementAction,
  ImprovementActionCreate
} from '../models/improvement_action';

describe('ImprovementActionService', () => {
  let service: ImprovementActionService;
  let httpMock: HttpTestingController;

  const evaluationId = 10;
  const actionId = 5;
  const baseUrl =
    `http://localhost:8000/api/evaluations/${evaluationId}/improvement-actions`;

  const action: ImprovementAction = {
    id: actionId,
    evaluation_id: evaluationId,
    indicator_id: null,
    ai_recommendation_id: null,
    title: 'Optimización energética',
    gap_description: 'Consumo energético elevado',
    description: 'Implementar iluminación LED',
    priority: 'HIGH',
    responsible: 'Operaciones',
    target_date: '2026-12-15',
    status: 'PENDING',
    created_at: '2026-11-03T12:00:00Z',
    updated_at: '2026-11-03T12:00:00Z'
  };

  beforeEach(() => {
    TestBed.configureTestingModule({
      providers: [
        ImprovementActionService,
        provideHttpClient(withInterceptorsFromDi()),
        provideHttpClientTesting()
      ]
    });

    service = TestBed.inject(ImprovementActionService);
    httpMock = TestBed.inject(HttpTestingController);
  });

  afterEach(() => {
    httpMock.verify();
  });

  it('should create an improvement action', () => {
    const payload: ImprovementActionCreate = {
      title: 'Optimización energética',
      gap_description: action.gap_description,
      description: action.description,
      priority: action.priority,
      responsible: action.responsible,
      target_date: action.target_date
    };

    service.createAction(evaluationId, payload).subscribe(result => {
      expect(result).toEqual(action);
    });

    const request = httpMock.expectOne(baseUrl);

    expect(request.request.method).toBe('POST');
    expect(request.request.body).toEqual(payload);

    request.flush(action);
  });

  it('should list improvement actions', () => {
    service.getActions(evaluationId).subscribe(result => {
      expect(result).toEqual([action]);
    });

    const request = httpMock.expectOne(baseUrl);

    expect(request.request.method).toBe('GET');

    request.flush([action]);
  });

  it('should get an improvement action', () => {
    service.getAction(evaluationId, actionId).subscribe(result => {
      expect(result).toEqual(action);
    });

    const request = httpMock.expectOne(`${baseUrl}/${actionId}`);

    expect(request.request.method).toBe('GET');

    request.flush(action);
  });

  it('should update an improvement action', () => {
    const payload = {
      status: 'IN_PROGRESS' as const
    };

    service.updateAction(
      evaluationId,
      actionId,
      payload
    ).subscribe(result => {
      expect(result.status).toBe('IN_PROGRESS');
    });

    const request = httpMock.expectOne(`${baseUrl}/${actionId}`);

    expect(request.request.method).toBe('PATCH');
    expect(request.request.body).toEqual(payload);

    request.flush({
      ...action,
      status: 'IN_PROGRESS'
    });
  });

  it('should delete an improvement action', () => {
    service.deleteAction(evaluationId, actionId).subscribe(result => {
      expect(result).toBeNull();
    });

    const request = httpMock.expectOne(`${baseUrl}/${actionId}`);

    expect(request.request.method).toBe('DELETE');

    request.flush(null, {
      status: 204,
      statusText: 'No Content'
    });
  });

  it('should get improvement progress metrics', () => {
    const progress: ImprovementProgress = {
      evaluation_id: evaluationId,
      total: 5,
      pending: 1,
      in_progress: 1,
      completed: 2,
      cancelled: 1,
      progress_percentage: 50.0
    };

    service.getProgressMetrics(evaluationId).subscribe(result => {
      expect(result).toEqual(progress);
    });

    const request = httpMock.expectOne(`${baseUrl}/progress`);

    expect(request.request.method).toBe('GET');

    request.flush(progress);
  });


  describe('AI recommendation origin contract', () => {
    const recommendationId = 31;

    const linkedAction: ImprovementAction = {
      ...action,
      id: 17,
      ai_recommendation_id: recommendationId
    };

    function manualPayload(): ImprovementActionCreate {
      return {
        indicator_id: null,
        title: action.title,
        gap_description: action.gap_description,
        description: action.description,
        priority: action.priority,
        responsible: action.responsible,
        target_date: action.target_date
      };
    }

    it('should return null origin for a manually created action', () => {
      const received = jasmine.createSpy('received');

      service.createAction(
        evaluationId,
        manualPayload()
      ).subscribe(received);

      const request = httpMock.expectOne(baseUrl);

      expect(request.request.method).toBe('POST');

      request.flush({
        ...action,
        ai_recommendation_id: null
      }, {
        status: 201,
        statusText: 'Created'
      });

      expect(received).toHaveBeenCalledOnceWith(
        jasmine.objectContaining({
          id: action.id,
          ai_recommendation_id: null
        })
      );
    });

    it('should preserve mixed origins when listing actions', () => {
      const received = jasmine.createSpy('received');

      service.getActions(
        evaluationId
      ).subscribe(received);

      const request = httpMock.expectOne(baseUrl);

      expect(request.request.method).toBe('GET');

      request.flush([action, linkedAction]);

      expect(received).toHaveBeenCalledOnceWith([
        action,
        linkedAction
      ]);
    });

    it('should preserve the AI origin in action details', () => {
      const received = jasmine.createSpy('received');

      service.getAction(
        evaluationId,
        linkedAction.id
      ).subscribe(received);

      const request = httpMock.expectOne(
        `${baseUrl}/${linkedAction.id}`
      );

      expect(request.request.method).toBe('GET');

      request.flush(linkedAction);

      expect(received).toHaveBeenCalledOnceWith(
        linkedAction
      );
    });

    it('should preserve the AI origin after updating an action', () => {
      const received = jasmine.createSpy('received');

      const payload = {
        description: 'Updated implementation plan',
        priority: 'LOW' as const
      };

      const updated: ImprovementAction = {
        ...linkedAction,
        ...payload
      };

      service.updateAction(
        evaluationId,
        linkedAction.id,
        payload
      ).subscribe(received);

      const request = httpMock.expectOne(
        `${baseUrl}/${linkedAction.id}`
      );

      expect(request.request.method).toBe('PATCH');
      expect(request.request.body).toEqual(payload);

      request.flush(updated);

      expect(received).toHaveBeenCalledOnceWith(
        updated
      );
    });

    it('should preserve the AI origin when cancelling an action', () => {
      const received = jasmine.createSpy('received');

      const payload = {
        status: 'CANCELLED' as const
      };

      service.updateAction(
        evaluationId,
        linkedAction.id,
        payload
      ).subscribe(received);

      const request = httpMock.expectOne(
        `${baseUrl}/${linkedAction.id}`
      );

      expect(request.request.method).toBe('PATCH');
      expect(request.request.body).toEqual(payload);

      request.flush({
        ...linkedAction,
        status: 'CANCELLED'
      });

      expect(received).toHaveBeenCalledOnceWith(
        jasmine.objectContaining({
          status: 'CANCELLED',
          ai_recommendation_id: recommendationId
        })
      );
    });

    it('should omit the AI origin from manual creation requests', () => {
      const payload = manualPayload();

      service.createAction(
        evaluationId,
        payload
      ).subscribe();

      const request = httpMock.expectOne(baseUrl);

      expect(request.request.method).toBe('POST');

      expect(request.request.body).toEqual(payload);

      expect(
        Object.prototype.hasOwnProperty.call(
          request.request.body,
          'ai_recommendation_id'
        )
      ).toBeFalse();

      request.flush(action, {
        status: 201,
        statusText: 'Created'
      });
    });

    it('should omit the AI origin from action update requests', () => {
      const payload = {
        title: 'Updated action title'
      };

      service.updateAction(
        evaluationId,
        linkedAction.id,
        payload
      ).subscribe();

      const request = httpMock.expectOne(
        `${baseUrl}/${linkedAction.id}`
      );

      expect(request.request.method).toBe('PATCH');

      expect(request.request.body).toEqual(payload);

      expect(
        Object.prototype.hasOwnProperty.call(
          request.request.body,
          'ai_recommendation_id'
        )
      ).toBeFalse();

      request.flush({
        ...linkedAction,
        ...payload
      });
    });

    it('should propagate the specific linked action deletion conflict', () => {
      const success = jasmine.createSpy('success');

      const failure = jasmine.createSpy('failure');

      const detail =
        'Improvement action linked to an AI recommendation cannot be deleted';

      service.deleteAction(
        evaluationId,
        linkedAction.id
      ).subscribe({
        next: success,
        error: failure
      });

      const request = httpMock.expectOne(
        `${baseUrl}/${linkedAction.id}`
      );

      expect(request.request.method).toBe('DELETE');

      request.flush(
        { detail },
        {
          status: 409,
          statusText: 'Conflict'
        }
      );

      expect(success).not.toHaveBeenCalled();

      expect(failure).toHaveBeenCalledOnceWith(
        jasmine.objectContaining({
          status: 409,
          error: { detail }
        })
      );
    });
  });


});
