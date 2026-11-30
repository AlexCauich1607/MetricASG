import {
  ChangeDetectionStrategy,
  afterNextRender,
  Injector,
  effect,
  Component,
  HostListener,
  OnDestroy,
  OnInit,
  Renderer2,
  inject,
  DestroyRef
} from '@angular/core';
import {
  ActivatedRoute,
  Router,
  RouterLink
} from '@angular/router';
import {
  parsePlanActionReference
} from './plan-action-reference';
import { ImprovementActionService } from '../../../services/improvement-action.service';
import {
  ImprovementAction,
  ImprovementActionCreate,
  ImprovementActionUpdate,
  ImprovementPriority,
  ImprovementStatus
} from '../../../models/improvement_action';
import { DOCUMENT } from '@angular/common';
import { HttpErrorResponse } from '@angular/common/http';
import { CompanyRole } from '../../../models/company_membership';
import { ImprovementProgress } from '../../../models/improvement_progress';
import { AdvancedExportService } from '../../../services/advanced-export.service';

import {
  Subject,
  take,
  takeUntil,
  distinctUntilChanged
} from 'rxjs';

import {
  toObservable,
  takeUntilDestroyed
} from '@angular/core/rxjs-interop';

import { CompanyContextService } from
  '../../../services/company-context.service';

import { EvaluationService } from
  '../../../services/evaluation.service';

import { PlanProgressComponent } from './plan-progress/plan-progress.component';
import { PlanActionCardComponent } from './plan-action-card/plan-action-card.component';
import { PlanActionModalComponent } from './plan-action-modal/plan-action-modal.component';
import { PlanActionDetailsComponent } from './plan-action-details/plan-action-details.component';
import { PlanDeleteConfirmationComponent } from './plan-delete-confirmation/plan-delete-confirmation.component';

import {
  PlanMethodologyContext,
  buildPlanMethodologyContext,
  buildPlanIndicatorOptions,
  PlanIndicatorGroup
} from './plan-methodology-context';

