import { ChangeDetectionStrategy, Component, Input, Output, EventEmitter } from '@angular/core';
import { DatePipe } from '@angular/common';
import { CdkMenuModule } from '@angular/cdk/menu';
import { ImprovementAction } from '../../../../models/improvement_action';

import {
  PlanMethodologyContext
} from '../plan-methodology-context';

@Component({
  selector: 'app-plan-action-card',
  standalone: true,
  imports: [DatePipe, CdkMenuModule],
  templateUrl: './plan-action-card.component.html',
  styleUrl: './plan-action-card.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class PlanActionCardComponent {
  @Input({ required: true }) action!: ImprovementAction;

  @Input() methodologyContext: PlanMethodologyContext | null = null;
  @Input({ required: true }) priorityLabel!: string;
  @Input({ required: true }) statusLabel!: string;
  @Input() canEdit = false;
  @Input() canDelete = false;
  @Input() saving = false;
  @Input() updating = false;
  @Input() deletingActionId: number | null = null;

  @Output() readonly detailsRequested = new EventEmitter<ImprovementAction>();
  @Output() readonly editRequested = new EventEmitter<ImprovementAction>();
  @Output() readonly deleteRequested = new EventEmitter<number>();


  get operationsDisabled(): boolean {
    return (
      this.saving ||
      this.updating ||
      this.deletingActionId !== null
    );
  }

  requestEdit(): void {
    if (!this.canEdit || this.operationsDisabled) {
      return;
    }

    this.editRequested.emit(this.action);
  }

  get isAiLinked(): boolean {
    return this.action.ai_recommendation_id != null;
  }

  requestDelete(): void {
    if (
      !this.canDelete ||
      this.operationsDisabled ||
      this.isAiLinked
    ) {
      return;
    }

    this.deleteRequested.emit(this.action.id);
  }
}
