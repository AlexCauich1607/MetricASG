import { ChangeDetectionStrategy, Component, Input } from '@angular/core';

@Component({
  selector: 'app-admin-dashboard-summary',
  standalone: true,
  templateUrl: './dashboard-summary.component.html',
  styleUrl: './dashboard-summary.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
  host: { style: 'display: contents' }
})
export class AdminDashboardSummaryComponent {
  @Input() loading = false;
  @Input({ required: true }) usersTotal!: number;
  @Input({ required: true }) companiesCompleted!: number;
  @Input({ required: true }) companiesPending!: number;
  @Input({ required: true }) asgAverage!: number;
}
