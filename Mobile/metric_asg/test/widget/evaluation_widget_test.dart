import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/features/evaluation/data/evaluation_repository.dart';
import 'package:metric_asg/features/evaluation/models/evaluation_models.dart';
import 'package:metric_asg/features/evaluation/presentation/evaluation_controller.dart';
import 'package:metric_asg/features/evaluation/presentation/evaluation_screen.dart';

import '../fixtures/api_fixtures.dart';

class _WidgetEvalGateway implements EvaluationGateway {
  @override
  Future<EvaluationDraft?> getDraft(
    int companyId, {
    CancelToken? cancelToken,
  }) async {
    return null;
  }

  @override
  Future<EvaluationStructure> getStructure({CancelToken? cancelToken}) async {
    return EvaluationStructure.fromJson(fixtureEvaluationStructureJson);
  }

  @override
  Future<EvaluationDraftSaveResult> saveDraft({
    required int companyId,
    required Map<int, int> responses,
  }) async {
    return const EvaluationDraftSaveResult(evaluationId: 77, status: 'DRAFT');
  }

  @override
  Future<EvaluationSubmitResult> submitEvaluation({
    required int companyId,
    required Map<int, int> responses,
  }) async {
    return const EvaluationSubmitResult(
      evaluationId: 77,
      globalScore: 9.0,
      globalMaturityLevelId: 2,
      status: 'COMPLETED',
    );
  }
}

class _EvalTestCompanyNotifier extends CompanyContextNotifier {
  _EvalTestCompanyNotifier(super.ref, CompanyContextState initial) {
    state = initial;
  }

  @override
  Future<void> loadMemberships({int? preferredCompanyId}) async {}
}

void main() {
  testWidgets(
    'EvaluationScreen renders questions, selects answer, and prompts safe exit when unsaved',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final gateway = _WidgetEvalGateway();
      final membership = UserCompanyMembership(
        membershipId: 1,
        companyId: 10,
        companyName: 'Plenumsoft',
        role: CompanyRole.asgManager,
        joinedAt: DateTime(2026, 1, 1),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
            companyContextProvider.overrideWith(
              (ref) => _EvalTestCompanyNotifier(
                ref,
                CompanyContextState(
                  memberships: [membership],
                  selectedCompanyId: 10,
                ),
              ),
            ),
            evaluationRepositoryProvider.overrideWithValue(gateway),
            evaluationControllerProvider.overrideWith((ref) {
              final controller = EvaluationController(
                gateway: gateway,
                companyId: 10,
                role: CompanyRole.asgManager,
                debounceDuration: const Duration(hours: 1),
              );
              controller.load();
              return controller;
            }),
          ],
          child: MaterialApp(
            theme: buildAsgTheme(),
            home: const EvaluationScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Pregunta 1 de 2'), findsOneWidget);
      expect(
        find.text('¿La empresa mide su consumo eléctrico mensual?'),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('Se mide y audita mensualmente'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Se mide y audita mensualmente'));
      await tester.pump();

      expect(find.text('Pendiente'), findsOneWidget);
      expect(find.text('1/2 respondidas'), findsOneWidget);

      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();

      expect(find.text('Cambios pendientes'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
