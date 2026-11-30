import {
  ComponentFixture,
  TestBed
} from '@angular/core/testing';

import {
  ImprovementAction
} from '../../../models/improvement_action';

import {
  PlanMethodologyContext
} from './plan-methodology-context';

import {
  PlanActionCardComponent
} from './plan-action-card/plan-action-card.component';

import {
  PlanActionDetailsComponent
} from './plan-action-details/plan-action-details.component';

describe('Methodological action rendering', () => {

  const action: ImprovementAction = {
    id: 20,
    evaluation_id: 10,
    indicator_id: 101,
    ai_recommendation_id: null,
    title: 'Implement energy monitoring',
    gap_description: 'Registered gap',
    description: 'Monthly monitoring procedure',
    priority: 'HIGH',
    responsible: 'Operations',
    target_date: '2026-12-15',
    status: 'IN_PROGRESS',
    created_at: '2026-11-20T12:00:00Z',
    updated_at: '2026-11-20T12:00:00Z'
  };

  const context: PlanMethodologyContext = {
    indicatorId: 101,
    indicatorTitle: 'Energy efficiency',
    question: 'Original energy question',
    answer: 'Recorded energy answer',
    score: 8,
    maturity: 'Intermediate',
    ambitName: 'Ambiental',
    componentId: 51,
    componentName: 'Energy management',
    componentDescription: 'Energy component description'
  };

  beforeEach(async () => {

    await TestBed.configureTestingModule({
      imports: [
        PlanActionCardComponent,
        PlanActionDetailsComponent
      ]
    }).compileComponents();

  });

  function card(
    metadata: PlanMethodologyContext | null = null,
    selectedAction: ImprovementAction = action
  ): ComponentFixture<PlanActionCardComponent> {

    const fixture = TestBed.createComponent(
      PlanActionCardComponent
    );

    fixture.componentRef.setInput('action', selectedAction);
    fixture.componentRef.setInput('priorityLabel', 'Alta');
    fixture.componentRef.setInput('statusLabel', 'En progreso');
    fixture.componentRef.setInput('methodologyContext', metadata);

    fixture.detectChanges();

    return fixture;
  }

  function details(
    metadata: PlanMethodologyContext | null = null
  ): ComponentFixture<PlanActionDetailsComponent> {

    const fixture = TestBed.createComponent(
      PlanActionDetailsComponent
    );

    fixture.componentRef.setInput('action', action);
    fixture.componentRef.setInput('priorityLabel', 'Alta');
    fixture.componentRef.setInput('statusLabel', 'En progreso');
    fixture.componentRef.setInput('methodologyContext', metadata);

    fixture.detectChanges();

    return fixture;
  }

  it('preserves traditional action cards', () => {

    const fixture = card();
    const element: HTMLElement = fixture.nativeElement;

    expect(
      element.querySelector('.plan-action-card__methodology')
    ).toBeNull();

    expect(element.textContent).toContain(action.title);
    expect(element.textContent).toContain(action.description);
    expect(element.textContent).toContain(action.responsible);

  });

  it('renders optional grouped context', () => {

    const fixture = card(context);
    const element: HTMLElement = fixture.nativeElement;

    const metadata = element.querySelector(
      '.plan-action-card__methodology'
    )!;

    expect(metadata.textContent).toContain('Ambiental');
    expect(metadata.textContent).toContain('Energy management');
    expect(metadata.textContent).toContain('Energy efficiency');

    expect(metadata.textContent).not.toContain(context.question!);
    expect(metadata.textContent).not.toContain(context.answer!);

    expect(element.textContent).toContain(action.title);

  });

  it('renders titles without artificial components', () => {

    const fixture = card({
      ...context,
      componentId: null,
      componentName: null,
      componentDescription: null
    });

    const element: HTMLElement = fixture.nativeElement;

    const metadata = element.querySelector(
      '.plan-action-card__methodology'
    )!;

    expect(metadata.textContent).toContain('Ambiental');
    expect(metadata.textContent).toContain('Energy efficiency');
    expect(metadata.textContent).not.toContain('Sin componente');

    expect(
      metadata.querySelector('.bi-chevron-right')
    ).toBeNull();

  });

  it('renders components without empty indicator labels', () => {

    const fixture = card({
      ...context,
      indicatorTitle: null
    });

    const element: HTMLElement = fixture.nativeElement;

    expect(element.textContent).toContain('Energy management');

    expect(
      element.querySelector('.plan-action-card__indicator')
    ).toBeNull();

  });

  it('preserves actions without indicator association', () => {

    const fixture = card(
      null,
      { ...action, indicator_id: null }
    );

    const element: HTMLElement = fixture.nativeElement;

    expect(
      element.querySelector('.plan-action-card__methodology')
    ).toBeNull();

    expect(element.textContent).toContain(action.title);

  });

  it('removes methodological information when context changes', () => {

    const fixture = card(context);

    fixture.componentRef.setInput('methodologyContext', null);

    fixture.detectChanges();

    expect(
      fixture.nativeElement.querySelector(
        '.plan-action-card__methodology'
      )
    ).toBeNull();

  });

  it('preserves traditional action details', () => {

    const fixture = details();
    const element: HTMLElement = fixture.nativeElement;

    expect(
      element.querySelector('.plan-details-modal__methodology')
    ).toBeNull();

    expect(element.textContent).toContain(action.title);
    expect(element.textContent).toContain(action.gap_description);

  });

  it('renders full registered methodological context', () => {

    const fixture = details(context);
    const element: HTMLElement = fixture.nativeElement;

    const metadata = element.querySelector(
      '.plan-details-modal__methodology'
    )!;

    for (const value of [
      'Ambiental',
      'Energy management',
      'Energy efficiency',
      'Energy component description',
      'Original energy question',
      'Recorded energy answer',
      'Intermediate'
    ]) {
      expect(metadata.textContent).toContain(value);
    }

    expect(metadata.textContent).toContain('8');
    expect(element.textContent).toContain(action.gap_description);

  });

  it('preserves zero without replacing it with N/D', () => {

    const fixture = details({
      ...context,
      score: 0
    });

    const metric: HTMLElement = fixture.nativeElement.querySelector(
      '.plan-methodology-metrics strong'
    );

    expect(metric.textContent?.trim()).toBe('0');

  });

  it('renders missing scores as unavailable', () => {

    const fixture = details({
      ...context,
      score: null,
      maturity: null
    });

    const metrics = fixture.nativeElement.querySelectorAll(
      '.plan-methodology-metrics strong'
    );

    expect(metrics[0].textContent.trim()).toBe('N/D');
    expect(metrics[1].textContent.trim()).toBe('N/D');

  });

  it('renders methodology text without executing HTML', () => {

    const unsafe = '<img src=x onerror=alert(1)>';

    const fixture = details({
      ...context,
      indicatorTitle: unsafe,
      componentDescription: unsafe,
      answer: unsafe
    });

    const element: HTMLElement = fixture.nativeElement;

    const metadata = element.querySelector(
      '.plan-details-modal__methodology'
    )!;

    expect(metadata.querySelector('img')).toBeNull();
    expect(metadata.textContent).toContain(unsafe);

  });

  it('preserves card operation restrictions', () => {

    const fixture = card(context);
    const component = fixture.componentInstance;

    const edit = spyOn(component.editRequested, 'emit');
    const remove = spyOn(component.deleteRequested, 'emit');

    component.requestEdit();
    component.requestDelete();

    expect(edit).not.toHaveBeenCalled();
    expect(remove).not.toHaveBeenCalled();

  });

  it('preserves details operation restrictions', () => {

    const fixture = details(context);
    const component = fixture.componentInstance;

    const edit = spyOn(component.editRequested, 'emit');
    const remove = spyOn(component.deleteRequested, 'emit');

    component.requestEdit();
    component.requestDelete();

    expect(edit).not.toHaveBeenCalled();
    expect(remove).not.toHaveBeenCalled();

  });

  it('preserves authorized action identifiers', () => {

    const fixture = details(context);
    const component = fixture.componentInstance;

    fixture.componentRef.setInput('canEdit', true);
    fixture.componentRef.setInput('canDelete', true);

    const edit = spyOn(component.editRequested, 'emit');
    const remove = spyOn(component.deleteRequested, 'emit');

    fixture.detectChanges();

    component.requestEdit();
    component.requestDelete();

    expect(edit).toHaveBeenCalledOnceWith(action);
    expect(remove).toHaveBeenCalledOnceWith(action.id);

  });

});
