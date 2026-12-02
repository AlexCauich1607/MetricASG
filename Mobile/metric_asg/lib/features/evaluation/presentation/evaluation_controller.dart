import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/session/company_context.dart';
import '../data/evaluation_repository.dart';
import '../models/evaluation_models.dart';

enum AutosaveStatus { idle, pending, saving, saved, error }

class EvaluationState {
  const EvaluationState({
    this.loading = true,
    this.loadErrorMessage,
    this.structure,
    this.evaluationId,
    this.companyId,
    this.companyContextInvalidated = false,
    this.responses = const {},
    this.savedResponses = const {},
    this.localRevision = 0,
    this.savedRevision = 0,
    this.ambitIndex = 0,
    this.questionIndex = 0,
    this.autosaveStatus = AutosaveStatus.idle,
    this.autosaveErrorMessage,
    this.submitting = false,
    this.submitErrorMessage,
    this.submitted = false,
    this.evidenceOperationPending = false,
  });

  final bool loading;
  final String? loadErrorMessage;
  final EvaluationStructure? structure;
  final int? evaluationId;
  final int? companyId;
  final bool companyContextInvalidated;
  final Map<int, int> responses;
  final Map<int, int> savedResponses;
  final int localRevision;
  final int savedRevision;
  final int ambitIndex;
  final int questionIndex;
  final AutosaveStatus autosaveStatus;
  final String? autosaveErrorMessage;
  final bool submitting;
  final String? submitErrorMessage;
  final bool submitted;
  final bool evidenceOperationPending;

  EvaluationAmbit? get currentAmbit {
    final s = structure;
    if (s == null || ambitIndex < 0 || ambitIndex >= s.ambits.length) {
      return null;
    }
    return s.ambits[ambitIndex];
  }

  EvaluationIndicator? get currentIndicator {
    final ambit = currentAmbit;
    if (ambit == null ||
        questionIndex < 0 ||
        questionIndex >= ambit.indicators.length) {
      return null;
    }
    return ambit.indicators[questionIndex];
  }

  EvaluationComponent? get currentComponent {
    final ambit = currentAmbit;
    final indicator = currentIndicator;
    if (ambit == null || indicator?.componentId == null) {
      return null;
    }
    for (final c in ambit.components) {
      if (c.id == indicator!.componentId) {
        return c;
      }
    }
    return null;
  }

  int get totalQuestions => structure?.totalIndicators ?? 0;
  int get answeredCount => responses.length;
  int get savedCount => savedResponses.length;

  int get currentQuestionNumber {
    final s = structure;
    if (s == null || currentIndicator == null) return 0;
    var count = 0;
    for (var i = 0; i < ambitIndex; i++) {
      count += s.ambits[i].indicators.length;
    }
    return count + questionIndex + 1;
  }

  bool get hasUnsavedChanges {
    if (localRevision != savedRevision) return true;
    if (responses.length != savedResponses.length) return true;
    for (final entry in responses.entries) {
      if (savedResponses[entry.key] != entry.value) {
        return true;
      }
    }
    return false;
  }

  bool get hasPrevious {
    final s = structure;
    if (s == null) return false;
    return _findAdjacent(s.ambits, ambitIndex, questionIndex, -1) != null;
  }

  bool get hasNext {
    final s = structure;
    if (s == null) return false;
    return _findAdjacent(s.ambits, ambitIndex, questionIndex, 1) != null;
  }

  bool canEditEvidenceFor(int indicatorId, {required bool canEditRole}) {
    if (!canEditRole ||
        companyContextInvalidated ||
        loading ||
        loadErrorMessage != null ||
        evaluationId == null ||
        submitting) {
      return false;
    }
    final selected = responses[indicatorId];
    final saved = savedResponses[indicatorId];
    return selected != null &&
        selected == saved &&
        autosaveStatus == AutosaveStatus.saved;
  }

  bool get requiresExitConfirmation {
    if (submitted) return false;
    return hasUnsavedChanges ||
        autosaveStatus == AutosaveStatus.pending ||
        autosaveStatus == AutosaveStatus.saving ||
        autosaveStatus == AutosaveStatus.error;
  }

