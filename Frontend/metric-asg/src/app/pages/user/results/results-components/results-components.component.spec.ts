import {
  ComponentFixture,
  TestBed
} from '@angular/core/testing';

import {
  ResultAmbit,
  ResultComponent,
  ResultIndicator
} from '../../../../models/evaluation_result';

import {
  ResultsComponentsComponent
} from './results-components.component';

describe('ResultsComponentsComponent', () => {

  let fixture: ComponentFixture<ResultsComponentsComponent>;

  const indicator: ResultIndicator = {
    indicator_id: 101,
    title: 'Water efficiency',
    question: 'Water management question',
    score: 8,
    maturity_level_id: 2,
    maturity_level: 'Intermediate',
    maturity_color: '#13b46e',
    indicator_answer_id: 201,
    answer_text: 'Selected test answer'
  };

  const water: ResultComponent = {
    component_id: 11,
    name: 'Water',
    description: 'Water management',
    display_order: 1,
    score: 8,
    indicator_count: 1,
    answered_count: 1,
    indicators: [indicator]
  };

  const empty: ResultComponent = {
    component_id: 12,
    name: 'Empty',
    description: null,
    display_order: 2,
    score: null,
    indicator_count: 0,
    answered_count: 0,
    indicators: []
  };

  const zero: ResultComponent = {
    ...water,
    component_id: 13,
    name: 'Zero',
    display_order: 3,
    score: 0,
    indicators: [
      { ...indicator, indicator_id: 102, score: 0 }
    ]
  };

  const environmental: ResultAmbit = {
    ambit_id: 1,
    ambit_name: 'Environmental',
    letter: 'A',
    color: '#397B49',
    score: 8,
    maturity_level: 'Intermediate',
    maturity_color: '#13b46e',
    feedback: '',
    components: [empty, zero, water],
    unassigned_indicators: [
      {
        ...indicator,
        indicator_id: 103,
        title: null,
        question: 'Unassigned question'
      }
    ]
  };

  const social: ResultAmbit = {
    ...environmental,
    ambit_id: 2,
    ambit_name: 'Social',
    letter: 'S',
    components: [
      {
        ...water,
        component_id: 21,
        name: 'Employment',
        description: 'Employment practices',
        indicators: [
          {
            ...indicator,
            indicator_id: 104,
            indicator_answer_id: 204,
            title: 'Working conditions',
            question: 'Employment conditions question',
            answer_text: 'Employment test answer'
          }
        ]
      }
    ],
    unassigned_indicators: []
  };

  const legacy: ResultAmbit = {
    ...environmental,
    components: undefined,
    unassigned_indicators: undefined
  };

  function render(ambits: ResultAmbit[]): void {
    fixture.componentRef.setInput('ambits', ambits);
    fixture.detectChanges();
  }

  function element(): HTMLElement {
    return fixture.nativeElement as HTMLElement;
  }

  function groups(): HTMLElement[] {
    return Array.from(
      element().querySelectorAll<HTMLElement>(
        '.thematic-group'
      )
    );
  }

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [ResultsComponentsComponent]
    }).compileComponents();

    fixture = TestBed.createComponent(
      ResultsComponentsComponent
    );
  });

  it('does not render a section for legacy results', () => {

    render([legacy]);

    expect(element().querySelector(
      '.thematic-analysis'
    )).toBeNull();

  });

  it('renders titled indicators without artificial components', () => {

    render([{
      ...environmental,
      components: [],
      unassigned_indicators: [indicator]
    }]);

    expect(element().querySelector(
      '.thematic-analysis'
    )).not.toBeNull();

    expect(element().textContent).toContain(
      'Detalle de indicadores'
    );

    expect(element().textContent).toContain('Water efficiency');
    expect(element().textContent).toContain('Water management question');
    expect(element().textContent).toContain('Selected test answer');

    expect(element().textContent).not.toContain('Sin componente');

    expect(groups().length).toBe(0);

    expect(element().querySelector(
      '.thematic-group__score'
    )).toBeNull();

  });

  it('ignores blank titles when no components exist', () => {

    for (const title of [null, '', '   ']) {

      render([{
        ...environmental,
        components: [],
        unassigned_indicators: [
          { ...indicator, title }
        ]
      }]);

      expect(element().querySelector(
        '.thematic-analysis'
      )).toBeNull();

    }

  });

  it('retains untitled indicators in a titles-only ambit', () => {

    render([{
      ...environmental,
      components: [],
      unassigned_indicators: [
        indicator,
        {
          ...indicator,
          indicator_id: 105,
          title: null,
          question: 'Untitled independent question'
        }
      ]
    }]);

    expect(element().querySelectorAll(
      '.thematic-indicator'
    ).length).toBe(2);

    expect(element().textContent).toContain(
      'Untitled independent question'
    );

  });

  it('switches between titled and grouped ambits', () => {

    render([
      {
        ...environmental,
        components: [],
        unassigned_indicators: [indicator]
      },
      social
    ]);

    expect(element().textContent).toContain(
      'Detalle de indicadores'
    );

    element().querySelectorAll<HTMLButtonElement>(
      '.thematic-analysis__option'
    )[1].click();

    fixture.detectChanges();

    expect(groups().length).toBe(1);
    expect(element().textContent).toContain('Employment');

  });

  it('does not render a section for empty inputs', () => {

    render([]);

    expect(element().querySelector(
      '.thematic-analysis'
    )).toBeNull();

  });

  it('renders only ambits with configured components', () => {

    render([
      legacy,
      social
    ]);

    expect(element().querySelectorAll(
      '.thematic-analysis__option'
    ).length).toBe(1);

    expect(element().textContent).toContain('Employment');

  });

  it('sorts components without mutating the input', () => {

    render([environmental]);

    expect(groups()[0].textContent).toContain('Water');
    expect(groups()[1].textContent).toContain('Empty');
    expect(groups()[2].textContent).toContain('Zero');

    expect(environmental.components?.[0].name)
      .toBe('Empty');

  });

  it('keeps the official ambit score unchanged', () => {

    render([environmental]);

    expect(element().querySelector(
      '.thematic-analysis__official'
    )?.textContent).toContain('8.0');

  });

  it('shows zero as a valid score with a bar', () => {

    render([environmental]);

    const group = groups()[2];

    expect(group.querySelector(
      '.thematic-group__score'
    )?.textContent).toContain('0.0');

    expect(group.querySelector(
      '.thematic-group__track'
    )).not.toBeNull();

  });

  it('shows missing scores without an artificial bar', () => {

    render([environmental]);

    const group = groups()[1];

    expect(group.textContent).toContain('Sin datos');

    expect(group.querySelector(
      '.thematic-group__track'
    )).toBeNull();

  });

  it('renders an empty component message', () => {

    render([environmental]);

    expect(groups()[1].querySelector(
      '.thematic-group__empty'
    )).not.toBeNull();

  });

  it('keeps indicator details collapsed initially', () => {

    render([environmental]);

    const details = groups()[0] as HTMLDetailsElement;

    expect(details.open).toBeFalse();

    details.querySelector('summary')?.click();

    expect(details.open).toBeTrue();

  });

  it('renders indicator title question and stored answer', () => {

    render([environmental]);

    const content = groups()[0].textContent;

    expect(content).toContain('Water efficiency');
    expect(content).toContain('Water management question');
    expect(content).toContain('Selected test answer');
    expect(content).toContain('Intermediate');

  });

  it('renders unassigned indicators without inventing a score', () => {

    render([environmental]);

    const group = groups()[3];

    expect(group.textContent).toContain('Sin componente');
    expect(group.textContent).toContain('Unassigned question');

    expect(group.querySelector(
      '.thematic-group__score'
    )).toBeNull();

  });

  it('switches between available ambits', () => {

    render([environmental, social]);

    const buttons = element().querySelectorAll<
      HTMLButtonElement
    >('.thematic-analysis__option');

    buttons[1].click();
    fixture.detectChanges();

    expect(buttons[1].getAttribute('aria-pressed'))
      .toBe('true');

    expect(element().textContent).toContain('Employment');

    expect(element().textContent)
      .not.toContain('Water efficiency');

  });

  it('resets expanded details on ambit change', () => {

    render([environmental, social]);

    (groups()[0] as HTMLDetailsElement).open = true;

    element().querySelectorAll<HTMLButtonElement>(
      '.thematic-analysis__option'
    )[1].click();

    fixture.detectChanges();

    expect(
      (groups()[0] as HTMLDetailsElement).open
    ).toBeFalse();

  });

  it('falls back to an available ambit when inputs change', () => {

    render([environmental, social]);

    fixture.componentInstance.selectAmbit(2);
    fixture.detectChanges();

    render([environmental]);

    expect(
      fixture.componentInstance.selectedAmbit()?.ambit_id
    ).toBe(1);

  });

  it('rejects invalid scores and preserves zero', () => {

    render([environmental]);

    const component = fixture.componentInstance;

    expect(component.validScore(null)).toBeFalse();
    expect(component.validScore(NaN)).toBeFalse();
    expect(component.validScore(-1)).toBeFalse();
    expect(component.validScore(11)).toBeFalse();
    expect(component.validScore(0)).toBeTrue();
    expect(component.validScore(10)).toBeTrue();

  });

});
