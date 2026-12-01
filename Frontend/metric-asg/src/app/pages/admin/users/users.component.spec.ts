import { ComponentFixture, TestBed } from '@angular/core/testing';
import { of, throwError, Subject } from 'rxjs';
import { MatDialog } from '@angular/material/dialog';
import { UsersComponent } from './users.component';
import { AdminService } from '../../../services/admin.service';
import { AdminDirectoryUser } from '../../../models/admin';

const account: AdminDirectoryUser = {
  id: 1, name: 'Ana', lastname: 'García', email: 'ana@test.local', position: null,
  role: 'user', active: true, joined: null, last_login: null, company_count: 0, memberships: []
};

describe('UsersComponent', () => {
  let fixture: ComponentFixture<UsersComponent>;
  let component: UsersComponent;
  let service: jasmine.SpyObj<AdminService>;
  let dialog: jasmine.SpyObj<MatDialog>;

  beforeEach(async () => {
    dialog = jasmine.createSpyObj<MatDialog>('MatDialog', ['open']);
    dialog.open.and.returnValue({ afterClosed: () => of(false) } as any);
    service = jasmine.createSpyObj('AdminService', ['getUserDirectory', 'changeUserState']);
    service.getUserDirectory.and.returnValue(of({
      summary: { total: 2, administrators: 1, active: 2, without_company: 1 },
      users: [account, { ...account, id: 2, name: 'Admin', email: 'admin@test.local', role: 'admin' }]
    }));
    await TestBed.configureTestingModule({
      imports: [UsersComponent], providers: [{ provide: AdminService, useValue: service }]
    }).overrideComponent(UsersComponent, {
      add: { providers: [{ provide: MatDialog, useValue: dialog }] }
    }).compileComponents();
    fixture = TestBed.createComponent(UsersComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('loads one directory and renders one table', () => {
    expect(service.getUserDirectory).toHaveBeenCalledTimes(1);
    expect(fixture.nativeElement.querySelectorAll('table').length).toBe(1);
    expect(component.rows().length).toBe(2);
    expect(fixture.nativeElement.querySelector('app-user-avatar').textContent.trim()).toBe('AG');
    expect(fixture.nativeElement.querySelectorAll('.plan-metric').length).toBe(4);
  });

  it('filters by role and name or email without additional requests', () => {
    component.roleFilter.set('user');
    expect(component.rows()).toEqual([account]);
    component.search.set('ANA@');
    expect(component.rows()).toEqual([account]);
    component.search.set('missing');
    expect(component.rows()).toEqual([]);
    expect(service.getUserDirectory).toHaveBeenCalledTimes(1);
  });

  it('reports a failed request and can retry', () => {
    service.getUserDirectory.and.returnValue(throwError(() => new Error('failed')));
    component.loadUsers();
    expect(component.error()).toBeTrue();
    expect(component.directory()).toBeNull();
    service.getUserDirectory.and.returnValue(of({ summary: { total: 0, administrators: 0, active: 0, without_company: 0 }, users: [] }));
    component.loadUsers();
    expect(component.error()).toBeFalse();
    expect(component.rows()).toEqual([]);
  });
  it('combines search, role, state and current company filters', () => {
    const linked: AdminDirectoryUser = { ...account, company_count: 1, memberships: [{ membership_id: 9, company_id: 3, company_name: 'Empresa A', company_active: true, role: 'COLLABORATOR' as AdminDirectoryUser['memberships'][number]['role'], status: 'ACTIVE' as AdminDirectoryUser['memberships'][number]['status'], joined_at: '2026-11-01T00:00:00Z' }] };
    const inactive: AdminDirectoryUser = { ...linked, id: 2, active: false };
    const historical: AdminDirectoryUser = { ...account, id: 3, memberships: linked.memberships.map(m => ({ ...m, company_active: false })) };
    component.directory.set({ summary: { total: 4, administrators: 1, active: 3, without_company: 1 }, users: [linked, inactive, historical, { ...account, id: 4, role: 'admin' }] });
    component.setRole('user'); component.setSearch('garcia ana'); component.setStatus('active'); component.setCompany('3');
    expect(component.rows()).toEqual([linked]);
    component.setCompany('none');
    expect(component.rows()).toEqual([historical]);
    component.clearFilters();
    expect(component.rows().length).toBe(4);
    expect(component.hasActiveFilters()).toBeFalse();
    expect(service.getUserDirectory).toHaveBeenCalledTimes(1);
  });

  it('paginates filtered accounts and resets when filters change', () => {
    const users = Array.from({ length: 23 }, (_, i) => ({ ...account, id: i + 1, email: `user${i}@test.local` }));
    component.directory.set({ summary: { total: 23, administrators: 0, active: 23, without_company: 23 }, users });
    expect(component.visibleRows().length).toBe(10);
    component.goToPage(3);
    expect(component.visibleRows().length).toBe(3);
    expect(component.firstResult()).toBe(21);
    expect(component.lastResult()).toBe(23);
    component.setSearch('user0@');
    expect(component.page()).toBe(1);
    expect(component.visibleRows()).toEqual([users[0]]);
    component.setSearch('missing');
    expect(component.firstResult()).toBe(0);
    expect(component.lastResult()).toBe(0);
    expect(component.visibleRows()).toEqual([]);
  });
  it('does not change state if confirmation is cancelled', () => {
    dialog.open.and.returnValue({ afterClosed: () => of(false) } as any);
    component.changeStateUser(account);
    expect(dialog.open).toHaveBeenCalledTimes(1);
    expect(service.changeUserState).not.toHaveBeenCalled();
  });

  it('sends the explicit desired state and reloads after confirmation', () => {
    dialog.open.and.returnValue({ afterClosed: () => of(true) } as any);
    service.changeUserState.and.returnValue(of({ message: 'User update success' }));
    component.changeStateUser(account);
    expect(dialog.open).toHaveBeenCalledTimes(1);
    expect(service.changeUserState).toHaveBeenCalledOnceWith(account.id, false);
    expect(service.getUserDirectory).toHaveBeenCalledTimes(2);
    expect(component.changingId()).toBeNull();
  });

  it('shows the specific company restriction', () => {
    dialog.open.and.returnValue({ afterClosed: () => of(true) } as any);
    service.changeUserState.and.returnValue(throwError(() => ({ status: 409, error: { detail: 'Cannot deactivate the last active company administrator: Empresa A' } })));
    component.changeStateUser(account);
    expect(dialog.open).toHaveBeenCalledTimes(1);
    expect(component.actionError()).toContain('Empresa A');
    expect(component.changingId()).toBeNull();
  });

  it('forwards row actions from the directory table', () => {
    const row = fixture.nativeElement.querySelector('tbody tr');
    const buttons = row.querySelectorAll('button');
    buttons[0].click();
    expect(dialog.open).toHaveBeenCalledTimes(1);
    expect((dialog.open.calls.mostRecent().args[1]?.data as { user: AdminDirectoryUser } | undefined)?.user).toEqual(account);
    dialog.open.calls.reset();
    buttons[1].click();
    expect(dialog.open).toHaveBeenCalledTimes(1);
    expect((dialog.open.calls.mostRecent().args[1]?.data as { active: boolean } | undefined)?.active).toBeTrue();
    expect(service.changeUserState).not.toHaveBeenCalled();
  });

  it('renders the skeleton only during a pending request', () => {
    const pending = new Subject<any>();
    service.getUserDirectory.and.returnValue(pending);
    component.loadUsers(); fixture.detectChanges();
    expect(fixture.nativeElement.querySelector('app-users-skeleton')).not.toBeNull();
    expect(fixture.nativeElement.querySelector('table')).toBeNull();
    pending.next({ summary: { total:0, administrators:0, active:0, without_company:0 }, users:[] }); pending.complete(); fixture.detectChanges();
    expect(fixture.nativeElement.querySelector('app-users-skeleton')).toBeNull();
  });
});