@Component({
  selector: 'app-improvement-plan',
  standalone: true,
  imports: [
    PlanProgressComponent,
    PlanActionCardComponent,
    PlanActionModalComponent,
    PlanActionDetailsComponent,
    PlanDeleteConfirmationComponent,
    RouterLink
  ],
  templateUrl: './improvement-plan.component.html',
  styleUrl: './improvement-plan.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class ImprovementPlanComponent implements OnInit, OnDestroy {
  evaluationId: number | null = null;

  actionReferenceError: string | null = null;

  private referenceVersion = 0;
  private consumedReference: string | null = null;
  private actionsLoaded = false;
  private referenceDetailsId: number | null = null;
  actions: ImprovementAction[] = [];

  private methodologyContexts =
    new Map<number, PlanMethodologyContext>();

  indicatorOptions: PlanIndicatorGroup[] = [];
  indicatorOptionsLoading = false;
  indicatorOptionsAvailable = false;

  getMethodologyContext(
    action: ImprovementAction
  ): PlanMethodologyContext | null {

    if (
      !this.hasValidContext ||
      this.companyContext.selectedCompanyId() !==
        this.activeCompanyId ||
      action.evaluation_id !== this.evaluationId ||
      action.indicator_id === null
    ) {
      return null;
    }

    return this.methodologyContexts.get(
      action.indicator_id
    ) ?? null;

  }

  searchQuery = '';
  statusFilter: ImprovementStatus | 'ALL' = 'ALL';

  loading = false;
  errorMessage: string | null = null;
  showCreateForm = false;
  saving = false;
  formError: string | null = null;
  editingActionId: number | null = null;
  updating = false;
  editError: string | null = null;
  deletingActionId: number | null = null;
  confirmDeleteActionId: number | null = null;
  deleteError: string | null = null;
  deleteConflict = false;
  editAction: ImprovementActionUpdate = {};
  activeModal: 'create' | 'edit' | 'details' | 'delete' | null = null;
  selectedDetailsAction: ImprovementAction | null = null;
  newAction: ImprovementActionCreate = {
    indicator_id: null,
    title: '',
    gap_description: '',
    description: '',
    priority: 'MEDIUM',
    responsible: '',
    target_date: ''
  };
  private readonly document = inject(DOCUMENT);
  private readonly injector = inject(Injector);

  private deleteOrigin: 'card' | 'details' = 'card';
  private readonly renderer = inject(Renderer2);
  private previousBodyOverflow: string | null = null;

  private readonly companyContext =
    inject(CompanyContextService);

  private readonly permissionChanges = effect(() => {
    const role = this.companyContext.selectedRole();
    const loading = this.companyContext.loading();
    const error = this.companyContext.error();

    const canModify =
      !loading &&
      !error &&
      (
        role === CompanyRole.COMPANY_ADMIN ||
        role === CompanyRole.ASG_MANAGER
      );

    const canDelete =
      !loading &&
      !error &&
      role === CompanyRole.COMPANY_ADMIN;

    if (!canModify) {
      if (this.activeModal === 'create' && !this.saving) {
        this.toggleCreateForm();
      }

      if (this.activeModal === 'edit' && !this.updating) {
        this.cancelEditing();
      }
    }

    if (!canDelete && this.deletingActionId === null) {
      this.cancelDelete();
    }
  });

  private readonly router = inject(Router);

  private readonly destroyRef = inject(DestroyRef);

  private readonly companyChanges$ =
    toObservable(this.companyContext.selectedCompanyId);

  private readonly contextReset$ =
    new Subject<void>();

  private activeCompanyId: number | null = null;

  private contextInvalidated = false;

  private readonly evaluationService =
    inject(EvaluationService);

  private requestedEvaluationId: number | null = null;

  private validatedEvaluationId: number | null = null;

  validatingEvaluation = false;

  evaluationValidationError = false;

  progress: ImprovementProgress | null = null;
  loadingProgress = false;
  progressError: string | null = null;

  exportError: string | null = null;


  private get hasValidContext(): boolean {

    return (

      !this.contextInvalidated &&

      !this.validatingEvaluation &&

      this.activeCompanyId !== null &&

      this.companyContext.selectedCompanyId() ===
      this.activeCompanyId &&

      this.evaluationId !== null &&

      this.validatedEvaluationId ===
      this.evaluationId

    );

  }


  private resetPlanContext(): void {

    this.methodologyContexts.clear();
    this.indicatorOptions = [];
    this.indicatorOptionsLoading = false;
    this.indicatorOptionsAvailable = false;

    this.contextReset$.next();
    this.referenceVersion++;
    this.consumedReference = null;
    this.actionsLoaded = false;
    this.referenceDetailsId = null;
    this.actionReferenceError = null;
    this.requestedEvaluationId = null;
    this.validatedEvaluationId = null;
    this.validatingEvaluation = false;
    this.evaluationValidationError = false;

    this.evaluationId = null;
    this.actions = [];
    this.clearFilters();

    this.loading = false;
    this.errorMessage = null;
    this.exportError = null;

    this.progress = null;
    this.loadingProgress = false;
    this.progressError = null;

    // Formulario de creación.

    this.showCreateForm = false;
    this.saving = false;
    this.formError = null;

    this.resetCreateForm();

    // Formulario de edición.

    this.editingActionId = null;
    this.updating = false;
    this.editError = null;
    this.editAction = {};

    // Eliminación de acciones.

    this.deletingActionId = null;
    this.confirmDeleteActionId = null;
    this.deleteError = null;
    this.deleteConflict = false;

    // Estado de ventanas modales.

    this.activeModal = null;
    this.selectedDetailsAction = null;
    this.deleteOrigin = 'card';

    this.unlockBodyScroll();

  }

  get canCreateAction(): boolean {
    if (
      !this.hasValidContext ||
      this.companyContext.loading() ||
      this.companyContext.error()
    ) {
      return false;
    }

    const role = this.companyContext.selectedRole();

    return (
      role === CompanyRole.COMPANY_ADMIN ||
      role === CompanyRole.ASG_MANAGER
    );
  }

  get canEditAction(): boolean {
    return this.canCreateAction;
  }

  get canDeleteAction(): boolean {
    return (
      this.hasValidContext &&
      !this.companyContext.loading() &&
      !this.companyContext.error() &&
      this.companyContext.selectedRole() ===
        CompanyRole.COMPANY_ADMIN
    );
  }

  get canExportActions(): boolean {
    return (
      this.hasValidContext &&
      this.evaluationId !== null &&
      this.actions.length > 0 &&
      !this.loading &&
      !this.saving &&
      !this.updating &&
      this.deletingActionId === null &&
      this.activeModal === null &&
      this.errorMessage === null
    );
  }

  exportActions(format: 'csv' | 'xlsx'): void {
    if (!this.canExportActions || this.evaluationId === null) {
      return;
    }

    this.exportError = null;

    try {
      const table =
        this.advancedExportService.buildImprovementActionsTable(
          this.actions
        );

      this.advancedExportService.downloadTable(
        table,
        format,
        `plan-mejora-evaluacion-${this.evaluationId}`
      );
    } catch (error) {
      console.error('Error al exportar el plan de mejora', error);

      this.exportError =
        'No fue posible exportar el plan de mejora. Inténtalo nuevamente.';
    }
  }

  private lockBodyScroll(): void {
    if (this.previousBodyOverflow !== null) {
      return;
    }

    this.previousBodyOverflow =
      this.document.body.style.overflow || '';

    this.renderer.setStyle(
      this.document.body,
      'overflow',
      'hidden'
    );
  }

  private unlockBodyScroll(): void {
    if (this.previousBodyOverflow === null) {
      return;
    }

    if (this.previousBodyOverflow) {
      this.renderer.setStyle(
        this.document.body,
        'overflow',
        this.previousBodyOverflow
      );
    } else {
      this.renderer.removeStyle(
        this.document.body,
        'overflow'
      );
    }

    this.previousBodyOverflow = null;
  }


  ngOnDestroy(): void {

    this.contextReset$.next();
    this.contextReset$.complete();

    this.unlockBodyScroll();

  }


  constructor(
    private route: ActivatedRoute,
    private improvementActionService: ImprovementActionService,
    private advancedExportService: AdvancedExportService
  ) { }

  @HostListener('document:keydown.escape')
  onEscapeKey(): void {
    if (this.activeModal === 'create' && !this.saving) {
      this.toggleCreateForm();
    } else if (this.activeModal === 'edit' && !this.updating) {
      this.cancelEditing();
    } else if (this.activeModal === 'details') {
      const expandedMenu = this.document.querySelector(
        '.plan-details-menu-trigger[aria-expanded="true"]'
      );

      if (!expandedMenu) {
        this.closeDetails();
      }
    } else if (this.activeModal === 'delete') {
      this.cancelDelete();
    }
  }

  ngOnInit(): void {

    this.activeCompanyId =
      this.companyContext.selectedCompanyId();

    this.companyChanges$
      .pipe(
        distinctUntilChanged(),
        takeUntilDestroyed(this.destroyRef)
      )
      .subscribe(companyId => {

        if (
          this.contextInvalidated ||
          companyId === this.activeCompanyId
        ) {
          return;
        }

        this.contextInvalidated = true;

        this.resetPlanContext();

        void this.router.navigate([
          '/user/improvement/plan'
        ]);

      });

    this.route.queryParamMap
      .pipe(takeUntilDestroyed(this.destroyRef))
      .subscribe(() => {
        this.scheduleActionReference();
      });

    this.route.paramMap
      .pipe(
        takeUntilDestroyed(this.destroyRef)
      )
      .subscribe(params => {

        this.resetPlanContext();

        if (
          this.contextInvalidated ||
          this.activeCompanyId === null ||
          this.companyContext.selectedCompanyId() !==
          this.activeCompanyId
        ) {

          this.errorMessage =
            'El contexto empresarial ya no es válido.';

          return;

        }

        const rawId = params.get('evaluationId');

        const evaluationId = Number(rawId);

        if (
          rawId === null ||
          !Number.isSafeInteger(evaluationId) ||
          evaluationId <= 0
        ) {

          this.errorMessage =
            'El identificador de la evaluación no es válido.';

          return;

        }

        this.requestedEvaluationId = evaluationId;

        this.validateEvaluationContext();

      });

  }


  private scheduleActionReference(): void {
    const version = ++this.referenceVersion;

    queueMicrotask(() => {
      if (
        this.destroyRef.destroyed ||
        version !== this.referenceVersion ||
        !this.hasValidContext ||
        !this.actionsLoaded ||
        this.loading ||
        this.errorMessage ||
        this.companyContext.loading() ||
        this.companyContext.error() ||
        this.companyContext.selectedRole() === null
      ) {
        return;
      }

      const snapshot = this.route.snapshot;

      if (
        !snapshot ||
        Number(snapshot.paramMap.get('evaluationId')) !==
          this.evaluationId
      ) {
        return;
      }

      const reference = parsePlanActionReference(
        snapshot.queryParamMap
      );

      if (reference.kind === 'absent') {
        this.consumedReference = null;
        this.actionReferenceError = null;
        return;
      }

      const key = reference.kind === 'valid'
        ? `${this.evaluationId}:${reference.actionId}`
        : `${this.evaluationId}:invalid`;

      if (this.consumedReference === key) {
        return;
      }

      if (
        this.saving ||
        this.updating ||
        this.deletingActionId !== null ||
        (
          this.activeModal !== null &&
          this.activeModal !== 'details'
        )
      ) {
        return;
      }

      this.consumedReference = key;
      this.actionReferenceError = null;

      if (reference.kind === 'invalid') {
        this.actionReferenceError =
          'La referencia de la acción de mejora no es válida.';
        return;
      }

      const action = this.actions.find(item =>
        item.id === reference.actionId &&
        item.evaluation_id === this.evaluationId
      );

      if (!action) {
        this.actionReferenceError =
          'La acción de mejora solicitada no está disponible.';
        return;
      }

      if (this.activeModal === 'details') {
        this.closeDetails();
      }

      this.openDetails(action);

      if (
        this.activeModal === 'details' &&
        this.selectedDetailsAction?.id === action.id
      ) {
        this.referenceDetailsId = action.id;
      }
    });
  }

  dismissActionReferenceError(): void {
    this.actionReferenceError = null;
  }

  private validateEvaluationContext(): void {

    const companyId = this.activeCompanyId;

    const evaluationId = this.requestedEvaluationId;

    if (

      this.contextInvalidated ||

      companyId === null ||

      evaluationId === null ||

      this.companyContext.selectedCompanyId() !== companyId ||

      this.validatingEvaluation

    ) {

      return;

    }

    this.validatedEvaluationId = null;

    this.evaluationId = null;

    this.validatingEvaluation = true;

    this.evaluationValidationError = false;

    this.loading = true;

    this.errorMessage = null;


    const isCurrentRequest = (): boolean =>

      !this.contextInvalidated &&

      this.activeCompanyId === companyId &&

      this.companyContext.selectedCompanyId() === companyId &&

      this.requestedEvaluationId === evaluationId;


    this.evaluationService
      .getEvaluationHistory()
      .pipe(

        take(1),

        takeUntil(this.contextReset$),

        takeUntilDestroyed(this.destroyRef)

      )
      .subscribe({

        next: history => {

          if (!isCurrentRequest()) {

            return;

          }

          this.validatingEvaluation = false;

          const belongsToCompany =
            history.history.some(

              evaluation =>

                evaluation.evaluation_id === evaluationId

            );

          if (!belongsToCompany) {

            this.loading = false;

            this.errorMessage =
              'La evaluación no pertenece a la empresa seleccionada.';

            void this.router.navigate([

              '/user/improvement/plan'

            ]);

            return;

          }

          this.validatedEvaluationId = evaluationId;

          this.evaluationId = evaluationId;

          this.loadActions();

          this.loadProgressMetrics();

          this.loadMethodologyContext();

        },

        error: () => {

          if (!isCurrentRequest()) {

            return;

          }

          this.validatingEvaluation = false;

          this.loading = false;

          this.evaluationValidationError = true;

          this.errorMessage =
            'No fue posible verificar la evaluación. Inténtalo nuevamente.';

        }

      });

  }

  retryEvaluationValidation(): void {

    if (!this.evaluationValidationError) {

      return;

    }

    this.validateEvaluationContext();

  }

  private loadMethodologyContext(): void {

    if (!this.hasValidContext || this.evaluationId === null) {
      return;
    }

    const evaluationId = this.evaluationId;
    const companyId = this.activeCompanyId;

    this.methodologyContexts.clear();
    this.indicatorOptions = [];
    this.indicatorOptionsLoading = true;
    this.indicatorOptionsAvailable = false;

    const isCurrentRequest = (): boolean =>
      this.hasValidContext &&
      this.evaluationId === evaluationId &&
      this.activeCompanyId === companyId &&
      this.companyContext.selectedCompanyId() === companyId;

    this.evaluationService
      .getEvaluationResultById(evaluationId)
      .pipe(
        take(1),
        takeUntil(this.contextReset$),
        takeUntilDestroyed(this.destroyRef)
      )
      .subscribe({
        next: result => {

          if (!isCurrentRequest()) {
            return;
          }

          this.indicatorOptionsLoading = false;

          if (result.evaluation_id !== evaluationId) {
            return;
          }

          this.methodologyContexts =
            buildPlanMethodologyContext(result);

          this.indicatorOptions =
            buildPlanIndicatorOptions(result);

          this.indicatorOptionsAvailable = true;

        },
        error: () => {

          if (isCurrentRequest()) {
            this.methodologyContexts.clear();
            this.indicatorOptions = [];
            this.indicatorOptionsLoading = false;
            this.indicatorOptionsAvailable = false;
          }

        }
      });

  }

  loadProgressMetrics(): void {
    if (!this.hasValidContext || this.evaluationId === null) {
      return;
    }

    this.loadingProgress = true;
    this.progressError = null;

    this.improvementActionService.getProgressMetrics(
      this.evaluationId
    ).pipe(
      takeUntil(this.contextReset$),
      takeUntilDestroyed(this.destroyRef)
    ).subscribe({
      next: progress => {
        this.progress = progress;
        this.loadingProgress = false;
      },
      error: () => {
        this.progress = null;
        this.loadingProgress = false;
        this.progressError =
          'No se pudieron cargar las métricas de progreso.';
      }
    });
  }


  loadActions(): void {
    if (!this.hasValidContext || this.evaluationId === null) {
      return;
    }

    this.loading = true;
    this.actionsLoaded = false;
    this.errorMessage = null;
    this.exportError = null;

    const evaluationId = this.evaluationId;

    this.improvementActionService.getActions(
      this.evaluationId
    ).pipe(
      takeUntil(this.contextReset$),
      takeUntilDestroyed(this.destroyRef)
    ).subscribe({
      next: actions => {
        if (
          !this.hasValidContext ||
          this.evaluationId !== evaluationId
        ) {
          return;
        }

        this.actions = actions;
        this.loading = false;
        this.actionsLoaded = true;
        this.scheduleActionReference();
      },
      error: () => {
        if (
          !this.hasValidContext ||
          this.evaluationId !== evaluationId
        ) {
          return;
        }

        this.actionsLoaded = false;
        this.actions = [];
        this.loading = false;
        this.errorMessage =
          'No se pudieron cargar las acciones de mejora.';
      }
    });
  }


  readonly statusFilterOptions: ReadonlyArray<{
    value: ImprovementStatus | 'ALL';
    label: string;
  }> = [
    { value: 'ALL', label: 'Todos los estados' },
    { value: 'PENDING', label: 'Pendiente' },
    { value: 'IN_PROGRESS', label: 'En progreso' },
    { value: 'COMPLETED', label: 'Completada' },
    { value: 'CANCELLED', label: 'Cancelada' }
  ];

  private normalizeSearch(value: string): string {
    return value
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .toLowerCase()
      .trim();
  }

  get hasActiveFilters(): boolean {
    return (
      this.searchQuery.length > 0 ||
      this.statusFilter !== 'ALL'
    );
  }

  get filteredActions(): ImprovementAction[] {
    const query = this.normalizeSearch(this.searchQuery);
    const status = this.statusFilter;

    if (!query && status === 'ALL') {
      return this.actions;
    }

    return this.actions.filter(action => {
      const matchesStatus =
        status === 'ALL' || action.status === status;

      if (!matchesStatus) {
        return false;
      }

      if (!query) {
        return true;
      }

      return [
        action.title,
        action.description,
        action.responsible
      ].some(value =>
        this.normalizeSearch(value ?? '').includes(query)
      );
    });
  }

  setSearchQuery(value: string): void {
    this.searchQuery = value;
  }

  setStatusFilter(value: string): void {
    const option = this.statusFilterOptions.find(
      item => item.value === value
    );

    this.statusFilter = option?.value ?? 'ALL';
  }

  clearFilters(): void {
    this.searchQuery = '';
    this.statusFilter = 'ALL';
  }

  getPriorityLabel(priority: ImprovementPriority): string {
    const labels: Record<ImprovementPriority, string> = {
      LOW: 'Baja',
      MEDIUM: 'Media',
      HIGH: 'Alta'
    };

    return labels[priority];
  }

  getPriorityClass(priority: ImprovementPriority): string {
    const classes: Record<ImprovementPriority, string> = {
      LOW: 'text-bg-success',
      MEDIUM: 'text-bg-warning',
      HIGH: 'text-bg-danger'
    };

    return classes[priority];
  }

  getStatusLabel(status: ImprovementStatus): string {
    const labels: Record<ImprovementStatus, string> = {
      PENDING: 'Pendiente',
      IN_PROGRESS: 'En progreso',
      COMPLETED: 'Completada',
      CANCELLED: 'Cancelada'
    };

    return labels[status];
  }

  getStatusClass(status: ImprovementStatus): string {
    const classes: Record<ImprovementStatus, string> = {
      PENDING: 'text-bg-secondary',
      IN_PROGRESS: 'text-bg-primary',
      COMPLETED: 'text-bg-success',
      CANCELLED: 'text-bg-dark'
    };

    return classes[status];
  }


  openDetails(action: ImprovementAction): void {
    if (
      !this.hasValidContext ||
      this.companyContext.loading() ||
      this.companyContext.error() ||
      this.activeModal !== null ||
      this.loading ||
      this.saving ||
      this.updating ||
      this.deletingActionId !== null ||
      action.evaluation_id !== this.evaluationId
    ) {
      return;
    }

    const currentAction = this.actions.find(
      item => item.id === action.id &&
        item.evaluation_id === this.evaluationId
    );

    if (!currentAction) {
      return;
    }

    this.cancelDelete();
    this.selectedDetailsAction = currentAction;
    this.activeModal = 'details';
    this.lockBodyScroll();
  }

  closeDetails(): void {
    if (this.activeModal !== 'details') {
      return;
    }

    const referenceId = this.referenceDetailsId;
    this.referenceDetailsId = null;
    this.selectedDetailsAction = null;
    this.activeModal = null;
    this.unlockBodyScroll();

    if (referenceId !== null) {
      this.restoreDeleteFocus(referenceId, 'details', false);
    }
  }

  editFromDetails(action: ImprovementAction): void {
    if (
      !this.canEditAction ||
      this.activeModal !== 'details' ||
      this.selectedDetailsAction?.id !== action.id
    ) {
      return;
    }

    const selectedAction = this.selectedDetailsAction;

    this.startEditing(selectedAction);

    if (this.editingActionId === selectedAction.id) {
      this.selectedDetailsAction = null;
    }
  }

  deleteFromDetails(actionId: number): void {
    if (
      !this.canDeleteAction ||
      this.activeModal !== 'details' ||
      this.selectedDetailsAction?.id !== actionId
    ) {
      return;
    }

    this.requestDelete(actionId);
  }

  toggleCreateForm(): void {
    if (
      this.activeModal !== null &&
      this.activeModal !== 'create'
    ) {
      return;
    }

    if (
      this.activeModal !== 'create' &&
      !this.canCreateAction
    ) {
      return;
    }

    if (this.saving || this.updating) {
      return;
    }

    if (this.activeModal === 'create') {
      this.activeModal = null;
      this.showCreateForm = false;
      this.resetCreateForm();
      this.unlockBodyScroll();
    } else {
      this.activeModal = 'create';
      this.showCreateForm = true;
      this.lockBodyScroll();
    }

    this.formError = null;
  }


  resetCreateForm(): void {
    this.newAction = {
      indicator_id: null,
      title: '',
      gap_description: '',
      description: '',
      priority: 'MEDIUM',
      responsible: '',
      target_date: ''
    };
  }


  createAction(): void {
    if (
      !this.canCreateAction ||
      !this.hasValidContext ||
      this.evaluationId === null ||
      this.saving
    ) {
      return;
    }

    const payload: ImprovementActionCreate = {
      ...this.newAction,
      title: this.newAction.title.trim(),
      gap_description: this.newAction.gap_description.trim(),
      description: this.newAction.description.trim(),
      responsible: this.newAction.responsible.trim(),
      target_date: this.newAction.target_date.trim()
    };

    if (
      !payload.title ||
      !payload.gap_description ||
      !payload.description ||
      !payload.responsible ||
      !payload.target_date
    ) {
      this.formError = 'Completa todos los campos obligatorios.';
      return;
    }

    if (payload.title.length > 255) {
      this.formError = 'El título no puede superar los 255 caracteres.';
      return;
    }

    this.saving = true;
    this.formError = null;

    this.improvementActionService.createAction(
      this.evaluationId,
      payload
    ).pipe(
      takeUntil(this.contextReset$),
      takeUntilDestroyed(this.destroyRef)
    ).subscribe({
      next: () => {
        this.saving = false;
        this.showCreateForm = false;
        this.activeModal = null;

        this.unlockBodyScroll();

        this.resetCreateForm();
        this.loadActions();
        this.loadProgressMetrics();
      },
      error: () => {
        this.saving = false;
        this.formError =
          'No se pudo registrar la acción de mejora. Verifica los datos e inténtalo nuevamente.';
      }
    });
  }


  startEditing(action: ImprovementAction): void {
    if (
      !this.canEditAction ||
      action.evaluation_id !== this.evaluationId ||
      this.updating ||
      this.saving ||
      this.deletingActionId !== null ||
      (
        this.activeModal !== null &&
        this.activeModal !== 'details'
      )
    ) {
      return;
    }

    this.editingActionId = action.id;
    this.activeModal = 'edit';
    this.lockBodyScroll();
    this.editError = null;

    this.editAction = {
      indicator_id: action.indicator_id,
      title: action.title,
      gap_description: action.gap_description,
      description: action.description,
      priority: action.priority,
      responsible: action.responsible,
      target_date: action.target_date,
      status: action.status
    };
  }

  cancelEditing(): void {
    if (this.updating) {
      return;
    }

    this.editingActionId = null;
    this.activeModal = null;
    this.editAction = {};
    this.editError = null;

    this.unlockBodyScroll();
  }

  updateAction(): void {
    if (
      !this.canEditAction ||
      !this.hasValidContext ||
      this.evaluationId === null ||
      this.editingActionId === null ||
      this.updating
    ) {
      return;
    }

    const payload: ImprovementActionUpdate = {
      ...this.editAction,
      title: this.editAction.title?.trim(),
      gap_description: this.editAction.gap_description?.trim(),
      description: this.editAction.description?.trim(),
      responsible: this.editAction.responsible?.trim(),
      target_date: this.editAction.target_date?.trim()
    };

    if (
      !payload.title ||
      !payload.gap_description ||
      !payload.description ||
      !payload.responsible ||
      !payload.target_date ||
      !payload.priority ||
      !payload.status
    ) {
      this.editError = 'Completa todos los campos obligatorios.';
      return;
    }

    if (payload.title.length > 255) {
      this.editError = 'El título no puede superar los 255 caracteres.';
      return;
    }

    this.updating = true;
    this.editError = null;

    this.improvementActionService.updateAction(
      this.evaluationId,
      this.editingActionId,
      payload
    ).pipe(
      takeUntil(this.contextReset$),
      takeUntilDestroyed(this.destroyRef)
    ).subscribe({
      next: () => {
        this.updating = false;
        this.cancelEditing();
        this.loadActions();
        this.loadProgressMetrics();
      },
      error: () => {
        this.updating = false;
        this.editError =
          'No se pudo actualizar la acción de mejora. Verifica los datos e inténtalo nuevamente.';
      }
    });
  }

  get selectedDeleteAction(): ImprovementAction | null {
    if (
      this.activeModal !== 'delete' ||
      !this.hasValidContext
    ) {
      return null;
    }

    return this.actions.find(action =>
      action.id === this.confirmDeleteActionId &&
      action.evaluation_id === this.evaluationId
    ) ?? null;
  }

  private focusDeleteConflictClose(
    actionId: number
  ): void {
    const evaluationId = this.evaluationId;

    afterNextRender(() => {
      if (
        !this.hasValidContext ||
        !this.canDeleteAction ||
        !this.deleteConflict ||
        this.activeModal !== 'delete' ||
        this.deletingActionId !== null ||
        this.evaluationId !== evaluationId ||
        this.confirmDeleteActionId !== actionId ||
        this.selectedDeleteAction?.id !== actionId
      ) {
        return;
      }

      const closeButton =
        this.document.querySelector<HTMLButtonElement>(
          '.plan-delete-modal .modal-footer button:not([disabled])'
        );

      if (closeButton && !closeButton.disabled) {
        closeButton.focus();
      }
    }, { injector: this.injector });
  }

  private restoreDeleteFocus(
    actionId: number,
    origin: 'card' | 'details',
    removed: boolean
  ): void {
    afterNextRender(() => {
      if (
        this.activeModal !== null ||
        !this.hasValidContext
      ) {
        return;
      }

      const article = this.document
        .getElementById(`plan-action-title-${actionId}`)
        ?.closest('.plan-action-card');

      const selector = origin === 'details'
        ? '.plan-action-card__details-button'
        : '.plan-action-menu-trigger';

      const trigger = removed
        ? null
        : article?.querySelector<HTMLElement>(selector);

      const fallback = this.document
        .getElementById('plan-actions-heading');

      if (trigger && !trigger.hasAttribute('disabled')) {
        trigger.focus();
      } else {
        fallback?.focus();
      }
    }, { injector: this.injector });
  }

  requestDelete(actionId: number): void {
    if (
      !this.canDeleteAction ||
      this.deletingActionId !== null ||
      this.updating ||
      this.saving ||
      this.loading ||
      (
        this.activeModal !== null &&
        this.activeModal !== 'details'
      )
    ) {
      return;
    }

    const action = this.actions.find(item =>
      item.id === actionId &&
      item.evaluation_id === this.evaluationId
    );

    if (!action || action.ai_recommendation_id != null) {
      return;
    }

    if (
      this.activeModal === 'details' &&
      this.selectedDetailsAction?.id !== actionId
    ) {
      return;
    }

    this.deleteOrigin = this.activeModal === 'details'
      ? 'details'
      : 'card';

    this.selectedDetailsAction = null;
    this.confirmDeleteActionId = actionId;
    this.deleteError = null;
    this.deleteConflict = false;
    this.activeModal = 'delete';

    this.lockBodyScroll();
  }

  cancelDelete(): void {
    if (this.deletingActionId !== null) {
      return;
    }

    const actionId = this.confirmDeleteActionId;
    const origin = this.deleteOrigin;

    this.confirmDeleteActionId = null;
    this.deleteError = null;
    this.deleteConflict = false;
    this.deleteOrigin = 'card';

    if (this.activeModal === 'delete') {
      this.activeModal = null;
      this.unlockBodyScroll();

      if (actionId !== null) {
        this.restoreDeleteFocus(actionId, origin, false);
      }
    }
  }

  deleteAction(): void {
    if (
      !this.canDeleteAction ||
      !this.hasValidContext ||
      this.deleteConflict ||
      this.activeModal !== 'delete' ||
      this.evaluationId === null ||
      this.confirmDeleteActionId === null ||
      this.deletingActionId !== null ||
      this.loading ||
      this.saving ||
      this.updating
    ) {
      return;
    }

    const selectedAction = this.selectedDeleteAction;

    if (!selectedAction) {
      return;
    }

    // Revalidate against the current evaluation action
    // before sending a destructive request.
    if (selectedAction.ai_recommendation_id != null) {
      this.cancelDelete();
      return;
    }

    const actionId = selectedAction.id;

    this.deletingActionId = actionId;
    this.deleteError = null;
    this.deleteConflict = false;

    this.improvementActionService.deleteAction(
      this.evaluationId,
      actionId
    ).pipe(
      takeUntil(this.contextReset$),
      takeUntilDestroyed(this.destroyRef)
    ).subscribe({
      next: () => {
        const origin = this.deleteOrigin;

        this.deletingActionId = null;
        this.confirmDeleteActionId = null;
        this.deleteError = null;
        this.deleteConflict = false;
        this.deleteOrigin = 'card';
        this.activeModal = null;

        this.unlockBodyScroll();

        this.loadActions();
        this.loadProgressMetrics();

        this.restoreDeleteFocus(actionId, origin, true);
      },
      error: (error: unknown) => {
        this.deletingActionId = null;

        if (!this.canDeleteAction) {
          this.cancelDelete();
          return;
        }

        if (
          error instanceof HttpErrorResponse &&
          error.status === 409 &&
          error.error?.detail ===
            'Improvement action linked to an AI recommendation cannot be deleted'
        ) {
          this.deleteConflict = true;
          this.deleteError =
            'La acción está vinculada a una recomendación IA. ' +
            'Para conservar su trazabilidad, no puede eliminarse. ' +
            'Puedes cambiar su estado a Cancelada desde la edición.';

          this.focusDeleteConflictClose(actionId);

          return;
        }

        this.deleteError =
          'No se pudo eliminar la acción de mejora. Inténtalo nuevamente.';
      }
    });
  }

}
