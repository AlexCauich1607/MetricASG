import {
  ComponentFixture,
  TestBed
} from '@angular/core/testing';

import {
  EvaluationComponentContextComponent
} from './evaluation-component-context.component';

import {
  ComponentProgress
} from '../evaluation-component-progress';

describe('EvaluationComponentContextComponent', () => {

  let fixture: ComponentFixture<
    EvaluationComponentContextComponent
  >;

  const progress: ComponentProgress = {
    id: 100,
    name: 'Water management',
    description: 'Water consumption',
    total: 3,
    answered: 1,
    percentage: 33,
    position: 2
  };

  function element(): HTMLElement {
    return fixture.nativeElement as HTMLElement;
  }

  function panel(): HTMLElement {
    return element().querySelector(
      '#evaluation-component-details'
    ) as HTMLElement;
  }

  function trigger(): HTMLButtonElement {
    return element().querySelector(
      '.evaluation-component-context__trigger'
    ) as HTMLButtonElement;
  }

  function setProgress(
    value: ComponentProgress
  ): void {

    fixture.componentRef.setInput('progress', value);
    fixture.detectChanges();
    TestBed.tick();

  }

  beforeEach(async () => {

    await TestBed.configureTestingModule({
      imports: [EvaluationComponentContextComponent]
    }).compileComponents();

    fixture = TestBed.createComponent(
      EvaluationComponentContextComponent
    );

    setProgress(progress);

  });

  afterEach(() => {

    if (panel()?.matches(':popover-open')) {
      panel().hidePopover();
    }

  });

  it('renders the component name in the methodological path', () => {

    expect(element().querySelector(
      '.evaluation-component-context__name'
    )?.textContent).toContain('Water management');

  });

  it('keeps component details hidden by default', () => {

    expect(panel().matches(':popover-open'))
      .toBeFalse();

    expect(getComputedStyle(panel()).display)
      .toBe('none');

  });

  it('provides an accessible native popover trigger', () => {

    expect(trigger().type).toBe('button');

    expect(trigger().getAttribute('aria-label'))
      .toContain('Water management');

    expect(trigger().getAttribute('popovertarget'))
      .toBe(panel().id);

    expect(panel().getAttribute('popover'))
      .toBe('auto');

  });

  it('opens details through the information button', () => {

    trigger().click();

    expect(panel().matches(':popover-open'))
      .toBeTrue();

    expect(panel().textContent)
      .toContain('Water consumption');

  });

  it('closes details when the trigger is clicked again', () => {

    trigger().click();
    trigger().click();

    expect(panel().matches(':popover-open'))
      .toBeFalse();

  });

  it('renders progress accessibly inside the popover', () => {

    trigger().click();

    const bar = panel().querySelector(
      '[role="progressbar"]'
    );

    expect(bar?.getAttribute('aria-valuenow'))
      .toBe('33');

    expect(bar?.getAttribute('aria-valuemin'))
      .toBe('0');

    expect(bar?.getAttribute('aria-valuemax'))
      .toBe('100');

    expect(bar?.getAttribute('aria-label'))
      .toContain('Water management');

  });

  it('updates progress when answers change', () => {

    setProgress({
      ...progress,
      answered: 3,
      percentage: 100
    });

    expect(panel().querySelector(
      '[role="progressbar"]'
    )?.getAttribute('aria-valuenow'))
      .toBe('100');

  });

  it('does not render an empty description', () => {

    setProgress({
      ...progress,
      description: null
    });

    expect(panel().querySelector(
      '.evaluation-component-context__description'
    )).toBeNull();

  });

  it('renders unassigned indicators correctly', () => {

    setProgress({
      ...progress,
      id: null,
      name: 'Sin componente',
      description: null
    });

    expect(element().textContent)
      .toContain('Sin componente');

  });

  it('closes details when navigating within a component', () => {

    trigger().click();

    setProgress({
      ...progress,
      position: 3
    });

    expect(panel().matches(':popover-open'))
      .toBeFalse();

  });

  it('closes details when changing components', () => {

    trigger().click();

    setProgress({
      ...progress,
      id: 200,
      name: 'Energy management',
      position: 1
    });

    expect(panel().matches(':popover-open'))
      .toBeFalse();

  });

});