  static (int, int)? _findAdjacent(
    List<EvaluationAmbit> ambits,
    int ambitIndex,
    int questionIndex,
    int direction,
  ) {
    if (ambitIndex < 0 || ambitIndex >= ambits.length) return null;
    final current = ambits[ambitIndex];
    final nextQ = questionIndex + direction;
    if (nextQ >= 0 && nextQ < current.indicators.length) {
      return (ambitIndex, nextQ);
    }
    for (
      var i = ambitIndex + direction;
      i >= 0 && i < ambits.length;
      i += direction
    ) {
      final count = ambits[i].indicators.length;
      if (count > 0) {
        return (i, direction > 0 ? 0 : count - 1);
      }
    }
    return null;
  }

  EvaluationState copyWith({
    bool? loading,
    String? loadErrorMessage,
    bool clearLoadError = false,
    EvaluationStructure? structure,
    int? evaluationId,
    int? companyId,
    bool? companyContextInvalidated,
    Map<int, int>? responses,
    Map<int, int>? savedResponses,
    int? localRevision,
    int? savedRevision,
    int? ambitIndex,
    int? questionIndex,
    AutosaveStatus? autosaveStatus,
    String? autosaveErrorMessage,
    bool clearAutosaveError = false,
    bool? submitting,
    String? submitErrorMessage,
    bool clearSubmitError = false,
    bool? submitted,
    bool? evidenceOperationPending,
  }) {
    return EvaluationState(
      loading: loading ?? this.loading,
      loadErrorMessage:
          clearLoadError ? null : (loadErrorMessage ?? this.loadErrorMessage),
      structure: structure ?? this.structure,
      evaluationId: evaluationId ?? this.evaluationId,
      companyId: companyId ?? this.companyId,
      companyContextInvalidated:
          companyContextInvalidated ?? this.companyContextInvalidated,
      responses: responses ?? this.responses,
      savedResponses: savedResponses ?? this.savedResponses,
      localRevision: localRevision ?? this.localRevision,
      savedRevision: savedRevision ?? this.savedRevision,
      ambitIndex: ambitIndex ?? this.ambitIndex,
      questionIndex: questionIndex ?? this.questionIndex,
      autosaveStatus: autosaveStatus ?? this.autosaveStatus,
      autosaveErrorMessage:
          clearAutosaveError
              ? null
              : (autosaveErrorMessage ?? this.autosaveErrorMessage),
      submitting: submitting ?? this.submitting,
      submitErrorMessage:
          clearSubmitError
              ? null
              : (submitErrorMessage ?? this.submitErrorMessage),
      submitted: submitted ?? this.submitted,
      evidenceOperationPending:
          evidenceOperationPending ?? this.evidenceOperationPending,
    );
  }
}

final evaluationControllerProvider = StateNotifierProvider.autoDispose<
  EvaluationController,
  EvaluationState
>((ref) {
  final companyState = ref.read(companyContextProvider);
  final gateway = ref.watch(evaluationRepositoryProvider);
  final controller = EvaluationController(
    gateway: gateway,
    companyId: companyState.selectedCompanyId,
    role: companyState.selectedRole,
    onLockCompanySwitch: (locked) {
      // Se pospone al microtask para no mutar otro provider dentro del ciclo build.
      Future.microtask(() {
        ref.read(companyContextProvider.notifier).setLockedByEvaluation(locked);
      });
    },
  );

  ref.listen<CompanyContextState>(companyContextProvider, (previous, next) {
    controller.onCompanyContextChanged(
      next.selectedCompanyId,
      next.selectedRole,
    );
  });

  controller.load();
  return controller;
});

class EvaluationController extends StateNotifier<EvaluationState> {
  EvaluationController({
    required EvaluationGateway gateway,
    required int? companyId,
    required CompanyRole? role,
    this.debounceDuration = const Duration(milliseconds: 800),
    this.recoveryDelays = const [
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
    ],
    this.onLockCompanySwitch,
  }) : _gateway = gateway,
       _role = role,
       super(EvaluationState(companyId: companyId));

