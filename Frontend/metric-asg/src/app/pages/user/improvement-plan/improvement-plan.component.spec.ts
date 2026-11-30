import { PlanDeleteConfirmationComponent } from './plan-delete-confirmation/plan-delete-confirmation.component';
import { PlanActionDetailsComponent } from './plan-action-details/plan-action-details.component';
import { PlanActionCardComponent } from './plan-action-card/plan-action-card.component';
import { HttpErrorResponse } from '@angular/common/http';
import { signal } from '@angular/core';
import { CompanyRole } from '../../../models/company_membership';

import { CompanyContextService } from
  '../../../services/company-context.service';
import { ComponentFixture, TestBed } from '@angular/core/testing';
import {
  ActivatedRoute,
  convertToParamMap,
  Router
} from '@angular/router';
import {
  BehaviorSubject,
  of,
  Subject,
  tap,
  throwError
} from 'rxjs';

import { ImprovementPlanComponent } from './improvement-plan.component';
import { ImprovementActionService } from '../../../services/improvement-action.service';
import { ImprovementAction } from '../../../models/improvement_action';

import {
  AdvancedExportService,
  ExportTable
} from '../../../services/advanced-export.service';

import { EvaluationService } from
  '../../../services/evaluation.service';

import {
  EvaluationHistory,
  History
} from '../../../models/history_evaluations';

