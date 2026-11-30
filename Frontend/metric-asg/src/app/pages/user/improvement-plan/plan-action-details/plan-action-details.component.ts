import {
  ChangeDetectionStrategy,
  Component,
  Input,
  Output,
  EventEmitter
} from '@angular/core';

import { DatePipe } from '@angular/common';
import { CdkTrapFocus } from '@angular/cdk/a11y';
import { CdkMenuModule } from '@angular/cdk/menu';

import {
  ImprovementAction
} from '../../../../models/improvement_action';

import {
  PlanMethodologyContext
} from '../plan-methodology-context';

@Component({
  selector: 'app-plan-action-details',
  standalone: true,
  imports: [
    DatePipe,
    CdkTrapFocus,
    CdkMenuModule
  ],
  templateUrl: './plan-action-details.component.html',
  styleUrl: './plan-action-details.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class PlanActionDetailsComponent {
  @Input({ required: true }) action!: ImprovementAction;

  @Input() methodologyContext: PlanMethodologyContext | null = null;
  @Input({ required: true }) statusLabel!: string;
  @Input({ required: true }) priorityLabel!: string;

  @Input() canEdit = false;
  @Input() canDelete = false;

  @Output() readonly closed = new EventEmitter<void>();
  @Output() readonly editRequested = new EventEmitter<ImprovementAction>();
  @Output() readonly deleteRequested = new EventEmitter<number>();

  menuOpen = false;

  requestEdit(): void {
    if (this.canEdit) {
      this.editRequested.emit(this.action);
    }
  }

  get isAiLinked(): boolean {
    return this.action.ai_recommendation_id != null;
  }

  requestDelete(): void {
    if (this.canDelete && !this.isAiLinked) {
      this.deleteRequested.emit(this.action.id);
    }
  }
}
