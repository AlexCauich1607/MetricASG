import { TestBed } from '@angular/core/testing';
import { MAT_DIALOG_DATA, MatDialogRef } from '@angular/material/dialog';
import { UserStateConfirmationComponent } from './user-state-confirmation.component';
describe('UserStateConfirmationComponent', () => {
  it('returns false on cancellation and true on confirmation', async () => {
    const dialog = Object.assign(jasmine.createSpyObj('MatDialogRef', ['close']), { id: 'test-dialog', _containerInstance: { _addAriaDescribedBy: () => {}, _removeAriaDescribedBy: () => {} } });
    await TestBed.configureTestingModule({ imports: [UserStateConfirmationComponent], providers: [
      { provide: MAT_DIALOG_DATA, useValue: { name: 'Ana', active: true } },
      { provide: MatDialogRef, useValue: dialog }
    ] }).compileComponents();
    const fixture = TestBed.createComponent(UserStateConfirmationComponent);
    fixture.detectChanges();
    const buttons = fixture.nativeElement.querySelectorAll('footer button');
    buttons[0].click(); buttons[1].click();
    expect(dialog.close.calls.allArgs()).toEqual([[false], [true]]);
  });
});
