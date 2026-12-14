import { ComponentFixture, TestBed } from '@angular/core/testing';
import { MAT_DIALOG_DATA, MatDialogRef } from '@angular/material/dialog';

import { SearchFilterComponent } from './search-filter.component';

describe('SearchFilterComponent', () => {
  let component: SearchFilterComponent;
  let fixture: ComponentFixture<SearchFilterComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [SearchFilterComponent],
      providers: [
        {
          provide: MatDialogRef,
          useValue: {
            close: jasmine.createSpy('close')
          }
        },
        {
          provide: MAT_DIALOG_DATA,
          useValue: {
            sectores: [],
            sectores_seleccionados: [],
            sizes: [],
            sizes_seleccionados: []
          }
        }
      ]
    })
      .compileComponents();

    fixture = TestBed.createComponent(SearchFilterComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('should create', () => {
    expect(component).toBeTruthy();
  });

  it('should preserve DOM identity, selection, and focus when sectors and sizes update by id without NG0956/NG0955', () => {
    const warnSpy = spyOn(console, 'warn').and.callThrough();

    component.data.sectores = [
      { id: 1, name: 'Energía' },
      { id: 2, name: 'Tecnología' }
    ];
    component.data.sizes = [
      { id: 10, name: 'Pequeña' },
      { id: 20, name: 'Mediana' }
    ];
    fixture.detectChanges();

    const menus = fixture.nativeElement.querySelectorAll('ul.dropdown-menu');
    const firstSectorCheckbox = menus[0].querySelectorAll('input[type="checkbox"]')[1] as HTMLInputElement;
    const firstSizeCheckbox = menus[1].querySelectorAll('input[type="checkbox"]')[1] as HTMLInputElement;

    // Bootstrap keeps closed dropdown menus hidden.
    // Reproduce the open state before testing focus retention.
    menus[0].classList.add('show');

    expect(firstSectorCheckbox.isConnected).toBeTrue();
    expect(firstSectorCheckbox.getClientRects().length).toBeGreaterThan(0);

    firstSectorCheckbox.focus();
    expect(document.activeElement).toBe(firstSectorCheckbox);
    firstSectorCheckbox.checked = true;
    firstSectorCheckbox.dispatchEvent(new Event('change'));
    fixture.detectChanges();

    component.data.sectores = [
      { id: 1, name: 'Energía Renovable' },
      { id: 2, name: 'Tecnología' }
    ];
    component.data.sizes = [
      { id: 10, name: 'Micro y Pequeña' },
      { id: 20, name: 'Mediana' }
    ];
    fixture.detectChanges();

    const updatedSectorCheckbox = menus[0].querySelectorAll('input[type="checkbox"]')[1] as HTMLInputElement;
    const updatedSizeCheckbox = menus[1].querySelectorAll('input[type="checkbox"]')[1] as HTMLInputElement;

    expect(updatedSectorCheckbox).toBe(firstSectorCheckbox);
    expect(updatedSizeCheckbox).toBe(firstSizeCheckbox);
    expect(updatedSectorCheckbox.checked).toBeTrue();
    expect(document.activeElement).toBe(updatedSectorCheckbox);
    expect(menus[0].textContent).toContain('Energía Renovable');
    expect(menus[1].textContent).toContain('Micro y Pequeña');

    const ngWarnings = warnSpy.calls.allArgs().filter(args =>
      args.some(arg => /NG0955|NG0956/.test(String(arg)))
    );
    expect(ngWarnings.length).toBe(0);
  });
});