  final EvaluationGateway _gateway;
  final Duration debounceDuration;
  final List<Duration> recoveryDelays;
  final void Function(bool locked)? onLockCompanySwitch;

  CompanyRole? _role;
  Timer? _debounceTimer;
  Timer? _recoveryTimer;
  int _autoRecoveryAttempts = 0;
  bool _savingDraft = false;
  bool _saveQueued = false;
  bool _submitLock = false;
  bool _disposed = false;

  Future<void> load() async {
    final companyId = state.companyId;
    if (companyId == null) {
      state = state.copyWith(
        loading: false,
        loadErrorMessage: 'No hay una empresa seleccionada.',
      );
      return;
    }

    onLockCompanySwitch?.call(true);
    state = state.copyWith(loading: true, clearLoadError: true);

    try {
      final structure = await _gateway.getStructure();
      if (_disposed || state.companyContextInvalidated) return;

      EvaluationDraft? draft;
      if (_role?.canEditDraft ?? false) {
        draft = await _gateway.getDraft(companyId);
      }
      if (_disposed || state.companyContextInvalidated) return;

      final validIndicatorAnswers = <int, Set<int>>{};
      for (final ambit in structure.ambits) {
        for (final indicator in ambit.indicators) {
          validIndicatorAnswers[indicator.id] =
              indicator.answers.map((a) => a.id).toSet();
        }
      }

      final restored = <int, int>{};
      for (final item
          in draft?.responses ?? const <EvaluationDraftResponseItem>[]) {
        final validAnswers = validIndicatorAnswers[item.indicatorId];
        if (validAnswers != null &&
            validAnswers.contains(item.indicatorAnswerId) &&
            !restored.containsKey(item.indicatorId)) {
          restored[item.indicatorId] = item.indicatorAnswerId;
        }
      }

      var firstAmbit = 0;
      for (var i = 0; i < structure.ambits.length; i++) {
        if (structure.ambits[i].indicators.isNotEmpty) {
          firstAmbit = i;
          break;
        }
      }

      state = state.copyWith(
        loading: false,
        structure: structure,
        evaluationId: draft?.evaluationId,
        responses: Map.unmodifiable(restored),
        savedResponses: Map.unmodifiable(restored),
        localRevision: 0,
        savedRevision: 0,
        ambitIndex: firstAmbit,
        questionIndex: 0,
        autosaveStatus:
            draft != null ? AutosaveStatus.saved : AutosaveStatus.idle,
      );
    } on ApiException catch (e) {
      if (_disposed || e.isCancelled) return;
      state = state.copyWith(loading: false, loadErrorMessage: e.message);
    } catch (_) {
      if (_disposed) return;
      state = state.copyWith(
        loading: false,
        loadErrorMessage: 'No fue posible cargar la evaluación.',
      );
    }
  }

  void onCompanyContextChanged(int? newCompanyId, CompanyRole? newRole) {
    _role = newRole;
    if (state.companyId != null && newCompanyId != state.companyId) {
      _debounceTimer?.cancel();
      _recoveryTimer?.cancel();
      _saveQueued = false;
      state = state.copyWith(
        companyContextInvalidated: true,
        loadErrorMessage:
            'El contexto empresarial cambió. Vuelve al inicio para continuar.',
      );
    }
  }

  void setEvidenceOperationPending(bool pending) {
    if (_disposed) return;
    state = state.copyWith(evidenceOperationPending: pending);
  }

  void selectAnswer(int indicatorId, int answerId) {
    if (!(_role?.canEditDraft ?? false) ||
        state.companyContextInvalidated ||
        state.loading ||
        state.loadErrorMessage != null ||
        state.submitting ||
        state.evidenceOperationPending) {
      return;
    }

    if (state.responses[indicatorId] == answerId) {
      return;
    }

    final updated = Map<int, int>.from(state.responses);
    updated[indicatorId] = answerId;
    final nextRevision = state.localRevision + 1;
    _recoveryTimer?.cancel();
    _autoRecoveryAttempts = 0;

    state = state.copyWith(
      responses: Map.unmodifiable(updated),
      localRevision: nextRevision,
      autosaveStatus: AutosaveStatus.pending,
      clearAutosaveError: true,
      clearSubmitError: true,
    );

    _scheduleDebouncedSave();
  }

