import {
  Component,
  ChangeDetectionStrategy,
  computed,
  input,
  signal
} from '@angular/core';

import { DecimalPipe, NgTemplateOutlet } from '@angular/common';

import {
  ResultAmbit
} from '../../../../models/evaluation_result';

import {
  hasThematicDetail
} from '../results-thematic.utils';

@Component({
  selector: 'app-results-components',
  standalone: true,
  imports: [DecimalPipe, NgTemplateOutlet],
  templateUrl: './results-components.component.html',
  styleUrl: './results-components.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush
})
export class ResultsComponentsComponent {

  readonly ambits = input.required<ResultAmbit[]>();

  private readonly selectedId = signal<number | null>(null);

  readonly thematicAmbits = computed(() =>
    this.ambits().filter(hasThematicDetail)
  );

  readonly selectedAmbit = computed(() => {
    const ambits = this.thematicAmbits();

    return ambits.find(
      ambit => ambit.ambit_id === this.selectedId()
    ) ?? ambits[0] ?? null;
  });

  readonly components = computed(() =>
    [...(this.selectedAmbit()?.components ?? [])]
      .sort((a, b) =>
        a.display_order - b.display_order ||
        a.component_id - b.component_id
      )
  );

  selectAmbit(id: number): void {
    if (this.thematicAmbits().some(
      ambit => ambit.ambit_id === id
    )) {
      this.selectedId.set(id);
    }
  }

  validScore(score: number | null): score is number {
    return typeof score === 'number' &&
      Number.isFinite(score) &&
      score >= 0 &&
      score <= 10;
  }

  scoreWidth(score: number | null): number {
    return this.validScore(score) ? score * 10 : 0;
  }

}
