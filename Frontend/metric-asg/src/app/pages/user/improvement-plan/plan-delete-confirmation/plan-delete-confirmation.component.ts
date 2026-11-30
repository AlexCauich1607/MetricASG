import {
  ChangeDetectionStrategy,
  Component,
  Input,
  Output,
  EventEmitter
} from '@angular/core';

import { CdkTrapFocus } from '@angular/cdk/a11y';

import {
  ImprovementAction
} from '../../../../models/improvement_action';

@Component({
  selector: 'app-plan-delete-confirmation',
  standalone: true,
  imports: [CdkTrapFocus],
  templateUrl: './plan-delete-confirmation.component.html',
  styleUrl: './plan-delete-confirmation.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class PlanDeleteConfirmationComponent {
  @Input({ required: true }) action!: ImprovementAction;

  @Input() canDelete = false;
  @Input() deletingActionId: number | null = null;
  @Input() deleteError: string | null = null;
  @Input() deleteConflict = false;

  @Output() readonly cancelled = new EventEmitter<void>();
  @Output() readonly confirmed = new EventEmitter<void>();

  get isDeleting(): boolean {
    return this.deletingActionId !== null;
  }

  cancel(): void {
    if (!this.isDeleting) {
      this.cancelled.emit();
    }
  }

  confirm(): void {
    if (
      this.canDelete &&
      !this.isDeleting &&
      !this.deleteConflict &&
      this.action.ai_recommendation_id == null
    ) {
      this.confirmed.emit();
    }
  }
}
