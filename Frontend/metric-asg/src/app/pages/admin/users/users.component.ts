import { UsersDirectoryTableComponent } from './users-directory-table/users-directory-table.component';
import { Component, ChangeDetectionStrategy, DestroyRef, inject, signal, computed } from '@angular/core';
import { CommonModule } from '@angular/common';
import { MatDialog, MatDialogModule } from '@angular/material/dialog';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { finalize } from 'rxjs';
import { UserStateConfirmationComponent } from './user-state-confirmation/user-state-confirmation.component';
import { AdminService } from '../../../services/admin.service';
import { AdminDirectoryUser, AdminUserDirectoryResponse } from '../../../models/admin';
import { UserDetailComponent } from './user-detail/user-detail.component';
import { UsersSkeletonComponent } from './users-skeleton/users-skeleton.component';
import { UserFormComponent } from '../../modals/user-form/user-form.component';
import { CompanyRole } from '../../../models/company_membership';

type AccountFilter = 'all' | 'admin' | 'user';

@Component({
  selector: 'app-users',
  standalone: true,
  imports: [CommonModule, MatDialogModule, UsersDirectoryTableComponent, UsersSkeletonComponent],
  templateUrl: './users.component.html',
  styleUrl: './users.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class UsersComponent {
  private readonly destroyRef = inject(DestroyRef);
  readonly directory = signal<AdminUserDirectoryResponse | null>(null);
  readonly loading = signal(false);
  readonly error = signal(false);
  readonly actionError = signal('');
  readonly actionSuccess = signal('');
  private confirmationOpen = false;
  readonly changingId = signal<number | null>(null);
  readonly roleFilter = signal<AccountFilter>('all');
  readonly search = signal('');
  readonly statusFilter = signal<'all' | 'active' | 'inactive'>('all');
  readonly companyFilter = signal('all');
  readonly pageSize = 10;
  private readonly requestedPage = signal(1);
  private requestSeq = 0;
  private searchDebounceTimer: ReturnType<typeof setTimeout> | null = null;

  readonly companyOptions = computed(() => {
    const serverCompanies = this.directory()?.companies;
    if (serverCompanies) {
      return [...serverCompanies].sort((a, b) => a.name.localeCompare(b.name, 'es') || a.id - b.id);
    }
    const companies = new Map<number, string>();
    for (const user of this.directory()?.users ?? []) {
      for (const membership of user.memberships) {
        if (membership.status === 'ACTIVE' && membership.company_active) {
          companies.set(membership.company_id, membership.company_name);
        }
      }
    }
    return Array.from(companies, ([id, name]) => ({ id, name }))
      .sort((a, b) => a.name.localeCompare(b.name, 'es') || a.id - b.id);
  });

  readonly hasActiveFilters = computed(() => this.roleFilter() !== 'all' ||
    !!this.search().trim() || this.statusFilter() !== 'all' || this.companyFilter() !== 'all');

  readonly rows = computed(() => this.directory()?.users ?? []);
  readonly totalCount = computed(() => this.directory()?.total ?? this.rows().length);
  readonly pageCount = computed(() => Math.max(1, Math.ceil(this.totalCount() / this.pageSize)));
  readonly page = computed(() => Math.min(this.requestedPage(), this.pageCount()));
  readonly visibleRows = computed(() => this.rows());
  readonly firstResult = computed(() => this.totalCount() ? (this.page() - 1) * this.pageSize + 1 : 0);
  readonly lastResult = computed(() => Math.min((this.page() - 1) * this.pageSize + this.visibleRows().length, this.totalCount()));
  readonly pageNumbers = computed(() => {
    const start = Math.max(1, Math.min(this.page() - 2, this.pageCount() - 4));
    return Array.from({ length: Math.min(5, this.pageCount()) }, (_, i) => start + i);
  });

  private clearSearchDebounce(): void {
    if (this.searchDebounceTimer !== null) {
      clearTimeout(this.searchDebounceTimer);
      this.searchDebounceTimer = null;
    }
  }

  onSearchInput(value: string): void {
    this.search.set(value);
    this.requestedPage.set(1);
    this.clearSearchDebounce();
    this.searchDebounceTimer = setTimeout(() => {
      this.searchDebounceTimer = null;
      this.loadUsers();
    }, 250);
  }

  setRole(value: AccountFilter): void {
    this.roleFilter.set(value);
    this.requestedPage.set(1);
    this.loadUsers();
  }

  setSearch(value: string): void {
    this.clearSearchDebounce();
    this.search.set(value);
    this.requestedPage.set(1);
    this.loadUsers();
  }

  setStatus(value: string): void {
    if (value === 'all' || value === 'active' || value === 'inactive') {
      this.statusFilter.set(value);
      this.requestedPage.set(1);
      this.loadUsers();
    }
  }

  setCompany(value: string): void {
    if (value === 'all' || value === 'none' || this.companyOptions().some(c => String(c.id) === value)) {
      this.companyFilter.set(value);
      this.requestedPage.set(1);
      this.loadUsers();
    }
  }

  goToPage(value: number): void {
    const nextPage = Math.max(1, Math.min(value, this.pageCount()));
    if (nextPage === this.requestedPage() && this.directory() !== null) {
      return;
    }
    this.requestedPage.set(nextPage);
    this.loadUsers();
  }

  clearFilters(): void {
    this.clearSearchDebounce();
    this.roleFilter.set('all');
    this.search.set('');
    this.statusFilter.set('all');
    this.companyFilter.set('all');
    this.requestedPage.set(1);
    this.loadUsers();
  }
  readonly filters: { value: AccountFilter; label: string }[] = [
    { value: 'all', label: 'Todos' },
    { value: 'admin', label: 'Administradores' },
    { value: 'user', label: 'Usuarios' }
  ];
  readonly roleLabels: Record<CompanyRole, string> = {
    COMPANY_ADMIN: 'Administrador empresarial',
    ASG_MANAGER: 'Responsable ASG',
    COLLABORATOR: 'Colaborador',
    AUDITOR: 'Auditor'
  };

  constructor(private readonly adminService: AdminService, private readonly dialog: MatDialog) {}

  ngOnInit(): void {
    this.destroyRef.onDestroy(() => this.clearSearchDebounce());
    this.loadUsers();
  }

  loadUsers(): void {
    const seq = ++this.requestSeq;
    this.loading.set(true);
    this.error.set(false);

    const role = this.roleFilter();
    const status = this.statusFilter();
    const company = this.companyFilter();
    const search = this.search().trim();
    const offset = (this.requestedPage() - 1) * this.pageSize;

    const query = {
      limit: this.pageSize,
      offset,
      ...(search ? { search } : {}),
      ...(role !== 'all' ? { role } : {}),
      ...(status !== 'all' ? { active: status === 'active' } : {}),
      ...(company === 'none'
        ? { without_company: true }
        : company !== 'all' && /^\d+$/.test(company)
          ? { company_id: Number(company) }
          : {}),
    };

    this.adminService.getUserDirectory(query).pipe(
      takeUntilDestroyed(this.destroyRef),
      finalize(() => {
        if (seq === this.requestSeq) {
          this.loading.set(false);
        }
      })
    ).subscribe({
      next: data => {
        if (seq !== this.requestSeq) {
          return;
        }
        this.directory.set(data);
        const totalPages = Math.max(1, Math.ceil((data.total ?? data.users.length) / this.pageSize));
        if (this.requestedPage() > totalPages) {
          this.requestedPage.set(totalPages);
          this.loadUsers();
        }
      },
      error: () => {
        if (seq !== this.requestSeq) {
          return;
        }
        this.directory.set(null);
        this.error.set(true);
      }
    });
  }

  countFor(role: AccountFilter): number {
    const summary = this.directory()?.summary;
    if (!summary) return 0;
    return role === 'all' ? summary.total : role === 'admin' ? summary.administrators : summary.total - summary.administrators;
  }

  fullName(user: AdminDirectoryUser): string {
    return [user.name, user.lastname].filter(Boolean).join(' ').trim() || user.email;
  }

  roleLabel(role: CompanyRole): string { return this.roleLabels[role] || role; }

  openCreateModal(): void {
    this.dialog.open(UserFormComponent, { panelClass: 'asg-institutional-dialog', backdropClass: 'asg-institutional-backdrop', width: '760px', maxWidth: 'calc(100vw - 24px)', maxHeight: 'calc(100dvh - 24px)', ariaLabelledBy: 'admin-create-title', autoFocus: '#admin-name' })
      .afterClosed().pipe(takeUntilDestroyed(this.destroyRef)).subscribe(result => {
        if (result) { this.actionError.set(''); this.actionSuccess.set('Administrador creado correctamente.'); this.loadUsers(); }
      });
  }

  openDetail(user: AdminDirectoryUser): void {
    this.dialog.open(UserDetailComponent, {
      data: { user, name: this.fullName(user), roleLabels: this.roleLabels },
      panelClass: 'asg-institutional-dialog', backdropClass: 'asg-institutional-backdrop', width: '760px', maxWidth: 'calc(100vw - 24px)', maxHeight: 'calc(100dvh - 24px)',
      ariaLabelledBy: 'admin-detail-title', autoFocus: 'dialog'
    });
  }

  changeStateUser(user: AdminDirectoryUser): void {
    if (this.loading() || this.changingId() !== null || this.confirmationOpen) return;
    this.confirmationOpen = true;
    this.dialog.open(UserStateConfirmationComponent, {
      data: { name: this.fullName(user), active: user.active }, panelClass: 'asg-institutional-dialog', backdropClass: 'asg-institutional-backdrop', width: '480px',
      maxWidth: 'calc(100vw - 24px)', role: 'alertdialog',
      ariaLabelledBy: 'user-state-title', ariaDescribedBy: 'user-state-description', autoFocus: 'first-tabbable'
    }).afterClosed().pipe(takeUntilDestroyed(this.destroyRef)).subscribe(confirmed => {
      this.confirmationOpen = false;
      if (confirmed !== true) return;
      this.applyState(user);
    });
  }

  private applyState(user: AdminDirectoryUser): void {
    if (this.loading() || this.changingId() !== null) return;
    this.actionError.set('');
    this.actionSuccess.set('');
    this.changingId.set(user.id);
    this.adminService.changeUserState(user.id, !user.active).pipe(
      takeUntilDestroyed(this.destroyRef),
      finalize(() => this.changingId.set(null))
    ).subscribe({
      next: () => {
        this.actionSuccess.set(user.active ? 'Cuenta desactivada correctamente.' : 'Cuenta activada correctamente.');
        this.loadUsers();
      },
      error: error => {
        const detail = error?.error?.detail;
        const companyPrefix = 'Cannot deactivate the last active company administrator: ';
        if (typeof detail === 'string' && detail.startsWith(companyPrefix)) {
          this.actionError.set('No puedes desactivar al último administrador activo de la empresa: ' + detail.slice(companyPrefix.length));
        } else {
          const messages: Record<string, string> = {
            'Cannot deactivate your own account': 'No puedes desactivar tu propia cuenta.',
            'Cannot deactivate the last active global administrator': 'No puedes desactivar al último administrador global activo.',
            'Administrator is no longer active or authorized': 'Tu cuenta ya no tiene permisos administrativos activos.',
            'User not found': 'La cuenta ya no existe.'
          };
          this.actionError.set(typeof detail === 'string' && Object.prototype.hasOwnProperty.call(messages, detail) ? messages[detail] : 'No fue posible cambiar el estado de la cuenta.');
        }
        if (error?.status === 409 || error?.status === 404) this.loadUsers();
      }
    });
  }
}
