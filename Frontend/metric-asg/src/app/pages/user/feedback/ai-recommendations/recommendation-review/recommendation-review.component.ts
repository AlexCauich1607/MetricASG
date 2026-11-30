import {
  ChangeDetectionStrategy,
  Component,
  ElementRef,
  Injector,
  OnChanges,
  SimpleChanges,
  afterNextRender,
  computed,
  inject,
  input,
  output,
  signal
} from '@angular/core';

import {
  AIRecommendation,
  AIRecommendationReviewRequest
} from '../../../../../models/ai_recommendation';

import {
  ImprovementPriority
} from '../../../../../models/improvement_action';

type ReviewMode = 'idle' | 'accept' | 'reject';

@Component({
  selector: 'app-recommendation-review',
  standalone: true,
  templateUrl: './recommendation-review.component.html',
  styleUrl: './recommendation-review.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush
})
export class AIRecommendationReviewComponent implements OnChanges {
  readonly recommendation = input.required<AIRecommendation>();

  readonly reviewContext = input.required<{
    companyId: number;
    evaluationId: number;
  } | null>();
  readonly disabled = input(false);
  readonly submitting = input(false);
  readonly reviewError = input<string | null>(null);

  readonly errorDismissed = output<void>();

  readonly submitted = output<AIRecommendationReviewRequest>();

  private readonly host: ElementRef<HTMLElement> =
    inject(ElementRef);
  private readonly injector = inject(Injector);

  readonly mode = signal<ReviewMode>('idle');

  private focusAfterRender(
    selector: string,
    expectedMode: ReviewMode
  ): void {
    afterNextRender(() => {
      if (
        this.mode() !== expectedMode ||
        !this.canInteract()
      ) {
        return;
      }

      if (
        expectedMode === 'accept' ||
        expectedMode === 'reject'
      ) {
        const dialog =
          this.host.nativeElement.querySelector<HTMLDialogElement>(
            `[data-testid="ai-review-${expectedMode}-modal"]`
          );

        if (dialog?.isConnected && !dialog.open) {
          dialog.showModal();
        }
      }

      const element =
        this.host.nativeElement.querySelector<HTMLElement>(
          selector
        );

      if (
        element?.isConnected &&
        !element.matches(':disabled')
      ) {
        element.focus();
      }
    }, { injector: this.injector });
  }

  readonly description = signal('');
  readonly responsible = signal('');
  readonly targetDate = signal('');
  readonly priority = signal<ImprovementPriority>('MEDIUM');

  ngOnChanges(changes: SimpleChanges): void {
    const recommendationChange = changes['recommendation'];

    const recommendationChanged =
      recommendationChange !== undefined &&
      recommendationChange.previousValue?.id !==
        recommendationChange.currentValue?.id;

    const contextChanged =
      changes['reviewContext'] !== undefined;

    if (contextChanged || recommendationChanged) {
      this.resetReviewForm();
      return;
    }

    if (changes['reviewError'] && this.reviewError()) {
      const mode = this.mode();
      const context = this.reviewContext();
      const recommendationId = this.recommendation().id;

      if (mode !== 'idle') {
        afterNextRender(() => {
          if (
            this.mode() !== mode ||
            this.reviewContext() !== context ||
            this.recommendation().id !== recommendationId ||
            !this.reviewError()
          ) {
            return;
          }

          const body =
            this.host.nativeElement.querySelector<HTMLElement>(
              'dialog[open] .ai-review__modal-body'
            );

          if (body) {
            body.scrollTop = 0;
          }
        }, { injector: this.injector });
      }
    }
  }

  private resetReviewForm(): void {
    this.mode.set('idle');
    this.description.set('');
    this.responsible.set('');
    this.targetDate.set('');
    this.priority.set('MEDIUM');
  }

  readonly canInteract = computed(() =>
    this.reviewContext() !== null &&
    !this.disabled() &&
    !this.submitting() &&
    this.recommendation().status === 'PENDING'
  );

  readonly descriptionLength = computed(
    () => Array.from(this.description()).length
  );

  readonly validAcceptance = computed(() => {
    const description = this.description().trim();
    const responsible = this.responsible().trim();
    const date = this.targetDate();

    if (
      !description ||
      Array.from(description).length > 2000 ||
      !responsible ||
      Array.from(responsible).length > 150 ||
      !['LOW', 'MEDIUM', 'HIGH'].includes(this.priority()) ||
      !/^\d{4}-\d{2}-\d{2}$/.test(date) ||
      date.startsWith('0000-')
    ) {
      return false;
    }

    const parsed = new Date(`${date}T00:00:00Z`);

    return !Number.isNaN(parsed.getTime()) &&
      parsed.toISOString().slice(0, 10) === date;
  });

  startAcceptance(): void {
    if (!this.canInteract()) {
      return;
    }

    this.errorDismissed.emit();

    const recommendation = this.recommendation();

    this.description.set(recommendation.description);
    this.priority.set(recommendation.priority);
    this.responsible.set('');
    this.targetDate.set('');

    this.mode.set('accept');

    this.focusAfterRender(
      '[data-testid="ai-review-description"]',
      'accept'
    );
  }

  startRejection(): void {
    if (this.canInteract()) {
      this.errorDismissed.emit();
      this.mode.set('reject');

      this.focusAfterRender(
        '[data-testid="ai-review-reject-heading"]',
        'reject'
      );
    }
  }

  cancelModal(event: Event): void {
    event.preventDefault();
    this.cancel();
  }

  cancel(): void {
    if (this.submitting()) {
      return;
    }

    const previousMode = this.mode();

    if (previousMode !== 'idle') {
      this.errorDismissed.emit();
    }

    if (
      previousMode === 'accept' ||
      previousMode === 'reject'
    ) {
      const dialog =
        this.host.nativeElement.querySelector<HTMLDialogElement>(
          `[data-testid="ai-review-${previousMode}-modal"]`
        );

      if (dialog?.open) {
        dialog.close();
      }
    }

    this.mode.set('idle');

    if (previousMode !== 'idle') {
      this.focusAfterRender(
        previousMode === 'accept'
          ? '[data-testid="ai-review-accept"]'
          : '[data-testid="ai-review-reject"]',
        'idle'
      );
    }
  }

  setPriority(value: string): void {
    if (
      value === 'LOW' ||
      value === 'MEDIUM' ||
      value === 'HIGH'
    ) {
      this.priority.set(value);
    }
  }

  accept(event: Event): void {
    event.preventDefault();

    if (
      this.mode() !== 'accept' ||
      !this.canInteract() ||
      !this.validAcceptance()
    ) {
      return;
    }

    this.submitted.emit({
      decision: 'ACCEPT',
      recommendation_id: this.recommendation().id,
      description: this.description().trim(),
      priority: this.priority(),
      responsible: this.responsible().trim(),
      target_date: this.targetDate()
    });
  }

  reject(): void {
    if (
      this.mode() !== 'reject' ||
      !this.canInteract()
    ) {
      return;
    }

    this.submitted.emit({
      decision: 'REJECT',
      recommendation_id: this.recommendation().id
    });
  }
}
