import { ChangeDetectionStrategy, Component, Input, Output, EventEmitter } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { CdkTrapFocus } from '@angular/cdk/a11y';
import { ImprovementActionCreate, ImprovementActionUpdate } from '../../../../models/improvement_action';

import {
  PlanIndicatorGroup
} from '../plan-methodology-context';

@Component({
  selector: 'app-plan-action-modal',
  standalone: true,
  imports: [FormsModule, CdkTrapFocus],
  templateUrl: './plan-action-modal.component.html',
  styleUrl: './plan-action-modal.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class PlanActionModalComponent {
  @Input() activeModal: 'create' | 'edit' | null = null;
  @Input() editingActionId: number | null = null;
  @Input({ required: true }) newAction!: ImprovementActionCreate;
  @Input({ required: true }) editAction!: ImprovementActionUpdate;
  @Input() indicatorOptions: PlanIndicatorGroup[] = [];
  @Input() indicatorOptionsLoading = false;
  @Input() indicatorOptionsAvailable = false;

  @Input() saving = false;
  @Input() updating = false;
  @Input() formError: string | null = null;
  @Input() editError: string | null = null;
  hasIndicatorOption(
    indicatorId: number | null | undefined
  ): boolean {

    return indicatorId != null &&
      this.indicatorOptions.some(group =>
        group.indicators.some(
          indicator => indicator.id === indicatorId
        )
      );

  }

  @Output() readonly createCancelled = new EventEmitter<void>();
  @Output() readonly editCancelled = new EventEmitter<void>();
  @Output() readonly createSubmitted = new EventEmitter<void>();
  @Output() readonly editSubmitted = new EventEmitter<void>();
}
