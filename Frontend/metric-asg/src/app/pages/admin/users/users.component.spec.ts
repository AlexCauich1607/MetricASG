import { ComponentFixture, TestBed } from '@angular/core/testing';
import { of, throwError, Subject } from 'rxjs';
import { MatDialog } from '@angular/material/dialog';
import { UsersComponent } from './users.component';
import { AdminService } from '../../../services/admin.service';
import { AdminDirectoryUser, AdminUserDirectoryResponse } from '../../../models/admin';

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

  it('queries server when filters or search change', () => {
    component.setRole('user');
    expect(service.getUserDirectory).toHaveBeenCalledWith({ limit: 10, offset: 0, role: 'user' });
    component.setSearch('ANA@');
    expect(service.getUserDirectory).toHaveBeenCalledWith({ limit: 10, offset: 0, search: 'ANA@', role: 'user' });
    component.setStatus('inactive');
    expect(service.getUserDirectory).toHaveBeenCalledWith({
      limit: 10, offset: 0, search: 'ANA@', role: 'user', active: false
    });
  });

  it('reports a failed request and can retry', () => {
    service.getUserDirectory.and.returnValue(throwError(() => new Error('failed')));
    component.loadUsers();
    expect(component.error()).toBeTrue();
    expect(component.directory()).toBeNull();
    service.getUserDirectory.and.returnValue(of({ summary: { total: 0, administrators: 0, active: 0, without_company: 0 }, total: 0, users: [] }));
    component.loadUsers();
    expect(component.error()).toBeFalse();
    expect(component.rows()).toEqual([]);
  });

  it('combines search, role, state and company filters in server query and preserves global summary', () => {
    service.getUserDirectory.and.returnValue(of({
      summary: { total: 40, administrators: 2, active: 35, without_company: 5 },
      total: 1,
      companies: [{ id: 3, name: 'Empresa A' }],
      users: [{ ...account, company_count: 1 }]
    }));
    component.loadUsers();
    component.setRole('user');
    component.setSearch('garcia ana');
    component.setStatus('active');
    component.setCompany('3');
    expect(service.getUserDirectory).toHaveBeenCalledWith({
      limit: 10, offset: 0, search: 'garcia ana', role: 'user', active: true, company_id: 3
    });
    expect(component.countFor('all')).toBe(40);
    expect(component.totalCount()).toBe(1);
    component.setCompany('none');
    expect(service.getUserDirectory).toHaveBeenCalledWith({
      limit: 10, offset: 0, search: 'garcia ana', role: 'user', active: true, without_company: true
    });
    component.clearFilters();
    expect(component.hasActiveFilters()).toBeFalse();
    expect(service.getUserDirectory).toHaveBeenCalledWith({ limit: 10, offset: 0 });
  });

  it('paginates server results and ignores stale responses', () => {
    const page1Users = Array.from({ length: 10 }, (_, i) => ({
      ...account,
      id: i + 1,
      email: `user${i}@test.local`
    }));
    const page2Users = Array.from({ length: 10 }, (_, i) => ({
      ...account,
      id: i + 11,
      email: `user${i + 10}@test.local`
    }));

    service.getUserDirectory.and.returnValue(of({
      summary: { total: 23, administrators: 0, active: 23, without_company: 23 },
      total: 23,
      limit: 10,
      offset: 0,
      users: page1Users
    }));
    component.loadUsers();
    expect(component.pageCount()).toBe(3);

    const firstPending = new Subject<AdminUserDirectoryResponse>();
    const secondPending = new Subject<AdminUserDirectoryResponse>();
    service.getUserDirectory.calls.reset();
    service.getUserDirectory.and.returnValues(
      firstPending.asObservable(),
      secondPending.asObservable()
    );

    component.loadUsers();
    component.goToPage(2);

    expect(service.getUserDirectory).toHaveBeenCalledTimes(2);
    expect(service.getUserDirectory.calls.mostRecent().args[0]).toEqual({
      limit: 10,
      offset: 10
    });

    secondPending.next({
      summary: { total: 23, administrators: 0, active: 23, without_company: 23 },
      total: 23,
      limit: 10,
      offset: 10,
      users: page2Users
    });
    secondPending.complete();

    firstPending.next({
      summary: { total: 23, administrators: 0, active: 23, without_company: 23 },
      total: 23,
      limit: 10,
      offset: 0,
      users: [page1Users[0]]
    });
    firstPending.complete();

    expect(component.page()).toBe(2);
    expect(component.visibleRows().length).toBe(10);
    expect(component.visibleRows()[0].id).toBe(11);
    expect(component.firstResult()).toBe(11);
    expect(component.lastResult()).toBe(20);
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
