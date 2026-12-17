import { ComponentFixture, TestBed } from '@angular/core/testing';
import { provideHttpClient, withXhr } from '@angular/common/http';

import { Subject } from 'rxjs';
import { AdminService } from '../../../services/admin.service';
import { Sumary } from '../../../models/admin';

import { DashboardComponent } from './dashboard.component';

describe('DashboardComponent', () => {
  let component: DashboardComponent;
  let fixture: ComponentFixture<DashboardComponent>;

  let summary$: Subject<Sumary>;

  beforeEach(async () => {
    summary$ = new Subject<Sumary>();
    await TestBed.configureTestingModule({
      imports: [
        DashboardComponent
      ],
      providers: [
        provideHttpClient(withXhr()),
        { provide: AdminService, useValue: { getSummary: () => summary$.asObservable() } }
      ]
    })
      .compileComponents();

    fixture = TestBed.createComponent(DashboardComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('should expose the administrative warning as a labelled region', () => {
    const host: HTMLElement = fixture.nativeElement;
    const warning = host.querySelector<HTMLElement>(
      'section.admin-dashboard-warning'
    );

    expect(warning).not.toBeNull();
    expect(warning?.getAttribute('aria-labelledby'))
      .toBe('admin-dashboard-warning-title');

    const title = warning?.querySelector(
      '#admin-dashboard-warning-title'
    );

    expect(title?.textContent?.trim())
      .toBe('Panel de administración');
  });

  it('should explain the impact of administrative changes', () => {
    const host: HTMLElement = fixture.nativeElement;
    const description = host.querySelector(
      '.admin-dashboard-warning__description'
    );

    const text = description?.textContent
      ?.replace(/\s+/g, ' ')
      .trim();

    expect(text).toContain(
      'pueden afectar los datos y el funcionamiento de MetricASG'
    );

    const icon = host.querySelector(
      '.admin-dashboard-warning__icon'
    );

    expect(icon?.getAttribute('aria-hidden')).toBe('true');
  });

  function renderSummary(users: number, completed: number, pending: number, average: number): string[] {
    summary$.next({
      users: { total: users },
      companies: { total: completed + pending, completed_evaluation: completed, pending_evaluation: pending },
      asg: { global_average: average },
      users_by_month: [],
      ambits: []
    });
    // Keep these tests focused on KPI rendering, not Chart.js canvas.
    component.loadingChart = false;
    fixture.detectChanges();
    const host: HTMLElement = fixture.nativeElement;
    return ['admin-users-total', 'admin-companies-completed', 'admin-companies-pending', 'admin-asg-average']
      .map(id => host.querySelector(`[data-testid="${id}"]`)?.textContent?.trim() ?? 'missing');
  }

  it('should preserve all four summary values and round the ASG average', () => {
    expect(renderSummary(12, 4, 7, 8.76)).toEqual(['12', '4', '7', '8.8']);
    expect(component.summary?.asg.global_average).toBe(8.76);
  });

  it('should render genuine zero values from the summary', () => {
    expect(renderSummary(0, 0, 0, 0)).toEqual(['0', '0', '0', '0']);
  });

  it('should group the four indicators into three labelled sections', () => {
    renderSummary(0, 0, 0, 0);
    const host: HTMLElement = fixture.nativeElement;
    const cards = host.querySelectorAll('.admin-summary__grid > section');
    expect(cards.length).toBe(3);
    expect(Array.from(cards).map(card => card.getAttribute('aria-labelledby')))
      .toEqual(['admin-asg-title', 'admin-users-title', 'admin-companies-title']);
    expect(cards[2].querySelectorAll('dd').length).toBe(2);
    expect(cards[0].querySelector('.admin-summary-card__ring')
      ?.getAttribute('aria-hidden')).toBe('true');
    expect(cards[0].querySelector('.admin-summary-card__scale')
      ?.textContent?.trim()).toBe('/ 10');
  });

  it('should render the ASG gauge using the displayed score', () => {
    const host: HTMLElement = fixture.nativeElement;
    for (const [score, expected] of [[0, '0 100'], [9.5, '95 100'], [10, '100 100']] as const) {
      renderSummary(9, 2, 7, score);
      const fill = host.querySelector('.admin-summary-card__gauge-fill');
      expect(fill?.getAttribute('stroke-dasharray')).toBe(expected);
      expect(fill?.getAttribute('opacity')).toBe(score === 0 ? '0' : '1');
    }
  });

  it('should display months without changing ISO source labels or order', () => {
    component.usersData.data = ['2026-01', '2026-02', '2026-11', '2026-13', 'N/D'];
    expect(component.userMonthLabels).toEqual(['1/2026', '2/2026', '11/2026', '2026-13', 'N/D']);
    expect(component.usersData.data).toEqual(['2026-01', '2026-02', '2026-11', '2026-13', 'N/D']);
  });

  it('should render labelled administrative charts with the history card pattern', () => {
    summary$.next({
      users: { total: 9 },
      companies: { total: 9, completed_evaluation: 2, pending_evaluation: 7 },
      asg: { global_average: 9.5 },
      users_by_month: [{ month: '2026-11', count: 9 }],
      ambits: [
        { id: 1, name: 'Ambiental', letter: 'A', color: '#319c48', maturity_levels: [
          { id: 1, name: 'Avanzado', color: '#0b4559', user_count: 2 }
        ] }
      ]
    });
    fixture.detectChanges();
    const host: HTMLElement = fixture.nativeElement;
    const cards = host.querySelectorAll('.admin-analysis__grid > article.asg-card');
    expect(cards.length).toBe(2);
    expect(cards[0].getAttribute('aria-labelledby')).toBe('admin-chart-users-title');
    expect(cards[1].getAttribute('aria-labelledby')).toBe('admin-chart-ambit-1');
    expect(cards[1].querySelector('h4')?.textContent?.trim()).toBe('Ambiental');
    expect(cards[1].querySelector('.bi-tree')).not.toBeNull();
    expect(host.querySelectorAll('.admin-analysis app-bar-chart').length).toBe(2);
    expect(cards[0].querySelector('canvas')?.getAttribute('aria-label')).toContain('11/2026: 9');
    expect(cards[0].querySelector('table')?.textContent).toContain('11/2026');
  });

  it('should show skeletons instead of zero metrics until the summary arrives', () => {
    const host = fixture.nativeElement as HTMLElement;
    expect(host.querySelector('.admin-initial-loading')).not.toBeNull();
    expect(host.querySelectorAll('.admin-initial-loading .dashboard-skeleton-card.admin-summary-placeholder').length).toBe(3);
    expect(host.querySelector('.admin-initial-loading .admin-summary-card')).toBeNull();
    expect(host.querySelector('.admin-initial-loading .dashboard-skeleton-card--featured')).not.toBeNull();
    expect(host.querySelector('.admin-initial-loading .admin-summary-placeholder__metric--completed .dashboard-skeleton--score')).not.toBeNull();
    expect(host.querySelectorAll('.admin-chart--loading.dashboard-skeleton-panel').length).toBe(4);
    expect(host.querySelector('.admin-chart--loading .admin-chart__header')).toBeNull();
    expect(host.querySelector('.admin-analysis app-bar-chart')).toBeNull();
    expect(host.querySelector('[data-testid=admin-users-total]')).toBeNull();
    renderSummary(0, 0, 0, 0);
    expect(host.querySelector('.admin-initial-loading')).toBeNull();
  });

  it('should show an error instead of indefinite loading when summary fails', () => {
    summary$.error(new Error('Synthetic unavailable'));
    fixture.detectChanges();
    const host = fixture.nativeElement as HTMLElement;
    expect(host.querySelector('.admin-initial-loading')).toBeNull();
    expect(host.querySelector('[role=alert]')?.textContent).toContain('No fue posible cargar');
  });

  it('should create', () => {
    expect(component).toBeTruthy();
  });
});
