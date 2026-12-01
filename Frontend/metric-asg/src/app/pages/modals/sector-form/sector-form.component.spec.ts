import { FormBuilder } from '@angular/forms';
import { of, Subject, throwError } from 'rxjs';
import { ComponentFixture, TestBed } from '@angular/core/testing';
import { MAT_DIALOG_DATA, MatDialogRef } from '@angular/material/dialog';
import { provideHttpClient, withXhr } from '@angular/common/http';
import { SectorFormComponent } from './sector-form.component';
import { CompanySector } from '../../../models/company_sector';

describe('SectorFormComponent', () => {
  let component: SectorFormComponent;
  let fixture: ComponentFixture<SectorFormComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [SectorFormComponent],
      providers: [
        provideHttpClient(withXhr()),
        {
          provide: MAT_DIALOG_DATA,
          useValue: {
            sector: undefined
          }
        },
        {
          provide: MatDialogRef,
          useValue: {
            close: jasmine.createSpy('close')
          }
        }
      ]
    })
      .compileComponents();

    fixture = TestBed.createComponent(SectorFormComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('should create', () => {
    expect(component).toBeTruthy();
  });
});

describe('SectorFormComponent - catalog operations', () => {
  let service: any, dialogRef: any, dialog: any;
  let component: SectorFormComponent;
  const item = { id: 7, name: 'Original' };
  beforeEach(() => {
    service = jasmine.createSpyObj('service', ['create', 'update', 'delete']);
    service.create.and.returnValue(of(item));
    service.update.and.returnValue(of(item));
    service.delete.and.returnValue(of(true));
    dialogRef = jasmine.createSpyObj('dialogRef', ['close']);
    dialog = jasmine.createSpyObj('dialog', ['open']);
    dialog.open.and.returnValue({ afterClosed: () => of(false) });
  });
  afterEach(() => component?.ngOnDestroy());
  function setup(editing = false) {
    component = new SectorFormComponent(new FormBuilder(), dialogRef, service, { sector: editing ? item : undefined }, dialog);
  }
  it('creates with a trimmed name and no id', () => {
    setup(); component.form.patchValue({ name: '  Nuevo  ' }); component.save();
    expect(service.create).toHaveBeenCalledOnceWith({ name: 'Nuevo' });
    expect(dialogRef.close).toHaveBeenCalledOnceWith(item);
  });
  it('rejects whitespace and overlong names', () => {
    setup(); component.form.patchValue({ name: '   ' }); component.save();
    component.form.patchValue({ name: 'a'.repeat(151) }); component.save();
    expect(service.create).not.toHaveBeenCalled();
  });
  it('updates the existing id', () => {
    setup(true); component.form.patchValue({ name: 'Cambio' }); component.save();
    expect(service.update).toHaveBeenCalledOnceWith(7, { name: 'Cambio' });
  });
  it('blocks duplicate requests and closing while saving', () => {
    setup(); const pending = new Subject<CompanySector>();
    service.create.and.returnValue(pending);
    component.form.patchValue({ name: 'Nuevo' }); component.save(); component.save(); component.close();
    expect(service.create).toHaveBeenCalledTimes(1); expect(dialogRef.close).not.toHaveBeenCalled();
    pending.next(item); pending.complete();
  });
  it('keeps the form open and allows retry on failure', () => {
    setup(true); service.update.and.returnValue(throwError(() => ({ status: 409 })));
    component.save(); expect(component.error).toBeTruthy(); expect(component.saving).toBeFalse();
    expect(component.form.enabled).toBeTrue(); expect(dialogRef.close).not.toHaveBeenCalled();
  });
  it('does not delete on cancellation', () => {
    setup(true); component.delete(); expect(service.delete).not.toHaveBeenCalled(); expect(component.busy).toBeFalse();
  });
  it('deletes only after explicit confirmation and warns about classification', () => {
    setup(true); dialog.open.and.returnValue({ afterClosed: () => of(true) });
    component.delete(); expect(service.delete).toHaveBeenCalledOnceWith(7);
    expect(dialog.open.calls.mostRecent().args[1].data.warning).toContain('comparativas empresariales');
    expect(dialogRef.close).toHaveBeenCalledOnceWith(true);
  });
  it('keeps the dialog open when deletion fails', () => {
    setup(true); dialog.open.and.returnValue({ afterClosed: () => of(true) });
    service.delete.and.returnValue(throwError(() => ({ status: 500 })));
    component.delete(); expect(component.error).toBeTruthy(); expect(component.busy).toBeFalse();
    expect(dialogRef.close).not.toHaveBeenCalled();
  });
})
