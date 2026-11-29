
import { ComponentFixture, TestBed } from '@angular/core/testing';
import { ActivatedRoute, convertToParamMap } from '@angular/router';
import { of, Subject, throwError } from 'rxjs';
import { signal } from '@angular/core';
import { CompanyContextService } from '../../../services/company-context.service';
import { CompareComponent } from './compare.component';
import { EvaluationService } from '../../../services/evaluation.service';
import { EvaluationComparison } from '../../../models/evaluation_comparison';
import {
  AdvancedExportService,
  ExportTable
} from '../../../services/advanced-export.service';

describe('CompareComponent', () => {
  let component: CompareComponent;
  let fixture: ComponentFixture<CompareComponent>;
  let evaluationService: jasmine.SpyObj<EvaluationService>;
  let selectedCompanyId: ReturnType<typeof signal<number | null>>;

  const mockComparison: EvaluationComparison = {
    comparable: true,
    warning: null,
    evaluations: [
      {
        evaluation_id: 12,
        date: '2026-09-10T12:00:00',
        methodology_id: 1,
        methodology_version: '1.0',
        global_score: 7.5,
        ambits: [
          { ambit_id: 1, ambit_name: 'Ambiental', score: 7 }
        ]
      },
      {
        evaluation_id: 15,
        date: '2026-10-20T12:00:00',
        methodology_id: 1,
        methodology_version: '1.0',
        global_score: 8.5,
        ambits: [
          { ambit_id: 1, ambit_name: 'Ambiental', score: 8 }
        ]
      }
    ],
    differences: {
      global_score: 1,
      ambits: [
        { ambit_id: 1, ambit_name: 'Ambiental', delta: 1 }
      ]
    }
  };


  async function createComponent(
    evaluationId1: string | null = '12',
    evaluationId2: string | null = '15',
    response$ = of(mockComparison)
  ): Promise<void> {
    TestBed.resetTestingModule();
    selectedCompanyId = signal<number | null>(3);
    evaluationService = jasmine.createSpyObj<EvaluationService>(
      'EvaluationService',
      ['getEvaluationComparison']
    );

    evaluationService.getEvaluationComparison.and.returnValue(response$);

    await TestBed.configureTestingModule({
      imports: [CompareComponent],
      providers: [
        {
          provide: EvaluationService,
          useValue: evaluationService
        },
        {
          provide: CompanyContextService,
          useValue: { selectedCompanyId }
        },
        {
          provide: ActivatedRoute,
          useValue: {
            snapshot: {
              queryParamMap: convertToParamMap({
                ...(evaluationId1 !== null
                  ? { evaluation_id_1: evaluationId1 }
                  : {}),
                ...(evaluationId2 !== null
                  ? { evaluation_id_2: evaluationId2 }
                  : {})
              })
            }
          }
        }
      ]
    }).compileComponents();

    fixture = TestBed.createComponent(CompareComponent);
    component = fixture.componentInstance;

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();
  }


  it('should create', async () => {
    await createComponent();

    expect(component).toBeTruthy();
  });

  it('should request the selected evaluations', async () => {
    await createComponent();

    expect(
      evaluationService.getEvaluationComparison
    ).toHaveBeenCalledOnceWith(12, 15);
  });

  it('should reject identical evaluation IDs', async () => {
    await createComponent('12', '12');

    expect(component.error).toBeTruthy();
    expect(
      evaluationService.getEvaluationComparison
    ).not.toHaveBeenCalled();
  });

  it('should reject missing or invalid evaluation IDs', async () => {
    await createComponent(null, '15');

    expect(component.error).toBeTruthy();
    expect(
      evaluationService.getEvaluationComparison
    ).not.toHaveBeenCalled();
  });

  it('should display the comparison results', async () => {
    await createComponent();

    expect(component.loading).toBeFalse();
    expect(component.comparison).toEqual(mockComparison);
    expect(component.getAmbitScore(0, 1)).toBe(7);
    expect(component.getAmbitScore(1, 1)).toBe(8);

    expect(fixture.nativeElement.textContent)
      .toContain('Diferencias por ámbito');
  });

  it('should clear loading after an HTTP error', async () => {
    await createComponent();

    evaluationService.getEvaluationComparison.and.returnValue(
      throwError(() => new Error('HTTP error'))
    );

    component.loadComparison(12, 15);

    expect(component.loading).toBeFalse();
    expect(component.error).toBeTruthy();
    expect(component.comparison).toBeNull();

    fixture.detectChanges();

    expect(fixture.nativeElement.textContent)
      .toContain('No fue posible obtener');
  });


  it('should display loading while the request is pending', async () => {
    const pendingResponse = new Subject<EvaluationComparison>();

    await createComponent(
      '12',
      '15',
      pendingResponse.asObservable()
    );

    expect(component.loading).toBeTrue();
    expect(fixture.nativeElement.textContent)
      .toContain('Cargando comparación');

    pendingResponse.next(mockComparison);
    pendingResponse.complete();

    fixture.detectChanges();

    expect(component.loading).toBeFalse();
    expect(component.comparison).toEqual(mockComparison);

    expect(fixture.nativeElement.textContent)
      .toContain('Diferencias por ámbito');
  });


  it('should show a warning for incompatible methodologies', async () => {
    await createComponent();

    const incompatibleComparison: EvaluationComparison = {
      ...mockComparison,
      comparable: false,
      warning: 'Las metodologías no son comparables.',
      differences: null
    };

    evaluationService.getEvaluationComparison.and.returnValue(
      of(incompatibleComparison)
    );

    component.loadComparison(12, 15);
    fixture.detectChanges();

    expect(component.comparison?.comparable).toBeFalse();
    expect(component.comparison?.differences).toBeNull();

    const text = fixture.nativeElement.textContent;

    expect(text).toContain('Las metodologías no son comparables.');
    expect(text).not.toContain('Diferencias por ámbito');
  });

  it('should permanently invalidate comparison after switching companies', async () => {
    await createComponent();

    // Iniciar una comparación en Empresa A.
    // createComponent() ya inicializa la empresa con ID 3.
    // La consulta inicial ya fue ejecutada por el componente.
    const initialCalls =
      evaluationService.getEvaluationComparison.calls.count();

    expect(initialCalls).toBe(1);

    // Cambiar de Empresa A a Empresa B.
    selectedCompanyId.set(7);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    expect(component.comparison).toBeNull();
    expect(component.loading).toBeFalse();
    expect(component.error).toContain(
      'La empresa seleccionada cambió'
    );

    // Regresar a Empresa A.
    selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    // No debe reutilizar los identificadores anteriores.
    expect(
      evaluationService.getEvaluationComparison
    ).toHaveBeenCalledTimes(initialCalls);

    expect(component.comparison).toBeNull();
  });

  it('should cancel a pending comparison when switching companies', async () => {
    const pendingComparison = new Subject<EvaluationComparison>();

    await createComponent(
      '12',
      '15',
      pendingComparison.asObservable()
    );

    // La comparación de Empresa A está pendiente.
    expect(component.loading).toBeTrue();
    expect(pendingComparison.observed).toBeTrue();

    // Cambiar a Empresa B.
    selectedCompanyId.set(7);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    // La suscripción anterior debe cancelarse.
    expect(pendingComparison.observed).toBeFalse();

    expect(component.loading).toBeFalse();
    expect(component.comparison).toBeNull();

    expect(component.error).toContain(
      'La empresa seleccionada cambió'
    );

    // Una respuesta tardía no debe modificar la comparación.
    pendingComparison.next(mockComparison);

    expect(component.comparison).toBeNull();

    // No debe consultar automáticamente las mismas evaluaciones.
    expect(
      evaluationService.getEvaluationComparison
    ).toHaveBeenCalledOnceWith(12, 15);
  });

  it('should disable export buttons when comparison is unavailable', async () => {
    await createComponent('12', '12');

    expect(component.canExportComparison).toBeFalse();

    const buttons = Array.from(
      fixture.nativeElement.querySelectorAll('button')
    ) as HTMLButtonElement[];

    const exportButtons = buttons.filter(button =>
      button.textContent?.includes('Exportar')
    );

    expect(exportButtons.length).toBe(2);
    expect(exportButtons.every(button => button.disabled)).toBeTrue();
  });

  it('should prevent exporting while comparison is loading', async () => {
    const pending = new Subject<EvaluationComparison>();

    await createComponent('12', '15', pending.asObservable());

    const exportService = TestBed.inject(AdvancedExportService);
    const downloadSpy = spyOn(exportService, 'downloadTable');

    expect(component.loading).toBeTrue();
    expect(component.canExportComparison).toBeFalse();

    component.exportComparison('csv');

    expect(downloadSpy).not.toHaveBeenCalled();

    const buttons = Array.from(
      fixture.nativeElement.querySelectorAll('button')
    ) as HTMLButtonElement[];

    const exportButtons = buttons.filter(button =>
      button.textContent?.includes('Exportar')
    );

    expect(exportButtons.every(button => button.disabled)).toBeTrue();
  });

  it('should export the loaded comparison as CSV', async () => {
    await createComponent();

    const exportService = TestBed.inject(AdvancedExportService);

    const table: ExportTable = {
      headers: ['Evaluación', 'Puntuación global'],
      rows: [[12, 7.5], [15, 8.5]]
    };

    const buildSpy = spyOn(
      exportService,
      'buildComparisonTable'
    ).and.returnValue(table);

    const downloadSpy = spyOn(
      exportService,
      'downloadTable'
    );

    const initialRequests =
      evaluationService.getEvaluationComparison.calls.count();

    fixture.detectChanges();

    const buttons = Array.from(
      fixture.nativeElement.querySelectorAll('button')
    ) as HTMLButtonElement[];

    const csvButton = buttons.find(button =>
      button.textContent?.includes('Exportar CSV')
    );

    expect(csvButton).toBeDefined();
    expect(csvButton?.disabled).toBeFalse();

    csvButton?.click();

    expect(buildSpy).toHaveBeenCalledOnceWith(mockComparison);

    expect(downloadSpy).toHaveBeenCalledOnceWith(
      table,
      'csv',
      'comparacion-asg-12-15'
    );

    expect(
      evaluationService.getEvaluationComparison
    ).toHaveBeenCalledTimes(initialRequests);
  });

  it('should export the loaded comparison as XLSX', async () => {
    await createComponent();

    const exportService = TestBed.inject(AdvancedExportService);

    const table: ExportTable = {
      headers: ['Evaluación'],
      rows: [[12], [15]]
    };

    spyOn(
      exportService,
      'buildComparisonTable'
    ).and.returnValue(table);

    const downloadSpy = spyOn(
      exportService,
      'downloadTable'
    );

    fixture.detectChanges();

    const buttons = Array.from(
      fixture.nativeElement.querySelectorAll('button')
    ) as HTMLButtonElement[];

    const excelButton = buttons.find(button =>
      button.textContent?.includes('Exportar Excel')
    );

    expect(excelButton).toBeDefined();
    expect(excelButton?.disabled).toBeFalse();

    excelButton?.click();

    expect(downloadSpy).toHaveBeenCalledOnceWith(
      table,
      'xlsx',
      'comparacion-asg-12-15'
    );
  });

  it('should export incompatible methodologies without differences', async () => {
    const incompatibleComparison: EvaluationComparison = {
      ...mockComparison,
      comparable: false,
      warning: 'Las metodologías no son comparables.',
      differences: null
    };

    await createComponent(
      '12',
      '15',
      of(incompatibleComparison)
    );

    const exportService = TestBed.inject(AdvancedExportService);

    const buildSpy = spyOn(
      exportService,
      'buildComparisonTable'
    ).and.callThrough();

    const downloadSpy = spyOn(
      exportService,
      'downloadTable'
    );

    expect(component.canExportComparison).toBeTrue();

    component.exportComparison('csv');

    expect(buildSpy).toHaveBeenCalledOnceWith(
      incompatibleComparison
    );

    expect(downloadSpy).toHaveBeenCalledTimes(1);

    const exportedTable = downloadSpy.calls.mostRecent()
      .args[0] as ExportTable;

    expect(exportedTable.rows.length).toBe(2);

    expect(
      exportedTable.rows.some(row =>
        row.includes('Las metodologías no son comparables.')
      )
    ).toBeTrue();

    expect(
      exportedTable.rows.some(row => row.includes(1))
    ).toBeTrue();
  });

  it('should prevent exporting after switching companies', async () => {
    await createComponent();

    const exportService = TestBed.inject(AdvancedExportService);
    const downloadSpy = spyOn(exportService, 'downloadTable');

    expect(component.canExportComparison).toBeTrue();

    selectedCompanyId.set(7);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    expect(component.canExportComparison).toBeFalse();

    component.exportComparison('xlsx');

    expect(downloadSpy).not.toHaveBeenCalled();

    selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    expect(component.canExportComparison).toBeFalse();
  });

  it('should display an error when comparison export fails', async () => {
    await createComponent();

    const exportService = TestBed.inject(AdvancedExportService);

    spyOn(
      exportService,
      'buildComparisonTable'
    ).and.throwError('Error de exportación');

    spyOn(console, 'error');

    component.exportComparison('csv');
    fixture.detectChanges();

    expect(component.exportError).toBe(
      'No fue posible exportar la comparación. Inténtalo nuevamente.'
    );

    const alert = fixture.nativeElement.querySelector(
      '[data-testid="comparison-export-error"]'
    ) as HTMLElement | null;

    expect(alert?.textContent).toContain(
      'No fue posible exportar la comparación.'
    );
  });


  /* HU-060-T02.2 - Comparison presentation tests */

  it('should display the integrated global comparison panel', async () => {
    await createComponent();

    const element: HTMLElement = fixture.nativeElement;

    expect(
      element.querySelector('.comparison-overview')
    ).not.toBeNull();

    expect(
      element.querySelectorAll('.comparison-evaluation').length
    ).toBe(2);

    expect(
      element.querySelector('[data-testid="comparison-global-delta"]')
        ?.textContent
    ).toContain('+1.0');
  });

  it('should display positive global differences', async () => {
    await createComponent();

    const insight = fixture.nativeElement.querySelector(
      '[data-testid="comparison-insight"]'
    ) as HTMLElement;

    expect(insight.getAttribute('data-state')).toBe('positive');

    expect(insight.textContent)
      .toContain('Mejora en el desempeño global');
  });

  it('should display negative global differences', async () => {
    const response: EvaluationComparison = {
      ...mockComparison,
      differences: {
        global_score: -1,
        ambits: []
      }
    };

    await createComponent('12', '15', of(response));

    const insight = fixture.nativeElement.querySelector(
      '[data-testid="comparison-insight"]'
    ) as HTMLElement;

    expect(insight.getAttribute('data-state')).toBe('negative');

    expect(insight.textContent)
      .toContain('Disminución en el desempeño global');
  });

  it('should display neutral global differences', async () => {
    const response: EvaluationComparison = {
      ...mockComparison,
      differences: {
        global_score: 0,
        ambits: []
      }
    };

    await createComponent('12', '15', of(response));

    const insight = fixture.nativeElement.querySelector(
      '[data-testid="comparison-insight"]'
    ) as HTMLElement;

    expect(insight.getAttribute('data-state')).toBe('neutral');

    expect(insight.textContent)
      .toContain('El desempeño global se mantiene');
  });

  it('should preserve the original backend difference', async () => {
    const response: EvaluationComparison = {
      ...mockComparison,
      differences: {
        global_score: 1.1,
        ambits: []
      }
    };

    await createComponent('12', '15', of(response));

    expect(
      fixture.nativeElement.querySelector(
        '[data-testid="comparison-global-delta"]'
      )?.textContent
    ).toContain('+1.1');
  });

  it('should display the initial and final scores in the bars', async () => {
    await createComponent();

    const element: HTMLElement = fixture.nativeElement;

    expect(
      element.querySelector('[data-testid="comparison-initial-score"]')
        ?.textContent
    ).toContain('7.0');

    expect(
      element.querySelector('[data-testid="comparison-final-score"]')
        ?.textContent
    ).toContain('8.0');

    const initialBar = element.querySelector(
      '.comparison-series__fill--initial'
    ) as HTMLElement;

    const finalBar = element.querySelector(
      '.comparison-series__fill--final'
    ) as HTMLElement;

    expect(initialBar.style.width).toBe('70%');
    expect(finalBar.style.width).toBe('80%');
  });

  it('should assign ASG colors without relying on numeric IDs', async () => {
    await createComponent();

    expect(component.getAmbitColor('Ambiental')).toBe('#32A344');
    expect(component.getAmbitColor('Social')).toBe('#1464BC');
    expect(component.getAmbitColor('Gobernanza')).toBe('#442398');
    expect(component.getAmbitColor('Otro')).toBe('#64748B');
  });

  it('should normalize ambit names', async () => {
    await createComponent();

    expect(component.getAmbitColor(' AMBIENTAL '))
      .toBe('#32A344');

    expect(component.getAmbitIcon('social'))
      .toBe('bi bi-people');
  });

  it('should constrain only visual bar widths', async () => {
    await createComponent();

    expect(component.getScorePercentage(0)).toBe(0);
    expect(component.getScorePercentage(7.5)).toBe(75);
    expect(component.getScorePercentage(10)).toBe(100);
    expect(component.getScorePercentage(-1)).toBe(0);
    expect(component.getScorePercentage(12)).toBe(100);
  });

  it('should handle unavailable and invalid scores', async () => {
    await createComponent();

    expect(component.formatScore(null)).toBe('N/D');
    expect(component.formatScore(Number.NaN)).toBe('N/D');
    expect(component.formatDelta(null)).toBe('N/D');
    expect(component.getDeltaState(Number.NaN)).toBe('unavailable');
    expect(component.getScorePercentage(null)).toBe(0);
    expect(component.getScorePercentage(Infinity)).toBe(0);
  });

  it('should hide differences for incompatible methodologies', async () => {
    const response: EvaluationComparison = {
      ...mockComparison,
      comparable: false,
      warning: 'Las metodologías no son comparables.',
      differences: null
    };

    await createComponent('12', '15', of(response));

    const element: HTMLElement = fixture.nativeElement;

    expect(
      element.querySelectorAll('.comparison-evaluation').length
    ).toBe(2);

    expect(
      element.querySelector('[data-testid="comparison-global-delta"]')
    ).toBeNull();

    expect(
      element.querySelector('[data-testid="comparison-bars"]')
    ).toBeNull();

    expect(
      element.querySelector('[data-testid="comparison-detail-table"]')
    ).toBeNull();

    expect(element.textContent)
      .toContain('No comparable');
  });

  it('should preserve accessible table headers', async () => {
    await createComponent();

    const element: HTMLElement = fixture.nativeElement;

    const table = element.querySelector(
      '[data-testid="comparison-detail-table"]'
    );

    expect(table).not.toBeNull();

    expect(
      table?.querySelectorAll('thead th[scope="col"]').length
    ).toBe(4);

    expect(
      table?.querySelectorAll('tbody th[scope="row"]').length
    ).toBe(1);

    expect(table?.querySelector('caption')).not.toBeNull();
  });
});
