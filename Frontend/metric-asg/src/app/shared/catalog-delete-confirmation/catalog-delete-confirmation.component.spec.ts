import { TestBed } from '@angular/core/testing';
import { MAT_DIALOG_DATA, MatDialogRef } from '@angular/material/dialog';
import { CatalogDeleteConfirmationComponent } from './catalog-delete-confirmation.component';

describe('CatalogDeleteConfirmationComponent', () => {
  it('returns an explicit decision from the corresponding button', async () => {
    const dialog = jasmine.createSpyObj('MatDialogRef', ['close']);
    await TestBed.configureTestingModule({ imports: [CatalogDeleteConfirmationComponent], providers: [
      { provide: MAT_DIALOG_DATA, useValue: { title: 'Eliminar nivel', name: 'Básico', warning: 'Prueba' } },
      { provide: MatDialogRef, useValue: dialog }
    ] }).compileComponents();
    const fixture = TestBed.createComponent(CatalogDeleteConfirmationComponent);
    fixture.detectChanges();
    const buttons = fixture.nativeElement.querySelectorAll('footer button');
    buttons[0].click(); buttons[1].click();
    expect(dialog.close.calls.allArgs()).toEqual([[false], [true]]);
  });
});
