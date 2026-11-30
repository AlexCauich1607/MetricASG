
import {
  ComponentFixture,
  TestBed
} from '@angular/core/testing';

import { signal } from '@angular/core';
import { Router } from '@angular/router';
import { HttpErrorResponse } from '@angular/common/http';

import {
  of,
  Subject,
  throwError
} from 'rxjs';

import { FeedbackComponent } from './feedback.component';

import { EvaluationService } from
  '../../../services/evaluation.service';

import { CompanyContextService } from
  '../../../services/company-context.service';

import { ResultEvaluation } from
  '../../../models/evaluation_result';

import {
  AIRecommendation,
  AIRecommendationListResponse,
  AIRecommendationGenerationResponse,
  AIRecommendationReviewResponse,
  AIRecommendationAcceptRequest
} from '../../../models/ai_recommendation';

import { AIRecommendationService } from
  '../../../services/ai-recommendation.service';

describe('FeedbackComponent', () => {

  let component: FeedbackComponent;
  let fixture: ComponentFixture<FeedbackComponent>;

  let evaluationService:
    jasmine.SpyObj<EvaluationService>;

  let router: jasmine.SpyObj<Router>;

  let aiService: jasmine.SpyObj<AIRecommendationService>;

  let selectedRole: ReturnType<typeof signal<
    'COMPANY_ADMIN' | 'ASG_MANAGER' | 'COLLABORATOR' | null
  >>;

  const aiRecommendation: AIRecommendation = {
    id: 25,
    indicator_id: null,
    title: 'Energy monitoring',
    gap_description: 'Energy consumption',
    description: 'Register monthly consumption',
    justification: 'Addresses an environmental gap',
    priority: 'HIGH',
    status: 'PENDING',
    reviewed_by: null,
    reviewed_at: null,
    improvement_action_id: null
  };

  let selectedCompanyId:
    ReturnType<typeof signal<number | null>>;

  const companyAResults: ResultEvaluation = {
    evaluation_id: 10,
    date: '2026-11-02T12:00:00',
    global_score: 8.5,
    global_maturity_level: 'Avanzado',
    ambits: []
  };

  const companyBResults: ResultEvaluation = {
    evaluation_id: 20,
    date: '2026-11-15T12:00:00',
    global_score: 9.2,
    global_maturity_level: 'Avanzado',
    ambits: []
  };

  beforeEach(async () => {

    selectedCompanyId =
      signal<number | null>(null);

    selectedRole = signal<
      'COMPANY_ADMIN' | 'ASG_MANAGER' | 'COLLABORATOR' | null
    >('COMPANY_ADMIN');

    aiService = jasmine.createSpyObj<AIRecommendationService>(
      'AIRecommendationService',
      [
        'getRecommendations',
        'generateRecommendations',
        'reviewRecommendation'
      ]
    );

    aiService.getRecommendations.and.callFake(
      evaluationId => of({
        evaluation_id: evaluationId,
        recommendations: []
      })
    );

    evaluationService =
      jasmine.createSpyObj<EvaluationService>(
        'EvaluationService',
        ['getLastEvaluationResult']
      );

    evaluationService.getLastEvaluationResult
      .and.returnValue(of(companyAResults));

    router = jasmine.createSpyObj<Router>(
      'Router',
      ['navigate']
    );

    router.navigate.and.returnValue(
      Promise.resolve(true)
    );

    await TestBed.configureTestingModule({

      imports: [
        FeedbackComponent
      ],

      providers: [
        {
          provide: EvaluationService,
          useValue: evaluationService
        },
        {
          provide: CompanyContextService,
          useValue: {
            selectedCompanyId,
            selectedRole
          }
        },
        {
          provide: AIRecommendationService,
          useValue: aiService
        },
        {
          provide: Router,
          useValue: router
        }
      ]

    }).compileComponents();

    fixture = TestBed.createComponent(
      FeedbackComponent
    );

    component = fixture.componentInstance;

    fixture.detectChanges();

  });

  async function selectCompany(
    companyId: number | null
  ): Promise<void> {

    selectedCompanyId.set(companyId);

    fixture.detectChanges();

    await fixture.whenStable();

    fixture.detectChanges();

  }

  // Creación del componente.

  it('should create', () => {

    expect(component).toBeTruthy();

  });

  // Contexto empresarial.

  it('should not request results without a selected company', async () => {

    await fixture.whenStable();

    expect(
      evaluationService.getLastEvaluationResult
    ).not.toHaveBeenCalled();

    expect(component.results()).toBeNull();

    expect(
      component.state().status
    ).toBe('empty');

  });

  it('should reload results when the selected company changes', async () => {

    evaluationService.getLastEvaluationResult
      .and.returnValues(
        of(companyAResults),
        of(companyBResults)
      );

    await selectCompany(3);

    expect(component.results())
      .toEqual(companyAResults);

    await selectCompany(7);

    expect(component.results())
      .toEqual(companyBResults);

    expect(
      evaluationService.getLastEvaluationResult
    ).toHaveBeenCalledTimes(2);

  });

  it('should clear previous results when switching companies', async () => {

    const pendingRequest =
      new Subject<ResultEvaluation>();

    evaluationService.getLastEvaluationResult
      .and.returnValues(
        of(companyAResults),
        pendingRequest.asObservable()
      );

    await selectCompany(3);

    expect(component.results())
      .toEqual(companyAResults);

    selectedCompanyId.set(7);

    // El contexto anterior se oculta inmediatamente.
    expect(component.results()).toBeNull();

    fixture.detectChanges();

    await fixture.whenStable();

    expect(component.results()).toBeNull();

    expect(
      component.state().status
    ).toBe('loading');

    pendingRequest.next(companyBResults);

    expect(
      component.results()?.evaluation_id
    ).toBe(20);

    expect(
      component.state().status
    ).toBe('ready');

  });

  it('should ignore pending results from the previous company', async () => {

    const previousRequest =
      new Subject<ResultEvaluation>();

    evaluationService.getLastEvaluationResult
      .and.returnValues(
        previousRequest.asObservable(),
        of(companyBResults)
      );

    await selectCompany(3);

    await selectCompany(7);

    previousRequest.next(companyAResults);

    expect(component.results())
      .toEqual(companyBResults);

  });

  it('should clear results when the selected company is removed', async () => {

    await selectCompany(3);

    expect(component.results())
      .toEqual(companyAResults);

    await selectCompany(null);

    expect(component.results()).toBeNull();

    expect(
      component.state().status
    ).toBe('empty');

    expect(component.canOpenPlan()).toBeFalse();

  });

  // Estados de interfaz.

  it('should show a loading state while requesting results', async () => {

    const pendingRequest =
      new Subject<ResultEvaluation>();

    evaluationService.getLastEvaluationResult
      .and.returnValue(
        pendingRequest.asObservable()
      );

    await selectCompany(3);

    expect(
      component.state().status
    ).toBe('loading');

    expect(
      fixture.nativeElement.querySelector(
        '.feedback-skeleton'
      )
    ).not.toBeNull();

    pendingRequest.next(companyAResults);

    fixture.detectChanges();

    expect(
      component.state().status
    ).toBe('ready');

    expect(
      fixture.nativeElement.querySelector(
        '.feedback-skeleton'
      )
    ).toBeNull();

  });

  it('should show an empty state when no evaluation exists', async () => {

    evaluationService.getLastEvaluationResult
      .and.returnValue(
        throwError(() =>
          new HttpErrorResponse({
            status: 404,
            statusText: 'Not Found'
          })
        )
      );

    await selectCompany(3);

    expect(
      component.state().status
    ).toBe('empty');

    expect(component.results()).toBeNull();

    expect(
      fixture.nativeElement.textContent
    ).toContain(
      'Aún no hay recomendaciones disponibles'
    );

  });

  it('should show an error state when the request fails', async () => {

    spyOn(console, 'error');

    evaluationService.getLastEvaluationResult
      .and.returnValue(
        throwError(() =>
          new HttpErrorResponse({
            status: 500,
            statusText: 'Internal Server Error'
          })
        )
      );

    await selectCompany(3);

    expect(
      component.state().status
    ).toBe('error');

    expect(component.results()).toBeNull();

    expect(
      fixture.nativeElement.textContent
    ).toContain(
      'No pudimos cargar las recomendaciones'
    );

  });

  it('should retry after a failed request', async () => {

    spyOn(console, 'error');

    evaluationService.getLastEvaluationResult
      .and.returnValues(
        throwError(() =>
          new HttpErrorResponse({
            status: 500
          })
        ),
        of(companyAResults)
      );

    await selectCompany(3);

    expect(
      component.state().status
    ).toBe('error');

    component.retry();

    fixture.detectChanges();

    await fixture.whenStable();

    fixture.detectChanges();

    expect(
      component.state().status
    ).toBe('ready');

    expect(component.results())
      .toEqual(companyAResults);

    expect(
      evaluationService.getLastEvaluationResult
    ).toHaveBeenCalledTimes(2);

  });

  it('should show an empty recommendation section when no ambits exist', async () => {

    await selectCompany(3);

    expect(
      component.state().status
    ).toBe('ready');

    expect(
      fixture.nativeElement.textContent
    ).toContain(
      'No hay recomendaciones por ámbito'
    );

  });

  // Navegación contextual.

  it('should navigate to the plan of the current evaluation', async () => {

    await selectCompany(3);

    expect(component.canOpenPlan()).toBeTrue();

    component.openPlan();

    expect(router.navigate)
      .toHaveBeenCalledWith([
        '/user/improvement/plan',
        10
      ]);

  });

  it('should not open a plan without results', async () => {

    await fixture.whenStable();

    expect(component.canOpenPlan()).toBeFalse();

    component.openPlan();

    expect(router.navigate)
      .not.toHaveBeenCalled();

  });

  it('should reject an invalid evaluation ID', async () => {

    evaluationService.getLastEvaluationResult
      .and.returnValue(
        of({
          ...companyAResults,
          evaluation_id: 0
        })
      );

    await selectCompany(3);

    expect(component.canOpenPlan()).toBeFalse();

    component.openPlan();

    expect(router.navigate)
      .not.toHaveBeenCalled();

  });

  it('should not open a plan belonging to the previous company', async () => {

    await selectCompany(3);

    selectedCompanyId.set(7);

    expect(component.canOpenPlan()).toBeFalse();

    component.openPlan();

    expect(router.navigate)
      .not.toHaveBeenCalled();

  });

  it('should navigate to the user home page', () => {

    component.goToHome();

    expect(router.navigate)
      .toHaveBeenCalledWith([
        '/user/home'
      ]);

  });


  // HU-060C: persisted AI recommendations.

  it('should not request AI recommendations without a company', async () => {
    await fixture.whenStable();

    expect(aiService.getRecommendations).not.toHaveBeenCalled();
    expect(component.aiState().status).toBe('idle');
  });

  it('should query persisted AI recommendations for the current evaluation', async () => {
    aiService.getRecommendations.and.returnValue(of({
      evaluation_id: 10,
      recommendations: [aiRecommendation]
    }));

    await selectCompany(3);

    expect(aiService.getRecommendations).toHaveBeenCalledOnceWith(10);
    expect(component.aiState().status).toBe('ready');
    expect(component.aiRecommendations()).toEqual([aiRecommendation]);

    expect(fixture.nativeElement.textContent)
      .toContain(aiRecommendation.title);

    expect(aiService.generateRecommendations).not.toHaveBeenCalled();
    expect(aiService.reviewRecommendation).not.toHaveBeenCalled();
  });

  it('should show an empty AI recommendation list', async () => {
    await selectCompany(3);

    expect(component.aiState().status).toBe('empty');
    expect(component.aiRecommendations()).toEqual([]);
  });

  it('should allow ASG managers to query AI recommendations', async () => {
    selectedRole.set('ASG_MANAGER');

    await selectCompany(3);

    expect(aiService.getRecommendations).toHaveBeenCalledOnceWith(10);
  });

  it('should not query AI recommendations for collaborators', async () => {
    selectedRole.set('COLLABORATOR');

    await selectCompany(3);

    expect(aiService.getRecommendations).not.toHaveBeenCalled();
    expect(component.aiState().status).toBe('idle');
    expect(component.results()).toEqual(companyAResults);
  });

  it('should not query AI recommendations with an unresolved role', async () => {
    selectedRole.set(null);

    await selectCompany(3);

    expect(aiService.getRecommendations).not.toHaveBeenCalled();
  });

  it('should not query AI recommendations for an invalid evaluation', async () => {
    evaluationService.getLastEvaluationResult.and.returnValue(of({
      ...companyAResults,
      evaluation_id: 0
    }));

    await selectCompany(3);

    expect(aiService.getRecommendations).not.toHaveBeenCalled();
  });

  it('should preserve conventional results when the AI query fails', async () => {
    aiService.getRecommendations.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 500 }))
    );

    await selectCompany(3);

    expect(component.aiState().status).toBe('error');
    expect(component.state().status).toBe('ready');
    expect(component.results()).toEqual(companyAResults);
  });

  it('should retry only the AI recommendation query', async () => {
    aiService.getRecommendations.and.returnValues(
      throwError(() => new HttpErrorResponse({ status: 503 })),
      of({
        evaluation_id: 10,
        recommendations: [aiRecommendation]
      })
    );

    await selectCompany(3);

    expect(component.aiState().status).toBe('error');

    component.retryAIRecommendations();

    fixture.detectChanges();
    await fixture.whenStable();
    fixture.detectChanges();

    expect(component.aiState().status).toBe('ready');
    expect(aiService.getRecommendations).toHaveBeenCalledTimes(2);
    expect(evaluationService.getLastEvaluationResult)
      .toHaveBeenCalledTimes(1);
    expect(aiService.generateRecommendations).not.toHaveBeenCalled();
  });

  it('should clear AI recommendations immediately when switching companies', async () => {
    evaluationService.getLastEvaluationResult.and.returnValues(
      of(companyAResults),
      of(companyBResults)
    );

    aiService.getRecommendations.and.returnValues(
      of({
        evaluation_id: 10,
        recommendations: [aiRecommendation]
      }),
      of({
        evaluation_id: 20,
        recommendations: []
      })
    );

    await selectCompany(3);

    expect(component.aiRecommendations().length).toBe(1);

    selectedCompanyId.set(7);

    expect(component.aiRecommendations()).toEqual([]);

    await selectCompany(7);

    expect(aiService.getRecommendations).toHaveBeenCalledWith(20);
    expect(component.aiState().status).toBe('empty');
  });

  it('should ignore delayed AI responses from a previous company', async () => {
    const previous = new Subject<AIRecommendationListResponse>();

    evaluationService.getLastEvaluationResult.and.returnValues(
      of(companyAResults),
      of(companyBResults)
    );

    aiService.getRecommendations.and.returnValues(
      previous.asObservable(),
      of({
        evaluation_id: 20,
        recommendations: []
      })
    );

    await selectCompany(3);

    expect(component.aiState().status).toBe('loading');

    await selectCompany(7);

    previous.next({
      evaluation_id: 10,
      recommendations: [aiRecommendation]
    });

    expect(component.aiRecommendations()).toEqual([]);
    expect(component.aiState().context?.evaluationId).toBe(20);
  });

  it('should hide AI recommendations when permissions are removed', async () => {
    aiService.getRecommendations.and.returnValue(of({
      evaluation_id: 10,
      recommendations: [aiRecommendation]
    }));

    await selectCompany(3);

    expect(component.aiRecommendations().length).toBe(1);

    selectedRole.set('COLLABORATOR');

    expect(component.aiRecommendations()).toEqual([]);
    expect(component.aiState().status).toBe('idle');

    fixture.detectChanges();
    await fixture.whenStable();

    expect(component.results()).toEqual(companyAResults);
  });

  it('should reject a response for an unexpected evaluation', async () => {
    aiService.getRecommendations.and.returnValue(of({
      evaluation_id: 99,
      recommendations: [aiRecommendation]
    }));

    await selectCompany(3);

    expect(component.aiState().status).toBe('error');
    expect(component.aiRecommendations()).toEqual([]);
  });

  it('should treat forbidden AI queries as errors instead of empty lists', async () => {
    aiService.getRecommendations.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 403 }))
    );

    await selectCompany(3);

    expect(component.aiState().status).toBe('error');
    expect(component.results()).toEqual(companyAResults);
  });

  // HU-060C T03: explicit AI recommendation generation.

  function generationResponse(
    evaluationId = 10
  ): AIRecommendationGenerationResponse {
    return {
      evaluation_id: evaluationId,
      generated_by_ai: true,
      requires_human_approval: true,
      recommendations: [aiRecommendation]
    };
  }

  it('should not automatically generate AI recommendations', async () => {
    await selectCompany(3);

    expect(component.canGenerateRecommendations()).toBeTrue();
    expect(aiService.generateRecommendations).not.toHaveBeenCalled();
  });

  it('should generate recommendations and reload persisted proposals', async () => {
    aiService.generateRecommendations.and.returnValue(
      of(generationResponse())
    );

    aiService.getRecommendations.and.returnValues(
      of({
        evaluation_id: 10,
        recommendations: []
      }),
      of({
        evaluation_id: 10,
        recommendations: [aiRecommendation]
      })
    );

    await selectCompany(3);

    component.generateRecommendations();

    fixture.detectChanges();
    await fixture.whenStable();
    fixture.detectChanges();

    expect(aiService.generateRecommendations)
      .toHaveBeenCalledOnceWith(10);

    expect(aiService.getRecommendations)
      .toHaveBeenCalledTimes(2);

    expect(component.aiRecommendations())
      .toEqual([aiRecommendation]);

    expect(component.generationFeedback()?.status)
      .toBe('success');

    expect(aiService.reviewRecommendation)
      .not.toHaveBeenCalled();
  });

  it('should block duplicate generation requests', async () => {
    const pending = new Subject<AIRecommendationGenerationResponse>();

    aiService.generateRecommendations.and.returnValue(
      pending.asObservable()
    );

    await selectCompany(3);

    component.generateRecommendations();
    component.generateRecommendations();

    expect(aiService.generateRecommendations)
      .toHaveBeenCalledTimes(1);

    expect(component.isGeneratingRecommendations()).toBeTrue();
    expect(component.canGenerateRecommendations()).toBeFalse();

    pending.next(generationResponse());
    pending.complete();

    fixture.detectChanges();
    await fixture.whenStable();

    expect(component.isGeneratingRecommendations()).toBeFalse();
  });

  it('should not generate recommendations for collaborators', async () => {
    selectedRole.set('COLLABORATOR');

    await selectCompany(3);

    component.generateRecommendations();

    expect(component.canGenerateRecommendations()).toBeFalse();

    expect(aiService.generateRecommendations)
      .not.toHaveBeenCalled();
  });

  it('should not generate recommendations without an evaluation', async () => {
    await fixture.whenStable();

    component.generateRecommendations();

    expect(aiService.generateRecommendations)
      .not.toHaveBeenCalled();
  });

  it('should preserve existing recommendations when AI is unavailable', async () => {
    aiService.getRecommendations.and.returnValue(of({
      evaluation_id: 10,
      recommendations: [aiRecommendation]
    }));

    aiService.generateRecommendations.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 503 }))
    );

    await selectCompany(3);

    component.generateRecommendations();

    expect(component.generationFeedback()?.status)
      .toBe('error');

    expect(component.generationFeedback()?.message)
      .toContain('no está disponible');

    expect(component.aiRecommendations())
      .toEqual([aiRecommendation]);

    expect(component.isGeneratingRecommendations()).toBeFalse();
    expect(component.canGenerateRecommendations()).toBeTrue();
  });

  it('should report invalid AI responses without discarding persisted data', async () => {
    aiService.generateRecommendations.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 422 }))
    );

    await selectCompany(3);

    component.generateRecommendations();

    expect(component.generationFeedback()?.message)
      .toContain('validar');

    expect(component.aiState().status).toBe('empty');
    expect(component.isGeneratingRecommendations()).toBeFalse();
  });

  it('should handle generation with no new recommendations', async () => {
    aiService.generateRecommendations.and.returnValue(of({
      ...generationResponse(),
      recommendations: []
    }));

    await selectCompany(3);

    component.generateRecommendations();

    fixture.detectChanges();
    await fixture.whenStable();

    expect(component.generationFeedback()?.message)
      .toContain('No se generaron nuevas');

    expect(aiService.getRecommendations)
      .toHaveBeenCalledTimes(2);
  });

  it('should not apply generation results to another company', async () => {
    const pending = new Subject<AIRecommendationGenerationResponse>();

    evaluationService.getLastEvaluationResult.and.returnValues(
      of(companyAResults),
      of(companyBResults)
    );

    aiService.generateRecommendations.and.returnValue(
      pending.asObservable()
    );

    await selectCompany(3);

    component.generateRecommendations();

    await selectCompany(7);

    component.generateRecommendations();

    expect(aiService.generateRecommendations)
      .toHaveBeenCalledTimes(1);

    expect(component.canGenerateRecommendations()).toBeFalse();

    pending.next(generationResponse());
    pending.complete();

    fixture.detectChanges();
    await fixture.whenStable();

    expect(component.generationFeedback()).toBeNull();

    expect(component.aiState().context?.evaluationId)
      .toBe(20);

    expect(component.aiRecommendations()).toEqual([]);

    expect(aiService.getRecommendations)
      .toHaveBeenCalledTimes(2);

    expect(component.isGeneratingRecommendations()).toBeFalse();
  });

  it('should reject a generation response for an unexpected evaluation', async () => {
    aiService.generateRecommendations.and.returnValue(
      of(generationResponse(99))
    );

    await selectCompany(3);

    component.generateRecommendations();

    expect(component.generationFeedback()?.status)
      .toBe('error');

    expect(component.aiRecommendations()).toEqual([]);

    expect(aiService.getRecommendations)
      .toHaveBeenCalledTimes(1);

    expect(component.isGeneratingRecommendations()).toBeFalse();
  });

  describe('AI recommendation action navigation', () => {
    async function prepareNavigation(
      recommendations: AIRecommendation[] = [
        persistedReview('ACCEPTED')
      ]
    ): Promise<void> {
      aiService.getRecommendations.and.returnValue(of({
        evaluation_id: 10,
        recommendations
      }));

      await selectCompany(3);
    }

    function actionButton(): HTMLButtonElement | null {
      return fixture.nativeElement.querySelector(
        '[data-testid="ai-view-improvement-action"]'
      );
    }

    function openCurrentRecommendation(
      recommendationId = 25
    ): void {
      component.openRecommendationAction(
        recommendationId,
        component.aiState().context
      );
    }

    it('N01 should display navigation for an accepted recommendation', async () => {
      await prepareNavigation();

      const button = actionButton();

      expect(button).not.toBeNull();
      expect(button?.disabled).toBeFalse();

      expect(button?.textContent).toContain(
        'Ver acción de mejora'
      );

      expect(button?.getAttribute('aria-label')).toBe(
        'Ver acción de mejora: ' + aiRecommendation.title
      );
    });

    it('N02 should omit navigation for a pending recommendation', async () => {
      await prepareNavigation([aiRecommendation]);

      expect(actionButton()).toBeNull();
    });

    it('N03 should omit navigation for a rejected recommendation', async () => {
      await prepareNavigation([
        persistedReview('REJECTED')
      ]);

      expect(actionButton()).toBeNull();
    });

    it('N04 should omit navigation without a linked action', async () => {
      await prepareNavigation([
        {
          ...persistedReview('ACCEPTED'),
          improvement_action_id: null
        }
      ]);

      expect(actionButton()).toBeNull();

      openCurrentRecommendation();

      expect(router.navigate).not.toHaveBeenCalled();
    });

    it('N05 should reject invalid linked action identifiers', async () => {
      const invalidIds = [
        0,
        -1,
        1.5,
        NaN,
        Infinity,
        Number.MAX_SAFE_INTEGER + 1
      ];

      const recommendations = invalidIds.map(
        (actionId, index): AIRecommendation => ({
          ...persistedReview('ACCEPTED'),
          id: 100 + index,
          improvement_action_id: actionId
        })
      );

      await prepareNavigation(recommendations);

      expect(actionButton()).toBeNull();

      for (const recommendation of recommendations) {
        openCurrentRecommendation(recommendation.id);
      }

      expect(router.navigate).not.toHaveBeenCalled();
    });

    it('N06 should navigate from the accepted recommendation button', async () => {
      await prepareNavigation();

      const button = actionButton();

      expect(button).not.toBeNull();

      button!.click();

      expect(router.navigate).toHaveBeenCalledOnceWith(
        ['/user/improvement/plan', 10],
        {
          queryParams: { actionId: 42 }
        }
      );

      expect(
        aiService.generateRecommendations
      ).not.toHaveBeenCalled();

      expect(
        aiService.reviewRecommendation
      ).not.toHaveBeenCalled();
    });

    it('N07 should navigate using the current persisted recommendation', async () => {
      await prepareNavigation();

      openCurrentRecommendation();

      expect(router.navigate).toHaveBeenCalledOnceWith(
        ['/user/improvement/plan', 10],
        {
          queryParams: { actionId: 42 }
        }
      );
    });

    it('N08 should reject recommendations outside the current list', async () => {
      await prepareNavigation();

      openCurrentRecommendation(999);

      expect(router.navigate).not.toHaveBeenCalled();
    });

    it('N09 should reject direct navigation for pending recommendations', async () => {
      await prepareNavigation([
        {
          ...aiRecommendation,
          improvement_action_id: 42
        }
      ]);

      openCurrentRecommendation();

      expect(actionButton()).toBeNull();
      expect(router.navigate).not.toHaveBeenCalled();
    });

    it('N10 should reject direct navigation for rejected recommendations', async () => {
      await prepareNavigation([
        {
          ...persistedReview('REJECTED'),
          improvement_action_id: 42
        }
      ]);

      openCurrentRecommendation();

      expect(actionButton()).toBeNull();
      expect(router.navigate).not.toHaveBeenCalled();
    });

    it('N11 should reject invalid recommendation identifiers', async () => {
      await prepareNavigation();

      for (const invalidId of [
        0,
        -1,
        1.5,
        NaN,
        Infinity,
        Number.MAX_SAFE_INTEGER + 1
      ]) {
        openCurrentRecommendation(invalidId);
      }

      expect(router.navigate).not.toHaveBeenCalled();
    });

    it('N12 should reject navigation from an obsolete company context', async () => {
      evaluationService.getLastEvaluationResult.and.returnValues(
        of(companyAResults),
        of(companyBResults)
      );

      aiService.getRecommendations.and.returnValues(
        of({
          evaluation_id: 10,
          recommendations: [
            persistedReview('ACCEPTED')
          ]
        }),
        of({
          evaluation_id: 20,
          recommendations: [
            {
              ...persistedReview('ACCEPTED'),
              improvement_action_id: 84
            }
          ]
        })
      );

      await selectCompany(3);

      const oldContext = component.aiState().context;

      selectedCompanyId.set(7);

      component.openRecommendationAction(
        25,
        oldContext
      );

      expect(router.navigate).not.toHaveBeenCalled();

      await selectCompany(7);

      component.openRecommendationAction(
        25,
        oldContext
      );

      expect(router.navigate).not.toHaveBeenCalled();

      openCurrentRecommendation();

      expect(router.navigate).toHaveBeenCalledOnceWith(
        ['/user/improvement/plan', 20],
        {
          queryParams: { actionId: 84 }
        }
      );
    });

    it('N13 should reject navigation immediately after permission loss', async () => {
      await prepareNavigation();

      const context = component.aiState().context;

      selectedRole.set('COLLABORATOR');

      component.openRecommendationAction(25, context);

      expect(router.navigate).not.toHaveBeenCalled();

      await settleReview();

      expect(actionButton()).toBeNull();
    });

    it('N14 should allow ASG manager navigation', async () => {
      selectedRole.set('ASG_MANAGER');

      await prepareNavigation();

      expect(actionButton()).not.toBeNull();

      openCurrentRecommendation();

      expect(router.navigate).toHaveBeenCalledOnceWith(
        ['/user/improvement/plan', 10],
        {
          queryParams: { actionId: 42 }
        }
      );
    });

    it('N15 should block navigation during AI generation', async () => {
      const pending =
        new Subject<AIRecommendationGenerationResponse>();

      aiService.generateRecommendations.and.returnValue(
        pending.asObservable()
      );

      await prepareNavigation();

      component.generateRecommendations();
      fixture.detectChanges();

      expect(
        component.isGeneratingRecommendations()
      ).toBeTrue();

      expect(actionButton()).toBeNull();

      openCurrentRecommendation();

      expect(router.navigate).not.toHaveBeenCalled();

      pending.complete();

      await settleReview();

      expect(actionButton()).not.toBeNull();
    });

    it('N16 should block navigation during an active human review', async () => {
      const pending =
        new Subject<AIRecommendationReviewResponse>();

      aiService.reviewRecommendation.and.returnValue(
        pending.asObservable()
      );

      await prepareNavigation([
        aiRecommendation,
        {
          ...persistedReview('ACCEPTED'),
          id: 26
        }
      ]);

      expect(actionButton()).not.toBeNull();

      component.reviewRecommendation(acceptanceRequest);
      fixture.detectChanges();

      expect(
        component.isReviewingRecommendations()
      ).toBeTrue();

      expect(actionButton()).toBeNull();

      openCurrentRecommendation(26);

      expect(router.navigate).not.toHaveBeenCalled();

      pending.complete();

      await settleReview();

      expect(actionButton()).not.toBeNull();

      openCurrentRecommendation(26);

      expect(router.navigate).toHaveBeenCalledOnceWith(
        ['/user/improvement/plan', 10],
        {
          queryParams: { actionId: 42 }
        }
      );
    });
  });

  // HU-060C T04: AI recommendation presentation.

  it('should summarize recommendations by review status', async () => {
    aiService.getRecommendations.and.returnValue(of({
      evaluation_id: 10,
      recommendations: [
        aiRecommendation,
        {
          ...aiRecommendation,
          id: 26,
          status: 'ACCEPTED',
          improvement_action_id: 42
        },
        {
          ...aiRecommendation,
          id: 27,
          status: 'REJECTED'
        }
      ]
    }));

    await selectCompany(3);

    expect(component.aiSummary()).toEqual({
      total: 3,
      pending: 1,
      accepted: 1,
      rejected: 1
    });

    const metrics = fixture.nativeElement.querySelectorAll(
      '.feedback-ai__metric'
    );

    expect(metrics.length).toBe(4);
  });

  it('should render accessible recommendation cards and status labels', async () => {
    aiService.getRecommendations.and.returnValue(of({
      evaluation_id: 10,
      recommendations: [aiRecommendation]
    }));

    await selectCompany(3);

    const card: HTMLElement =
      fixture.nativeElement.querySelector('.feedback-ai__card');

    expect(card).not.toBeNull();

    expect(card.getAttribute('aria-labelledby'))
      .toBe('ai-title-25');

    expect(card.querySelector('#ai-title-25')?.textContent)
      .toContain(aiRecommendation.title);

    expect(card.querySelector('.feedback-ai__badge--high')?.textContent)
      .toContain('Alta');

    expect(card.querySelector('.feedback-ai__badge--pending')?.textContent)
      .toContain('Pendiente de revisión');
  });

  it('should display the AI skeleton while loading recommendations', async () => {
    const pending = new Subject<AIRecommendationListResponse>();

    aiService.getRecommendations.and.returnValue(
      pending.asObservable()
    );

    await selectCompany(3);

    const skeleton = fixture.nativeElement.querySelector(
      '.feedback-ai__skeleton'
    );

    expect(skeleton).not.toBeNull();
    expect(skeleton.getAttribute('aria-hidden')).toBe('true');

    expect(
      fixture.nativeElement.querySelector(
        '.feedback-ai__content'
      ).getAttribute('aria-busy')
    ).toBe('true');

    pending.next({
      evaluation_id: 10,
      recommendations: [aiRecommendation]
    });

    pending.complete();

    fixture.detectChanges();

    expect(
      fixture.nativeElement.querySelector('.feedback-ai__skeleton')
    ).toBeNull();

    expect(component.aiSummary().total).toBe(1);
  });

  it('should clear the AI summary when the company changes', async () => {
    aiService.getRecommendations.and.returnValue(of({
      evaluation_id: 10,
      recommendations: [aiRecommendation]
    }));

    await selectCompany(3);

    expect(component.aiSummary().total).toBe(1);

    selectedCompanyId.set(7);

    expect(component.aiSummary()).toEqual({
      total: 0,
      pending: 0,
      accepted: 0,
      rejected: 0
    });
  });

  it('should disable the generation button during an active request', async () => {
    const pending = new Subject<AIRecommendationGenerationResponse>();

    aiService.generateRecommendations.and.returnValue(
      pending.asObservable()
    );

    await selectCompany(3);

    const button: HTMLButtonElement =
      fixture.nativeElement.querySelector('.feedback-ai__generate');

    expect(button.disabled).toBeFalse();

    button.click();

    fixture.detectChanges();

    expect(button.disabled).toBeTrue();

    expect(button.textContent)
      .toContain('Generando recomendaciones');

    expect(aiService.generateRecommendations)
      .toHaveBeenCalledOnceWith(10);

    pending.next(generationResponse());
    pending.complete();

    fixture.detectChanges();
    await fixture.whenStable();
    fixture.detectChanges();

    expect(button.disabled).toBeFalse();
  });

  // HU-060C T05: human review of AI recommendations.

  const acceptanceRequest: AIRecommendationAcceptRequest = {
    decision: 'ACCEPT',
    recommendation_id: 25,
    description: 'Updated improvement description',
    priority: 'MEDIUM',
    responsible: 'Environmental department',
    target_date: '2027-01-31'
  };

  function reviewResponse(
    status: 'ACCEPTED' | 'REJECTED' = 'ACCEPTED',
    evaluationId = 10
  ): AIRecommendationReviewResponse {
    return {
      evaluation_id: evaluationId,
      recommendation: {
        id: 25,
        status,
        reviewed_by: 4,
        reviewed_at: '2026-11-30T12:00:00Z',
        improvement_action_id: status === 'ACCEPTED' ? 42 : null
      }
    };
  }

  function persistedReview(
    status: 'ACCEPTED' | 'REJECTED'
  ): AIRecommendation {
    return {
      ...aiRecommendation,
      ...reviewResponse(status).recommendation
    };
  }

  async function preparePendingReview(): Promise<void> {
    aiService.getRecommendations.and.returnValue(of({
      evaluation_id: 10,
      recommendations: [aiRecommendation]
    }));

    await selectCompany(3);
  }

  async function settleReview(): Promise<void> {
    fixture.detectChanges();
    await fixture.whenStable();
    fixture.detectChanges();
  }

  it('should accept a recommendation and reload persisted review data', async () => {
    aiService.getRecommendations.and.returnValues(
      of({
        evaluation_id: 10,
        recommendations: [aiRecommendation]
      }),
      of({
        evaluation_id: 10,
        recommendations: [persistedReview('ACCEPTED')]
      })
    );

    aiService.reviewRecommendation.and.returnValue(
      of(reviewResponse())
    );

    await selectCompany(3);

    component.reviewRecommendation(acceptanceRequest);

    await settleReview();

    expect(aiService.reviewRecommendation)
      .toHaveBeenCalledOnceWith(10, acceptanceRequest);

    expect(component.aiSummary().accepted).toBe(1);
    expect(component.aiSummary().pending).toBe(0);

    expect(component.aiRecommendations()[0].improvement_action_id)
      .toBe(42);

    expect(component.aiRecommendations()[0].description)
      .toBe(aiRecommendation.description);

    expect(component.reviewFeedback()?.status).toBe('success');

    expect(aiService.generateRecommendations)
      .not.toHaveBeenCalled();
  });

  it('should reject a recommendation using only decision and ID', async () => {
    aiService.getRecommendations.and.returnValues(
      of({
        evaluation_id: 10,
        recommendations: [aiRecommendation]
      }),
      of({
        evaluation_id: 10,
        recommendations: [persistedReview('REJECTED')]
      })
    );

    aiService.reviewRecommendation.and.returnValue(
      of(reviewResponse('REJECTED'))
    );

    await selectCompany(3);

    component.reviewRecommendation({
      decision: 'REJECT',
      recommendation_id: 25
    });

    await settleReview();

    expect(aiService.reviewRecommendation)
      .toHaveBeenCalledOnceWith(10, {
        decision: 'REJECT',
        recommendation_id: 25
      });

    expect(component.aiSummary().rejected).toBe(1);
    expect(component.aiRecommendations()[0].improvement_action_id)
      .toBeNull();
  });

  it('should reject an acceptance without a responsible person', async () => {
    await preparePendingReview();

    component.reviewRecommendation({
      ...acceptanceRequest,
      responsible: '   '
    });

    expect(aiService.reviewRecommendation).not.toHaveBeenCalled();
    expect(component.reviewFeedback()?.status).toBe('error');
  });

  it('should enforce acceptance text length limits', async () => {
    await preparePendingReview();

    component.reviewRecommendation({
      ...acceptanceRequest,
      responsible: 'a'.repeat(151)
    });

    component.reviewRecommendation({
      ...acceptanceRequest,
      description: 'a'.repeat(2001)
    });

    expect(aiService.reviewRecommendation).not.toHaveBeenCalled();
  });

  it('should reject invalid calendar dates', async () => {
    await preparePendingReview();

    component.reviewRecommendation({
      ...acceptanceRequest,
      target_date: '2027-02-30'
    });

    component.reviewRecommendation({
      ...acceptanceRequest,
      target_date: ''
    });

    expect(aiService.reviewRecommendation).not.toHaveBeenCalled();
  });

  it('should not review recommendations outside the current list', async () => {
    await preparePendingReview();

    component.reviewRecommendation({
      decision: 'REJECT',
      recommendation_id: 999
    });

    expect(aiService.reviewRecommendation).not.toHaveBeenCalled();
  });

  it('should not review an already accepted recommendation', async () => {
    aiService.getRecommendations.and.returnValue(of({
      evaluation_id: 10,
      recommendations: [persistedReview('ACCEPTED')]
    }));

    await selectCompany(3);

    component.reviewRecommendation(acceptanceRequest);

    expect(aiService.reviewRecommendation).not.toHaveBeenCalled();
  });

  it('should block reviews for collaborators', async () => {
    await preparePendingReview();

    selectedRole.set('COLLABORATOR');

    component.reviewRecommendation(acceptanceRequest);

    expect(component.canReviewRecommendations()).toBeFalse();
    expect(aiService.reviewRecommendation).not.toHaveBeenCalled();
  });

  it('should prevent duplicate reviews and concurrent generation', async () => {
    const pending = new Subject<AIRecommendationReviewResponse>();

    aiService.reviewRecommendation.and.returnValue(
      pending.asObservable()
    );

    await preparePendingReview();

    component.reviewRecommendation(acceptanceRequest);
    component.reviewRecommendation(acceptanceRequest);
    component.generateRecommendations();

    expect(aiService.reviewRecommendation).toHaveBeenCalledTimes(1);
    expect(aiService.generateRecommendations).not.toHaveBeenCalled();

    expect(component.isReviewingRecommendations()).toBeTrue();
    expect(component.reviewingRecommendationId()).toBe(25);

    pending.next(reviewResponse());
    pending.complete();

    await settleReview();

    expect(component.isReviewingRecommendations()).toBeFalse();
  });

  it('should block review during an active generation', async () => {
    const pending = new Subject<AIRecommendationGenerationResponse>();

    aiService.generateRecommendations.and.returnValue(
      pending.asObservable()
    );

    await preparePendingReview();

    component.generateRecommendations();
    component.reviewRecommendation(acceptanceRequest);

    expect(component.canReviewRecommendations()).toBeFalse();
    expect(aiService.reviewRecommendation).not.toHaveBeenCalled();

    pending.complete();
  });

  it('should refresh persisted data when a review conflicts', async () => {
    aiService.getRecommendations.and.returnValues(
      of({
        evaluation_id: 10,
        recommendations: [aiRecommendation]
      }),
      of({
        evaluation_id: 10,
        recommendations: [persistedReview('REJECTED')]
      })
    );

    aiService.reviewRecommendation.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 409 }))
    );

    await selectCompany(3);

    component.reviewRecommendation(acceptanceRequest);

    await settleReview();

    expect(component.reviewFeedback()?.status).toBe('error');
    expect(component.reviewFeedback()?.message)
      .toContain('ya fue revisada');

    expect(component.aiSummary().rejected).toBe(1);
    expect(component.isReviewingRecommendations()).toBeFalse();
  });

  it('should preserve pending recommendations after a validation error', async () => {
    await preparePendingReview();

    aiService.reviewRecommendation.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 422 }))
    );

    component.reviewRecommendation(acceptanceRequest);

    expect(component.reviewFeedback()?.status).toBe('error');
    expect(component.aiSummary().pending).toBe(1);
    expect(component.isReviewingRecommendations()).toBeFalse();
  });

  it('should not apply a delayed review to another company', async () => {
    const pending = new Subject<AIRecommendationReviewResponse>();

    evaluationService.getLastEvaluationResult.and.returnValues(
      of(companyAResults),
      of(companyBResults)
    );

    aiService.getRecommendations.and.returnValues(
      of({
        evaluation_id: 10,
        recommendations: [aiRecommendation]
      }),
      of({
        evaluation_id: 20,
        recommendations: []
      })
    );

    aiService.reviewRecommendation.and.returnValue(
      pending.asObservable()
    );

    await selectCompany(3);

    component.reviewRecommendation(acceptanceRequest);

    await selectCompany(7);

    expect(component.canReviewRecommendations()).toBeFalse();

    pending.next(reviewResponse());
    pending.complete();

    await settleReview();

    expect(component.reviewFeedback()).toBeNull();
    expect(component.aiRecommendations()).toEqual([]);
    expect(component.aiState().context?.evaluationId).toBe(20);
    expect(aiService.getRecommendations).toHaveBeenCalledTimes(2);
  });

  it('should reject a submission from an obsolete evaluation context', async () => {
    await preparePendingReview();

    const previousContext = component.aiState().context;

    evaluationService.getLastEvaluationResult.and.returnValue(
      of(companyBResults)
    );

    aiService.getRecommendations.and.returnValue(of({
      evaluation_id: 20,
      recommendations: [aiRecommendation]
    }));

    await selectCompany(7);

    component.reviewRecommendation(
      acceptanceRequest,
      previousContext
    );

    expect(aiService.reviewRecommendation).not.toHaveBeenCalled();
  });

  it('should detect an inconsistent review response', async () => {
    await preparePendingReview();

    aiService.reviewRecommendation.and.returnValue(
      of(reviewResponse('ACCEPTED', 99))
    );

    component.reviewRecommendation(acceptanceRequest);

    await settleReview();

    expect(component.reviewFeedback()?.status).toBe('error');

    expect(component.reviewFeedback()?.message)
      .toContain('verificar');

    expect(component.aiSummary().accepted).toBe(0);
  });

  // HU-060C T05.2B: human review form integration.

  function reviewButton(testId: string): HTMLButtonElement {
    return fixture.nativeElement.querySelector(
      `[data-testid="${testId}"]`
    );
  }

  function setReviewField(
    testId: string,
    value: string,
    eventName = 'input'
  ): void {
    const field = fixture.nativeElement.querySelector(
      `[data-testid="${testId}"]`
    ) as HTMLInputElement | HTMLTextAreaElement | HTMLSelectElement;

    field.value = value;
    field.dispatchEvent(new Event(eventName, { bubbles: true }));
    fixture.detectChanges();
  }

  it('should show review controls only for pending recommendations', async () => {
    await preparePendingReview();

    expect(reviewButton('ai-review-accept')).not.toBeNull();
    expect(reviewButton('ai-review-reject')).not.toBeNull();
  });

  it('should prefill the original description and priority when accepting', async () => {
    await preparePendingReview();

    reviewButton('ai-review-accept').click();
    fixture.detectChanges();

    const description = fixture.nativeElement.querySelector(
      '[data-testid="ai-review-description"]'
    ) as HTMLTextAreaElement;

    const priority = fixture.nativeElement.querySelector(
      '[data-testid="ai-review-priority"]'
    ) as HTMLSelectElement;

    expect(description.value).toBe(aiRecommendation.description);
    expect(priority.value).toBe(aiRecommendation.priority);

    expect(reviewButton('ai-review-confirm-accept').disabled)
      .toBeTrue();

    expect(aiService.reviewRecommendation).not.toHaveBeenCalled();
  });

  it('should submit the edited acceptance form', async () => {
    aiService.getRecommendations.and.returnValues(
      of({
        evaluation_id: 10,
        recommendations: [aiRecommendation]
      }),
      of({
        evaluation_id: 10,
        recommendations: [persistedReview('ACCEPTED')]
      })
    );

    aiService.reviewRecommendation.and.returnValue(
      of(reviewResponse())
    );

    await selectCompany(3);

    reviewButton('ai-review-accept').click();
    fixture.detectChanges();

    setReviewField(
      'ai-review-description',
      acceptanceRequest.description!
    );

    setReviewField(
      'ai-review-priority',
      acceptanceRequest.priority!,
      'change'
    );

    setReviewField(
      'ai-review-responsible',
      acceptanceRequest.responsible
    );

    setReviewField(
      'ai-review-date',
      acceptanceRequest.target_date
    );

    expect(reviewButton('ai-review-confirm-accept').disabled)
      .toBeFalse();

    reviewButton('ai-review-confirm-accept').click();

    await settleReview();

    expect(aiService.reviewRecommendation)
      .toHaveBeenCalledOnceWith(10, acceptanceRequest);

    expect(component.aiSummary().accepted).toBe(1);
    expect(reviewButton('ai-review-accept')).toBeNull();
    expect(reviewButton('ai-review-reject')).toBeNull();
  });

  it('should require explicit confirmation before rejecting', async () => {
    await preparePendingReview();

    aiService.reviewRecommendation.and.returnValue(
      of(reviewResponse('REJECTED'))
    );

    reviewButton('ai-review-reject').click();
    fixture.detectChanges();

    expect(aiService.reviewRecommendation).not.toHaveBeenCalled();

    reviewButton('ai-review-confirm-reject').click();

    await settleReview();

    expect(aiService.reviewRecommendation)
      .toHaveBeenCalledOnceWith(10, {
        decision: 'REJECT',
        recommendation_id: 25
      });
  });

  it('should cancel review without sending a request', async () => {
    await preparePendingReview();

    reviewButton('ai-review-accept').click();
    fixture.detectChanges();

    reviewButton('ai-review-cancel').click();
    fixture.detectChanges();

    expect(reviewButton('ai-review-accept')).not.toBeNull();

    expect(reviewButton('ai-review-confirm-accept'))
      .toBeNull();

    expect(aiService.reviewRecommendation).not.toHaveBeenCalled();
  });

  it('should preserve form data after a failed acceptance', async () => {
    await preparePendingReview();

    aiService.reviewRecommendation.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 422 }))
    );

    reviewButton('ai-review-accept').click();
    fixture.detectChanges();

    setReviewField('ai-review-responsible', 'Environmental department');
    setReviewField('ai-review-date', '2027-01-31');

    reviewButton('ai-review-confirm-accept').click();

    await settleReview();

    const responsible = fixture.nativeElement.querySelector(
      '[data-testid="ai-review-responsible"]'
    ) as HTMLInputElement;

    expect(responsible.value).toBe('Environmental department');
    expect(component.reviewFeedback()?.status).toBe('error');

    expect(reviewButton('ai-review-confirm-accept').disabled)
      .toBeFalse();
  });

  // HU-060C T05.3A: review safeguards and interaction.

  it('should reject blank descriptions in the acceptance form', async () => {
    await preparePendingReview();

    reviewButton('ai-review-accept').click();
    fixture.detectChanges();

    setReviewField('ai-review-description', '   ');
    setReviewField('ai-review-responsible', 'Environmental department');
    setReviewField('ai-review-date', '2027-01-31');

    expect(reviewButton('ai-review-confirm-accept').disabled)
      .toBeTrue();

    expect(aiService.reviewRecommendation)
      .not.toHaveBeenCalled();
  });

  it('should reject whitespace-only responsible values in the form', async () => {
    await preparePendingReview();

    reviewButton('ai-review-accept').click();
    fixture.detectChanges();

    setReviewField('ai-review-responsible', '   ');
    setReviewField('ai-review-date', '2027-01-31');

    expect(reviewButton('ai-review-confirm-accept').disabled)
      .toBeTrue();

    expect(aiService.reviewRecommendation)
      .not.toHaveBeenCalled();
  });

  it('should trim acceptance fields before submitting', async () => {
    await preparePendingReview();

    aiService.reviewRecommendation.and.returnValue(
      of(reviewResponse())
    );

    reviewButton('ai-review-accept').click();
    fixture.detectChanges();

    setReviewField('ai-review-description', '  Updated action  ');
    setReviewField('ai-review-responsible', '  Environmental department  ');
    setReviewField('ai-review-date', '2027-01-31');

    reviewButton('ai-review-confirm-accept').click();

    expect(aiService.reviewRecommendation)
      .toHaveBeenCalledOnceWith(10, {
        decision: 'ACCEPT',
        recommendation_id: 25,
        description: 'Updated action',
        priority: aiRecommendation.priority,
        responsible: 'Environmental department',
        target_date: '2027-01-31'
      });

    await settleReview();
  });

  it('should cancel rejection without changing the recommendation', async () => {
    await preparePendingReview();

    reviewButton('ai-review-reject').click();
    fixture.detectChanges();

    reviewButton('ai-review-cancel').click();
    fixture.detectChanges();

    expect(reviewButton('ai-review-reject')).not.toBeNull();
    expect(reviewButton('ai-review-confirm-reject')).toBeNull();

    expect(component.aiSummary().pending).toBe(1);

    expect(aiService.reviewRecommendation)
      .not.toHaveBeenCalled();
  });

  it('should disable review and generation controls while saving', async () => {
    const pending = new Subject<AIRecommendationReviewResponse>();

    aiService.reviewRecommendation.and.returnValue(
      pending.asObservable()
    );

    await preparePendingReview();

    reviewButton('ai-review-reject').click();
    fixture.detectChanges();

    reviewButton('ai-review-confirm-reject').click();
    fixture.detectChanges();

    expect(reviewButton('ai-review-confirm-reject').disabled)
      .toBeTrue();

    expect(reviewButton('ai-review-cancel').disabled)
      .toBeTrue();

    const generateButton =
      fixture.nativeElement.querySelector(
        '.feedback-ai__generate'
      ) as HTMLButtonElement;

    expect(generateButton.disabled).toBeTrue();

    reviewButton('ai-review-confirm-reject').click();

    expect(aiService.reviewRecommendation)
      .toHaveBeenCalledTimes(1);

    pending.error(new HttpErrorResponse({ status: 500 }));

    await settleReview();

    expect(component.isReviewingRecommendations()).toBeFalse();

    expect(reviewButton('ai-review-confirm-reject').disabled)
      .toBeFalse();
  });

  it('should remove an open review form when permissions are lost', async () => {
    await preparePendingReview();

    reviewButton('ai-review-accept').click();
    fixture.detectChanges();

    selectedRole.set('COLLABORATOR');

    await settleReview();

    expect(reviewButton('ai-review-confirm-accept')).toBeNull();
    expect(reviewButton('ai-review-accept')).toBeNull();

    expect(aiService.reviewRecommendation)
      .not.toHaveBeenCalled();
  });

  it('should remove an open review form when the company changes', async () => {
    evaluationService.getLastEvaluationResult.and.returnValues(
      of(companyAResults),
      of(companyBResults)
    );

    aiService.getRecommendations.and.returnValues(
      of({
        evaluation_id: 10,
        recommendations: [aiRecommendation]
      }),
      of({
        evaluation_id: 20,
        recommendations: [aiRecommendation]
      })
    );

    await selectCompany(3);

    reviewButton('ai-review-accept').click();
    fixture.detectChanges();

    setReviewField(
      'ai-review-responsible',
      'Previous company responsible'
    );

    await selectCompany(7);

    expect(reviewButton('ai-review-confirm-accept')).toBeNull();

    reviewButton('ai-review-accept').click();
    fixture.detectChanges();

    const responsible =
      fixture.nativeElement.querySelector(
        '[data-testid="ai-review-responsible"]'
      ) as HTMLInputElement;

    expect(responsible.value).toBe('');

    expect(aiService.reviewRecommendation)
      .not.toHaveBeenCalled();
  });

  it('should associate acceptance labels with their corresponding fields', async () => {
    await preparePendingReview();

    reviewButton('ai-review-accept').click();
    fixture.detectChanges();

    const fields = [
      'ai-review-description',
      'ai-review-responsible',
      'ai-review-priority',
      'ai-review-date'
    ];

    for (const testId of fields) {
      const field =
        fixture.nativeElement.querySelector(
          `[data-testid="${testId}"]`
        ) as HTMLElement;

      expect(field.id).toBeTruthy();

      const label =
        fixture.nativeElement.querySelector(
          `label[for="${field.id}"]`
        );

      expect(label).not.toBeNull();
    }
  });

  it('should expose an accessible rejection confirmation dialog', async () => {
    await preparePendingReview();

    reviewButton('ai-review-reject').click();
    fixture.detectChanges();

    await fixture.whenStable();
    fixture.detectChanges();

    const heading =
      fixture.nativeElement.querySelector(
        '[data-testid="ai-review-reject-heading"]'
      ) as HTMLElement;

    expect(heading).not.toBeNull();
    expect(heading.getAttribute('tabindex')).toBe('-1');
    expect(heading.id).toBe('ai-reject-title-25');

    const dialog = heading.closest<HTMLDialogElement>(
      'dialog[data-testid="ai-review-reject-modal"]'
    );

    expect(dialog).not.toBeNull();

    if (!dialog) {
      return;
    }

    expect(dialog.getAttribute('role')).toBe('alertdialog');

    expect(dialog.getAttribute('aria-labelledby'))
      .toBe(heading.id);

    expect(dialog.getAttribute('aria-describedby'))
      .toBe('ai-reject-description-25');

    const description = dialog.querySelector(
      '#ai-reject-description-25'
    );

    expect(description).not.toBeNull();

    expect(description?.textContent?.trim())
      .toContain('rechazar');

    expect(dialog.open).toBeTrue();

    expect(
      dialog.contains(document.activeElement)
    ).toBeTrue();
  });


  // HU-060C T05.4B.4F.1F: native dialog error lifecycle.

  function currentReviewDialog(): HTMLDialogElement | null {
    return fixture.nativeElement.querySelector(
      'dialog[open]'
    );
  }

  function currentReviewError(): HTMLElement | null {
    return currentReviewDialog()?.querySelector(
      '[data-testid="ai-review-error"]'
    ) ?? null;
  }

  async function openAcceptanceDialog(): Promise<void> {
    reviewButton('ai-review-accept').click();
    await settleReview();

    expect(currentReviewDialog()?.open).toBeTrue();

    setReviewField(
      'ai-review-description',
      acceptanceRequest.description!
    );

    setReviewField(
      'ai-review-priority',
      acceptanceRequest.priority!,
      'change'
    );

    setReviewField(
      'ai-review-responsible',
      acceptanceRequest.responsible
    );

    setReviewField(
      'ai-review-date',
      acceptanceRequest.target_date
    );
  }

  async function openRejectionDialog(): Promise<void> {
    reviewButton('ai-review-reject').click();
    await settleReview();

    expect(currentReviewDialog()?.open).toBeTrue();
  }

  function reviewFieldValue(testId: string): string {
    const field = fixture.nativeElement.querySelector(
      `[data-testid="${testId}"]`
    ) as HTMLInputElement | HTMLTextAreaElement | HTMLSelectElement;

    return field.value;
  }

  it('should display a validation error inside the acceptance dialog', async () => {
    await preparePendingReview();

    aiService.reviewRecommendation.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 422 }))
    );

    await openAcceptanceDialog();

    reviewButton('ai-review-confirm-accept').click();

    await settleReview();

    const alert = currentReviewError();

    expect(currentReviewDialog()?.open).toBeTrue();
    expect(alert).not.toBeNull();
    expect(alert?.getAttribute('role')).toBe('alert');

    expect(alert?.textContent).toContain(
      'Los datos de revisión no son válidos'
    );

    expect(component.aiSummary().pending).toBe(1);
  });

  it('should preserve all acceptance fields after a recoverable error', async () => {
    await preparePendingReview();

    aiService.reviewRecommendation.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 500 }))
    );

    await openAcceptanceDialog();

    reviewButton('ai-review-confirm-accept').click();

    await settleReview();

    expect(reviewFieldValue('ai-review-description'))
      .toBe(acceptanceRequest.description!);

    expect(reviewFieldValue('ai-review-priority'))
      .toBe(acceptanceRequest.priority!);

    expect(reviewFieldValue('ai-review-responsible'))
      .toBe(acceptanceRequest.responsible);

    expect(reviewFieldValue('ai-review-date'))
      .toBe(acceptanceRequest.target_date);

    expect(reviewButton('ai-review-confirm-accept').disabled)
      .toBeFalse();

    expect(aiService.getRecommendations)
      .toHaveBeenCalledTimes(1);
  });

  it('should display server errors inside the rejection dialog', async () => {
    await preparePendingReview();

    aiService.reviewRecommendation.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 500 }))
    );

    await openRejectionDialog();

    reviewButton('ai-review-confirm-reject').click();

    await settleReview();

    expect(currentReviewDialog()?.open).toBeTrue();

    expect(currentReviewError()?.textContent)
      .toContain('No pudimos confirmar la revisión');

    expect(reviewButton('ai-review-confirm-reject').disabled)
      .toBeFalse();

    expect(component.aiSummary().pending).toBe(1);
  });

  it('should preserve the dialog after a connection failure', async () => {
    await preparePendingReview();

    aiService.reviewRecommendation.and.returnValue(
      throwError(() => new HttpErrorResponse({
        status: 0,
        statusText: 'Unknown Error'
      }))
    );

    await openAcceptanceDialog();

    reviewButton('ai-review-confirm-accept').click();

    await settleReview();

    expect(currentReviewDialog()?.open).toBeTrue();
    expect(currentReviewError()).not.toBeNull();

    expect(reviewButton('ai-review-confirm-accept').disabled)
      .toBeFalse();

    expect(component.aiSummary().pending).toBe(1);
  });

  it('should clear the previous modal error when retrying a review', async () => {
    await preparePendingReview();

    const pending = new Subject<AIRecommendationReviewResponse>();

    aiService.reviewRecommendation.and.returnValues(
      throwError(() => new HttpErrorResponse({ status: 500 })),
      pending.asObservable()
    );

    await openRejectionDialog();

    reviewButton('ai-review-confirm-reject').click();

    await settleReview();

    expect(currentReviewError()).not.toBeNull();

    reviewButton('ai-review-confirm-reject').click();

    await settleReview();

    expect(currentReviewError()).toBeNull();
    expect(component.reviewFeedback()).toBeNull();

    expect(component.isReviewingRecommendations()).toBeTrue();

    expect(aiService.reviewRecommendation)
      .toHaveBeenCalledTimes(2);

    pending.error(new HttpErrorResponse({ status: 422 }));

    await settleReview();

    expect(currentReviewError()?.textContent)
      .toContain('Los datos de revisión no son válidos');

    expect(component.isReviewingRecommendations()).toBeFalse();
  });

  it('should dismiss stale errors when cancelling and reopening a dialog', async () => {
    await preparePendingReview();

    aiService.reviewRecommendation.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 500 }))
    );

    await openAcceptanceDialog();

    reviewButton('ai-review-confirm-accept').click();

    await settleReview();

    expect(currentReviewError()).not.toBeNull();

    reviewButton('ai-review-cancel').click();

    await settleReview();

    expect(currentReviewDialog()).toBeNull();
    expect(component.reviewFeedback()).toBeNull();

    await openAcceptanceDialog();

    expect(currentReviewError()).toBeNull();

    expect(aiService.reviewRecommendation)
      .toHaveBeenCalledTimes(1);
  });

  it('should isolate modal errors by recommendation ID', async () => {
    const secondRecommendation = {
      ...aiRecommendation,
      id: 26,
      title: 'Second recommendation'
    };

    aiService.getRecommendations.and.returnValue(of({
      evaluation_id: 10,
      recommendations: [
        aiRecommendation,
        secondRecommendation
      ]
    }));

    aiService.reviewRecommendation.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 422 }))
    );

    await selectCompany(3);

    component.reviewRecommendation({
      decision: 'REJECT',
      recommendation_id: 25
    });

    await settleReview();

    expect(component.reviewFeedback()?.recommendationId)
      .toBe(25);

    const secondCard: HTMLElement =
      fixture.nativeElement.querySelector(
        '[aria-labelledby="ai-title-26"]'
      );

    const secondButton = secondCard.querySelector<HTMLButtonElement>(
      '[data-testid="ai-review-reject"]'
    )!;

    secondButton.click();

    await settleReview();

    expect(currentReviewDialog()?.getAttribute('aria-labelledby'))
      .toBe('ai-reject-title-26');

    expect(currentReviewError()).toBeNull();

    expect(component.reviewFeedback()?.recommendationId)
      .toBe(25);
  });

  it('should discard modal errors when changing company context', async () => {
    evaluationService.getLastEvaluationResult.and.returnValues(
      of(companyAResults),
      of(companyBResults)
    );

    aiService.getRecommendations.and.returnValues(
      of({
        evaluation_id: 10,
        recommendations: [aiRecommendation]
      }),
      of({
        evaluation_id: 20,
        recommendations: [aiRecommendation]
      })
    );

    aiService.reviewRecommendation.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 500 }))
    );

    await selectCompany(3);

    await openRejectionDialog();

    reviewButton('ai-review-confirm-reject').click();

    await settleReview();

    expect(currentReviewError()).not.toBeNull();

    const previousDialog = currentReviewDialog()!;

    await selectCompany(7);

    expect(previousDialog.isConnected).toBeFalse();
    expect(currentReviewDialog()).toBeNull();
    expect(component.reviewFeedback()).toBeNull();

    await openRejectionDialog();

    expect(currentReviewError()).toBeNull();

    expect(component.aiState().context?.evaluationId)
      .toBe(20);
  });

  it('should prevent Escape from closing a submitting dialog', async () => {
    await preparePendingReview();

    const pending = new Subject<AIRecommendationReviewResponse>();

    aiService.reviewRecommendation.and.returnValue(
      pending.asObservable()
    );

    await openRejectionDialog();

    reviewButton('ai-review-confirm-reject').click();

    await settleReview();

    const dialog = currentReviewDialog()!;

    const cancelEvent = new Event('cancel', {
      cancelable: true
    });

    dialog.dispatchEvent(cancelEvent);

    await settleReview();

    expect(cancelEvent.defaultPrevented).toBeTrue();
    expect(dialog.open).toBeTrue();

    expect(component.isReviewingRecommendations()).toBeTrue();

    expect(aiService.reviewRecommendation)
      .toHaveBeenCalledTimes(1);

    pending.error(new HttpErrorResponse({ status: 500 }));

    await settleReview();

    expect(currentReviewError()).not.toBeNull();

    reviewButton('ai-review-cancel').click();

    await settleReview();

    expect(currentReviewDialog()).toBeNull();
  });

  it('should close the dialog and preserve contextual feedback after a review conflict', async () => {
    aiService.getRecommendations.and.returnValues(
      of({
        evaluation_id: 10,
        recommendations: [aiRecommendation]
      }),
      of({
        evaluation_id: 10,
        recommendations: [persistedReview('REJECTED')]
      })
    );

    aiService.reviewRecommendation.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 409 }))
    );

    await selectCompany(3);

    await openRejectionDialog();

    reviewButton('ai-review-confirm-reject').click();

    await settleReview();

    expect(currentReviewDialog()).toBeNull();

    expect(component.reviewFeedback()?.status)
      .toBe('error');

    expect(component.reviewFeedback()?.message)
      .toContain('ya fue revisada');

    expect(component.aiSummary().rejected).toBe(1);
    expect(component.aiSummary().pending).toBe(0);

    expect(aiService.getRecommendations)
      .toHaveBeenCalledTimes(2);

    const feedbackNotice =
      fixture.nativeElement.querySelector(
        '.feedback-ai__notice--error'
      ) as HTMLElement;

    expect(feedbackNotice).not.toBeNull();

    expect(feedbackNotice.textContent)
      .toContain('ya fue revisada');
  });

});
