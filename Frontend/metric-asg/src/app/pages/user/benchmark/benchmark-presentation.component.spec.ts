import { ComponentFixture, TestBed } from '@angular/core/testing';
import { signal } from '@angular/core';

import { BenchmarkComponent } from './benchmark.component';
import { CompanyContextService } from '../../../services/company-context.service';
import { EvaluationService } from '../../../services/evaluation.service';
import { BenchmarkService } from '../../../services/benchmark.service';

describe('BenchmarkComponent - Modern presentation', () => {
  let component: BenchmarkComponent;
  let fixture: ComponentFixture<BenchmarkComponent>;
  let element: HTMLElement;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [BenchmarkComponent],
      providers: [
        {
          provide: CompanyContextService,
          useValue: {
            selectedCompanyId: signal<number | null>(null)
          }
        },
        {
          provide: EvaluationService,
          useValue: jasmine.createSpyObj(
            'EvaluationService',
            ['getHistoricalDashboard']
          )
        },
        {
          provide: BenchmarkService,
          useValue: jasmine.createSpyObj(
            'BenchmarkService',
            ['getBenchmark']
          )
        }
      ]
    }).compileComponents();

    fixture = TestBed.createComponent(BenchmarkComponent);
    component = fixture.componentInstance;
    element = fixture.nativeElement;

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();
  });

  function showResults(): void {
    component.state.set({
      loading: false,
      error: null,
      available: true,
      methodologyVersion: '1.0.0',
      companyScore: 9.5,
      benchmarkAverage: 8.8,
      globalDifference: 0.7,
      comparisons: [
        {
          ambit_id: 1,
          name: 'Ambiental',
          letter: 'A',
          companyScore: 9.8,
          benchmarkAverage: 8.9,
          difference: 0.9
        },
        {
          ambit_id: 2,
          name: 'Social',
          letter: 'S',
          companyScore: 9.6,
          benchmarkAverage: 8.7,
          difference: 0.9
        },
        {
          ambit_id: 3,
          name: 'Gobernanza',
          letter: 'G',
          companyScore: 9,
          benchmarkAverage: 8.6,
          difference: 0.4
        }
      ]
    });

    fixture.detectChanges();
  }

  it('should display the unavailable state', () => {
    expect(
      element.querySelector('.benchmark-unavailable')
    ).not.toBeNull();

    expect(element.textContent)
      .toContain('Comparación no disponible');

    expect(
      element.querySelector('.benchmark-summary')
    ).toBeNull();
  });

  it('should preserve privacy information without results', () => {
    expect(
      element.querySelector('.benchmark-privacy-note')
    ).not.toBeNull();

    expect(element.textContent)
      .toContain('estimación estadística protegida');
  });

  it('should render the three KPI cards', () => {
    showResults();

    expect(
      element.querySelectorAll('.benchmark-kpi').length
    ).toBe(3);

    expect(
      element.querySelector('.benchmark-kpi--featured')
        ?.textContent
    ).toContain('Mi empresa');
  });

  it('should preserve company and aggregate scores', () => {
    showResults();

    expect(
      element.querySelector('[data-testid="benchmark-company-score"]')
        ?.textContent
    ).toContain('9.50');

    expect(
      element.querySelector('[data-testid="benchmark-group-score"]')
        ?.textContent
    ).toContain('8.80');
  });

  it('should display the original global difference', () => {
    showResults();

    expect(
      element.querySelector('[data-testid="benchmark-global-difference"]')
        ?.textContent
    ).toContain('+0.70');
  });

  it('should display a positive difference state', () => {
    showResults();

    expect(
      element.querySelector('.benchmark-kpi--difference')
        ?.getAttribute('data-state')
    ).toBe('positive');
  });

  it('should display a negative difference state', () => {
    showResults();

    component.state.update(state => ({
      ...state,
      globalDifference: -0.5
    }));

    fixture.detectChanges();

    expect(
      element.querySelector('.benchmark-kpi--difference')
        ?.getAttribute('data-state')
    ).toBe('negative');
  });

  it('should display a neutral difference state', () => {
    showResults();

    component.state.update(state => ({
      ...state,
      globalDifference: 0
    }));

    fixture.detectChanges();

    expect(
      element.querySelector('.benchmark-kpi--difference')
        ?.getAttribute('data-state')
    ).toBe('neutral');
  });

  it('should display an unavailable difference without inventing zero', () => {
    showResults();

    component.state.update(state => ({
      ...state,
      globalDifference: null
    }));

    fixture.detectChanges();

    expect(
      element.querySelector('.benchmark-kpi--difference')
        ?.getAttribute('data-state')
    ).toBe('unavailable');

    expect(
      element.querySelector('[data-testid="benchmark-global-difference"]')
        ?.textContent
    ).toContain('N/D');
  });

  it('should assign colors according to ambit letters', () => {
    expect(component.getAmbitColor('A')).toBe('#32A344');
    expect(component.getAmbitColor('S')).toBe('#1464BC');
    expect(component.getAmbitColor('G')).toBe('#442398');
    expect(component.getAmbitColor(' a ')).toBe('#32A344');
    expect(component.getAmbitColor(null)).toBe('#64748B');
  });

  it('should render two bars per comparable ambit', () => {
    showResults();

    expect(
      element.querySelectorAll('.benchmark-series__fill--company').length
    ).toBe(3);

    expect(
      element.querySelectorAll('.benchmark-series__fill--group').length
    ).toBe(3);
  });

  it('should preserve the score scale of zero to ten', () => {
    expect(component.getScorePercentage(0)).toBe(0);
    expect(component.getScorePercentage(8.5)).toBe(85);
    expect(component.getScorePercentage(10)).toBe(100);
    expect(component.getScorePercentage(-1)).toBe(0);
    expect(component.getScorePercentage(11)).toBe(100);
    expect(component.getScorePercentage(null)).toBe(0);
    expect(component.getScorePercentage(NaN)).toBe(0);
  });

  it('should preserve the methodology version', () => {
    showResults();

    expect(
      element.querySelector('.benchmark-context__methodology')
        ?.textContent
    ).toContain('1.0.0');
  });

  it('should show the empty ambit comparison state', () => {
    showResults();

    component.state.update(state => ({
      ...state,
      comparisons: []
    }));

    fixture.detectChanges();

    expect(element.textContent)
      .toContain('No hay datos comparables por ámbito.');
  });

  it('should display loading without comparison results', () => {
    component.state.update(state => ({
      ...state,
      loading: true
    }));

    fixture.detectChanges();

    expect(
      element.querySelector('.benchmark-loading[role="status"]')
    ).not.toBeNull();

    expect(
      element.querySelector('.benchmark-summary')
    ).toBeNull();
  });

  it('should preserve backend error presentation', () => {
    component.state.update(state => ({
      ...state,
      error: 'No se pudo cargar el benchmarking.'
    }));

    fixture.detectChanges();

    expect(
      element.querySelector('[role="alert"]')?.textContent
    ).toContain('No se pudo cargar el benchmarking.');
  });

  it('should preserve privacy information with results', () => {
    showResults();

    expect(
      element.querySelector('.benchmark-privacy-note')
    ).not.toBeNull();

    expect(element.textContent)
      .toContain('estimación estadística protegida');
  });
});
