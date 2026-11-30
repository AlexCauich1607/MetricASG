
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
  AIRecommendationGenerationResponse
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
});
