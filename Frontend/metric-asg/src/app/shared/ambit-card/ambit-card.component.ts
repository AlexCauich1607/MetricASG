import {
  Component,
  Input,
  ChangeDetectionStrategy
} from '@angular/core';


@Component({
  selector: 'app-ambit-card',
  standalone: true,
  templateUrl: './ambit-card.component.html',
  changeDetection: ChangeDetectionStrategy.Eager,
  styleUrl: './ambit-card.component.scss',
  host: {
    '[class.ambit-card--dashboard]': 'variant === "dashboard" || variant === "history"'
  }
})
export class AmbitCardComponent {
  @Input() title: string = '';
  @Input() subtitle: string = '';
  @Input() score: number | null = 0;
  @Input() delta: number | null = null;
  @Input() showDelta: boolean = false;
  @Input() color: string = '';
  @Input() letter: string = '';
  @Input() maturity_color: string = '';

  @Input() variant: 'default' | 'dashboard' | 'history' = 'default';
  @Input() featured = false;

  get dashboardIcon(): string {

    switch (this.letter.trim().toUpperCase()) {
      case 'A':
        return 'bi bi-tree';

      case 'S':
        return 'bi bi-people';

      case 'G':
        return 'bi bi-bank';

      default:
        return 'bi bi-bar-chart';
    }
  }

  get hasValidScore(): boolean {
    return (
      typeof this.score === 'number' &&
      Number.isFinite(this.score)
    );
  }

  get formattedScore(): string {
    return this.hasValidScore
      ? this.score!.toFixed(1)
      : 'N/D';
  }

  get progressPercentage(): number {
    if (!this.hasValidScore) {
      return 0;
    }

    return Math.min(
      100,
      Math.max(0, this.score! * 10)
    );
  }

  get hasValidDelta(): boolean {
    return (
      typeof this.delta === 'number' &&
      Number.isFinite(this.delta)
    );
  }

  get historicalDeltaLabel(): string {
    if (!this.hasValidDelta) {
      return 'Sin comparación';
    }

    const value = this.delta!;

    return `${value > 0 ? '+' : ''}${value.toFixed(1)}`;
  }

  get historicalDeltaIcon(): string {
    if (!this.hasValidDelta) {
      return 'bi bi-dash-circle';
    }

    if (this.delta! > 0) {
      return 'bi bi-graph-up-arrow';
    }

    if (this.delta! < 0) {
      return 'bi bi-graph-down-arrow';
    }

    return 'bi bi-dash-lg';
  }

  get dashboardMaturityColor(): string | null {
    const color = this.maturity_color?.trim();

    if (
      !color ||
      !/^#[0-9a-f]{6}$/i.test(color)
    ) {
      return null;
    }

    return color;
  }
}