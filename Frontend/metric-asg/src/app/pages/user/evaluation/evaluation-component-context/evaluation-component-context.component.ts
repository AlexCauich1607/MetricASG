import {
  Component,
  ChangeDetectionStrategy,
  ElementRef,
  effect,
  input,
  viewChild
} from '@angular/core';

import {
  ComponentProgress
} from '../evaluation-component-progress';

@Component({
  selector: 'app-evaluation-component-context',
  standalone: true,
  templateUrl: './evaluation-component-context.component.html',
  styleUrl: './evaluation-component-context.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush
})
export class EvaluationComponentContextComponent {

  readonly progress = input.required<ComponentProgress>();

  private readonly details =
    viewChild<ElementRef<HTMLElement>>('details');

  private previousKey: string | null = null;

  constructor() {

    effect(() => {

      const progress = this.progress();
      const panel = this.details()?.nativeElement;

      const key = [
        progress.id,
        progress.name,
        progress.position
      ].join(':');

      if (
        this.previousKey !== null &&
        this.previousKey !== key &&
        panel?.matches(':popover-open')
      ) {
        panel.hidePopover();
      }

      this.previousKey = key;

    });

  }

}
