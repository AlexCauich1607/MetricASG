import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metric_asg/core/network/api_exception.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/features/evaluation/data/evaluation_repository.dart';
import 'package:metric_asg/features/evaluation/models/evaluation_models.dart';
import 'package:metric_asg/features/evaluation/presentation/evaluation_controller.dart';

import '../fixtures/api_fixtures.dart';

class _FakeEvaluationGateway implements EvaluationGateway {
  _FakeEvaluationGateway({this.initialDraft});

  final EvaluationDraft? initialDraft;
  final List<Map<int, int>> savedPayloads = [];
  final List<Map<int, int>> submittedPayloads = [];

  Completer<EvaluationDraftSaveResult>? nextSaveCompleter;
  bool failNextSave = false;
  int submitCount = 0;

  @override
  Future<EvaluationStructure> getStructure({CancelToken? cancelToken}) async {
    return EvaluationStructure.fromJson(fixtureEvaluationStructureJson);
  }

  @override
  Future<EvaluationDraft?> getDraft(
    int companyId, {
    CancelToken? cancelToken,
  }) async {
    return initialDraft;
  }

  @override
  Future<EvaluationDraftSaveResult> saveDraft({
    required int companyId,
    required Map<int, int> responses,
  }) async {
    savedPayloads.add(Map<int, int>.from(responses));
    if (failNextSave) {
      failNextSave = false;
      throw const ApiException(
        statusCode: 409,
        message: 'Conflicto de borrador',
      );
    }
    final completer = nextSaveCompleter;
    if (completer != null) {
      nextSaveCompleter = null;
      return completer.future;
    }
    return const EvaluationDraftSaveResult(evaluationId: 99, status: 'DRAFT');
  }

  @override
  Future<EvaluationSubmitResult> submitEvaluation({
    required int companyId,
    required Map<int, int> responses,
  }) async {
    submitCount++;
    submittedPayloads.add(Map<int, int>.from(responses));
    return const EvaluationSubmitResult(
      evaluationId: 99,
      globalScore: 9.0,
      globalMaturityLevelId: 2,
      status: 'COMPLETED',
    );
  }
}

