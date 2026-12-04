import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../../evaluation/presentation/evaluation_controller.dart';
import '../models/evaluation_evidence.dart';
import 'camera_capture_service.dart';
import 'evidence_repository.dart';

enum CameraRecoveryOutcomeType { uploaded, restoredPositionOnly, warning }

class CameraRecoveryOutcome {
  const CameraRecoveryOutcome._(this.type, [this.message]);

  const CameraRecoveryOutcome.uploaded()
    : this._(
        CameraRecoveryOutcomeType.uploaded,
        'Fotografía recuperada y subida automáticamente.',
      );

  const CameraRecoveryOutcome.restoredPositionOnly()
    : this._(CameraRecoveryOutcomeType.restoredPositionOnly);

  const CameraRecoveryOutcome.warning(String message)
    : this._(CameraRecoveryOutcomeType.warning, message);

  final CameraRecoveryOutcomeType type;
  final String? message;
}

final cameraRecoveryCoordinatorProvider = Provider<CameraRecoveryCoordinator>((
  ref,
) {
  return CameraRecoveryCoordinator(ref);
});

class CameraRecoveryCoordinator {
  CameraRecoveryCoordinator(this._ref);

  final Ref _ref;
  bool _coldStartChecked = false;
  bool _evaluationRecovering = false;

  Future<bool> prepareColdStartEvaluationResume() async {
    if (_coldStartChecked) return false;

    final auth = _ref.read(authStateProvider);
    final company = _ref.read(companyContextProvider);
    if (!auth.isAuthenticated || company.loading) {
      return false;
    }

    _coldStartChecked = true;
    final store = _ref.read(pendingCameraCaptureStoreProvider);
    final pending = store.readValid();
    if (pending == null) return false;

    if (auth.user?.id != pending.userId ||
        !company.memberships.any((m) => m.companyId == pending.companyId)) {
      await store.clear();
      return false;
    }

    if (company.selectedCompanyId != pending.companyId) {
      await _ref
          .read(companyContextProvider.notifier)
          .selectCompany(pending.companyId);
    }
    return true;
  }

  Future<CameraRecoveryOutcome?> recoverInEvaluation({
    required EvaluationController controller,
    required EvaluationState currentState,
  }) async {
    if (_evaluationRecovering) return null;
    _evaluationRecovering = true;

    try {
      final store = _ref.read(pendingCameraCaptureStoreProvider);
      final pending = store.readValid();
      if (pending == null) return null;

      final auth = _ref.read(authStateProvider);
      final state = currentState;
      if (!auth.isAuthenticated ||
          auth.user?.id != pending.userId ||
          state.companyId != pending.companyId ||
          state.companyContextInvalidated ||
          state.structure == null) {
        await store.clear();
        return null;
      }

      controller.goToQuestion(pending.ambitIndex, pending.questionIndex);

      final lost =
          await _ref.read(imagePickerGatewayProvider).retrieveLostImage();
      await store.clear();

      if (lost.errorMessage != null) {
        return CameraRecoveryOutcome.warning(lost.errorMessage!);
      }

      final file = lost.file;
      if (file == null) {
        return const CameraRecoveryOutcome.restoredPositionOnly();
      }

      final evaluationId = currentState.evaluationId ?? pending.evaluationId;
      final hasSavedAnswer =
          currentState.savedResponses[pending.indicatorId] != null;

      if (evaluationId == null || !hasSavedAnswer) {
        return const CameraRecoveryOutcome.warning(
          'Se restauró el indicador, pero debes tener la respuesta guardada para adjuntar la fotografía.',
        );
      }

      final sizeBytes = await file.length();
      final validationError = EvidenceValidator.validateFileMetadata(
        filename: file.name,
        sizeBytes: sizeBytes,
      );
      if (validationError != null) {
        return CameraRecoveryOutcome.warning(validationError);
      }

      controller.setEvidenceOperationPending(true);
      try {
        await _ref
            .read(evidenceRepositoryProvider)
            .uploadFileEvidence(
              evaluationId: evaluationId,
              indicatorId: pending.indicatorId,
              filePath: file.path,
              fileName: file.name,
            );
        _ref
            .read(recoveredEvidenceTickProvider(pending.indicatorId).notifier)
            .state++;
        return const CameraRecoveryOutcome.uploaded();
      } on ApiException catch (e) {
        return CameraRecoveryOutcome.warning(e.message);
      } finally {
        controller.setEvidenceOperationPending(false);
      }
    } finally {
      _evaluationRecovering = false;
    }
  }
}
