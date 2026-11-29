import { Component, Input } from '@angular/core';

@Component({
  selector: 'app-benchmark-empty-state',
  standalone: true,
  templateUrl: './benchmark-empty-state.component.html',
  styleUrl: './benchmark-empty-state.component.scss'
})
export class BenchmarkEmptyStateComponent {
  @Input() methodologyVersion: string | null | undefined = null;
}