describe('ImprovementPlanComponent', () => {
  let component: ImprovementPlanComponent;
  let fixture: ComponentFixture<ImprovementPlanComponent>;
  let improvementActionService: jasmine.SpyObj<ImprovementActionService>;
  let routeParams: Subject<ReturnType<typeof convertToParamMap>>;
  let queryParams: BehaviorSubject<ReturnType<typeof convertToParamMap>>;
  let currentRouteParams: ReturnType<typeof convertToParamMap>;
  let selectedCompanyId: ReturnType<typeof signal<number | null>>;
  let selectedRole: ReturnType<typeof signal<CompanyRole | null>>;
  let contextLoading: ReturnType<typeof signal<boolean>>;
  let contextError: ReturnType<typeof signal<boolean>>;
  let evaluationService:
    jasmine.SpyObj<EvaluationService>;

  let router: jasmine.SpyObj<Router>;

  const action: ImprovementAction = {
    id: 5,
    evaluation_id: 10,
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


  function buildHistory(
    evaluationIds: number[]
  ): EvaluationHistory {

    const history: History[] =
      evaluationIds.map(evaluationId => ({

        evaluation_id: evaluationId,

        date: '2026-11-20',

        global_score: 7.5,

        ambits: []

      }));

    return {

      history,

      averages: {

        global_score: 7.5,

        ambits: []

      }

    };

  }


  beforeEach(async () => {
    routeParams = new Subject();
    queryParams = new BehaviorSubject(convertToParamMap({}));
    currentRouteParams = convertToParamMap({});

    improvementActionService = jasmine.createSpyObj(
      'ImprovementActionService',
      ['getActions', 'getProgressMetrics', 'createAction', 'updateAction', 'deleteAction']
    );

    improvementActionService.getActions.and.returnValue(of([]));

    improvementActionService.getProgressMetrics.and.returnValue(
      of({
        evaluation_id: 10,
        total: 0,
        pending: 0,
        in_progress: 0,
        completed: 0,
        cancelled: 0,
        progress_percentage: 0
      })
    );

    selectedCompanyId = signal<number | null>(1);
    selectedRole = signal<CompanyRole | null>(
      CompanyRole.COMPANY_ADMIN
    );
    contextLoading = signal(false);
    contextError = signal(false);

    router = jasmine.createSpyObj(
      'Router',
      ['navigate']
    );

    router.navigate.and.returnValue(
      Promise.resolve(true)
    );

    evaluationService =
      jasmine.createSpyObj<EvaluationService>(
        'EvaluationService',
        ['getEvaluationHistory', 'getEvaluationResultById']
      );

    evaluationService.getEvaluationHistory.and.returnValue(
      of(buildHistory([10, 11, 20]))
    );

    evaluationService.getEvaluationResultById.and.callFake(
      evaluationId => of({
        evaluation_id: evaluationId,
        date: '2026-11-20',
        global_score: 7.5,
        global_maturity_level: 'Intermedio',
        ambits: []
      })
    );

    await TestBed.configureTestingModule({
      imports: [ImprovementPlanComponent],
      providers: [
        {
          provide: ImprovementActionService,
          useValue: improvementActionService
        },
        {
          provide: ActivatedRoute,
          useValue: {
            paramMap: routeParams.pipe(
              tap(params => currentRouteParams = params)
            ),
            queryParamMap: queryParams.asObservable(),
            get snapshot() {
              return {
                paramMap: currentRouteParams,
                queryParamMap: queryParams.value
              };
            }
          }
        },
        {
          provide: CompanyContextService,
          useValue: {
            selectedCompanyId,
            selectedRole,
            loading: contextLoading,
            error: contextError
          }
        },
        {
          provide: Router,
          useValue: router
        },
        {
          provide: EvaluationService,
          useValue: evaluationService
        },
      ]
    }).compileComponents();

    fixture = TestBed.createComponent(ImprovementPlanComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  [
    {
      role: CompanyRole.COMPANY_ADMIN,
      modify: true,
      remove: true
    },
    {
      role: CompanyRole.ASG_MANAGER,
      modify: true,
      remove: false
    },
    {
      role: CompanyRole.COLLABORATOR,
      modify: false,
      remove: false
    },
    {
      role: CompanyRole.AUDITOR,
      modify: false,
      remove: false
    },
    {
      role: null,
      modify: false,
      remove: false
    }
  ].forEach(({ role, modify, remove }) => {
    it(`should enforce improvement action permissions for ${role}`, () => {
      selectedRole.set(role);

      improvementActionService.getActions.and.returnValue(
        of([action])
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      expect(component.canCreateAction).toBe(modify);
      expect(component.canEditAction).toBe(modify);
      expect(component.canDeleteAction).toBe(remove);

      expect(
        !!el.querySelector('.plan-create-button')
      ).toBe(modify);

      const trigger = el.querySelector<HTMLButtonElement>(
        '.plan-action-menu-trigger'
      );

      expect(!!trigger).toBe(modify || remove);

      if (trigger) {
        trigger.click();
        fixture.detectChanges();

        expect(
          !!document.querySelector(
            '.plan-action-menu .plan-edit-button'
          )
        ).toBe(modify);

        expect(
          !!document.querySelector(
            '.plan-action-menu .plan-action-button--danger'
          )
        ).toBe(remove);

        trigger.click();
        fixture.detectChanges();
      }

      expect(
        el.querySelector('.plan-action-card')
      ).not.toBeNull();

      expect(component.canExportActions).toBeTrue();
    });
  });

  it('should block unauthorized mutation handlers', () => {
    selectedRole.set(CompanyRole.AUDITOR);

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    fixture.detectChanges();

    component.toggleCreateForm();
    component.startEditing(action);
    component.requestDelete(action.id);

    expect(component.activeModal).toBeNull();
    expect(component.confirmDeleteActionId).toBeNull();

    component.newAction = {
      indicator_id: null,
      title: action.title,
      gap_description: action.gap_description,
      description: action.description,
      priority: action.priority,
      responsible: action.responsible,
      target_date: action.target_date
    };

    component.editingActionId = action.id;

    component.editAction = {
      ...component.newAction,
      status: action.status
    };

    component.confirmDeleteActionId = action.id;

    component.createAction();
    component.updateAction();
    component.deleteAction();

    expect(
      improvementActionService.createAction
    ).not.toHaveBeenCalled();

    expect(
      improvementActionService.updateAction
    ).not.toHaveBeenCalled();

    expect(
      improvementActionService.deleteAction
    ).not.toHaveBeenCalled();
  });

  it('should prevent ASG managers from deleting actions', () => {
    selectedRole.set(CompanyRole.ASG_MANAGER);

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    fixture.detectChanges();

    component.requestDelete(action.id);

    expect(component.confirmDeleteActionId).toBeNull();

    component.confirmDeleteActionId = action.id;
    component.deleteAction();

    expect(
      improvementActionService.deleteAction
    ).not.toHaveBeenCalled();
  });

  it('should revoke permissions immediately when the company changes', () => {
    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    fixture.detectChanges();

    expect(component.canDeleteAction).toBeTrue();

    selectedCompanyId.set(2);

    expect(component.canCreateAction).toBeFalse();
    expect(component.canEditAction).toBeFalse();
    expect(component.canDeleteAction).toBeFalse();
  });

  it('should hide mutation controls while membership data is loading', () => {
    improvementActionService.getActions.and.returnValue(
      of([action])
    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    contextLoading.set(true);

    fixture.detectChanges();

    const el: HTMLElement = fixture.nativeElement;

    expect(component.canCreateAction).toBeFalse();
    expect(component.canEditAction).toBeFalse();
    expect(component.canDeleteAction).toBeFalse();

    expect(
      el.querySelector('.plan-create-button')
    ).toBeNull();

    expect(
      el.querySelector('.plan-action-menu-trigger')
    ).toBeNull();
  });

  it('should deny mutations when the membership context has an error', () => {
    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    contextError.set(true);

    fixture.detectChanges();

    expect(component.canCreateAction).toBeFalse();
    expect(component.canEditAction).toBeFalse();
    expect(component.canDeleteAction).toBeFalse();
  });

  it('should close an idle edit modal after a role downgrade', () => {
    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    component.startEditing(action);

    fixture.detectChanges();

    expect(component.activeModal).toBe('edit');

    selectedRole.set(CompanyRole.AUDITOR);

    fixture.detectChanges();

    expect(component.activeModal).toBeNull();
    expect(component.editingActionId).toBeNull();
    expect(component.canEditAction).toBeFalse();
  });

  describe('improvement action filters', () => {
    beforeEach(() => {
      improvementActionService.getActions.and.returnValue(
        of([
          {
            ...action,
            id: 101,
            title: 'Optimización energética',
            description: 'Implementar iluminación LED',
            responsible: 'Operaciones',
            status: 'PENDING'
          },
          {
            ...action,
            id: 102,
            title: 'Gestión de residuos',
            description: 'Separación de residuos',
            responsible: 'Gestión Ambiental',
            status: 'IN_PROGRESS'
          },
          {
            ...action,
            id: 103,
            title: 'Capacitación',
            description: 'Formación sostenible',
            responsible: 'Recursos Humanos',
            status: 'COMPLETED'
          },
          {
            ...action,
            id: 104,
            title: 'Políticas internas',
            description: 'Actualizar procedimientos',
            responsible: 'Dirección General',
            status: 'CANCELLED'
          }
        ])
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      fixture.detectChanges();
    });

    it('should show all actions without active filters', () => {
      expect(component.filteredActions.length).toBe(4);
      expect(component.hasActiveFilters).toBeFalse();
    });

    it('should search titles ignoring accents and case', () => {
      component.setSearchQuery('OPTIMIZACION ENERGETICA');

      expect(
        component.filteredActions.map(item => item.id)
      ).toEqual([101]);
    });

    it('should search action descriptions', () => {
      component.setSearchQuery('iluminacion LED');

      expect(
        component.filteredActions.map(item => item.id)
      ).toEqual([101]);
    });

    it('should search action owners', () => {
      component.setSearchQuery('gestion ambiental');

      expect(
        component.filteredActions.map(item => item.id)
      ).toEqual([102]);
    });

    it('should ignore leading and trailing search spaces', () => {
      component.setSearchQuery('   operaciones   ');

      expect(
        component.filteredActions.map(item => item.id)
      ).toEqual([101]);
    });

    [
      { status: 'PENDING', id: 101 },
      { status: 'IN_PROGRESS', id: 102 },
      { status: 'COMPLETED', id: 103 },
      { status: 'CANCELLED', id: 104 }
    ].forEach(({ status, id }) => {
      it(`should filter actions with status ${status}`, () => {
        component.setStatusFilter(status);

        expect(
          component.filteredActions.map(item => item.id)
        ).toEqual([id]);
      });
    });

    it('should combine search and status filters', () => {
      component.setSearchQuery('gestion');
      component.setStatusFilter('IN_PROGRESS');

      expect(
        component.filteredActions.map(item => item.id)
      ).toEqual([102]);

      component.setStatusFilter('COMPLETED');

      expect(component.filteredActions).toEqual([]);
    });

    it('should restore all actions when filters are cleared', () => {
      component.setSearchQuery('residuos');
      component.setStatusFilter('IN_PROGRESS');

      component.clearFilters();

      expect(component.searchQuery).toBe('');
      expect(component.statusFilter).toBe('ALL');
      expect(component.filteredActions.length).toBe(4);
      expect(component.hasActiveFilters).toBeFalse();
    });

    it('should handle invalid status filters safely', () => {
      component.setStatusFilter('INVALID');

      expect(component.statusFilter).toBe('ALL');
      expect(component.filteredActions.length).toBe(4);
    });

    it('should preserve source actions and progress', () => {
      const originalActions = [...component.actions];
      const originalProgress = component.progress;

      component.setSearchQuery('capacitacion');
      component.setStatusFilter('COMPLETED');

      expect(component.filteredActions.length).toBe(1);
      expect(component.actions).toEqual(originalActions);
      expect(component.progress).toEqual(originalProgress);
    });

    it('should filter cards through the search input', () => {
      const el: HTMLElement = fixture.nativeElement;

      const input = el.querySelector<HTMLInputElement>(
        '#plan-action-search'
      )!;

      input.value = 'residuos';
      input.dispatchEvent(new Event('input'));

      fixture.detectChanges();

      expect(
        el.querySelectorAll('app-plan-action-card').length
      ).toBe(1);

      expect(
        el.querySelector('.plan-filters__count')?.textContent
      ).toMatch(/Mostrando\s+1\s+de 4 acciones/);
    });

    it('should filter cards through the status selector', () => {
      const el: HTMLElement = fixture.nativeElement;

      const select = el.querySelector<HTMLSelectElement>(
        '#plan-action-status'
      )!;

      select.value = 'CANCELLED';
      select.dispatchEvent(new Event('change'));

      fixture.detectChanges();

      expect(
        el.querySelectorAll('app-plan-action-card').length
      ).toBe(1);

      expect(
        el.querySelector('.plan-action-card__title')?.textContent
      ).toContain('Políticas internas');
    });

    it('should show a dedicated empty state without matches', () => {
      component.setSearchQuery('sin coincidencias');

      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      expect(
        el.querySelector('.plan-filter-empty')
      ).not.toBeNull();

      expect(
        el.querySelectorAll('app-plan-action-card').length
      ).toBe(0);

      expect(component.actions.length).toBe(4);
      expect(component.canExportActions).toBeTrue();
    });

    it('should clear filters using the empty-state button', () => {
      component.setSearchQuery('sin coincidencias');

      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      el.querySelector<HTMLButtonElement>(
        '.plan-filter-empty button'
      )!.click();

      fixture.detectChanges();

      expect(
        el.querySelector('.plan-filter-empty')
      ).toBeNull();

      expect(
        el.querySelectorAll('app-plan-action-card').length
      ).toBe(4);
    });

    it('should reset filters when the evaluation changes', () => {
      component.setSearchQuery('residuos');
      component.setStatusFilter('IN_PROGRESS');

      routeParams.next(
        convertToParamMap({ evaluationId: '11' })
      );

      fixture.detectChanges();

      expect(component.searchQuery).toBe('');
      expect(component.statusFilter).toBe('ALL');
    });

    it('should keep filters when the action list is refreshed', () => {
      component.setSearchQuery('residuos');
      component.setStatusFilter('IN_PROGRESS');

      component.loadActions();

      fixture.detectChanges();

      expect(component.searchQuery).toBe('residuos');
      expect(component.statusFilter).toBe('IN_PROGRESS');
      expect(component.filteredActions.length).toBe(1);
    });

    it('should remove the search filter independently', () => {
      component.setSearchQuery('residuos');
      component.setStatusFilter('IN_PROGRESS');

      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      el.querySelector<HTMLButtonElement>(
        '[data-testid="clear-search-filter"]'
      )!.click();

      fixture.detectChanges();

      expect(component.searchQuery).toBe('');
      expect(component.statusFilter).toBe('IN_PROGRESS');
      expect(component.filteredActions.length).toBe(1);

      expect(
        el.querySelector('[data-testid="clear-search-filter"]')
      ).toBeNull();

      expect(
        el.querySelector('[data-testid="clear-status-filter"]')
      ).not.toBeNull();
    });

    it('should remove the status filter independently', () => {
      component.setSearchQuery('residuos');
      component.setStatusFilter('IN_PROGRESS');

      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      el.querySelector<HTMLButtonElement>(
        '[data-testid="clear-status-filter"]'
      )!.click();

      fixture.detectChanges();

      expect(component.searchQuery).toBe('residuos');
      expect(component.statusFilter).toBe('ALL');
      expect(component.filteredActions.length).toBe(1);

      expect(
        el.querySelector('[data-testid="clear-status-filter"]')
      ).toBeNull();

      expect(
        el.querySelector('[data-testid="clear-search-filter"]')
      ).not.toBeNull();
    });

    it('should not display filter chips without active filters', () => {
      component.clearFilters();

      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      expect(
        el.querySelectorAll('.plan-filter-chip').length
      ).toBe(0);
    });

    it('should display the results count outside the filter card', () => {
      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      expect(
        el.querySelector('.plan-filters .plan-filters__count')
      ).toBeNull();

      expect(
        el.querySelector(
          '.plan-filters-summary .plan-filters__count'
        )
      ).not.toBeNull();
    });

    it('should preserve the complete action title in the DOM', () => {
      const longTitle =
        'Actualizar las políticas internas de cumplimiento empresarial y establecer responsabilidades para todos los departamentos.';

      component.actions = [
        {
          ...action,
          title: longTitle
        }
      ];

      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      expect(
        el.querySelector(
          '.plan-action-card__title'
        )?.textContent?.trim()
      ).toBe(longTitle);

      expect(component.actions[0].title).toBe(longTitle);
    });

    it('should keep filtering available for read-only users', () => {
      selectedRole.set(CompanyRole.AUDITOR);

      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      expect(
        el.querySelector('#plan-action-search')
      ).not.toBeNull();

      expect(
        el.querySelector('#plan-action-status')
      ).not.toBeNull();

      expect(
        el.querySelector('.plan-create-button')
      ).toBeNull();
    });
  });

  describe('direct action navigation', () => {
    const linkedAction: ImprovementAction = {
      ...action,
      ai_recommendation_id: 31
    };

    async function settleNavigation(): Promise<void> {
      await Promise.resolve();
      fixture.detectChanges();
      await fixture.whenStable();
      fixture.detectChanges();
    }

    function navigateToAction(
      actionId: string | string[] = String(action.id),
      evaluationId = '10'
    ): void {
      queryParams.next(convertToParamMap({ actionId }));
      routeParams.next(convertToParamMap({ evaluationId }));
    }

    it('D01 opens the existing details modal from the URL', async () => {
      improvementActionService.getActions.and.returnValue(
        of([linkedAction])
      );

      navigateToAction();
      await settleNavigation();

      expect(component.activeModal).toBe('details');
      expect(component.selectedDetailsAction).toEqual(linkedAction);

      expect(
        fixture.nativeElement.querySelector('app-plan-action-details')
      ).not.toBeNull();

      expect(
        improvementActionService.getActions
      ).toHaveBeenCalledOnceWith(10);
    });

    it('D02 waits for the authorized action list', async () => {
      const pending = new Subject<ImprovementAction[]>();

      improvementActionService.getActions.and.returnValue(
        pending.asObservable()
      );

      navigateToAction();
      await settleNavigation();

      expect(component.activeModal).toBeNull();

      pending.next([linkedAction]);
      pending.complete();

      await settleNavigation();

      expect(component.selectedDetailsAction).toEqual(linkedAction);
      expect(component.activeModal).toBe('details');
    });

    it('D03 preserves conventional navigation without actionId', async () => {
      improvementActionService.getActions.and.returnValue(
        of([linkedAction])
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      await settleNavigation();

      expect(component.activeModal).toBeNull();
      expect(component.actionReferenceError).toBeNull();
      expect(component.actions).toEqual([linkedAction]);
    });

    it('D04 reports malformed references without hiding the plan', async () => {
      improvementActionService.getActions.and.returnValue(
        of([linkedAction])
      );

      navigateToAction('invalid');
      await settleNavigation();

      expect(component.activeModal).toBeNull();
      expect(component.actionReferenceError).not.toBeNull();
      expect(component.actions).toEqual([linkedAction]);
      expect(component.errorMessage).toBeNull();

      expect(
        fixture.nativeElement.querySelector(
          '[data-testid="plan-action-reference-error"]'
        )
      ).not.toBeNull();
    });

    it('D05 rejects duplicated action references', async () => {
      improvementActionService.getActions.and.returnValue(
        of([linkedAction])
      );

      navigateToAction([
        String(action.id),
        String(action.id)
      ]);

      await settleNavigation();

      expect(component.activeModal).toBeNull();
      expect(component.actionReferenceError).not.toBeNull();
    });

    it('D06 rejects unavailable and foreign evaluation actions', async () => {
      improvementActionService.getActions.and.returnValue(
        of([
          {
            ...linkedAction,
            evaluation_id: 11
          }
        ])
      );

      navigateToAction();
      await settleNavigation();

      expect(component.activeModal).toBeNull();
      expect(component.selectedDetailsAction).toBeNull();
      expect(component.actionReferenceError).toBe(
        'La acción de mejora solicitada no está disponible.'
      );
    });

    it('D07 does not reopen consumed references after reload', async () => {
      improvementActionService.getActions.and.returnValue(
        of([linkedAction])
      );

      navigateToAction();
      await settleNavigation();

      expect(component.activeModal).toBe('details');

      component.closeDetails();
      component.loadActions();

      await settleNavigation();

      expect(component.activeModal).toBeNull();
      expect(component.selectedDetailsAction).toBeNull();
    });

    it('D08 discards obsolete responses after a company change', async () => {
      const pending = new Subject<ImprovementAction[]>();

      improvementActionService.getActions.and.returnValue(
        pending.asObservable()
      );

      navigateToAction();

      selectedCompanyId.set(2);
      fixture.detectChanges();

      pending.next([linkedAction]);
      pending.complete();

      await settleNavigation();

      expect(component.activeModal).toBeNull();
      expect(component.selectedDetailsAction).toBeNull();
      expect(component.actions).toEqual([]);
    });

    it('D09 discards obsolete responses after an evaluation change', async () => {
      const pending = new Subject<ImprovementAction[]>();

      improvementActionService.getActions.and.returnValues(
        pending.asObservable(),
        of([])
      );

      navigateToAction();

      queryParams.next(convertToParamMap({}));

      routeParams.next(
        convertToParamMap({ evaluationId: '11' })
      );

      pending.next([linkedAction]);
      pending.complete();

      await settleNavigation();

      expect(component.activeModal).toBeNull();
      expect(component.selectedDetailsAction).toBeNull();
      expect(component.actions).toEqual([]);
    });

    it('D10 handles query-only navigation without reloading or mutating data', async () => {
      improvementActionService.getActions.and.returnValue(
        of([linkedAction])
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      await settleNavigation();

      queryParams.next(
        convertToParamMap({
          actionId: String(action.id)
        })
      );

      await settleNavigation();

      expect(component.activeModal).toBe('details');

      expect(
        improvementActionService.getActions
      ).toHaveBeenCalledTimes(1);

      expect(improvementActionService.createAction)
        .not.toHaveBeenCalled();

      expect(improvementActionService.updateAction)
        .not.toHaveBeenCalled();

      expect(improvementActionService.deleteAction)
        .not.toHaveBeenCalled();
    });
  });

  describe('improvement action details', () => {
    beforeEach(() => {
      improvementActionService.getActions.and.returnValue(
        of([action])
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      fixture.detectChanges();
    });

    it('should open action details using the card button', () => {
      const el: HTMLElement = fixture.nativeElement;

      el.querySelector<HTMLButtonElement>(
        '.plan-action-card__details-button'
      )!.click();

      fixture.detectChanges();

      expect(component.activeModal).toBe('details');
      expect(component.selectedDetailsAction).toEqual(action);

      expect(
        el.querySelector('.plan-details-modal')
      ).not.toBeNull();
    });

    it('should display complete action information', () => {
      const longAction = {
        ...action,
        title: 'Título de acción '.repeat(12).trim(),
        description: 'Descripción detallada '.repeat(60).trim(),
        gap_description: 'Brecha identificada '.repeat(50).trim()
      };

      component.actions = [longAction];

      component.openDetails(longAction);

      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      expect(
        el.querySelector('.plan-details-modal__action-title')
          ?.textContent?.trim()
      ).toBe(longAction.title);

      expect(
        el.querySelector('.plan-details-modal__description')
          ?.textContent?.trim()
      ).toBe(longAction.description);

      expect(
        el.querySelector('.plan-details-modal__gap')
          ?.textContent?.trim()
      ).toBe(longAction.gap_description);

      expect(
        el.querySelector('.plan-details-modal__responsible')
          ?.textContent?.trim()
      ).toBe(longAction.responsible);
    });

    it('should show the semantic target date', () => {
      component.openDetails(action);
      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      expect(
        el.querySelector('.plan-details-modal time')
          ?.getAttribute('datetime')
      ).toBe(action.target_date);
    });

    it('should omit the indicator section without an association', () => {
      component.openDetails(action);
      fixture.detectChanges();

      expect(
        fixture.nativeElement.querySelector(
          '[data-testid="details-indicator"]'
        )
      ).toBeNull();
    });

    it('should display the associated indicator identifier', () => {
      const linkedAction = {
        ...action,
        indicator_id: 42
      };

      component.actions = [linkedAction];
      component.openDetails(linkedAction);

      fixture.detectChanges();

      expect(
        fixture.nativeElement.querySelector(
          '[data-testid="details-indicator"]'
        )?.textContent
      ).toContain('Indicador #42');
    });

    it('should close details using the header close button', () => {
      component.openDetails(action);
      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      el.querySelector<HTMLButtonElement>(
        '.plan-details-modal .btn-close'
      )!.click();

      fixture.detectChanges();

      expect(component.activeModal).toBeNull();
      expect(component.selectedDetailsAction).toBeNull();

      expect(
        el.querySelector('.plan-details-modal')
      ).toBeNull();
    });

    it('should close details with Escape', () => {
      component.openDetails(action);
      fixture.detectChanges();

      component.onEscapeKey();
      fixture.detectChanges();

      expect(component.activeModal).toBeNull();
      expect(component.selectedDetailsAction).toBeNull();
    });

    it('should preserve filters after opening and closing details', () => {
      component.setSearchQuery('energética');
      component.setStatusFilter('PENDING');

      component.openDetails(action);
      component.closeDetails();

      expect(component.searchQuery).toBe('energética');
      expect(component.statusFilter).toBe('PENDING');
    });

    it('should lock and restore body scrolling', () => {
      const originalOverflow = document.body.style.overflow;

      try {
        document.body.style.overflow = 'auto';

        component.openDetails(action);

        expect(document.body.style.overflow).toBe('hidden');

        component.closeDetails();

        expect(document.body.style.overflow).toBe('auto');
      } finally {
        component.closeDetails();
        document.body.style.overflow = originalOverflow;
      }
    });

    it('should make the background content inert', () => {
      component.openDetails(action);
      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      expect(
        el.querySelector('.improvement-plan-shell')
          ?.hasAttribute('inert')
      ).toBeTrue();

      component.closeDetails();
      fixture.detectChanges();

      expect(
        el.querySelector('.improvement-plan-shell')
          ?.hasAttribute('inert')
      ).toBeFalse();
    });

    it('should close details after an evaluation change', () => {
      component.openDetails(action);

      routeParams.next(
        convertToParamMap({ evaluationId: '11' })
      );

      fixture.detectChanges();

      expect(component.activeModal).toBeNull();
      expect(component.selectedDetailsAction).toBeNull();
    });

    it('should close details after a company change', () => {
      component.openDetails(action);

      selectedCompanyId.set(2);

      TestBed.tick();
      fixture.detectChanges();

      expect(component.activeModal).toBeNull();
      expect(component.selectedDetailsAction).toBeNull();
    });

    it('should reject an action outside the current evaluation', () => {
      component.openDetails({
        ...action,
        evaluation_id: 20
      });

      expect(component.activeModal).toBeNull();
    });

    it('should reject an action outside the loaded list', () => {
      component.openDetails({
        ...action,
        id: 99999
      });

      expect(component.activeModal).toBeNull();
    });

    it('should not issue additional requests when opening details', () => {
      const actionsRequests =
        improvementActionService.getActions.calls.count();

      const progressRequests =
        improvementActionService.getProgressMetrics.calls.count();

      component.openDetails(action);
      component.closeDetails();

      expect(
        improvementActionService.getActions.calls.count()
      ).toBe(actionsRequests);

      expect(
        improvementActionService.getProgressMetrics.calls.count()
      ).toBe(progressRequests);
    });

    [
      {
        role: CompanyRole.COMPANY_ADMIN,
        edit: true,
        remove: true
      },
      {
        role: CompanyRole.ASG_MANAGER,
        edit: true,
        remove: false
      },
      {
        role: CompanyRole.COLLABORATOR,
        edit: false,
        remove: false
      },
      {
        role: CompanyRole.AUDITOR,
        edit: false,
        remove: false
      }
    ].forEach(({ role, edit, remove }) => {
      it(`should enforce details menu permissions for ${role}`, () => {
        selectedRole.set(role);

        component.openDetails(action);
        fixture.detectChanges();

        const el: HTMLElement = fixture.nativeElement;

        expect(component.activeModal).toBe('details');

        const trigger = el.querySelector<HTMLButtonElement>(
          '.plan-details-menu-trigger'
        );

        expect(!!trigger).toBe(edit || remove);

        if (trigger) {
          trigger.click();
          fixture.detectChanges();

          expect(
            !!document.querySelector(
              '[data-testid="details-edit"]'
            )
          ).toBe(edit);

          expect(
            !!document.querySelector(
              '[data-testid="details-delete"]'
            )
          ).toBe(remove);

          trigger.click();
          fixture.detectChanges();
        }
      });
    });

    it('should switch from details to the edit modal', () => {
      component.openDetails(action);
      component.editFromDetails(action);

      fixture.detectChanges();

      expect(component.activeModal).toBe('edit');
      expect(component.selectedDetailsAction).toBeNull();
      expect(component.editingActionId).toBe(action.id);

      expect(
        fixture.nativeElement.querySelectorAll('[role="dialog"]').length
      ).toBe(1);
    });

    it('should forward deletion from details without deleting immediately', () => {
      component.openDetails(action);
      component.deleteFromDetails(action.id);

      fixture.detectChanges();

      expect(component.activeModal).toBe('delete');
      expect(component.selectedDetailsAction).toBeNull();
      expect(component.confirmDeleteActionId).toBe(action.id);

      expect(
        improvementActionService.deleteAction
      ).not.toHaveBeenCalled();
    });

    it('should block unauthorized operations from details', () => {
      selectedRole.set(CompanyRole.AUDITOR);

      component.openDetails(action);
      component.editFromDetails(action);
      component.deleteFromDetails(action.id);

      expect(component.activeModal).toBe('details');
      expect(component.editingActionId).toBeNull();
      expect(component.confirmDeleteActionId).toBeNull();

      expect(
        improvementActionService.deleteAction
      ).not.toHaveBeenCalled();
    });

    it('should expose an accessible modal without a footer', () => {
      component.openDetails(action);
      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      const modal = el.querySelector<HTMLElement>(
        '.plan-details-modal'
      )!;

      expect(modal.getAttribute('role')).toBe('dialog');
      expect(modal.getAttribute('aria-modal')).toBe('true');

      expect(
        modal.querySelector(
          '#' + modal.getAttribute('aria-labelledby')
        )
      ).not.toBeNull();

      expect(modal.querySelector('.modal-footer')).toBeNull();

      expect(
        modal.querySelector('.btn-close')
          ?.getAttribute('aria-label')
      ).toBe('Cerrar detalles');
    });
  });

  describe('improvement action deletion modal', () => {
    beforeEach(() => {
      improvementActionService.getActions.and.returnValue(
        of([action])
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      fixture.detectChanges();
    });

    it('should display deletion as an independent modal', () => {
      component.requestDelete(action.id);
      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      expect(component.activeModal).toBe('delete');

      expect(
        el.querySelector('.plan-delete-modal')
      ).not.toBeNull();

      expect(
        el.querySelector(
          '.plan-action-card .plan-delete-confirmation'
        )
      ).toBeNull();

      expect(
        el.querySelectorAll('app-plan-delete-confirmation').length
      ).toBe(1);
    });

    it('should identify the selected action by its full title', () => {
      const longTitle = 'Título de eliminación '.repeat(10).trim();

      component.actions = [
        { ...action, title: longTitle }
      ];

      component.requestDelete(action.id);
      fixture.detectChanges();

      expect(
        fixture.nativeElement.querySelector(
          '#plan-delete-action-title'
        )?.textContent?.trim()
      ).toBe(longTitle);
    });

    it('should expose valid alertdialog accessibility references', () => {
      component.requestDelete(action.id);
      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;
      const modal = el.querySelector<HTMLElement>(
        '.plan-delete-modal'
      )!;

      expect(modal.getAttribute('role')).toBe('alertdialog');
      expect(modal.getAttribute('aria-modal')).toBe('true');

      expect(
        modal.querySelector(
          '#' + modal.getAttribute('aria-labelledby')
        )
      ).not.toBeNull();

      const ids = modal.getAttribute('aria-describedby')!.split(' ');

      ids.forEach(id => {
        expect(modal.querySelector('#' + id)).not.toBeNull();
      });

      expect(modal.querySelector('.btn-close')).toBeNull();

      expect(
        modal.querySelector('button[cdkFocusInitial]:not(:disabled)')
      ).not.toBeNull();
    });

    it('should replace details without opening overlapping dialogs', () => {
      component.openDetails(action);
      fixture.detectChanges();

      component.deleteFromDetails(action.id);
      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      expect(component.activeModal).toBe('delete');
      expect(component.selectedDetailsAction).toBeNull();

      expect(
        el.querySelector('.plan-details-modal')
      ).toBeNull();

      expect(
        el.querySelectorAll(
          '[role="dialog"], [role="alertdialog"]'
        ).length
      ).toBe(1);

      expect(document.body.style.overflow).toBe('hidden');
    });

    it('should close deletion with Escape when idle', () => {
      component.requestDelete(action.id);

      component.onEscapeKey();
      fixture.detectChanges();

      expect(component.activeModal).toBeNull();
      expect(component.confirmDeleteActionId).toBeNull();

      expect(
        improvementActionService.deleteAction
      ).not.toHaveBeenCalled();
    });

    it('should lock and restore body scrolling for deletion', () => {
      const originalOverflow = document.body.style.overflow;

      try {
        document.body.style.overflow = 'auto';

        component.requestDelete(action.id);

        expect(document.body.style.overflow).toBe('hidden');

        component.cancelDelete();

        expect(document.body.style.overflow).toBe('auto');
        expect(component.activeModal).toBeNull();
      } finally {
        component.cancelDelete();
        document.body.style.overflow = originalOverflow;
      }
    });

    it('should make the background inert during deletion', () => {
      component.requestDelete(action.id);
      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      expect(
        el.querySelector('.improvement-plan-shell')
          ?.hasAttribute('inert')
      ).toBeTrue();

      component.cancelDelete();
      fixture.detectChanges();

      expect(
        el.querySelector('.improvement-plan-shell')
          ?.hasAttribute('inert')
      ).toBeFalse();
    });

    it('should reject unknown actions for deletion', () => {
      component.requestDelete(99999);

      expect(component.activeModal).toBeNull();
      expect(component.confirmDeleteActionId).toBeNull();
    });

    it('should reject deletion without an active confirmation modal', () => {
      component.confirmDeleteActionId = action.id;

      component.deleteAction();

      expect(
        improvementActionService.deleteAction
      ).not.toHaveBeenCalled();
    });

    it('should prevent overlapping create or edit modals', () => {
      component.requestDelete(action.id);

      component.toggleCreateForm();
      component.startEditing(action);

      expect(component.activeModal).toBe('delete');
      expect(component.editingActionId).toBeNull();
      expect(component.showCreateForm).toBeFalse();
    });

    it('should preserve active filters when cancelling deletion', () => {
      component.setSearchQuery('energética');
      component.setStatusFilter('PENDING');

      component.requestDelete(action.id);
      component.cancelDelete();

      expect(component.searchQuery).toBe('energética');
      expect(component.statusFilter).toBe('PENDING');
    });

    it('should preserve filters after successful deletion', () => {
      improvementActionService.deleteAction.and.returnValue(
        of(undefined)
      );

      improvementActionService.getActions.and.returnValue(
        of([])
      );

      component.setSearchQuery('energética');
      component.setStatusFilter('PENDING');

      component.requestDelete(action.id);
      component.deleteAction();

      fixture.detectChanges();

      expect(component.activeModal).toBeNull();
      expect(component.actions).toEqual([]);
      expect(component.searchQuery).toBe('energética');
      expect(component.statusFilter).toBe('PENDING');
    });

    describe('AI recommendation conflict accessibility', () => {
      function conflictResponse(): HttpErrorResponse {
        return new HttpErrorResponse({
          status: 409,
          error: {
            detail:
              'Improvement action linked to an AI recommendation cannot be deleted'
          }
        });
      }

      function preparePendingDelete(): Subject<void> {
        const pendingDelete = new Subject<void>();

        improvementActionService.deleteAction.and.returnValue(
          pendingDelete.asObservable()
        );

        component.requestDelete(action.id);
        fixture.detectChanges();

        return pendingDelete;
      }

      function modalElement(): HTMLElement | null {
        return fixture.nativeElement.querySelector(
          '.plan-delete-modal'
        );
      }

      function modalButtons(): HTMLButtonElement[] {
        const el: HTMLElement = fixture.nativeElement;

        return Array.from(
          el.querySelectorAll<HTMLButtonElement>(
            '.plan-delete-modal .modal-footer button'
          )
        );
      }

      it('A01 should expose busy state during an asynchronous delete', () => {
        const pendingDelete = preparePendingDelete();

        component.deleteAction();
        fixture.detectChanges();

        const buttons = modalButtons();

        expect(buttons.length).toBe(2);
        expect(buttons.every(button => button.disabled)).toBeTrue();

        expect(
          modalElement()
            ?.querySelector('.modal-content')
            ?.getAttribute('aria-busy')
        ).toBe('true');

        expect(
          modalElement()
            ?.querySelector('.modal-body')
            ?.getAttribute('tabindex')
        ).toBe('0');

        pendingDelete.error(conflictResponse());
        fixture.detectChanges();

        expect(component.deleteConflict).toBeTrue();

        expect(
          modalElement()
            ?.querySelector('.modal-content')
            ?.getAttribute('aria-busy')
        ).toBe('false');

        expect(modalButtons()[0].disabled).toBeFalse();
        expect(modalButtons()[1].disabled).toBeTrue();
      });

      it('A02 should restore focus to Close after an asynchronous conflict', async () => {
        const pendingDelete = preparePendingDelete();

        await fixture.whenStable();
        fixture.detectChanges();

        const confirmButton = modalButtons()[1];

        expect(confirmButton).toBeDefined();
        expect(confirmButton.disabled).toBeFalse();

        confirmButton.focus();

        expect(document.activeElement).toBe(confirmButton);

        confirmButton.click();
        fixture.detectChanges();

        expect(component.deletingActionId).toBe(action.id);

        await fixture.whenStable();

        pendingDelete.error(conflictResponse());

        fixture.detectChanges();
        await fixture.whenStable();
        fixture.detectChanges();

        const closeButton = modalButtons()[0];

        expect(component.deleteConflict).toBeTrue();
        expect(closeButton.disabled).toBeFalse();
        expect(closeButton.textContent).toContain('Cerrar');

        const active = document.activeElement;

        console.info(
          'AI_CONFLICT_FOCUS_DIAGNOSTIC',
          active?.tagName,
          active?.className,
          active === closeButton
        );

        expect(document.activeElement)
          .withContext(
            'Focus must return to the enabled Close button'
          )
          .toBe(closeButton);
      });

      it('A03 should maintain valid accessible conflict references', () => {
        const pendingDelete = preparePendingDelete();

        component.deleteAction();
        pendingDelete.error(conflictResponse());

        fixture.detectChanges();

        const dialog = modalElement()!;

        const ids = (
          dialog.getAttribute('aria-describedby') ?? ''
        ).split(/\s+/).filter(Boolean);

        expect(dialog.getAttribute('role')).toBe('alertdialog');
        expect(dialog.getAttribute('aria-modal')).toBe('true');

        expect(ids).toContain('plan-delete-error');

        for (const id of ids) {
          expect(dialog.querySelector('#' + id))
            .withContext('Missing ARIA description: ' + id)
            .not.toBeNull();
        }

        expect(
          dialog.querySelector('#plan-delete-error')
            ?.getAttribute('role')
        ).toBe('alert');

        expect(
          dialog.querySelector('#plan-delete-modal-warning')
        ).toBeNull();
      });

      it('A04 should close an idle conflict with Escape and restore scrolling', () => {
        const previousOverflow = document.body.style.overflow;

        try {
          document.body.style.overflow = 'auto';

          const pendingDelete = preparePendingDelete();

          expect(document.body.style.overflow).toBe('hidden');

          component.deleteAction();
          pendingDelete.error(conflictResponse());

          fixture.detectChanges();

          expect(component.deleteConflict).toBeTrue();

          component.onEscapeKey();
          fixture.detectChanges();

          expect(component.activeModal).toBeNull();
          expect(component.deleteConflict).toBeFalse();
          expect(component.deleteError).toBeNull();
          expect(document.body.style.overflow).toBe('auto');

          expect(
            improvementActionService.deleteAction
          ).toHaveBeenCalledTimes(1);
        } finally {
          component.cancelDelete();
          document.body.style.overflow = previousOverflow;
        }
      });

      it('A05 should ignore an obsolete conflict after evaluation changes', () => {
        const pendingDelete = preparePendingDelete();

        component.deleteAction();

        expect(component.deletingActionId).toBe(action.id);

        routeParams.next(
          convertToParamMap({ evaluationId: '11' })
        );

        fixture.detectChanges();

        pendingDelete.error(conflictResponse());
        fixture.detectChanges();

        expect(component.activeModal).toBeNull();
        expect(component.deleteConflict).toBeFalse();
        expect(component.deleteError).toBeNull();
        expect(component.deletingActionId).toBeNull();

        expect(modalElement()).toBeNull();
      });
    });

    describe('AI recommendation child deletion protection', () => {
      function makeCard(
        recommendationId: number | null
      ): PlanActionCardComponent {
        const child = new PlanActionCardComponent();

        child.action = {
          ...action,
          ai_recommendation_id: recommendationId
        };

        child.canEdit = true;
        child.canDelete = true;

        return child;
      }

      function makeDetails(
        recommendationId: number | null
      ): PlanActionDetailsComponent {
        const child = new PlanActionDetailsComponent();

        child.action = {
          ...action,
          ai_recommendation_id: recommendationId
        };

        child.canEdit = true;
        child.canDelete = true;

        return child;
      }

      function makeConfirmation(
        recommendationId: number | null
      ): PlanDeleteConfirmationComponent {
        const child = new PlanDeleteConfirmationComponent();

        child.action = {
          ...action,
          ai_recommendation_id: recommendationId
        };

        child.canDelete = true;

        return child;
      }

      function renderLinkedAction(): void {
        component.actions = component.actions.map(item =>
          item.id === action.id
            ? { ...item, ai_recommendation_id: 31 }
            : item
        );

        fixture.detectChanges();
      }

      it('H01 should block direct card deletion for an AI action', () => {
        const child = makeCard(31);
        const emitted = spyOn(child.deleteRequested, 'emit');

        expect(child.isAiLinked).toBeTrue();

        child.requestDelete();

        expect(emitted).not.toHaveBeenCalled();
      });

      it('H02 should allow authorized manual card deletion', () => {
        const child = makeCard(null);
        const emitted = spyOn(child.deleteRequested, 'emit');

        expect(child.isAiLinked).toBeFalse();

        child.requestDelete();

        expect(emitted).toHaveBeenCalledOnceWith(action.id);

        child.canDelete = false;
        child.requestDelete();

        expect(emitted).toHaveBeenCalledTimes(1);
      });

      it('H03 should preserve card editing for an AI action', () => {
        const child = makeCard(31);
        const emitted = spyOn(child.editRequested, 'emit');

        child.requestEdit();

        expect(emitted).toHaveBeenCalledOnceWith(child.action);
      });

      it('H04 should block direct details deletion for an AI action', () => {
        const child = makeDetails(31);
        const emitted = spyOn(child.deleteRequested, 'emit');

        expect(child.isAiLinked).toBeTrue();

        child.requestDelete();

        expect(emitted).not.toHaveBeenCalled();
      });

      it('H05 should allow authorized manual details deletion', () => {
        const child = makeDetails(null);
        const emitted = spyOn(child.deleteRequested, 'emit');

        expect(child.isAiLinked).toBeFalse();

        child.requestDelete();

        expect(emitted).toHaveBeenCalledOnceWith(action.id);

        child.canDelete = false;
        child.requestDelete();

        expect(emitted).toHaveBeenCalledTimes(1);
      });

      it('H06 should preserve details editing for an AI action', () => {
        const child = makeDetails(31);
        const emitted = spyOn(child.editRequested, 'emit');

        child.requestEdit();

        expect(emitted).toHaveBeenCalledOnceWith(child.action);
      });

      it('H07 should block direct confirmation for an AI action', () => {
        const child = makeConfirmation(31);
        const emitted = spyOn(child.confirmed, 'emit');

        child.confirm();

        expect(emitted).not.toHaveBeenCalled();
      });

      it('H08 should block direct confirmation after an AI conflict', () => {
        const child = makeConfirmation(null);
        const emitted = spyOn(child.confirmed, 'emit');

        child.deleteConflict = true;
        child.confirm();

        expect(emitted).not.toHaveBeenCalled();
      });

      it('H09 should preserve authorized manual confirmation', () => {
        const child = makeConfirmation(null);
        const emitted = spyOn(child.confirmed, 'emit');

        child.confirm();

        expect(emitted).toHaveBeenCalledTimes(1);

        child.canDelete = false;
        child.confirm();

        expect(emitted).toHaveBeenCalledTimes(1);

        child.canDelete = true;
        child.deletingActionId = action.id;
        child.confirm();

        expect(emitted).toHaveBeenCalledTimes(1);
      });

      it('H10 should preserve cancellation after an AI conflict', () => {
        const child = makeConfirmation(null);
        const emitted = spyOn(child.cancelled, 'emit');

        child.deleteConflict = true;

        child.cancel();

        expect(emitted).toHaveBeenCalledTimes(1);

        child.deletingActionId = action.id;
        child.cancel();

        expect(emitted).toHaveBeenCalledTimes(1);
      });

      it('H11 should disable the linked card deletion menu item', async () => {
        renderLinkedAction();

        const el: HTMLElement = fixture.nativeElement;

        const trigger = el.querySelector<HTMLButtonElement>(
          '.plan-action-menu-trigger'
        );

        expect(trigger).not.toBeNull();

        trigger!.click();
        fixture.detectChanges();

        await fixture.whenStable();
        fixture.detectChanges();

        const item = document.querySelector<HTMLElement>(
          '[data-testid="card-delete"]'
        );

        const note = document.querySelector<HTMLElement>(
          '[data-testid="card-delete-protection"]'
        );

        expect(item).not.toBeNull();
        expect(item?.getAttribute('aria-disabled')).toBe('true');
        expect(item?.querySelector('.bi-lock')).not.toBeNull();

        expect(note?.textContent).toContain(
          'Las acciones vinculadas a IA no pueden eliminarse.'
        );

        expect(item?.getAttribute('aria-describedby')).toBe(note?.id);

        item?.click();
        fixture.detectChanges();

        expect(component.activeModal).toBeNull();

        expect(
          improvementActionService.deleteAction
        ).not.toHaveBeenCalled();
      });

      it('H12 should disable the linked details deletion menu item', async () => {
        renderLinkedAction();

        const linked = component.actions.find(
          item => item.id === action.id
        )!;

        component.openDetails(linked);
        fixture.detectChanges();

        expect(component.activeModal).toBe('details');

        const el: HTMLElement = fixture.nativeElement;

        const trigger = el.querySelector<HTMLButtonElement>(
          '.plan-details-menu-trigger'
        );

        expect(trigger).not.toBeNull();

        trigger!.click();
        fixture.detectChanges();

        await fixture.whenStable();
        fixture.detectChanges();

        const item = document.querySelector<HTMLElement>(
          '[data-testid="details-delete"]'
        );

        const note = document.querySelector<HTMLElement>(
          '[data-testid="details-delete-protection"]'
        );

        expect(item).not.toBeNull();
        expect(item?.getAttribute('aria-disabled')).toBe('true');
        expect(item?.querySelector('.bi-lock')).not.toBeNull();

        expect(note?.textContent).toContain(
          'Las acciones vinculadas a IA no pueden eliminarse.'
        );

        expect(item?.getAttribute('aria-describedby')).toBe(note?.id);

        item?.click();
        fixture.detectChanges();

        expect(component.activeModal).toBe('details');
        expect(component.confirmDeleteActionId).toBeNull();

        expect(
          improvementActionService.deleteAction
        ).not.toHaveBeenCalled();
      });
    });

    describe('AI recommendation visual origin', () => {
      function renderOrigin(recommendationId: number | null): void {
        component.actions = component.actions.map(item =>
          item.id === action.id
            ? {
                ...item,
                ai_recommendation_id: recommendationId
              }
            : item
        );

        fixture.detectChanges();
      }

      function openCurrentDetails(): void {
        const currentAction = component.actions.find(
          item => item.id === action.id
        )!;

        component.openDetails(currentAction);
        fixture.detectChanges();
      }

      function findOriginCard(): HTMLElement | null {
        return fixture.nativeElement.querySelector(
          '[data-testid="action-ai-origin"]'
        );
      }

      it('V01 should display AI origin on a linked action card', () => {
        renderOrigin(31);

        const origin = findOriginCard();

        expect(origin).not.toBeNull();
        expect(origin?.textContent).toContain('Originada mediante IA');

        expect(
          origin?.querySelector('.bi-stars')
        ).not.toBeNull();
      });

      it('V02 should omit AI origin on a manual action card', () => {
        renderOrigin(null);

        expect(findOriginCard()).toBeNull();
      });

      it('V03 should show the recommendation identifier in details', () => {
        renderOrigin(31);
        openCurrentDetails();

        expect(component.activeModal).toBe('details');

        const el: HTMLElement = fixture.nativeElement;

        expect(
          el.querySelector('[data-testid="details-ai-origin"]')
            ?.textContent
        ).toContain('Recomendación IA #31');

        expect(
          el.querySelector('[data-testid="details-manual-origin"]')
        ).toBeNull();
      });

      it('V04 should show unassociated origin for a manual action', () => {
        renderOrigin(null);
        openCurrentDetails();

        expect(component.activeModal).toBe('details');

        const el: HTMLElement = fixture.nativeElement;

        expect(
          el.querySelector('[data-testid="details-manual-origin"]')
            ?.textContent
        ).toContain('Sin recomendación IA asociada');

        expect(
          el.querySelector('[data-testid="details-ai-origin"]')
        ).toBeNull();
      });

      it('V05 should explain the human acceptance of an AI action', () => {
        renderOrigin(31);
        openCurrentDetails();

        const el: HTMLElement = fixture.nativeElement;

        const origin = el.querySelector(
          '[data-testid="details-action-origin"]'
        );

        expect(origin).not.toBeNull();

        expect(origin?.textContent).toContain(
          'Propuesta incorporada al plan mediante revisión y aceptación humana.'
        );
      });

      it('V06 should update the card origin when association changes', () => {
        renderOrigin(null);

        expect(findOriginCard()).toBeNull();

        renderOrigin(31);

        expect(findOriginCard()).not.toBeNull();

        renderOrigin(null);

        expect(findOriginCard()).toBeNull();
      });

      it('V07 should identify only linked actions in a mixed collection', () => {
        const manualAction = {
          ...action,
          ai_recommendation_id: null
        };

        const linkedAction = {
          ...action,
          id: action.id + 1000,
          title: 'AI-linked test action',
          ai_recommendation_id: 31
        };

        component.actions = [manualAction, linkedAction];
        fixture.detectChanges();

        const el: HTMLElement = fixture.nativeElement;

        const origins = el.querySelectorAll(
          '[data-testid="action-ai-origin"]'
        );

        const manualCard = el.querySelector(
          '#plan-action-title-' + manualAction.id
        )?.closest('.plan-action-card');

        const linkedCard = el.querySelector(
          '#plan-action-title-' + linkedAction.id
        )?.closest('.plan-action-card');

        expect(origins.length).toBe(1);
        expect(manualCard).not.toBeNull();
        expect(linkedCard).not.toBeNull();

        expect(
          manualCard?.querySelector('[data-testid="action-ai-origin"]')
        ).toBeNull();

        expect(
          linkedCard?.querySelector('[data-testid="action-ai-origin"]')
        ).not.toBeNull();
      });

      it('V08 should preserve action data when rendering AI origin', () => {
        renderOrigin(31);

        const before = component.actions.map(item => ({
          ...item
        }));

        openCurrentDetails();

        expect(component.actions).toEqual(before);

        expect(
          component.selectedDetailsAction?.ai_recommendation_id
        ).toBe(31);

        expect(
          improvementActionService.deleteAction
        ).not.toHaveBeenCalled();

        expect(
          improvementActionService.updateAction
        ).not.toHaveBeenCalled();
      });
    });

    describe('AI recommendation parent deletion protection', () => {
      function setLinkedAction(): void {
        component.actions = component.actions.map(item =>
          item.id === action.id
            ? { ...item, ai_recommendation_id: 31 }
            : item
        );

        fixture.detectChanges();
      }

      it('P11 should prevent opening deletion for a linked action', () => {
        setLinkedAction();

        component.requestDelete(action.id);
        fixture.detectChanges();

        expect(component.activeModal).toBeNull();
        expect(component.confirmDeleteActionId).toBeNull();
        expect(component.selectedDeleteAction).toBeNull();

        expect(
          improvementActionService.deleteAction
        ).not.toHaveBeenCalled();
      });

      it('P12 should preserve linked action details when deletion is requested', () => {
        setLinkedAction();

        const linked = component.actions.find(
          item => item.id === action.id
        )!;

        component.openDetails(linked);
        fixture.detectChanges();

        expect(component.activeModal).toBe('details');

        component.requestDelete(action.id);
        fixture.detectChanges();

        expect(component.activeModal).toBe('details');
        expect(component.selectedDetailsAction?.id).toBe(action.id);
        expect(component.confirmDeleteActionId).toBeNull();

        expect(
          improvementActionService.deleteAction
        ).not.toHaveBeenCalled();
      });

      it('P13 should revalidate origin immediately before deletion', () => {
        component.requestDelete(action.id);

        expect(component.activeModal).toBe('delete');

        setLinkedAction();

        expect(
          component.selectedDeleteAction?.ai_recommendation_id
        ).toBe(31);

        component.deleteAction();
        fixture.detectChanges();

        expect(component.activeModal).toBeNull();
        expect(component.confirmDeleteActionId).toBeNull();

        expect(
          improvementActionService.deleteAction
        ).not.toHaveBeenCalled();

        expect(
          component.actions.find(item => item.id === action.id)
            ?.ai_recommendation_id
        ).toBe(31);
      });

      it('P15a should block confirmation while actions are loading', () => {
        component.requestDelete(action.id);

        expect(component.activeModal).toBe('delete');

        try {
          component.loading = true;
          component.deleteAction();

          expect(
            improvementActionService.deleteAction
          ).not.toHaveBeenCalled();
        } finally {
          component.loading = false;
          component.cancelDelete();
        }
      });

      it('P15b should block confirmation while creating an action', () => {
        component.requestDelete(action.id);

        expect(component.activeModal).toBe('delete');

        try {
          component.saving = true;
          component.deleteAction();

          expect(
            improvementActionService.deleteAction
          ).not.toHaveBeenCalled();
        } finally {
          component.saving = false;
          component.cancelDelete();
        }
      });

      it('P15c should block confirmation while updating an action', () => {
        component.requestDelete(action.id);

        expect(component.activeModal).toBe('delete');

        try {
          component.updating = true;
          component.deleteAction();

          expect(
            improvementActionService.deleteAction
          ).not.toHaveBeenCalled();
        } finally {
          component.updating = false;
          component.cancelDelete();
        }
      });

      it('P10 should preserve manual action deletion confirmation', () => {
        component.requestDelete(action.id);
        fixture.detectChanges();

        expect(component.activeModal).toBe('delete');
        expect(component.selectedDeleteAction?.id).toBe(action.id);

        expect(
          component.selectedDeleteAction?.ai_recommendation_id
        ).toBeNull();

        const el: HTMLElement = fixture.nativeElement;

        const button = el.querySelector<HTMLButtonElement>(
          '[data-testid="delete-confirm"]'
        );

        expect(button).not.toBeNull();
        expect(button?.disabled).toBeFalse();

        component.cancelDelete();

        expect(
          improvementActionService.deleteAction
        ).not.toHaveBeenCalled();
      });

      it('P16 should preserve administrator-only deletion permission', () => {
        const restrictedRoles = [
          CompanyRole.ASG_MANAGER,
          CompanyRole.COLLABORATOR,
          CompanyRole.AUDITOR
        ];

        for (const role of restrictedRoles) {
          selectedRole.set(role);
          fixture.detectChanges();

          component.requestDelete(action.id);

          expect(component.canDeleteAction).toBeFalse();
          expect(component.activeModal).toBeNull();
          expect(component.confirmDeleteActionId).toBeNull();
        }

        expect(
          improvementActionService.deleteAction
        ).not.toHaveBeenCalled();
      });
    });

    describe('AI recommendation deletion conflict', () => {
      const conflictDetail =
        'Improvement action linked to an AI recommendation cannot be deleted';

      function simulateDeleteError(
        status: number,
        detail?: string
      ): void {
        improvementActionService.deleteAction.and.returnValue(
          throwError(() => new HttpErrorResponse({
            status,
            error: detail === undefined ? {} : { detail }
          }))
        );
      }

      function triggerConflict(): void {
        simulateDeleteError(409, conflictDetail);

        component.requestDelete(action.id);
        component.deleteAction();
        fixture.detectChanges();
      }

      function confirmButton(): HTMLButtonElement | null {
        return fixture.nativeElement.querySelector(
          '[data-testid="delete-confirm"]'
        );
      }

      it('C01 should recognize the specific AI deletion conflict', () => {
        triggerConflict();

        expect(component.deleteConflict).toBeTrue();
        expect(component.activeModal).toBe('delete');
        expect(component.deletingActionId).toBeNull();
        expect(component.confirmDeleteActionId).toBe(action.id);
      });

      it('C02 should display the specific traceability message', () => {
        triggerConflict();

        const el: HTMLElement = fixture.nativeElement;

        expect(
          el.querySelector('[data-testid="delete-error"]')?.textContent
        ).toContain('Para conservar su trazabilidad');

        expect(
          el.querySelector('[data-testid="delete-error"]')?.textContent
        ).toContain('Cancelada');

        expect(
          el.querySelector('#plan-delete-modal-title')?.textContent
        ).toContain('No se puede eliminar la acción');
      });

      it('C03 should disable confirmation but keep closing available', () => {
        triggerConflict();

        const el: HTMLElement = fixture.nativeElement;

        const buttons = Array.from(
          el.querySelectorAll<HTMLButtonElement>(
            '.plan-delete-modal .modal-footer button'
          )
        );

        expect(buttons.length).toBe(2);
        expect(buttons[0].disabled).toBeFalse();
        expect(buttons[0].textContent).toContain('Cerrar');
        expect(confirmButton()?.disabled).toBeTrue();
      });

      it('C04 should block another DELETE after the conflict', () => {
        triggerConflict();

        component.deleteAction();
        component.deleteAction();
        confirmButton()?.click();

        fixture.detectChanges();

        expect(
          improvementActionService.deleteAction
        ).toHaveBeenCalledTimes(1);

        expect(component.deleteConflict).toBeTrue();
      });

      it('C05 should reset the conflict when closing confirmation', () => {
        triggerConflict();

        component.cancelDelete();
        fixture.detectChanges();

        expect(component.deleteConflict).toBeFalse();
        expect(component.deleteError).toBeNull();
        expect(component.confirmDeleteActionId).toBeNull();
        expect(component.activeModal).toBeNull();

        component.requestDelete(action.id);
        fixture.detectChanges();

        expect(component.deleteConflict).toBeFalse();
        expect(confirmButton()?.disabled).toBeFalse();
      });

      it('C06 should retain generic handling for another HTTP 409', () => {
        simulateDeleteError(
          409,
          'Improvement actions require a completed evaluation'
        );

        component.requestDelete(action.id);
        component.deleteAction();
        fixture.detectChanges();

        expect(component.deleteConflict).toBeFalse();
        expect(component.deleteError).toContain('No se pudo eliminar');
        expect(component.activeModal).toBe('delete');
        expect(confirmButton()?.disabled).toBeFalse();
      });

      it('C07 should permit retry after an HTTP 500 error', () => {
        simulateDeleteError(500, 'Internal Server Error');

        component.requestDelete(action.id);
        component.deleteAction();
        fixture.detectChanges();

        expect(component.deleteConflict).toBeFalse();
        expect(confirmButton()?.disabled).toBeFalse();

        component.deleteAction();

        expect(
          improvementActionService.deleteAction
        ).toHaveBeenCalledTimes(2);
      });

      it('C08 should retain generic handling for a connection error', () => {
        simulateDeleteError(0);

        component.requestDelete(action.id);
        component.deleteAction();
        fixture.detectChanges();

        expect(component.deleteConflict).toBeFalse();
        expect(component.deleteError).toContain('No se pudo eliminar');
        expect(confirmButton()?.disabled).toBeFalse();
      });

      it('C09 should not recognize a conflict without its exact detail', () => {
        simulateDeleteError(409);

        component.requestDelete(action.id);
        component.deleteAction();
        fixture.detectChanges();

        expect(component.deleteConflict).toBeFalse();
        expect(confirmButton()?.disabled).toBeFalse();

        simulateDeleteError(409, conflictDetail + ' unexpected');

        component.deleteAction();
        fixture.detectChanges();

        expect(component.deleteConflict).toBeFalse();
        expect(confirmButton()?.disabled).toBeFalse();
      });

      it('C10 should clear the conflict after a company change', () => {
        triggerConflict();

        selectedCompanyId.set(2);
        TestBed.tick();
        fixture.detectChanges();

        expect(component.deleteConflict).toBeFalse();
        expect(component.deleteError).toBeNull();
        expect(component.activeModal).toBeNull();
        expect(component.confirmDeleteActionId).toBeNull();
      });

      it('C11 should clear the conflict after an evaluation change', () => {
        triggerConflict();

        routeParams.next(
          convertToParamMap({ evaluationId: '11' })
        );

        fixture.detectChanges();

        expect(component.deleteConflict).toBeFalse();
        expect(component.deleteError).toBeNull();
        expect(component.activeModal).toBeNull();
      });

      it('C12 should clear the conflict when permissions are revoked', () => {
        triggerConflict();

        selectedRole.set(CompanyRole.ASG_MANAGER);
        fixture.detectChanges();

        expect(component.deleteConflict).toBeFalse();
        expect(component.deleteError).toBeNull();
        expect(component.activeModal).toBeNull();

        component.deleteAction();

        expect(
          improvementActionService.deleteAction
        ).toHaveBeenCalledTimes(1);
      });

      it('C13 should associate the conflict message with the dialog', () => {
        triggerConflict();

        const el: HTMLElement = fixture.nativeElement;

        const dialog = el.querySelector(
          '.plan-delete-modal[role="alertdialog"]'
        );

        expect(
          dialog?.getAttribute('aria-describedby')
        ).toContain('plan-delete-error');

        expect(
          el.querySelector('#plan-delete-error')
            ?.getAttribute('role')
        ).toBe('alert');

        expect(
          el.querySelector('#plan-delete-modal-warning')
        ).toBeNull();
      });

      it('C14 should preserve actions and their reported AI origin', () => {
        const originalActions = component.actions.map(item => ({
          ...item
        }));

        triggerConflict();

        expect(component.actions).toEqual(originalActions);

        expect(
          component.actions.find(item => item.id === action.id)
            ?.ai_recommendation_id
        ).toBeNull();

        expect(component.selectedDeleteAction?.id).toBe(action.id);
      });
    });

    it('should retain the modal and display server errors', () => {
      improvementActionService.deleteAction.and.returnValue(
        throwError(() => new Error('Request failed'))
      );

      component.requestDelete(action.id);
      component.deleteAction();

      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      expect(component.activeModal).toBe('delete');
      expect(component.deletingActionId).toBeNull();
      expect(component.confirmDeleteActionId).toBe(action.id);

      expect(
        el.querySelector('.plan-delete-modal [role="alert"]')
          ?.textContent
      ).toContain('No se pudo eliminar');

      expect(component.actions).toEqual([action]);
    });

    it('should prevent duplicate confirmation and cancellation while deleting', () => {
      const pendingDelete = new Subject<void>();

      improvementActionService.deleteAction.and.returnValue(
        pendingDelete.asObservable()
      );

      component.requestDelete(action.id);
      component.deleteAction();

      fixture.detectChanges();

      const el: HTMLElement = fixture.nativeElement;

      const buttons = Array.from(
        el.querySelectorAll<HTMLButtonElement>(
          '.plan-delete-modal .modal-footer button'
        )
      );

      expect(buttons.length).toBe(2);
      expect(buttons.every(button => button.disabled)).toBeTrue();

      const busyFocusTarget =
        el.querySelector<HTMLElement>(
          '.plan-delete-modal .modal-body[cdkFocusInitial]'
        );

      expect(busyFocusTarget).not.toBeNull();
      expect(busyFocusTarget?.tabIndex).toBe(0);

      expect(
        el.querySelector(
          '.plan-delete-modal button[cdkFocusInitial]'
        )
      ).toBeNull();

      expect(
        el.querySelector('.plan-action-button--danger-solid')
          ?.textContent
      ).toContain('Eliminando...');

      component.deleteAction();
      component.cancelDelete();
      component.onEscapeKey();

      expect(component.activeModal).toBe('delete');

      expect(
        improvementActionService.deleteAction
      ).toHaveBeenCalledOnceWith(10, action.id);

      pendingDelete.next(undefined);
      pendingDelete.complete();

      fixture.detectChanges();

      expect(component.activeModal).toBeNull();
    });

    it('should close deletion when administrator permissions are revoked', () => {
      component.requestDelete(action.id);
      fixture.detectChanges();

      selectedRole.set(CompanyRole.ASG_MANAGER);

      fixture.detectChanges();

      expect(component.activeModal).toBeNull();
      expect(component.confirmDeleteActionId).toBeNull();

      expect(
        improvementActionService.deleteAction
      ).not.toHaveBeenCalled();
    });

    it('should close deletion after a company change', () => {
      component.requestDelete(action.id);

      selectedCompanyId.set(2);

      TestBed.tick();
      fixture.detectChanges();

      expect(component.activeModal).toBeNull();
      expect(component.confirmDeleteActionId).toBeNull();
      expect(component.selectedDeleteAction).toBeNull();
    });

    it('should close deletion after an evaluation change', () => {
      component.requestDelete(action.id);

      routeParams.next(
        convertToParamMap({ evaluationId: '11' })
      );

      fixture.detectChanges();

      expect(component.activeModal).toBeNull();
      expect(component.confirmDeleteActionId).toBeNull();
    });

    it('should block deletion when permissions change before confirmation', () => {
      component.requestDelete(action.id);

      selectedRole.set(CompanyRole.AUDITOR);

      component.deleteAction();

      expect(
        improvementActionService.deleteAction
      ).not.toHaveBeenCalled();
    });
  });

  it('should load actions for a valid evaluation ID', () => {
    improvementActionService.getActions.and.returnValue(of([action]));

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    expect(component.evaluationId).toBe(10);
    expect(improvementActionService.getActions).toHaveBeenCalledWith(10);
    expect(component.actions).toEqual([action]);
    expect(component.loading).toBeFalse();
  });

  it('should reject an invalid evaluation ID', () => {
    routeParams.next(convertToParamMap({ evaluationId: 'invalid' }));
    fixture.detectChanges();

    expect(component.evaluationId).toBeNull();
    expect(component.errorMessage).toBe(
      'El identificador de la evaluación no es válido.'
    );
    expect(improvementActionService.getActions).not.toHaveBeenCalled();
  });

  it('should show an empty state when there are no actions', () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    expect(component.actions).toEqual([]);
    expect(fixture.nativeElement.textContent).toContain(
      'No hay acciones de mejora registradas.'
    );
  });

  it('should handle a service error', () => {
    improvementActionService.getActions.and.returnValue(
      throwError(() => new Error('Request failed'))
    );

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    expect(component.loading).toBeFalse();
    expect(component.actions).toEqual([]);
    expect(component.errorMessage).toBe(
      'No se pudieron cargar las acciones de mejora.'
    );
  });


  it('should create an improvement action and reload the list', () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    improvementActionService.createAction.and.returnValue(of(action));
    improvementActionService.getActions.and.returnValue(of([action]));

    component.showCreateForm = true;

    component.newAction = {
      indicator_id: null,
      title: ' Optimización energética ',
      gap_description: ' Consumo energético elevado ',
      description: ' Implementar iluminación LED ',
      priority: 'HIGH',
      responsible: ' Operaciones ',
      target_date: '2026-12-15'
    };

    component.createAction();
    fixture.detectChanges();

    expect(improvementActionService.createAction).toHaveBeenCalledWith(
      10,
      {
        indicator_id: null,
        title: 'Optimización energética',
        gap_description: 'Consumo energético elevado',
        description: 'Implementar iluminación LED',
        priority: 'HIGH',
        responsible: 'Operaciones',
        target_date: '2026-12-15'
      }
    );

    expect(improvementActionService.getActions).toHaveBeenCalledTimes(2);
    expect(component.actions).toEqual([action]);
    expect(component.saving).toBeFalse();
    expect(component.showCreateForm).toBeFalse();
    expect(component.formError).toBeNull();
    expect(component.newAction.title).toBe('');
    expect(component.newAction.description).toBe('');
    expect(
      improvementActionService.getProgressMetrics
    ).toHaveBeenCalledTimes(2);
  });

  [
    'title',
    'gap_description',
    'description',
    'responsible',
    'target_date'
  ].forEach(field => {
    it(`should reject an empty ${field} when creating an action`, () => {
      routeParams.next(convertToParamMap({ evaluationId: '10' }));
      fixture.detectChanges();

      component.newAction = {
        indicator_id: null,
        title: 'Optimización energética',
        gap_description: 'Consumo energético elevado',
        description: 'Implementar iluminación LED',
        priority: 'MEDIUM',
        responsible: 'Operaciones',
        target_date: '2026-12-15'
      };

      component.newAction = {
        ...component.newAction,
        [field]: '   '
      };

      component.createAction();

      expect(improvementActionService.createAction)
        .not.toHaveBeenCalled();

      expect(component.formError).toBe(
        'Completa todos los campos obligatorios.'
      );

      expect(component.saving).toBeFalse();
    });
  });

  it('should preserve the form when action creation fails', () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    const payload = {
      indicator_id: null,
      title: 'Optimización energética',
      gap_description: 'Consumo energético elevado',
      description: 'Implementar iluminación LED',
      priority: 'HIGH' as const,
      responsible: 'Operaciones',
      target_date: '2026-12-15'
    };

    improvementActionService.createAction.and.returnValue(
      throwError(() => new Error('Request failed'))
    );

    component.toggleCreateForm();
    component.newAction = { ...payload };

    component.createAction();
    fixture.detectChanges();

    expect(improvementActionService.createAction).toHaveBeenCalledWith(
      10,
      payload
    );

    expect(component.saving).toBeFalse();
    expect(component.showCreateForm).toBeTrue();
    expect(component.activeModal).toBe('create');
    expect(component.newAction).toEqual(payload);

    expect(component.formError).toBe(
      'No se pudo registrar la acción de mejora. Verifica los datos e inténtalo nuevamente.'
    );

    expect(fixture.nativeElement.textContent).toContain(
      'No se pudo registrar la acción de mejora.'
    );
  });


  it('should update an improvement action and reload the list', () => {
    const updatedAction: ImprovementAction = {
      ...action,
      title: 'Seguimiento energético',
      description: 'Reducir el consumo energético',
      priority: 'MEDIUM',
      status: 'IN_PROGRESS'
    };

    improvementActionService.getActions.and.returnValues(
      of([action]),
      of([updatedAction])
    );

    improvementActionService.updateAction.and.returnValue(
      of(updatedAction)
    );

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    component.startEditing(action);

    expect(component.editingActionId).toBe(5);
    expect(component.editAction.description).toBe(
      'Implementar iluminación LED'
    );

    expect(component.editAction.title).toBe(action.title);
    component.editAction.title = ' Seguimiento energético ';
    component.editAction.description = ' Reducir el consumo energético ';
    component.editAction.priority = 'MEDIUM';
    component.editAction.status = 'IN_PROGRESS';

    component.updateAction();
    fixture.detectChanges();

    expect(improvementActionService.updateAction).toHaveBeenCalledWith(
      10,
      5,
      {
        indicator_id: null,
        title: 'Seguimiento energético',
        gap_description: 'Consumo energético elevado',
        description: 'Reducir el consumo energético',
        priority: 'MEDIUM',
        responsible: 'Operaciones',
        target_date: '2026-12-15',
        status: 'IN_PROGRESS'
      }
    );

    expect(improvementActionService.getActions).toHaveBeenCalledTimes(2);
    expect(component.actions).toEqual([updatedAction]);
    expect(component.editingActionId).toBeNull();
    expect(component.editAction).toEqual({});
    expect(component.updating).toBeFalse();
    expect(component.editError).toBeNull();
    expect(
      improvementActionService.getProgressMetrics
    ).toHaveBeenCalledTimes(2);
  });

  it('should preserve the edit form when updating an action fails', () => {
    improvementActionService.getActions.and.returnValue(of([action]));

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    improvementActionService.updateAction.and.returnValue(
      throwError(() => new Error('Request failed'))
    );

    component.startEditing(action);
    component.editAction.description = ' Reducir consumo energético ';

    component.updateAction();
    fixture.detectChanges();

    expect(improvementActionService.updateAction).toHaveBeenCalledWith(
      10,
      5,
      jasmine.objectContaining({
        description: 'Reducir consumo energético'
      })
    );

    expect(component.updating).toBeFalse();
    expect(component.editingActionId).toBe(5);
    expect(component.editAction.description).toBe(
      ' Reducir consumo energético '
    );

    expect(component.editError).toBe(
      'No se pudo actualizar la acción de mejora. Verifica los datos e inténtalo nuevamente.'
    );

    expect(fixture.nativeElement.textContent).toContain(
      'No se pudo actualizar la acción de mejora.'
    );

    expect(improvementActionService.getActions).toHaveBeenCalledTimes(1);
  });

  it('should delete an action after confirmation and reload the list', () => {
    improvementActionService.getActions.and.returnValues(
      of([action]),
      of([])
    );

    improvementActionService.deleteAction.and.returnValue(
      of(undefined)
    );

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    expect(component.actions).toEqual([action]);

    // Solicitar la eliminación todavía no debe llamar al servicio.
    component.requestDelete(action.id);
    fixture.detectChanges();

    expect(component.confirmDeleteActionId).toBe(action.id);
    expect(improvementActionService.deleteAction)
      .not.toHaveBeenCalled();

    expect(fixture.nativeElement.textContent).toContain(
      '¿Estás seguro de que deseas eliminar la siguiente acción de mejora?'
    );

    // Confirmar la eliminación.
    component.deleteAction();
    fixture.detectChanges();

    expect(improvementActionService.deleteAction)
      .toHaveBeenCalledOnceWith(10, 5);

    expect(improvementActionService.getActions)
      .toHaveBeenCalledTimes(2);

    expect(component.actions).toEqual([]);
    expect(component.deletingActionId).toBeNull();
    expect(component.confirmDeleteActionId).toBeNull();
    expect(component.deleteError).toBeNull();

    expect(fixture.nativeElement.textContent).toContain(
      'No hay acciones de mejora registradas.'
    );
    expect(
      improvementActionService.getProgressMetrics
    ).toHaveBeenCalledTimes(2);
  });


  it('should cancel deletion without calling the service', () => {
    improvementActionService.getActions.and.returnValue(
      of([action])
    );

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    component.requestDelete(action.id);

    expect(component.confirmDeleteActionId).toBe(5);

    component.cancelDelete();
    fixture.detectChanges();

    expect(component.confirmDeleteActionId).toBeNull();
    expect(component.deleteError).toBeNull();
    expect(component.actions).toEqual([action]);

    expect(improvementActionService.deleteAction)
      .not.toHaveBeenCalled();
  });

  it('should preserve confirmation when deleting an action fails', () => {
    improvementActionService.getActions.and.returnValue(
      of([action])
    );

    improvementActionService.deleteAction.and.returnValue(
      throwError(() => new Error('Request failed'))
    );

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    component.requestDelete(action.id);
    component.deleteAction();
    fixture.detectChanges();

    expect(improvementActionService.deleteAction)
      .toHaveBeenCalledOnceWith(10, 5);

    expect(component.deletingActionId).toBeNull();
    expect(component.confirmDeleteActionId).toBe(5);
    expect(component.actions).toEqual([action]);

    expect(component.deleteError).toBe(
      'No se pudo eliminar la acción de mejora. Inténtalo nuevamente.'
    );

    expect(fixture.nativeElement.textContent).toContain(
      'No se pudo eliminar la acción de mejora.'
    );

    expect(improvementActionService.getActions)
      .toHaveBeenCalledTimes(1);
  });

  it('should close the create modal when Escape is pressed', () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();
    component.toggleCreateForm();

    expect(component.activeModal).toBe('create');

    document.dispatchEvent(
      new KeyboardEvent('keydown', {
        key: 'Escape',
        bubbles: true
      })
    );

    expect(component.activeModal).toBeNull();
    expect(component.showCreateForm).toBeFalse();
  });

  it('should close the edit modal when Escape is pressed', () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();
    component.startEditing(action);

    expect(component.activeModal).toBe('edit');
    expect(component.editingActionId).toBe(action.id);

    document.dispatchEvent(
      new KeyboardEvent('keydown', {
        key: 'Escape',
        bubbles: true
      })
    );

    expect(component.activeModal).toBeNull();
    expect(component.editingActionId).toBeNull();
  });

  it('should not close modals with Escape while saving or updating', () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();
    component.toggleCreateForm();
    component.saving = true;

    component.onEscapeKey();

    expect(component.activeModal).toBe('create');

    component.saving = false;
    component.toggleCreateForm();

    component.startEditing(action);
    component.updating = true;

    component.onEscapeKey();

    expect(component.activeModal).toBe('edit');
    expect(component.editingActionId).toBe(action.id);
  });

  it('should lock and restore body scroll for the create modal', () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();
    const originalOverflow = document.body.style.overflow;

    try {
      document.body.style.overflow = 'auto';

      component.toggleCreateForm();

      expect(component.activeModal).toBe('create');
      expect(document.body.style.overflow).toBe('hidden');

      component.toggleCreateForm();

      expect(component.activeModal).toBeNull();
      expect(document.body.style.overflow).toBe('auto');
    } finally {
      fixture.destroy();
      document.body.style.overflow = originalOverflow;
    }
  });

  it('should lock and restore body scroll for the edit modal', () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();
    const originalOverflow = document.body.style.overflow;

    try {
      document.body.style.overflow = 'auto';

      component.startEditing(action);

      expect(component.activeModal).toBe('edit');
      expect(document.body.style.overflow).toBe('hidden');

      component.cancelEditing();

      expect(component.activeModal).toBeNull();
      expect(document.body.style.overflow).toBe('auto');
    } finally {
      fixture.destroy();
      document.body.style.overflow = originalOverflow;
    }
  });

  it('should load progress metrics for the selected evaluation', () => {
    const expectedProgress = {
      evaluation_id: 10,
      total: 5,
      pending: 1,
      in_progress: 1,
      completed: 2,
      cancelled: 1,
      progress_percentage: 50
    };

    improvementActionService.getProgressMetrics.and.returnValue(
      of(expectedProgress)
    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    fixture.detectChanges();

    expect(
      improvementActionService.getProgressMetrics
    ).toHaveBeenCalledWith(10);

    expect(component.progress).toEqual(expectedProgress);
    expect(component.loadingProgress).toBeFalse();
    expect(component.progressError).toBeNull();
  });

  it('should handle an error when loading progress metrics', () => {
    improvementActionService.getProgressMetrics.and.returnValue(
      throwError(() => new Error('Request failed'))
    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    fixture.detectChanges();

    expect(
      improvementActionService.getProgressMetrics
    ).toHaveBeenCalledWith(10);

    expect(component.progress).toBeNull();
    expect(component.loadingProgress).toBeFalse();

    expect(component.progressError).toBe(
      'No se pudieron cargar las métricas de progreso.'
    );

    expect(component.errorMessage).toBeNull();
  });

  it('should disable export buttons when there are no actions', () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    expect(component.canExportActions).toBeFalse();

    const buttons = Array.from(
      fixture.nativeElement.querySelectorAll('button')
    ) as HTMLButtonElement[];

    const exportButtons = buttons.filter(button =>
      button.textContent?.includes('Exportar')
    );

    expect(exportButtons.length).toBe(2);
    expect(exportButtons.every(button => button.disabled)).toBeTrue();
  });

  it('should export the loaded improvement actions as CSV', () => {
    improvementActionService.getActions.and.returnValue(of([action]));

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    const exportService = TestBed.inject(AdvancedExportService);

    const table: ExportTable = {
      headers: ['ID', 'Descripción'],
      rows: [[5, action.description]]
    };

    const buildSpy = spyOn(
      exportService,
      'buildImprovementActionsTable'
    ).and.returnValue(table);

    const downloadSpy = spyOn(
      exportService,
      'downloadTable'
    );

    const initialRequests =
      improvementActionService.getActions.calls.count();

    const buttons = Array.from(
      fixture.nativeElement.querySelectorAll('button')
    ) as HTMLButtonElement[];

    const csvButton = buttons.find(button =>
      button.textContent?.includes('Exportar CSV')
    );

    expect(csvButton).toBeDefined();
    expect(csvButton?.disabled).toBeFalse();

    csvButton?.click();

    expect(buildSpy).toHaveBeenCalledOnceWith([action]);

    expect(downloadSpy).toHaveBeenCalledOnceWith(
      table,
      'csv',
      'plan-mejora-evaluacion-10'
    );

    expect(
      improvementActionService.getActions
    ).toHaveBeenCalledTimes(initialRequests);
  });

  it('should export the loaded improvement actions as XLSX', () => {
    improvementActionService.getActions.and.returnValue(of([action]));

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    const exportService = TestBed.inject(AdvancedExportService);

    const table: ExportTable = {
      headers: ['ID'],
      rows: [[5]]
    };

    const buildSpy = spyOn(
      exportService,
      'buildImprovementActionsTable'
    ).and.returnValue(table);

    const downloadSpy = spyOn(
      exportService,
      'downloadTable'
    );

    const buttons = Array.from(
      fixture.nativeElement.querySelectorAll('button')
    ) as HTMLButtonElement[];

    const excelButton = buttons.find(button =>
      button.textContent?.includes('Exportar Excel')
    );

    expect(excelButton).toBeDefined();
    expect(excelButton?.disabled).toBeFalse();

    excelButton?.click();

    expect(buildSpy).toHaveBeenCalledOnceWith([action]);

    expect(downloadSpy).toHaveBeenCalledOnceWith(
      table,
      'xlsx',
      'plan-mejora-evaluacion-10'
    );
  });

  it('should block exports while loading or modifying actions', () => {
    improvementActionService.getActions.and.returnValue(of([action]));

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    const exportService = TestBed.inject(AdvancedExportService);
    const downloadSpy = spyOn(exportService, 'downloadTable');

    expect(component.canExportActions).toBeTrue();

    component.loading = true;
    expect(component.canExportActions).toBeFalse();
    component.exportActions('csv');

    component.loading = false;
    component.saving = true;
    expect(component.canExportActions).toBeFalse();
    component.exportActions('xlsx');

    component.saving = false;
    component.updating = true;
    expect(component.canExportActions).toBeFalse();
    component.exportActions('csv');

    component.updating = false;
    component.deletingActionId = 5;
    expect(component.canExportActions).toBeFalse();
    component.exportActions('xlsx');

    component.deletingActionId = null;
    component.toggleCreateForm();

    expect(component.canExportActions).toBeFalse();
    component.exportActions('csv');

    component.toggleCreateForm();

    expect(downloadSpy).not.toHaveBeenCalled();
  });

  it('should export updated actions after reloading the list', () => {
    const updatedAction: ImprovementAction = {
      ...action,
      description: 'Instalar luminarias LED eficientes',
      status: 'IN_PROGRESS'
    };

    improvementActionService.getActions.and.returnValues(
      of([action]),
      of([updatedAction])
    );

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    const exportService = TestBed.inject(AdvancedExportService);

    const buildSpy = spyOn(
      exportService,
      'buildImprovementActionsTable'
    ).and.callThrough();

    spyOn(exportService, 'downloadTable');

    component.loadActions();
    component.exportActions('csv');

    expect(component.actions).toEqual([updatedAction]);

    expect(buildSpy).toHaveBeenCalledOnceWith([updatedAction]);

    expect(
      improvementActionService.getActions
    ).toHaveBeenCalledTimes(2);
  });

  it('should block export when a different evaluation is loading', () => {
    improvementActionService.getActions.and.returnValue(of([action]));

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    const exportService = TestBed.inject(AdvancedExportService);
    const downloadSpy = spyOn(exportService, 'downloadTable');

    const pendingActions = new Subject<ImprovementAction[]>();

    improvementActionService.getActions.and.returnValue(
      pendingActions.asObservable()
    );

    routeParams.next(convertToParamMap({ evaluationId: '11' }));
    fixture.detectChanges();

    expect(component.evaluationId).toBe(11);
    expect(component.loading).toBeTrue();
    expect(component.canExportActions).toBeFalse();

    component.exportActions('csv');

    expect(downloadSpy).not.toHaveBeenCalled();
  });

  it('should display an error when improvement export fails', () => {
    improvementActionService.getActions.and.returnValue(of([action]));

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    const exportService = TestBed.inject(AdvancedExportService);

    spyOn(
      exportService,
      'buildImprovementActionsTable'
    ).and.throwError('Error de exportación');

    spyOn(console, 'error');

    component.exportActions('csv');
    fixture.detectChanges();

    expect(component.exportError).toBe(
      'No fue posible exportar el plan de mejora. Inténtalo nuevamente.'
    );

    const alert = fixture.nativeElement.querySelector(
      '[data-testid="improvement-export-error"]'
    ) as HTMLElement | null;

    expect(alert).not.toBeNull();
    expect(alert?.textContent).toContain(
      'No fue posible exportar el plan de mejora.'
    );
  });

  it('should invalidate the plan when the selected company changes', () => {

    improvementActionService.getActions.and.returnValue(
      of([action])
    );

    routeParams.next(
      convertToParamMap({
        evaluationId: '10'
      })
    );

    fixture.detectChanges();

    expect(component.actions).toEqual([action]);

    selectedCompanyId.set(2);

    TestBed.tick();
    fixture.detectChanges();

    expect(component.evaluationId).toBeNull();

    expect(component.actions).toEqual([]);

    expect(component.progress).toBeNull();

    expect(component.canExportActions).toBeFalse();

    expect(router.navigate).toHaveBeenCalledWith([
      '/user/improvement/plan'
    ]);

  });

  it('should ignore pending actions after a company change', () => {

    const pendingActions$ =
      new Subject<ImprovementAction[]>();

    improvementActionService.getActions.and.returnValue(
      pendingActions$.asObservable()
    );

    routeParams.next(
      convertToParamMap({
        evaluationId: '10'
      })
    );

    fixture.detectChanges();

    selectedCompanyId.set(2);

    TestBed.tick();

    pendingActions$.next([action]);

    fixture.detectChanges();

    expect(component.actions).toEqual([]);

    expect(component.evaluationId).toBeNull();

    expect(component.loading).toBeFalse();

  });

  it('should ignore pending actions after an evaluation change', () => {

    const previousActions$ =
      new Subject<ImprovementAction[]>();

    const currentAction: ImprovementAction = {
      ...action,
      id: 6,
      evaluation_id: 20
    };

    improvementActionService.getActions.and.callFake(
      evaluationId =>
        evaluationId === 10
          ? previousActions$.asObservable()
          : of([currentAction])
    );

    routeParams.next(
      convertToParamMap({
        evaluationId: '10'
      })
    );

    routeParams.next(
      convertToParamMap({
        evaluationId: '20'
      })
    );

    previousActions$.next([action]);

    fixture.detectChanges();

    expect(component.evaluationId).toBe(20);

    expect(component.actions).toEqual([
      currentAction
    ]);

  });

  it('should close the create form after a company change', () => {

    routeParams.next(
      convertToParamMap({
        evaluationId: '10'
      })
    );

    fixture.detectChanges();

    component.toggleCreateForm();

    expect(component.activeModal).toBe('create');

    selectedCompanyId.set(2);

    TestBed.tick();
    fixture.detectChanges();

    expect(component.activeModal).toBeNull();

    expect(component.showCreateForm).toBeFalse();

    expect(component.saving).toBeFalse();

    expect(component.newAction.title).toBe('');
    expect(component.newAction.description).toBe('');

  });


  it('should prevent mutations when the company context changes', () => {

    routeParams.next(
      convertToParamMap({
        evaluationId: '10'
      })
    );

    fixture.detectChanges();

    selectedCompanyId.set(2);

    component.createAction();
    component.updateAction();
    component.deleteAction();

    expect(
      improvementActionService.createAction
    ).not.toHaveBeenCalled();

    expect(
      improvementActionService.updateAction
    ).not.toHaveBeenCalled();

    expect(
      improvementActionService.deleteAction
    ).not.toHaveBeenCalled();

  });

  it('should validate evaluation ownership before loading the plan', () => {

    const pendingHistory =
      new Subject<EvaluationHistory>();

    evaluationService.getEvaluationHistory.and.returnValue(
      pendingHistory.asObservable()
    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    fixture.detectChanges();

    expect(component.validatingEvaluation)
      .toBeTrue();

    expect(component.evaluationId)
      .toBeNull();

    expect(improvementActionService.getActions)
      .not.toHaveBeenCalled();

    expect(improvementActionService.getProgressMetrics)
      .not.toHaveBeenCalled();

    pendingHistory.next(buildHistory([10]));

    fixture.detectChanges();

    expect(component.validatingEvaluation)
      .toBeFalse();

    expect(component.evaluationId)
      .toBe(10);

    expect(improvementActionService.getActions)
      .toHaveBeenCalledOnceWith(10);

    expect(improvementActionService.getProgressMetrics)
      .toHaveBeenCalledOnceWith(10);

  });


  it('should reject an evaluation outside the selected company', () => {

    evaluationService.getEvaluationHistory.and.returnValue(
      of(buildHistory([20]))
    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    fixture.detectChanges();

    expect(component.evaluationId)
      .toBeNull();

    expect(improvementActionService.getActions)
      .not.toHaveBeenCalled();

    expect(improvementActionService.getProgressMetrics)
      .not.toHaveBeenCalled();

    expect(router.navigate)
      .toHaveBeenCalledOnceWith([
        '/user/improvement/plan'
      ]);

  });


  it('should block plan loading when ownership validation fails', () => {

    evaluationService.getEvaluationHistory.and.returnValue(
      throwError(() => new Error('Request failed'))
    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    fixture.detectChanges();

    expect(component.evaluationValidationError)
      .toBeTrue();

    expect(component.validatingEvaluation)
      .toBeFalse();

    expect(component.loading)
      .toBeFalse();

    expect(component.evaluationId)
      .toBeNull();

    expect(component.errorMessage)
      .toContain('No fue posible verificar la evaluación');

    expect(improvementActionService.getActions)
      .not.toHaveBeenCalled();

    expect(improvementActionService.getProgressMetrics)
      .not.toHaveBeenCalled();

    expect(router.navigate)
      .not.toHaveBeenCalled();

  });


  it('should retry a failed ownership validation', () => {

    evaluationService.getEvaluationHistory.and.returnValues(

      throwError(() => new Error('Request failed')),

      of(buildHistory([10]))

    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    expect(component.evaluationValidationError)
      .toBeTrue();

    component.retryEvaluationValidation();

    fixture.detectChanges();

    expect(evaluationService.getEvaluationHistory)
      .toHaveBeenCalledTimes(2);

    expect(component.evaluationValidationError)
      .toBeFalse();

    expect(component.evaluationId)
      .toBe(10);

    expect(improvementActionService.getActions)
      .toHaveBeenCalledOnceWith(10);

  });


  it('should ignore ownership validation after a company change', () => {

    const pendingHistory =
      new Subject<EvaluationHistory>();

    evaluationService.getEvaluationHistory.and.returnValue(
      pendingHistory.asObservable()
    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    expect(pendingHistory.observed)
      .toBeTrue();

    selectedCompanyId.set(2);

    // Respuesta anterior antes de sincronizar los efectos.

    pendingHistory.next(buildHistory([10]));

    expect(improvementActionService.getActions)
      .not.toHaveBeenCalled();

    expect(improvementActionService.getProgressMetrics)
      .not.toHaveBeenCalled();

    TestBed.flushEffects();

    fixture.detectChanges();

    expect(pendingHistory.observed)
      .toBeFalse();

    expect(component.evaluationId)
      .toBeNull();

  });


  it('should cancel ownership validation when changing evaluations', () => {

    const previousHistory =
      new Subject<EvaluationHistory>();

    evaluationService.getEvaluationHistory.and.returnValues(

      previousHistory.asObservable(),

      of(buildHistory([10, 20]))

    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    expect(previousHistory.observed)
      .toBeTrue();

    routeParams.next(
      convertToParamMap({ evaluationId: '20' })
    );

    expect(previousHistory.observed)
      .toBeFalse();

    previousHistory.next(buildHistory([10]));

    fixture.detectChanges();

    expect(component.evaluationId)
      .toBe(20);

    expect(improvementActionService.getActions)
      .toHaveBeenCalledOnceWith(20);

    expect(improvementActionService.getProgressMetrics)
      .toHaveBeenCalledOnceWith(20);

  });


  it('should block mutations while validating evaluation ownership', () => {

    const pendingHistory =
      new Subject<EvaluationHistory>();

    evaluationService.getEvaluationHistory.and.returnValue(
      pendingHistory.asObservable()
    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    component.newAction = {
      indicator_id: null,
      title: 'Optimización energética',
      gap_description: 'Brecha de prueba',
      description: 'Acción de prueba',
      priority: 'HIGH',
      responsible: 'Operaciones',
      target_date: '2026-12-15'
    };

    component.editingActionId = 5;

    component.editAction = {
      ...component.newAction,
      status: 'PENDING'
    };

    component.confirmDeleteActionId = 5;

    component.actions = [action];

    component.createAction();

    component.updateAction();

    component.deleteAction();

    expect(component.canExportActions)
      .toBeFalse();

    expect(improvementActionService.createAction)
      .not.toHaveBeenCalled();

    expect(improvementActionService.updateAction)
      .not.toHaveBeenCalled();

    expect(improvementActionService.deleteAction)
      .not.toHaveBeenCalled();

  });

  it('should display the evaluation validation loading state', () => {

    const pendingHistory =
      new Subject<EvaluationHistory>();

    evaluationService.getEvaluationHistory.and.returnValue(
      pendingHistory.asObservable()
    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    fixture.detectChanges();

    const content: string =
      fixture.nativeElement.textContent;

    expect(content)
      .toContain('Verificando evaluación...');

    expect(content)
      .not.toContain('Nueva acción');

    expect(content)
      .not.toContain('Progreso del plan de mejora');

  });


  it('should retry evaluation validation using the HTML button', () => {

    evaluationService.getEvaluationHistory.and.returnValues(

      throwError(() => new Error('Request failed')),

      of(buildHistory([10]))

    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    fixture.detectChanges();

    const element: HTMLElement =
      fixture.nativeElement;

    const retryButton =
      Array.from(
        element.querySelectorAll<HTMLButtonElement>(
          'button'
        )
      ).find(button =>
        button.textContent?.includes('Reintentar')
      );

    expect(retryButton).toBeDefined();

    retryButton?.click();

    fixture.detectChanges();

    expect(evaluationService.getEvaluationHistory)
      .toHaveBeenCalledTimes(2);

    expect(component.evaluationValidationError)
      .toBeFalse();

    expect(component.evaluationId)
      .toBe(10);

    expect(improvementActionService.getActions)
      .toHaveBeenCalledOnceWith(10);

  });


  it('should display the action title and description separately', () => {
    improvementActionService.getActions.and.returnValue(of([action]));

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    const el: HTMLElement = fixture.nativeElement;

    const title = el.querySelector<HTMLElement>(
      '.plan-action-card__title'
    )!;

    const description = el.querySelector<HTMLElement>(
      '.plan-action-card__description'
    )!;

    expect(title.textContent?.trim()).toBe(action.title);
    expect(description.textContent?.trim()).toBe(action.description);
  });

  it('should display the responsible person directly on the card', () => {
    improvementActionService.getActions.and.returnValue(of([action]));

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    const el: HTMLElement = fixture.nativeElement;

    const responsible = el.querySelector<HTMLElement>(
      '.plan-action-card__responsible'
    )!;

    expect(responsible.textContent?.trim()).toBe(action.responsible);
    expect(responsible.closest('.plan-action-card')).not.toBeNull();
  });

  it('should preserve long responsible names and descriptions', () => {
    const longAction: ImprovementAction = {
      ...action,
      responsible: 'Departamento de operaciones '.repeat(5).trim(),
      description: 'Detailed improvement description '.repeat(30).trim()
    };

    improvementActionService.getActions.and.returnValue(
      of([longAction])
    );

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    const el: HTMLElement = fixture.nativeElement;

    expect(
      el.querySelector('.plan-action-card__responsible')
        ?.textContent?.trim()
    ).toBe(longAction.responsible);

    expect(
      el.querySelector('.plan-action-card__description')
        ?.textContent?.trim()
    ).toBe(longAction.description);
  });

  it('should render semantic status and priority attributes', () => {
    const statuses = [
      'PENDING',
      'IN_PROGRESS',
      'COMPLETED',
      'CANCELLED'
    ] as const;

    const actions: ImprovementAction[] = statuses.map(
      (status, index) => ({
        ...action,
        id: index + 1,
        status
      })
    );

    improvementActionService.getActions.and.returnValue(of(actions));

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    const el: HTMLElement = fixture.nativeElement;

    const cards = Array.from(
      el.querySelectorAll<HTMLElement>('.plan-action-card')
    );

    expect(cards.length).toBe(4);

    cards.forEach((card, index) => {
      expect(card.dataset['status']).toBe(statuses[index]);

      expect(
        card.querySelector('.plan-action-badge--status')
          ?.textContent?.trim()
      ).toBe(component.getStatusLabel(statuses[index]));

      expect(
        card.querySelector('.plan-action-badge--priority')
          ?.getAttribute('data-priority')
      ).toBe(action.priority);
    });
  });

  it('should expose the target date as a semantic time element', () => {
    improvementActionService.getActions.and.returnValue(of([action]));

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    const el: HTMLElement = fixture.nativeElement;

    const date = el.querySelector<HTMLTimeElement>(
      '.plan-action-card__metadata time'
    )!;

    expect(date.getAttribute('datetime')).toBe(action.target_date);
    expect(date.textContent?.trim()).toBeTruthy();
  });

  it('should associate the action card with its unique title', () => {
    improvementActionService.getActions.and.returnValue(
      of([action, { ...action, id: 6 }])
    );

    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();

    const el: HTMLElement = fixture.nativeElement;

    const cards = Array.from(
      el.querySelectorAll<HTMLElement>('.plan-action-card')
    );

    expect(cards.length).toBe(2);

    cards.forEach((card, index) => {
      const id = `plan-action-title-${index + 5}`;

      expect(card.getAttribute('aria-labelledby')).toBe(id);
      expect(card.querySelector('#' + id)).not.toBeNull();
    });
  });

  it('should close the contextual menu after requesting edit', () => {
    improvementActionService.getActions.and.returnValue(
      of([action])
    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    fixture.detectChanges();

    const el: HTMLElement = fixture.nativeElement;

    const trigger = el.querySelector<HTMLButtonElement>(
      '.plan-action-menu-trigger'
    )!;

    trigger.click();
    fixture.detectChanges();

    expect(
      document.querySelector('.plan-action-menu')
    ).not.toBeNull();

    document.querySelector<HTMLButtonElement>(
      '.plan-action-menu .plan-edit-button'
    )!.click();

    fixture.detectChanges();

    expect(component.activeModal).toBe('edit');

    expect(
      document.querySelector('.plan-action-menu')
    ).toBeNull();
  });

  it('should provide an accessible name for the contextual menu', () => {
    improvementActionService.getActions.and.returnValue(
      of([action])
    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    fixture.detectChanges();

    const el: HTMLElement = fixture.nativeElement;

    const trigger = el.querySelector<HTMLButtonElement>(
      '.plan-action-menu-trigger'
    )!;

    expect(
      trigger.getAttribute('aria-label')
    ).toBe('Opciones de ' + action.title);

    expect(
      trigger.getAttribute('aria-haspopup')
    ).toBe('menu');
  });

  it('should disable the contextual menu during mutations', () => {
    improvementActionService.getActions.and.returnValue(
      of([action])
    );

    routeParams.next(
      convertToParamMap({ evaluationId: '10' })
    );

    component.saving = true;

    fixture.detectChanges();

    const el: HTMLElement = fixture.nativeElement;

    expect(
      el.querySelector<HTMLButtonElement>(
        '.plan-action-menu-trigger'
      )!.disabled
    ).toBeTrue();
  });

  it('should route card edit and delete clicks to the parent', () => {
    improvementActionService.getActions.and.returnValue(of([action]));
    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();
    const el: HTMLElement = fixture.nativeElement;
    el.querySelector<HTMLButtonElement>('.plan-action-menu-trigger')!.click();
    fixture.detectChanges();

    document.querySelector<HTMLButtonElement>(
      '.plan-action-menu .plan-edit-button'
    )!.click();
    fixture.detectChanges();
    expect(component.activeModal).toBe('edit');
    expect(component.editingActionId).toBe(action.id);
    el.querySelector<HTMLButtonElement>('.plan-modal .btn-close')!.click();
    fixture.detectChanges();
    expect(component.activeModal).toBeNull();
    el.querySelector<HTMLButtonElement>('.plan-action-menu-trigger')!.click();
    fixture.detectChanges();

    document.querySelector<HTMLButtonElement>(
      '.plan-action-menu .plan-action-button--danger'
    )!.click();
    fixture.detectChanges();
    expect(component.confirmDeleteActionId).toBe(action.id);
    el.querySelector<HTMLButtonElement>('.plan-delete-confirmation__actions .plan-action-button')!.click();
    fixture.detectChanges();
    expect(component.confirmDeleteActionId).toBeNull();
    expect(improvementActionService.deleteAction).not.toHaveBeenCalled();
  });

  it('should retry progress through the extracted dashboard', () => {
    improvementActionService.getProgressMetrics.and.returnValues(
      throwError(() => new Error('Request failed')),
      of({ evaluation_id: 10, total: 1, pending: 1, in_progress: 0,
        completed: 0, cancelled: 0, progress_percentage: 0 })
    );
    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();
    const el: HTMLElement = fixture.nativeElement;
    el.querySelector<HTMLButtonElement>('app-plan-progress button')!.click();
    fixture.detectChanges();
    expect(component.progress?.total).toBe(1);
    expect(component.progressError).toBeNull();
  });

  it('should render valid modal accessible names and preserve form references', () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    component.toggleCreateForm();
    fixture.detectChanges();
    const el: HTMLElement = fixture.nativeElement;
    const modal = el.querySelector<HTMLElement>('[role="dialog"]')!;
    expect(modal.querySelector('#' + modal.getAttribute('aria-labelledby'))).not.toBeNull();
    expect(modal.querySelectorAll('.plan-form-section[aria-label]').length).toBe(2);
    expect(modal.querySelector('#gapDescription')).not.toBeNull();
    component.toggleCreateForm();
    fixture.detectChanges();
    expect(el.querySelector('[role="dialog"]')).toBeNull();
  });

  it('should submit the extracted create form with current field values', async () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    improvementActionService.createAction.and.returnValue(of(action));
    component.toggleCreateForm();
    component.newAction = {
      indicator_id: null,
      title: 'Optimización energética',
      gap_description: action.gap_description,
      description: action.description,
      priority: action.priority,
      responsible: action.responsible,
      target_date: action.target_date
    };
    fixture.detectChanges();
    await fixture.whenStable();
    fixture.detectChanges();
    const el: HTMLElement = fixture.nativeElement;
    const responsible = el.querySelector<HTMLInputElement>('#responsible')!;
    responsible.value = 'Administración';
    responsible.dispatchEvent(new Event('input', { bubbles: true }));
    fixture.detectChanges();
    expect(component.newAction.responsible).toBe('Administración');
    const submit = el.querySelector<HTMLButtonElement>('.plan-modal-submit')!;
    expect(submit.disabled).toBeFalse();
    // Dispatch submit explicitly so this test does not depend on native browser validation.
    el.querySelector<HTMLFormElement>('.plan-modal form')!.dispatchEvent(
      new Event('submit', { bubbles: true, cancelable: true })
    );
    fixture.detectChanges();
    expect(improvementActionService.createAction).toHaveBeenCalledOnceWith(10,
      jasmine.objectContaining({ responsible: 'Administración' }));
    expect(component.activeModal).toBeNull();
  });

  it('should reject an action title longer than 255 characters', () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));

    component.newAction = {
      title: 'x'.repeat(256),
      indicator_id: null,
      gap_description: action.gap_description,
      description: action.description,
      priority: action.priority,
      responsible: action.responsible,
      target_date: action.target_date
    };

    component.createAction();

    expect(improvementActionService.createAction)
      .not.toHaveBeenCalled();

    expect(component.formError)
      .toContain('255 caracteres');
  });

  it('should reject an empty title when editing', () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));

    component.startEditing(action);
    component.editAction.title = '   ';

    component.updateAction();

    expect(improvementActionService.updateAction)
      .not.toHaveBeenCalled();

    expect(component.editError)
      .toBe('Completa todos los campos obligatorios.');
  });

  it('should reject an oversized title when editing', () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));

    component.startEditing(action);
    component.editAction.title = 'x'.repeat(256);

    component.updateAction();

    expect(improvementActionService.updateAction)
      .not.toHaveBeenCalled();

    expect(component.editError)
      .toContain('255 caracteres');
  });

  it('should accept a title with exactly 255 characters', () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));

    improvementActionService.createAction.and.returnValue(of(action));

    component.newAction = {
      title: 'x'.repeat(255),
      indicator_id: null,
      gap_description: action.gap_description,
      description: action.description,
      priority: action.priority,
      responsible: action.responsible,
      target_date: action.target_date
    };

    component.createAction();

    expect(improvementActionService.createAction)
      .toHaveBeenCalledOnceWith(
        10,
        jasmine.objectContaining({
          title: 'x'.repeat(255)
        })
      );
  });

  it('should render the required title input in the create modal', async () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));

    component.toggleCreateForm();

    fixture.detectChanges();
    await fixture.whenStable();
    fixture.detectChanges();

    const element: HTMLElement = fixture.nativeElement;

    const input = element.querySelector<HTMLInputElement>(
      '#actionTitle'
    )!;

    expect(input).not.toBeNull();
    expect(input.required).toBeTrue();
    expect(input.maxLength).toBe(255);

    input.value = 'Nuevo título';
    input.dispatchEvent(new Event('input', { bubbles: true }));

    fixture.detectChanges();

    expect(component.newAction.title).toBe('Nuevo título');
  });

  it('should populate the title input in the edit modal', async () => {
    routeParams.next(convertToParamMap({ evaluationId: '10' }));

    component.startEditing(action);

    fixture.detectChanges();
    await fixture.whenStable();
    fixture.detectChanges();

    const element: HTMLElement = fixture.nativeElement;

    const input = element.querySelector<HTMLInputElement>(
      '#editActionTitle'
    )!;

    expect(input).not.toBeNull();
    expect(input.value).toBe(action.title);
    expect(input.required).toBeTrue();
    expect(input.maxLength).toBe(255);

    input.value = 'Título actualizado';
    input.dispatchEvent(new Event('input', { bubbles: true }));

    fixture.detectChanges();

    expect(component.editAction.title).toBe('Título actualizado');
  });

  it('should forward the deletion confirmation to the parent', () => {
    improvementActionService.getActions.and.returnValues(of([action]), of([]));
    improvementActionService.deleteAction.and.returnValue(of(undefined));
    routeParams.next(convertToParamMap({ evaluationId: '10' }));
    fixture.detectChanges();
    const el: HTMLElement = fixture.nativeElement;
    el.querySelector<HTMLButtonElement>('.plan-action-menu-trigger')!.click();
    fixture.detectChanges();

    document.querySelector<HTMLButtonElement>(
      '.plan-action-menu .plan-action-button--danger'
    )!.click();
    fixture.detectChanges();
    el.querySelector<HTMLButtonElement>('.plan-delete-confirmation .plan-action-button--danger-solid')!.click();
    fixture.detectChanges();
    expect(improvementActionService.deleteAction).toHaveBeenCalledOnceWith(10, 5);
    expect(component.actions).toEqual([]);
  });



  describe('HU-060B methodological context isolation', () => {

    function enrichedResult(evaluationId: number) {

      return {
        evaluation_id: evaluationId,
        methodology_id: 2,
        methodology_version: '1.0',
        date: '2026-11-20',
        global_score: 8,
        global_maturity_level: 'Intermedio',
        ambits: [{
          ambit_id: 1,
          ambit_name: 'Ambiental',
          letter: 'A',
          color: '#5D9732',
          score: 8,
          maturity_level: 'Intermedio',
          maturity_color: '#315D91',
          feedback: '',
          components: [{
            component_id: 51,
            name: 'Energy management',
            description: 'Component description',
            display_order: 1,
            score: 8,
            indicator_count: 1,
            answered_count: 1,
            indicators: [{
              indicator_id: 101,
              title: 'Energy efficiency',
              question: 'Energy question',
              score: 8,
              maturity_level_id: 2,
              maturity_level: 'Intermedio',
              maturity_color: '#315D91',
              indicator_answer_id: 201,
              answer_text: 'Recorded answer'
            }]
          }],
          unassigned_indicators: []
        }]
      };

    }


    function thematicAction(evaluationId: number) {

      return {
        id: 20,
        evaluation_id: evaluationId,
        indicator_id: 101,
        ai_recommendation_id: null,
        title: 'Monitoring',
        gap_description: 'Gap',
        description: 'Action',
        priority: 'HIGH' as const,
        responsible: 'Operations',
        target_date: '2026-12-15',
        status: 'PENDING' as const,
        created_at: '2026-11-20',
        updated_at: '2026-11-20'
      };

    }

    it('resolves authorized methodological context', () => {

      evaluationService.getEvaluationResultById.and.returnValue(
        of(enrichedResult(10))
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      expect(component.evaluationId).toBe(10);

      const context = component.getMethodologyContext(
        thematicAction(10)
      );

      expect(context).not.toBeNull();
      expect(context?.indicatorId).toBe(101);
      expect(context?.componentId).toBe(51);
      expect(context?.indicatorTitle).toBe('Energy efficiency');

    });

    it('should cancel pending methodological results when changing evaluations', () => {

      const previous = new Subject<
        ReturnType<typeof enrichedResult>
      >();

      const current = enrichedResult(20);

      current.ambits[0].components[0].name =
        'Current energy component';

      evaluationService.getEvaluationResultById.and.callFake(
        evaluationId =>
          evaluationId === 10
            ? previous.asObservable()
            : of(current)
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      expect(previous.observed).toBeTrue();

      routeParams.next(
        convertToParamMap({ evaluationId: '20' })
      );

      expect(previous.observed).toBeFalse();
      expect(component.evaluationId).toBe(20);

      previous.next(enrichedResult(10));

      expect(
        component.getMethodologyContext(thematicAction(10))
      ).toBeNull();

      expect(
        component.getMethodologyContext(thematicAction(20))
          ?.componentName
      ).toBe('Current energy component');

      previous.complete();

    });

    it('clears previously loaded methodological context', () => {

      evaluationService.getEvaluationResultById.and.callFake(
        evaluationId => of(enrichedResult(evaluationId))
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      expect(
        component.getMethodologyContext(thematicAction(10))
      ).not.toBeNull();

      const pending = new Subject<
        ReturnType<typeof enrichedResult>
      >();

      evaluationService.getEvaluationResultById.and.returnValue(
        pending.asObservable()
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '20' })
      );

      expect(
        component.getMethodologyContext(thematicAction(10))
      ).toBeNull();

      expect(
        component.getMethodologyContext(thematicAction(20))
      ).toBeNull();

      pending.next(enrichedResult(20));

      expect(
        component.getMethodologyContext(thematicAction(20))
      ).not.toBeNull();

      pending.complete();

    });

    it('preserves plan availability when methodology loading fails', () => {

      evaluationService.getEvaluationResultById.and.returnValue(
        throwError(() => new Error('Metadata unavailable'))
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      expect(component.evaluationId).toBe(10);

      expect(
        component.getMethodologyContext(thematicAction(10))
      ).toBeNull();

      expect(component.errorMessage).toBeNull();

      expect(
        improvementActionService.getActions
      ).toHaveBeenCalledWith(10);

      expect(
        improvementActionService.getProgressMetrics
      ).toHaveBeenCalledWith(10);

    });

    it('rejects results belonging to a different evaluation', () => {

      evaluationService.getEvaluationResultById.and.returnValue(
        of(enrichedResult(999))
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      expect(component.evaluationId).toBe(10);

      expect(
        component.getMethodologyContext(thematicAction(10))
      ).toBeNull();

    });

    it('cancels pending methodology requests on destruction', () => {

      const pending = new Subject<
        ReturnType<typeof enrichedResult>
      >();

      evaluationService.getEvaluationResultById.and.returnValue(
        pending.asObservable()
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      expect(pending.observed).toBeTrue();

      fixture.destroy();

      expect(pending.observed).toBeFalse();

      pending.complete();

    });



    function loadSelectableIndicators(): void {

      const result = enrichedResult(10);

      const first =
        result.ambits[0].components[0].indicators[0];

      result.ambits[0].components[0].indicators.push({
        ...first,
        indicator_id: 102,
        title: 'Water consumption',
        indicator_answer_id: 202
      });

      result.ambits[0].components[0].indicator_count = 2;
      result.ambits[0].components[0].answered_count = 2;

      evaluationService.getEvaluationResultById.and.returnValue(
        of(result)
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      fixture.detectChanges();

    }

    function chooseIndicator(
      selectorId: string,
      label: string
    ): void {

      const select: HTMLSelectElement =
        fixture.nativeElement.querySelector(
          '#' + selectorId
        );

      expect(select).not.toBeNull();
      expect(select.disabled).toBeFalse();

      const option = Array.from(select.options).find(
        item => item.textContent?.trim() === label
      );

      expect(option).toBeDefined();

      if (!option) {
        throw new Error('Indicator option not found');
      }

      select.value = option.value;

      select.dispatchEvent(new Event('change'));

      fixture.detectChanges();

    }

    it('should create an action with a selected indicator', async () => {

      loadSelectableIndicators();

      improvementActionService.createAction.and.returnValue(
        of({ ...action, indicator_id: 101 })
      );

      component.toggleCreateForm();

      component.newAction = {
        indicator_id: null,
        title: 'Monitoring',
        gap_description: 'Registered gap',
        description: 'Action description',
        priority: 'HIGH',
        responsible: 'Operations',
        target_date: '2026-12-15'
      };

      fixture.detectChanges();
      await fixture.whenStable();
      fixture.detectChanges();

      chooseIndicator(
        'actionIndicator',
        'Energy management - Energy efficiency'
      );

      expect(component.newAction.indicator_id).toBe(101);

      component.createAction();

      expect(
        improvementActionService.createAction
      ).toHaveBeenCalledWith(
        10,
        jasmine.objectContaining({
          indicator_id: 101
        })
      );

    });

    it('should preselect an existing indicator when editing', async () => {

      loadSelectableIndicators();

      component.startEditing({
        ...action,
        indicator_id: 101
      });

      fixture.detectChanges();
      await fixture.whenStable();
      fixture.detectChanges();

      const select: HTMLSelectElement =
        fixture.nativeElement.querySelector(
          '#editActionIndicator'
        );

      expect(component.editAction.indicator_id).toBe(101);

      expect(
        select.selectedOptions[0].textContent?.trim()
      ).toBe('Energy management - Energy efficiency');

    });

    it('should persist reassigned indicator identifiers', async () => {

      loadSelectableIndicators();

      improvementActionService.updateAction.and.returnValue(
        of({ ...action, indicator_id: 102 })
      );

      component.startEditing({
        ...action,
        indicator_id: 101
      });

      fixture.detectChanges();
      await fixture.whenStable();
      fixture.detectChanges();

      chooseIndicator(
        'editActionIndicator',
        'Energy management - Water consumption'
      );

      expect(component.editAction.indicator_id).toBe(102);

      component.updateAction();

      expect(
        improvementActionService.updateAction
      ).toHaveBeenCalledWith(
        10,
        action.id,
        jasmine.objectContaining({
          indicator_id: 102
        })
      );

    });

    it('should allow unlinking an existing indicator', async () => {

      loadSelectableIndicators();

      improvementActionService.updateAction.and.returnValue(
        of({ ...action, indicator_id: null })
      );

      component.startEditing({
        ...action,
        indicator_id: 101
      });

      fixture.detectChanges();
      await fixture.whenStable();
      fixture.detectChanges();

      chooseIndicator(
        'editActionIndicator',
        'Sin indicador asociado'
      );

      expect(component.editAction.indicator_id).toBeNull();

      component.updateAction();

      expect(
        improvementActionService.updateAction
      ).toHaveBeenCalledWith(
        10,
        action.id,
        jasmine.objectContaining({
          indicator_id: null
        })
      );

    });

    it('should preserve association when indicator loading fails', async () => {

      evaluationService.getEvaluationResultById.and.returnValue(
        throwError(() => new Error('Catalog unavailable'))
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      fixture.detectChanges();

      component.startEditing({
        ...action,
        indicator_id: 101
      });

      fixture.detectChanges();
      await fixture.whenStable();
      fixture.detectChanges();

      const select: HTMLSelectElement =
        fixture.nativeElement.querySelector(
          '#editActionIndicator'
        );

      expect(select.disabled).toBeTrue();
      expect(component.editAction.indicator_id).toBe(101);

      improvementActionService.updateAction.and.returnValue(
        of({ ...action, indicator_id: 101 })
      );

      component.updateAction();

      expect(
        improvementActionService.updateAction
      ).toHaveBeenCalledWith(
        10,
        action.id,
        jasmine.objectContaining({
          indicator_id: 101
        })
      );

    });

    it('should preserve selection after a failed update', () => {

      loadSelectableIndicators();

      improvementActionService.updateAction.and.returnValue(
        throwError(() => new Error('Update failed'))
      );

      component.startEditing({
        ...action,
        indicator_id: 101
      });

      component.editAction.indicator_id = 102;

      component.updateAction();

      expect(component.editAction.indicator_id).toBe(102);
      expect(component.activeModal).toBe('edit');
      expect(component.editError).not.toBeNull();

    });

    it('should cancel pending indicator options when changing companies', () => {

      const pending = new Subject<
        ReturnType<typeof enrichedResult>
      >();

      evaluationService.getEvaluationResultById.and.returnValue(
        pending.asObservable()
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      expect(pending.observed).toBeTrue();
      expect(component.indicatorOptionsLoading).toBeTrue();

      selectedCompanyId.set(2);

      TestBed.flushEffects();

      fixture.detectChanges();

      expect(pending.observed).toBeFalse();

      pending.next(enrichedResult(10));

      expect(component.indicatorOptions).toEqual([]);
      expect(component.indicatorOptionsAvailable).toBeFalse();
      expect(component.indicatorOptionsLoading).toBeFalse();

      expect(
        component.getMethodologyContext(thematicAction(10))
      ).toBeNull();

      pending.complete();

    });

    it('should clear loaded indicator options on company change', () => {

      loadSelectableIndicators();

      expect(component.indicatorOptions.length).toBeGreaterThan(0);

      selectedCompanyId.set(2);

      TestBed.flushEffects();

      fixture.detectChanges();

      expect(component.indicatorOptions).toEqual([]);
      expect(component.indicatorOptionsAvailable).toBeFalse();

      expect(
        component.getMethodologyContext(thematicAction(10))
      ).toBeNull();

    });

    it('should reject late indicator responses before company effects run', () => {

      const pending = new Subject<
        ReturnType<typeof enrichedResult>
      >();

      evaluationService.getEvaluationResultById.and.returnValue(
        pending.asObservable()
      );

      routeParams.next(
        convertToParamMap({ evaluationId: '10' })
      );

      expect(pending.observed).toBeTrue();

      selectedCompanyId.set(2);

      pending.next(enrichedResult(10));

      expect(component.indicatorOptions).toEqual([]);
      expect(component.indicatorOptionsAvailable).toBeFalse();

      expect(
        component.getMethodologyContext(thematicAction(10))
      ).toBeNull();

      TestBed.flushEffects();

      fixture.detectChanges();

      expect(component.indicatorOptions).toEqual([]);

      pending.complete();

    });

    it('preserves authorized evaluation identifiers', () => {

      const action = {
        id: 20,
        evaluation_id: 10,
        indicator_id: 101,
        ai_recommendation_id: null,
        title: 'Monitoring',
        gap_description: 'Gap',
        description: 'Action',
        priority: 'HIGH' as const,
        responsible: 'Operations',
        target_date: '2026-12-15',
        status: 'PENDING' as const,
        created_at: '2026-11-20',
        updated_at: '2026-11-20'
      };

      evaluationService.getEvaluationResultById.and.returnValue(
        of(enrichedResult(10))
      );

      component.ngOnInit();

      expect(
        component.getMethodologyContext({
          ...action,
          evaluation_id: 999
        })
      ).toBeNull();

      expect(
        component.getMethodologyContext({
          ...action,
          indicator_id: null
        })
      ).toBeNull();

      expect(
        component.getMethodologyContext({
          ...action,
          indicator_id: 999
        })
      ).toBeNull();

    });

  });

});