void main() {
  group('EvaluationController autosave integrity & concurrency regressions', () {
    test(
      'always sends full accumulated response map and gates evidence until saved',
      () async {
        final gateway = _FakeEvaluationGateway(
          initialDraft: const EvaluationDraft(
            evaluationId: 55,
            status: 'DRAFT',
            responses: [
              EvaluationDraftResponseItem(
                indicatorId: 101,
                indicatorAnswerId: 1001,
              ),
            ],
          ),
        );

        final controller = EvaluationController(
          gateway: gateway,
          companyId: 10,
          role: CompanyRole.asgManager,
          debounceDuration: Duration.zero,
        );

        await controller.load();

        expect(controller.state.evaluationId, 55);
        expect(
          controller.state.canEditEvidenceFor(101, canEditRole: true),
          isTrue,
        );
        expect(
          controller.state.canEditEvidenceFor(102, canEditRole: true),
          isFalse,
        );

        // Seleccionar respuesta en el indicador 102
        controller.selectAnswer(102, 1003);
        expect(controller.state.autosaveStatus, AutosaveStatus.pending);
        expect(
          controller.state.canEditEvidenceFor(102, canEditRole: true),
          isFalse,
        );
        expect(controller.state.requiresExitConfirmation, isTrue);

        await controller.flushSaveDraft();

        expect(gateway.savedPayloads.length, 1);
        // CRÍTICO: debe incluir tanto 101 como 102 para no eliminar 101 ni sus evidencias
        expect(gateway.savedPayloads.single, {101: 1001, 102: 1003});
        expect(controller.state.autosaveStatus, AutosaveStatus.saved);
        expect(
          controller.state.canEditEvidenceFor(102, canEditRole: true),
          isTrue,
        );
        expect(controller.state.requiresExitConfirmation, isFalse);

        controller.dispose();
      },
    );

    test(
      'serializes autosave and re-saves newer local revision changed during in-flight save',
      () async {
        final gateway = _FakeEvaluationGateway();
        final controller = EvaluationController(
          gateway: gateway,
          companyId: 10,
          role: CompanyRole.asgManager,
          debounceDuration: const Duration(hours: 1),
        );

        await controller.load();

        final firstSaveCompleter = Completer<EvaluationDraftSaveResult>();
        gateway.nextSaveCompleter = firstSaveCompleter;

        controller.selectAnswer(101, 1001);
        final saveFuture = controller.flushSaveDraft();

        // Mientras la primera petición sigue en vuelo, el usuario cambia a 1002 y responde 102
        expect(controller.state.autosaveStatus, AutosaveStatus.saving);
        controller.selectAnswer(101, 1002);
        controller.selectAnswer(102, 1003);

        // Intentar flush concurrente solo encola, no dispara segunda llamada en paralelo
        unawaited(controller.flushSaveDraft());
        expect(gateway.savedPayloads.length, 1);
        expect(gateway.savedPayloads.first, {101: 1001});

        firstSaveCompleter.complete(
          const EvaluationDraftSaveResult(evaluationId: 88, status: 'DRAFT'),
        );
        await saveFuture;

        expect(gateway.savedPayloads.length, 2);
        expect(gateway.savedPayloads[1], {101: 1002, 102: 1003});
        expect(controller.state.autosaveStatus, AutosaveStatus.saved);
        expect(controller.state.savedResponses, {101: 1002, 102: 1003});

        controller.dispose();
      },
    );

    test(
      'blocks submit on autosave error, incomplete responses, and prevents double submit',
      () async {
        final gateway = _FakeEvaluationGateway();
        final controller = EvaluationController(
          gateway: gateway,
          companyId: 10,
          role: CompanyRole.asgManager,
          debounceDuration: const Duration(hours: 1),
        );
        await controller.load();

        // Incompleta -> bloqueada
        controller.selectAnswer(101, 1001);
        expect(await controller.submit(), isNull);
        expect(gateway.submitCount, 0);

        // Error de guardado -> bloqueada
        controller.selectAnswer(102, 1003);
        gateway.failNextSave = true;
        await controller.flushSaveDraft();
        expect(controller.state.autosaveStatus, AutosaveStatus.error);
        expect(controller.state.requiresExitConfirmation, isTrue);
        expect(await controller.submit(), isNull);
        expect(gateway.submitCount, 0);

        // Reintentar guardado y enviar dos veces concurrentemente -> solo 1 envío
        expect(await controller.retrySaveDraft(), isTrue);
        final results = await Future.wait([
          controller.submit(),
          controller.submit(),
        ]);
        expect(gateway.submitCount, 1);
        expect(results.whereType<EvaluationSubmitResult>().length, 1);

        controller.dispose();
      },
    );

    test('invalidates evaluation when company context changes', () async {
      final gateway = _FakeEvaluationGateway();
      final controller = EvaluationController(
        gateway: gateway,
        companyId: 10,
        role: CompanyRole.asgManager,
      );
      await controller.load();

      controller.onCompanyContextChanged(20, CompanyRole.companyAdmin);

      expect(controller.state.companyContextInvalidated, isTrue);
      expect(
        controller.state.canEditEvidenceFor(101, canEditRole: true),
        isFalse,
      );
      expect(await controller.submit(), isNull);

      controller.dispose();
    });

    test(
      'BUG-MOB-003: automatically recovers failed offline draft via bounded retry, navigation, and app resume without re-answering',
      () async {
        final gateway = _FakeEvaluationGateway();
        final controller = EvaluationController(
          gateway: gateway,
          companyId: 10,
          role: CompanyRole.asgManager,
          debounceDuration: Duration.zero,
          recoveryDelays: const [Duration(milliseconds: 25)],
        );
        await controller.load();

        gateway.failNextSave = true;
        controller.selectAnswer(101, 1001);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(controller.state.autosaveStatus, AutosaveStatus.error);
        expect(controller.state.savedCount, 0);
        expect(controller.state.answeredCount, 1);

        // El reintento acotado automático guarda sin requerir tocar respuesta otra vez.
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(controller.state.autosaveStatus, AutosaveStatus.saved);
        expect(controller.state.savedCount, 1);

        // Ahora falla y se agota reintento automático; volver a primer plano recupera.
        final exhaustedController = EvaluationController(
          gateway: gateway,
          companyId: 10,
          role: CompanyRole.asgManager,
          debounceDuration: const Duration(hours: 1),
          recoveryDelays: const [],
        );
        await exhaustedController.load();

        gateway.failNextSave = true;
        exhaustedController.selectAnswer(101, 1001);
        expect(await exhaustedController.flushSaveDraft(), isFalse);
        expect(exhaustedController.state.autosaveStatus, AutosaveStatus.error);

        await exhaustedController.onAppResumed();
        expect(exhaustedController.state.autosaveStatus, AutosaveStatus.saved);
        expect(exhaustedController.state.hasUnsavedChanges, isFalse);

        // Navegar entre preguntas también dispara recuperación si quedó pendiente/error.
        gateway.failNextSave = true;
        exhaustedController.selectAnswer(102, 1003);
        expect(await exhaustedController.flushSaveDraft(), isFalse);
        exhaustedController.nextQuestion();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(exhaustedController.state.autosaveStatus, AutosaveStatus.saved);

        exhaustedController.dispose();
        controller.dispose();
      },
    );
  });
}
