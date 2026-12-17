import { ComponentFixture, TestBed } from '@angular/core/testing';
import { MAT_DIALOG_DATA, MatDialog, MatDialogRef } from '@angular/material/dialog';
import { of, Subject, throwError } from 'rxjs';
import { AdminCompanyDetailResponse, AdminCompanyDirectoryResponse } from '../../../models/admin';
import { CompanyMembershipStatus, CompanyRole } from '../../../models/company_membership';
import { AdminService } from '../../../services/admin.service';
import { AdminCompaniesComponent } from './admin-companies.component';
import { AdminCompanyDetailComponent } from './company-detail/admin-company-detail.component';

const mockDirectory: AdminCompanyDirectoryResponse = {
  summary: { total: 2, active: 1, inactive: 1, cycle_eligible: 1 },
  total: 2,
  limit: 20,
  offset: 0,
  sectors: [{ id: 1, name: 'Energía' }],
  sizes: [{ id: 2, name: 'Mediana' }],
  companies: [
    {
      id: 10,
      name: 'Empresa Verde SA',
      sector_id: 1,
      sector_name: 'Energía',
      size_id: 2,
      size_name: 'Mediana',
      active: true,
      created_at: '2026-01-01T00:00:00Z',
      active_members_count: 4,
      total_evaluations_count: 2,
      completed_evaluations_count: 2,
      has_draft_evaluation: false,
      biannual_evaluation: true,
      next_evaluation: '2027-06-01T00:00:00Z',
      cycle_eligible: false
    }
  ]
};

