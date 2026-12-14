import { ComponentFixture, TestBed } from '@angular/core/testing';

import { PdfReportTemplateComponent } from './pdf-template.component';

describe('PdfReportTemplateComponent', () => {
  let component: PdfReportTemplateComponent;
  let fixture: ComponentFixture<PdfReportTemplateComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [
        PdfReportTemplateComponent
      ]
    })
      .compileComponents();

    fixture = TestBed.createComponent(PdfReportTemplateComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('should create', () => {
    expect(component).toBeTruthy();
  });

  it('should preserve ambit card DOM identity and update content when results.ambits update by ambit_id without NG0956/NG0955', () => {
    const warnSpy = spyOn(console, 'warn').and.callThrough();

    const baseResults = {
      evaluation_id: 1,
      date: '2026-12-01',
      global_score: 8.5,
      global_maturity_level: 'Avanzado',
      ambits: [
        {
          ambit_id: 1,
          ambit_name: 'Ambiental',
          score: 8.5,
          letter: 'A',
          color: '#5d9732',
          maturity_level: 'Avanzado',
          maturity_color: '#15b91dff',
          feedback: 'Feedback A'
        },
        {
          ambit_id: 2,
          ambit_name: 'Social',
          score: 7.5,
          letter: 'S',
          color: '#1565c0',
          maturity_level: 'Intermedio',
          maturity_color: '#ffa616ff',
          feedback: 'Feedback S'
        }
      ]
    };

    component.results = {
      ...baseResults,
      ambits: baseResults.ambits.map(a => ({ ...a }))
    };
    fixture.detectChanges();

    const initialCards = Array.from(
      fixture.nativeElement.querySelectorAll('app-ambit-card')
    ) as HTMLElement[];
    expect(initialCards.length).toBe(2);

    component.results = {
      ...baseResults,
      ambits: baseResults.ambits.map((a, idx) =>
        idx === 0 ? { ...a, ambit_name: 'Ambiental Actualizado' } : { ...a }
      )
    };
    fixture.detectChanges();

    const updatedCards = Array.from(
      fixture.nativeElement.querySelectorAll('app-ambit-card')
    ) as HTMLElement[];
    expect(updatedCards.length).toBe(2);
    expect(updatedCards[0]).toBe(initialCards[0]);
    expect(updatedCards[1]).toBe(initialCards[1]);
    expect(updatedCards[0].textContent).toContain('Ambiental Actualizado');

    const ngWarnings = warnSpy.calls.allArgs().filter(args =>
      args.some(arg => /NG0955|NG0956/.test(String(arg)))
    );
    expect(ngWarnings.length).toBe(0);
  });
});