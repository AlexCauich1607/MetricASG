import { TestBed } from '@angular/core/testing';
import { UsersDirectoryTableComponent } from './users-directory-table.component';
import { AdminDirectoryUser } from '../../../../models/admin';
const account: AdminDirectoryUser = { id: 1, name: 'Ana', lastname: 'García', email: 'ana@test.local', position: null, role: 'user', active: true, joined: null, last_login: null, company_count: 0, memberships: [] };
describe('UsersDirectoryTableComponent', () => {
  it('renders accounts and emits typed row events', async () => {
    await TestBed.configureTestingModule({ imports: [UsersDirectoryTableComponent] }).compileComponents();
    const fixture = TestBed.createComponent(UsersDirectoryTableComponent);
    fixture.componentRef.setInput('rows', [account]);
    const detail = jasmine.createSpy('detail');
    const state = jasmine.createSpy('state');
    fixture.componentInstance.detailRequested.subscribe(detail);
    fixture.componentInstance.stateRequested.subscribe(state);
    fixture.detectChanges();
    const buttons = fixture.nativeElement.querySelectorAll('tbody button');
    buttons[0].click(); buttons[1].click();
    expect(detail).toHaveBeenCalledOnceWith(account);
    expect(state).toHaveBeenCalledOnceWith(account);
    fixture.componentRef.setInput('changingId', account.id);
    fixture.detectChanges();
    expect(buttons[1].disabled).toBeTrue();
  });
});
