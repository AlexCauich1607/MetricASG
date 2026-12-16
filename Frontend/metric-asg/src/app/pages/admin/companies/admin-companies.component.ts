import { CommonModule } from '@angular/common';
import { ChangeDetectionStrategy, Component, DestroyRef, computed, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { MatDialog, MatDialogModule } from '@angular/material/dialog';
import { finalize } from 'rxjs';
import { AdminCompanyDirectoryResponse, AdminCompanyListItem } from '../../../models/admin';
import { AdminService } from '../../../services/admin.service';
import { AdminCompanyDetailComponent } from './company-detail/admin-company-detail.component';

type CompanyStatusFilter = 'all' | 'active' | 'inactive';

@Component({
  selector: 'app-admin-companies',
  standalone: true,
  imports: [CommonModule, MatDialogModule],
  templateUrl: './admin-companies.component.html',
  styleUrl: './admin-companies.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class AdminCompaniesComponent {
  private readonly destroyRef = inject(DestroyRef);
  private readonly adminService = inject(AdminService);
  private readonly dialog = inject(MatDialog);

  readonly directory = signal<AdminCompanyDirectoryResponse | null>(null);
  readonly loading = signal(false);
  readonly error = signal(false);

  readonly search = signal('');
  readonly statusFilter = signal<CompanyStatusFilter>('all');
  readonly sectorFilter = signal('all');
  readonly sizeFilter = signal('all');
  readonly pageSize = 20;
  private readonly requestedPage = signal(1);
  private requestSeq = 0;
  private searchDebounceTimer: ReturnType<typeof setTimeout> | null = null;

  readonly rows = computed(() => this.directory()?.companies ?? []);
  readonly totalCount = computed(() => this.directory()?.total ?? this.rows().length);
  readonly pageCount = computed(() => Math.max(1, Math.ceil(this.totalCount() / this.pageSize)));
  readonly page = computed(() => Math.min(this.requestedPage(), this.pageCount()));
  readonly firstResult = computed(() => (this.totalCount() ? (this.page() - 1) * this.pageSize + 1 : 0));
  readonly lastResult = computed(() => Math.min((this.page() - 1) * this.pageSize + this.rows().length, this.totalCount()));
  readonly pageNumbers = computed(() => {
    const start = Math.max(1, Math.min(this.page() - 2, this.pageCount() - 4));
    return Array.from({ length: Math.min(5, this.pageCount()) }, (_, i) => start + i);
  });
  readonly hasActiveFilters = computed(() =>
    !!this.search().trim() ||
    this.statusFilter() !== 'all' ||
    this.sectorFilter() !== 'all' ||
    this.sizeFilter() !== 'all'
  );

  ngOnInit(): void {
    this.destroyRef.onDestroy(() => this.clearSearchDebounce());
    this.loadCompanies();
  }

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
      this.loadCompanies();
    }, 250);
  }

  setSearch(value: string): void {
    this.clearSearchDebounce();
    this.search.set(value);
    this.requestedPage.set(1);
    this.loadCompanies();
  }

  setStatus(value: string): void {
    if (value === 'all' || value === 'active' || value === 'inactive') {
      this.statusFilter.set(value);
      this.requestedPage.set(1);
      this.loadCompanies();
    }
  }

  setSector(value: string): void {
    if (value === 'all' || /^\d+$/.test(value)) {
      this.sectorFilter.set(value);
      this.requestedPage.set(1);
      this.loadCompanies();
    }
  }

  setSize(value: string): void {
    if (value === 'all' || /^\d+$/.test(value)) {
      this.sizeFilter.set(value);
      this.requestedPage.set(1);
      this.loadCompanies();
    }
  }

  goToPage(value: number): void {
    const nextPage = Math.max(1, Math.min(value, this.pageCount()));
    if (nextPage === this.requestedPage() && this.directory() !== null) {
      return;
    }
    this.requestedPage.set(nextPage);
    this.loadCompanies();
  }

  clearFilters(): void {
    this.clearSearchDebounce();
    this.search.set('');
    this.statusFilter.set('all');
    this.sectorFilter.set('all');
    this.sizeFilter.set('all');
    this.requestedPage.set(1);
    this.loadCompanies();
  }

  loadCompanies(): void {
    const seq = ++this.requestSeq;
    this.loading.set(true);
    this.error.set(false);

    const status = this.statusFilter();
    const sector = this.sectorFilter();
    const size = this.sizeFilter();
    const search = this.search().trim();
    const offset = (this.requestedPage() - 1) * this.pageSize;

    this.adminService.getCompanyDirectory({
      limit: this.pageSize,
      offset,
      ...(search ? { search } : {}),
      ...(status !== 'all' ? { active: status === 'active' } : {}),
      ...(sector !== 'all' ? { sector_id: Number(sector) } : {}),
      ...(size !== 'all' ? { size_id: Number(size) } : {})
    }).pipe(
      takeUntilDestroyed(this.destroyRef),
      finalize(() => {
        if (seq === this.requestSeq) {
          this.loading.set(false);
        }
      })
    ).subscribe({
      next: data => {
        if (seq !== this.requestSeq) return;
        this.directory.set(data);
        const totalPages = Math.max(1, Math.ceil((data.total ?? data.companies.length) / this.pageSize));
        if (this.requestedPage() > totalPages) {
          this.requestedPage.set(totalPages);
          this.loadCompanies();
        }
      },
      error: () => {
        if (seq !== this.requestSeq) return;
        this.directory.set(null);
        this.error.set(true);
      }
    });
  }

  openDetail(company: AdminCompanyListItem): void {
    this.dialog.open(AdminCompanyDetailComponent, {
      data: { companyId: company.id, companyName: company.name },
      panelClass: 'asg-institutional-dialog',
      backdropClass: 'asg-institutional-backdrop',
      width: '820px',
      maxWidth: 'calc(100vw - 24px)',
      maxHeight: 'calc(100dvh - 24px)',
      ariaLabelledBy: 'admin-company-detail-title',
      autoFocus: 'dialog'
    }).afterClosed().pipe(takeUntilDestroyed(this.destroyRef)).subscribe(changed => {
      if (changed) {
        this.loadCompanies();
      }
    });
  }
}
