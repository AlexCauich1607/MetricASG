import { ComponentFixture, TestBed } from '@angular/core/testing';
import { AmbitCardComponent } from './ambit-card.component';

describe('AmbitCardComponent - Historical variant', () => {
  let component: AmbitCardComponent;
  let fixture: ComponentFixture<AmbitCardComponent>;
  let element: HTMLElement;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [AmbitCardComponent]
    }).compileComponents();

    fixture = TestBed.createComponent(AmbitCardComponent);
    component = fixture.componentInstance;
    element = fixture.nativeElement;

    component.variant = 'history';
    component.title = 'Ambiental';
    component.letter = 'A';
    component.color = '#32A344';
    component.score = 9.8;
    component.showDelta = true;
  });

  function render(): void {
    fixture.detectChanges();
  }

  it('should render the historical presentation', () => {
    render();

    expect(
      element.querySelector('.dashboard-kpi--history')
    ).not.toBeNull();

    expect(element.textContent).toContain('Ambiental');
    expect(element.textContent).toContain('9.8');
    expect(element.textContent).toContain('/ 10');
  });

  it('should not display maturity information in history mode', () => {
    component.subtitle = 'Avanzado';

    render();

    expect(
      element.querySelector('.dashboard-kpi__maturity')
    ).toBeNull();

    expect(element.textContent).not.toContain('Nivel de madurez');
  });

  it('should display positive historical differences', () => {
    component.delta = 0.2;

    render();

    expect(component.historicalDeltaLabel).toBe('+0.2');

    expect(
      element.querySelector(
        '.dashboard-kpi__historical-delta--positive'
      )
    ).not.toBeNull();

    expect(element.textContent).toContain('+0.2');
  });

  it('should display negative historical differences', () => {
    component.delta = -0.3;

    render();

    expect(component.historicalDeltaLabel).toBe('-0.3');

    expect(
      element.querySelector(
        '.dashboard-kpi__historical-delta--negative'
      )
    ).not.toBeNull();

    expect(element.textContent).toContain('-0.3');
  });

  it('should display zero differences without positive or negative styles', () => {
    component.delta = 0;

    render();

    expect(component.historicalDeltaLabel).toBe('0.0');

    expect(
      element.querySelector(
        '.dashboard-kpi__historical-delta--positive'
      )
    ).toBeNull();

    expect(
      element.querySelector(
        '.dashboard-kpi__historical-delta--negative'
      )
    ).toBeNull();

    expect(element.textContent).toContain('0.0');
  });

  it('should display unavailable comparisons', () => {
    component.delta = null;

    render();

    expect(component.hasValidDelta).toBeFalse();

    expect(element.textContent).toContain('Sin comparación');
  });

  it('should reject non-finite historical differences', () => {
    component.delta = Number.NaN;

    render();

    expect(component.hasValidDelta).toBeFalse();
    expect(component.historicalDeltaLabel).toBe('Sin comparación');

    component.delta = Number.POSITIVE_INFINITY;

    fixture.detectChanges();

    expect(component.hasValidDelta).toBeFalse();
  });

  it('should hide historical differences when showDelta is false', () => {
    component.showDelta = false;

    render();

    expect(
      element.querySelector('.dashboard-kpi__historical-footer')
    ).toBeNull();
  });

  it('should preserve the featured global gauge', () => {
    component.featured = true;
    component.title = 'Nivel ASG global';
    component.score = 9.5;

    render();

    expect(
      element.querySelector('.dashboard-kpi--featured')
    ).not.toBeNull();

    expect(
      element.querySelector('.dashboard-kpi__gauge')
    ).not.toBeNull();

    expect(
      element.querySelector('.dashboard-kpi__brand-icon')
    ).not.toBeNull();
  });

  it('should display unavailable scores without a progress bar', () => {
    component.score = null;

    render();

    expect(component.formattedScore).toBe('N/D');
    expect(element.textContent).toContain('N/D');

    expect(
      element.querySelector('.dashboard-kpi__progress')
    ).toBeNull();
  });

  it('should preserve maturity information in dashboard mode', () => {
    component.variant = 'dashboard';
    component.subtitle = 'Avanzado';

    render();

    expect(
      element.querySelector('.dashboard-kpi__maturity')
    ).not.toBeNull();

    expect(element.textContent).toContain('Avanzado');

    expect(
      element.querySelector('.dashboard-kpi--history')
    ).toBeNull();
  });

  it('should preserve the legacy default presentation', () => {
    component.variant = 'default';

    render();

    expect(
      element.querySelector('.dashboard-kpi')
    ).toBeNull();

    expect(element.textContent).toContain('Ambiental');
    expect(element.textContent).toContain('9.8');
  });
});