  void _scheduleDebouncedSave() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounceDuration, () {
      flushSaveDraft();
    });
  }

  Future<bool> flushSaveDraft() async {
    _debounceTimer?.cancel();
    if (!(_role?.canEditDraft ?? false) ||
        state.companyContextInvalidated ||
        state.companyId == null) {
      return false;
    }

    if (_savingDraft) {
      _saveQueued = true;
      return false;
    }

    if (!state.hasUnsavedChanges &&
        state.autosaveStatus != AutosaveStatus.error) {
      return true;
    }

    return _performSerializedSave();
  }

  Future<bool> _performSerializedSave() async {
    final companyId = state.companyId;
    if (companyId == null || state.companyContextInvalidated) {
      return false;
    }

    _savingDraft = true;
    _saveQueued = false;

    final snapshotResponses = Map<int, int>.from(state.responses);
    final snapshotRevision = state.localRevision;

    state = state.copyWith(
      autosaveStatus: AutosaveStatus.saving,
      clearAutosaveError: true,
    );

    try {
      final result = await _gateway.saveDraft(
        companyId: companyId,
        responses: snapshotResponses,
      );

      if (_disposed || state.companyContextInvalidated) {
        return false;
      }

      final hasNewerChanges =
          _saveQueued || state.localRevision > snapshotRevision;

      state = state.copyWith(
        evaluationId: result.evaluationId,
        savedResponses: Map.unmodifiable(snapshotResponses),
        savedRevision: snapshotRevision,
        autosaveStatus:
            hasNewerChanges ? AutosaveStatus.pending : AutosaveStatus.saved,
      );

      _savingDraft = false;
      _autoRecoveryAttempts = 0;
      _recoveryTimer?.cancel();
      if (hasNewerChanges) {
        return _performSerializedSave();
      }
      return true;
    } on ApiException catch (e) {
      _savingDraft = false;
      if (_disposed || state.companyContextInvalidated) {
        return false;
      }
      state = state.copyWith(
        autosaveStatus: AutosaveStatus.error,
        autosaveErrorMessage: e.message,
      );
      _scheduleAutoRecovery();
      return false;
    } catch (_) {
      _savingDraft = false;
      if (_disposed || state.companyContextInvalidated) {
        return false;
      }
      state = state.copyWith(
        autosaveStatus: AutosaveStatus.error,
        autosaveErrorMessage: 'No fue posible guardar el borrador.',
      );
      _scheduleAutoRecovery();
      return false;
    }
  }

  void _scheduleAutoRecovery() {
    if (_disposed ||
        state.companyContextInvalidated ||
        !(_role?.canEditDraft ?? false) ||
        _autoRecoveryAttempts >= recoveryDelays.length) {
      return;
    }
    _recoveryTimer?.cancel();
    final delay = recoveryDelays[_autoRecoveryAttempts];
    _autoRecoveryAttempts++;
    _recoveryTimer = Timer(delay, () {
      if (_disposed || state.companyContextInvalidated) return;
      if (state.hasUnsavedChanges ||
          state.autosaveStatus == AutosaveStatus.error) {
        unawaited(flushSaveDraft());
      }
    });
  }

  Future<bool> retrySaveDraft() {
    _recoveryTimer?.cancel();
    _autoRecoveryAttempts = 0;
    return flushSaveDraft();
  }

  Future<void> onAppResumed() async {
    if (_disposed ||
        state.companyContextInvalidated ||
        !(_role?.canEditDraft ?? false)) {
      return;
    }
    if (state.hasUnsavedChanges ||
        state.autosaveStatus == AutosaveStatus.error) {
      _recoveryTimer?.cancel();
      _autoRecoveryAttempts = 0;
      await flushSaveDraft();
    }
  }

  void _flushPendingOnNavigation() {
    if (!(_role?.canEditDraft ?? false) || state.companyContextInvalidated) {
      return;
    }
    if (state.hasUnsavedChanges ||
        state.autosaveStatus == AutosaveStatus.error) {
      unawaited(flushSaveDraft());
    }
  }

  void nextQuestion() {
    if (state.evidenceOperationPending || state.submitting) return;
    final s = state.structure;
    if (s == null) return;
    final target = EvaluationState._findAdjacent(
      s.ambits,
      state.ambitIndex,
      state.questionIndex,
      1,
    );
    if (target != null) {
      state = state.copyWith(ambitIndex: target.$1, questionIndex: target.$2);
      _flushPendingOnNavigation();
    }
  }

  void previousQuestion() {
    if (state.evidenceOperationPending || state.submitting) return;
    final s = state.structure;
    if (s == null) return;
    final target = EvaluationState._findAdjacent(
      s.ambits,
      state.ambitIndex,
      state.questionIndex,
      -1,
    );
    if (target != null) {
      state = state.copyWith(ambitIndex: target.$1, questionIndex: target.$2);
      _flushPendingOnNavigation();
    }
  }

  void goToAmbit(int ambitIndex) {
    if (state.evidenceOperationPending || state.submitting) return;
    final s = state.structure;
    if (s == null || ambitIndex < 0 || ambitIndex >= s.ambits.length) return;
    if (s.ambits[ambitIndex].indicators.isEmpty) return;
    state = state.copyWith(ambitIndex: ambitIndex, questionIndex: 0);
    _flushPendingOnNavigation();
  }

  void goToQuestion(int ambitIndex, int questionIndex) {
    if (state.evidenceOperationPending || state.submitting) return;
    final s = state.structure;
    if (s == null || ambitIndex < 0 || ambitIndex >= s.ambits.length) return;
    final indicators = s.ambits[ambitIndex].indicators;
    if (indicators.isEmpty) return;
    final safeQuestion = questionIndex.clamp(0, indicators.length - 1);
    state = state.copyWith(ambitIndex: ambitIndex, questionIndex: safeQuestion);
    _flushPendingOnNavigation();
  }

  Future<EvaluationSubmitResult?> submit() async {
    if (_submitLock ||
        state.submitting ||
        state.submitted ||
        !(_role?.canSubmitEvaluation ?? false) ||
        state.companyContextInvalidated ||
        state.loading ||
        state.loadErrorMessage != null ||
        state.evidenceOperationPending) {
      return null;
    }

    final companyId = state.companyId;
    if (companyId == null) return null;

    if (state.responses.length != state.totalQuestions) {
      state = state.copyWith(
        submitErrorMessage:
            'Debes responder todos los indicadores antes de finalizar.',
      );
      return null;
    }

    if (state.autosaveStatus == AutosaveStatus.error) {
      state = state.copyWith(
        submitErrorMessage:
            'Resuelve o reintenta el guardado del borrador antes de finalizar.',
      );
      return null;
    }

    _submitLock = true;
    state = state.copyWith(submitting: true, clearSubmitError: true);

    try {
      // Garantiza que cualquier cambio pendiente termine de serializarse antes de enviar.
      if (state.hasUnsavedChanges || _savingDraft) {
        while (_savingDraft) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        if (state.hasUnsavedChanges) {
          final savedOk = await flushSaveDraft();
          if (!savedOk) {
            state = state.copyWith(
              submitting: false,
              submitErrorMessage:
                  'No se pudo confirmar el borrador previo al envío.',
            );
            return null;
          }
        }
      }

      final result = await _gateway.submitEvaluation(
        companyId: companyId,
        responses: Map<int, int>.from(state.responses),
      );

      if (_disposed || state.companyContextInvalidated) return null;

      state = state.copyWith(
        submitting: false,
        submitted: true,
        evaluationId: result.evaluationId,
      );
      onLockCompanySwitch?.call(false);
      return result;
    } on ApiException catch (e) {
      if (_disposed) return null;
      state = state.copyWith(submitting: false, submitErrorMessage: e.message);
      return null;
    } catch (_) {
      if (_disposed) return null;
      state = state.copyWith(
        submitting: false,
        submitErrorMessage: 'No fue posible enviar la evaluación.',
      );
      return null;
    } finally {
      _submitLock = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    _recoveryTimer?.cancel();
    onLockCompanySwitch?.call(false);
    super.dispose();
  }
}