describe('AdminCompaniesComponent', () => {
  let fixture: ComponentFixture<AdminCompaniesComponent>;
  let component: AdminCompaniesComponent;
  let adminService: jasmine.SpyObj<AdminService>;
  let dialog: jasmine.SpyObj<MatDialog>;

  beforeEach(async () => {
    adminService = jasmine.createSpyObj<AdminService>('AdminService', [
      'getCompanyDirectory',
      'getCompanyDetail',
      'changeCompanyState',
      'enableCompanyCycle'
    ]);
    adminService.getCompanyDirectory.and.returnValue(of(mockDirectory));

    dialog = jasmine.createSpyObj<MatDialog>('MatDialog', ['open']);
    dialog.open.and.returnValue({ afterClosed: () => of(false) } as any);

    await TestBed.configureTestingModule({
      imports: [AdminCompaniesComponent],
      providers: [{ provide: AdminService, useValue: adminService }]
    }).overrideComponent(AdminCompaniesComponent, {
      add: { providers: [{ provide: MatDialog, useValue: dialog }] }
    }).compileComponents();

    fixture = TestBed.createComponent(AdminCompaniesComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('loads paginated company directory and summary on init', () => {
    expect(adminService.getCompanyDirectory).toHaveBeenCalledWith({ limit: 20, offset: 0 });
    expect(component.rows().length).toBe(1);
    expect(component.totalCount()).toBe(2);
  });

  it('applies server-side search and filters and ignores stale responses', () => {
    const first$ = new Subject<AdminCompanyDirectoryResponse>();
    const second$ = new Subject<AdminCompanyDirectoryResponse>();
    adminService.getCompanyDirectory.and.returnValues(first$.asObservable(), second$.asObservable());

    component.setSearch('Verde');
    component.setStatus('inactive');

    expect(adminService.getCompanyDirectory).toHaveBeenCalledWith({
      limit: 20,
      offset: 0,
      search: 'Verde',
      active: false
    });

    second$.next({ ...mockDirectory, total: 0, companies: [] });
    second$.complete();
    first$.next(mockDirectory);
    first$.complete();

    expect(component.rows()).toEqual([]);
  });

  it('handles errors and reloads when detail dialog reports a change', () => {
    adminService.getCompanyDirectory.and.returnValue(throwError(() => new Error('Network')));
    component.loadCompanies();
    expect(component.error()).toBeTrue();

    adminService.getCompanyDirectory.and.returnValue(of(mockDirectory));
    dialog.open.and.returnValue({ afterClosed: () => of(true) } as any);
    component.openDetail(mockDirectory.companies[0]);
    expect(adminService.getCompanyDirectory).toHaveBeenCalledTimes(3);
  });

  it('renders approved summary cards, filter controls, status pill, and accessible eye detail button', () => {
    const el = fixture.nativeElement as HTMLElement;
    expect(el.querySelector('h1')?.textContent?.trim()).toBe('Gestión de empresas');
    expect(el.querySelectorAll('.plan-metric').length).toBe(4);
    expect(el.querySelector('#company-search')).toBeTruthy();
    expect(el.querySelector('#company-status')).toBeTruthy();
    expect(el.querySelector('#company-sector')).toBeTruthy();
    expect(el.querySelector('#company-size')).toBeTruthy();

    const statusPill = el.querySelector('.members-status--active');
    expect(statusPill?.textContent?.trim()).toContain('Activa');

    const detailBtn = el.querySelector('.companies-detail-btn') as HTMLButtonElement;
    expect(detailBtn).toBeTruthy();
    expect(detailBtn.classList.contains('plan-action-card__details-button')).toBeTrue();
    expect(detailBtn.querySelector('.bi-eye')).not.toBeNull();
    expect(detailBtn.getAttribute('aria-label')).toBe('Ver detalle de Empresa Verde SA');
    expect(el.querySelectorAll('thead th').length).toBe(6);
  });
});

describe('AdminCompanyDetailComponent independent pagination', () => {
  it('navigates members and evaluations pages independently without truncation', async () => {
    const adminService = jasmine.createSpyObj<AdminService>('AdminService', [
      'getCompanyDetail',
      'changeCompanyState',
      'enableCompanyCycle'
    ]);
    const page1: AdminCompanyDetailResponse = {
      id: 10,
      name: 'Empresa Verde SA',
      sector_id: 1,
      sector_name: 'Energía',
      size_id: 2,
      size_name: 'Mediana',
      active: true,
      created_at: '2026-01-01T00:00:00Z',
      biannual_evaluation: true,
      next_evaluation: '2027-06-01T00:00:00Z',
      cycle_eligible: false,
      has_draft_evaluation: false,
      active_members_count: 12,
      members_total: 12,
      members_limit: 10,
      members_offset: 0,
      total_evaluations_count: 15,
      completed_evaluations_count: 15,
      evaluations_limit: 10,
      evaluations_offset: 0,
      operations: {
        can_deactivate: true,
        can_reactivate: false,
        can_enable_new_cycle: true,
        cycle_block_reason: null
      },
      members: Array.from({ length: 10 }, (_, idx) => ({
        membership_id: idx + 1,
        user_id: idx + 100,
        name: `User${idx}`,
        lastname: 'Test',
        email: `u${idx}@test.local`,
        position: null,
        user_active: true,
        role: CompanyRole.COLLABORATOR,
        status: CompanyMembershipStatus.ACTIVE,
        joined_at: '2026-01-01T00:00:00Z'
      })),
      evaluations: Array.from({ length: 10 }, (_, idx) => ({
        id: idx + 1,
        date: '2026-01-01T00:00:00Z',
        status: 'COMPLETED' as const,
        global_score: 80,
        methodology_id: 1,
        methodology_name: 'Met',
        maturity_level_name: 'Alto'
      }))
    };
    adminService.getCompanyDetail.and.returnValue(of(page1));

    await TestBed.configureTestingModule({
      imports: [AdminCompanyDetailComponent],
      providers: [
        { provide: AdminService, useValue: adminService },
        { provide: MAT_DIALOG_DATA, useValue: { companyId: 10, companyName: 'Empresa Verde SA' } },
        { provide: MatDialogRef, useValue: jasmine.createSpyObj('MatDialogRef', ['close']) }
      ]
    }).compileComponents();

    const fixture = TestBed.createComponent(AdminCompanyDetailComponent);
    const detailComp = fixture.componentInstance;
    fixture.detectChanges();

    expect(detailComp.membersPageCount()).toBe(2);
    expect(detailComp.evaluationsPageCount()).toBe(2);

    detailComp.goToMembersPage(2);
    expect(adminService.getCompanyDetail).toHaveBeenCalledWith(10, {
      members_limit: 10,
      members_offset: 10,
      evaluations_limit: 10,
      evaluations_offset: 0
    });

    detailComp.goToEvaluationsPage(2);
    expect(adminService.getCompanyDetail).toHaveBeenCalledWith(10, {
      members_limit: 10,
      members_offset: 10,
      evaluations_limit: 10,
      evaluations_offset: 10
    });
  });
});
