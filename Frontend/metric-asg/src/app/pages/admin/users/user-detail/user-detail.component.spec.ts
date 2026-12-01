import { TestBed } from '@angular/core/testing';
import { MAT_DIALOG_DATA, MatDialogRef } from '@angular/material/dialog';
import { UserDetailComponent } from './user-detail.component';
import { AdminDirectoryUser } from '../../../../models/admin';
const account: AdminDirectoryUser = { id: 1, name: 'Ana', lastname: 'García', email: 'ana@test.local', position: null, role: 'user', active: true, joined: null, last_login: null, company_count: 0, memberships: [] };
describe('UserDetailComponent', () => {
  it('renders identity and empty memberships with one close control', async () => {
    await TestBed.configureTestingModule({ imports: [UserDetailComponent], providers: [
      { provide: MAT_DIALOG_DATA, useValue: { user: account, name: 'Ana García', roleLabels: {} } },
      { provide: MatDialogRef, useValue: Object.assign(jasmine.createSpyObj('MatDialogRef', ['close']), { id: 'test-dialog', _containerInstance: { _addAriaDescribedBy: () => {}, _removeAriaDescribedBy: () => {} } }) }
    ] }).compileComponents();
    const fixture = TestBed.createComponent(UserDetailComponent);
    fixture.detectChanges();
    expect(fixture.nativeElement.textContent).toContain(account.email);
    expect(fixture.nativeElement.textContent).toContain('No hay membresías registradas.');
    expect(fixture.nativeElement.querySelectorAll('button').length).toBe(1);
  });
});
