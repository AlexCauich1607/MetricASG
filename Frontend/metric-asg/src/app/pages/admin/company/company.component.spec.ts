import { of, throwError } from 'rxjs';
import { ComponentFixture, TestBed } from '@angular/core/testing';
import { provideHttpClient, withXhr } from '@angular/common/http';

import { CompanyComponent } from './company.component';

describe('CompanyComponent', () => {
  let component: CompanyComponent;
  let fixture: ComponentFixture<CompanyComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      providers: [
        provideHttpClient(withXhr())
      ],
      imports: [
        CompanyComponent
      ],
    })
      .compileComponents();

    fixture = TestBed.createComponent(CompanyComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('should create', () => {
    expect(component).toBeTruthy();
  });
});

describe('CompanyComponent - catalogs', () => {
  let component: CompanyComponent;
  let sectors: any, sizes: any, dialog: any;
  beforeEach(() => {
    sectors = jasmine.createSpyObj('sectors', ['getAll']);
    sizes = jasmine.createSpyObj('sizes', ['getAll']);
    dialog = jasmine.createSpyObj('dialog', ['open']);
    sectors.getAll.and.returnValue(of([{ id: 1, name: 'Tecnología' }, { id: 2, name: 'Comercio' }]));
    sizes.getAll.and.returnValue(of([{ id: 3, name: 'Microempresa' }]));
    dialog.open.and.returnValue({ afterClosed: () => of(null) });
    component = new CompanyComponent(sectors, sizes, dialog);
    component.ngOnInit();
  });
  afterEach(() => component.ngOnDestroy());
  it('loads both catalogs independently and normalizes sector search', () => {
    component.sectorSearch = ' TECNOLOGIA ';
    expect(component.filteredSectors.map(item => item.id)).toEqual([1]);
    expect(component.sizes.length).toBe(1);
  });
  it('does not reload on cancellation or open an unknown record', () => {
    component.openSectorEditModal(99);
    expect(dialog.open).not.toHaveBeenCalled();
    component.openSectorEditModal(1);
    expect(sectors.getAll).toHaveBeenCalledTimes(1);
    expect(component.busy).toBeFalse();
  });
  it('refreshes only the affected catalog after a successful change', () => {
    dialog.open.and.returnValue({ afterClosed: () => of(true) });
    component.openSizeEditModal(3);
    expect(sizes.getAll).toHaveBeenCalledTimes(2);
    expect(sectors.getAll).toHaveBeenCalledTimes(1);
  });
  it('recovers from a sector loading error without affecting sizes', () => {
    sectors.getAll.and.returnValue(throwError(() => new Error('network')));
    component.loadSectores();
    expect(component.sectorError).toBeTruthy();
    expect(component.sectorLoading).toBeFalse();
    expect(component.sizes.length).toBe(1);
    sectors.getAll.and.returnValue(of([]));
    component.loadSectores();
    expect(component.sectorError).toBe('');
    expect(component.sectores).toEqual([]);
  });
});
