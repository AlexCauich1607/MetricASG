import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/app/theme/asg_tokens.dart';
import 'package:metric_asg/core/network/api_exception.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/core/widgets/asg_design_system.dart';
import 'package:metric_asg/features/evaluation/data/evaluation_repository.dart';
import 'package:metric_asg/features/evaluation/models/evaluation_models.dart';
import 'package:metric_asg/features/evaluation/presentation/evaluation_controller.dart';
import 'package:metric_asg/features/evaluation/presentation/evaluation_screen.dart';
import 'package:metric_asg/features/evidence/presentation/indicator_evidences_panel.dart';

import '../fixtures/api_fixtures.dart';

class _TestEvalGateway implements EvaluationGateway {
  int getStructureCalls = 0;
  int getDraftCalls = 0;
  int saveDraftCalls = 0;
  int submitCalls = 0;
  Map<int, int>? lastSavedResponses;

  Completer<EvaluationStructure>? structureCompleter;
  Completer<EvaluationDraftSaveResult>? saveCompleter;
  Completer<EvaluationSubmitResult>? submitCompleter;
  Object? structureError;
  Object? saveError;
  EvaluationStructure? customStructure;
  EvaluationDraft? customDraft;

  @override
  Future<EvaluationDraft?> getDraft(
    int companyId, {
    CancelToken? cancelToken,
  }) async {
    getDraftCalls++;
    return customDraft;
  }

  @override
  Future<EvaluationStructure> getStructure({CancelToken? cancelToken}) async {
    getStructureCalls++;
    if (structureCompleter != null) {
      return structureCompleter!.future;
    }
    if (structureError != null) {
      throw structureError!;
    }
    return customStructure ??
        EvaluationStructure.fromJson(fixtureEvaluationStructureJson);
  }

  @override
  Future<EvaluationDraftSaveResult> saveDraft({
    required int companyId,
    required Map<int, int> responses,
  }) async {
    saveDraftCalls++;
    lastSavedResponses = Map<int, int>.from(responses);
    if (saveCompleter != null) {
      return saveCompleter!.future;
    }
    if (saveError != null) {
      throw saveError!;
    }
    return const EvaluationDraftSaveResult(evaluationId: 77, status: 'DRAFT');
  }

  @override
  Future<EvaluationSubmitResult> submitEvaluation({
    required int companyId,
    required Map<int, int> responses,
  }) async {
    submitCalls++;
    if (submitCompleter != null) {
      return submitCompleter!.future;
    }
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

EvaluationStructure _longTextStructure() {
  return EvaluationStructure(
    ambits: [
      EvaluationAmbit(
        id: 1,
        name: 'Ambiental',
        letter: 'A',
        color: '#37AB48',
        components: const [
          EvaluationComponent(
            id: 101,
            ambitId: 1,
            name: 'Gestión energética, eficiencia operativa y descarbonización',
            displayOrder: 1,
          ),
        ],
        indicators: const [
          EvaluationIndicator(
            id: 1001,
            componentId: 101,
            title:
                'Consumo eléctrico y monitoreo continuo de instalaciones operativas',
            question:
                '¿La empresa mide, audita y consolida mensualmente su consumo eléctrico en todas sus sedes operativas para reducir emisiones?',
            answers: [
              EvaluationIndicatorAnswer(
                id: 1,
                text:
                    'No se mide regularmente ni se cuenta con registro consolidado en las sedes',
                maturityLevelId: 1,
                maturityName: 'Básico',
              ),
              EvaluationIndicatorAnswer(
                id: 2,
                text:
                    'Se mide y audita mensualmente con metas verificables de reducción energética',
                maturityLevelId: 3,
                maturityName: 'Avanzado',
              ),
            ],
          ),
        ],
      ),
      EvaluationAmbit(
        id: 2,
        name: 'Social',
        letter: 'S',
        color: '#1565C0',
        components: const [
          EvaluationComponent(
            id: 201,
            ambitId: 2,
            name: 'Seguridad y salud laboral',
            displayOrder: 1,
          ),
        ],
        indicators: const [
          EvaluationIndicator(
            id: 2001,
            componentId: 201,
            title: 'Programa preventivo laboral',
            question:
                '¿Cuenta la organización con programa documentado de prevención de riesgos laborales?',
            answers: [
              EvaluationIndicatorAnswer(
                id: 3,
                text: 'Sí, documentado y auditado anualmente',
                maturityLevelId: 3,
                maturityName: 'Avanzado',
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

Future<EvaluationController> _pumpEvaluationScreen(
  WidgetTester tester, {
  required _TestEvalGateway gateway,
  CompanyRole role = CompanyRole.asgManager,
  Duration debounceDuration = const Duration(milliseconds: 20),
  double textScale = 1.0,
  bool autoLoad = true,
  EvaluationState? manualState,
  GoRouter? router,
}) async {
  late EvaluationController controller;
  final membership = UserCompanyMembership(
    membershipId: 1,
    companyId: 10,
    companyName: 'Corporativo Industrial Sostenible S.A.',
    role: role,
    joinedAt: DateTime.utc(2026, 1, 1),
  );

  final overrides = [
    sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
    companyContextProvider.overrideWith(
      (ref) => _EvalTestCompanyNotifier(
        ref,
        CompanyContextState(memberships: [membership], selectedCompanyId: 10),
      ),
    ),
    evaluationRepositoryProvider.overrideWithValue(gateway),
    evaluationControllerProvider.overrideWith((ref) {
      controller = EvaluationController(
        gateway: gateway,
        companyId: 10,
        role: role,
        debounceDuration: debounceDuration,
      );
      if (manualState != null) {
        controller.state = manualState;
      } else if (autoLoad) {
        controller.load();
      }
      return controller;
    }),
  ];

  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: overrides,
      child:
          router != null
              ? MaterialApp.router(
                theme: buildAsgTheme(),
                routerConfig: router,
                builder:
                    (context, child) => MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: TextScaler.linear(textScale)),
                      child: child!,
                    ),
              )
              : MaterialApp(
                theme: buildAsgTheme(),
                builder:
                    (context, child) => MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: TextScaler.linear(textScale)),
                      child: child!,
                    ),
                home: const EvaluationScreen(),
              ),
    ),
  );
  return controller;
}

void main() {
  group('M12.10.5 EvaluationScreen responsive matrix (12 combinations)', () {
    const viewports = <Size>[
      Size(320, 640),
      Size(390, 844),
      Size(753, 1205),
      Size(1205, 753),
    ];
    const scales = <double>[1.0, 1.3, 2.0];

    for (final viewport in viewports) {
      for (final scale in scales) {
        testWidgets(
          'renders EvaluationScreen cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()} with ${scale}x text scale',
          (tester) async {
            await tester.binding.setSurfaceSize(viewport);
            addTearDown(() => tester.binding.setSurfaceSize(null));

            final gateway =
                _TestEvalGateway()..customStructure = _longTextStructure();
            final controller = await _pumpEvaluationScreen(
              tester,
              gateway: gateway,
              textScale: scale,
              debounceDuration: const Duration(hours: 1),
            );
            await tester.pumpAndSettle();

            // Encabezado institucional.
            expect(find.text('EVALUACIÓN EMPRESARIAL'), findsOneWidget);
            expect(find.text('Autodiagnóstico'), findsOneWidget);
            expect(
              find.text(
                'Responde los indicadores correspondientes a tu evaluación ASG.',
              ),
              findsOneWidget,
            );

            // Geometría de tarjetas <= 1120 dp y regla de 2 regiones.
            final progressCard = find.byKey(
              const ValueKey('evaluation_progress_card'),
            );
            final questionCard = find.byKey(
              const ValueKey('evaluation_question_card'),
            );
            expect(progressCard, findsOneWidget);
            expect(questionCard, findsOneWidget);

            final progressRect = tester.getRect(progressCard);
            final questionRect = tester.getRect(questionCard);
            expect(progressRect.width, lessThanOrEqualTo(1120));
            expect(questionRect.width, lessThanOrEqualTo(1120));

            final expectTwoRegions = viewport.width == 1205 && scale < 1.8;
            if (expectTwoRegions) {
              expect(
                find.byKey(const ValueKey('evaluation_two_region_layout')),
                findsOneWidget,
              );
              expect(progressRect.right, lessThan(questionRect.left));
              expect(progressRect.top, questionRect.top);
            } else {
              expect(
                find.byKey(const ValueKey('evaluation_single_column_layout')),
                findsOneWidget,
              );
              expect(
                questionRect.top,
                greaterThanOrEqualTo(progressRect.bottom),
              );
            }

            // Sin exposición anticipada de madurez.
            expect(find.text('Básico'), findsNothing);
            expect(find.text('Avanzado'), findsNothing);

            // Opción de respuesta >= 48 dp, alcanzable por scroll y selección efectiva.
            const answerLabel =
                'Se mide y audita mensualmente con metas verificables de reducción energética';
            final answerFinder = find.text(answerLabel);
            final answerInkWell = find.ancestor(
              of: answerFinder,
              matching: find.byType(InkWell),
            );
            expect(
              tester.getSize(answerInkWell.first).height,
              greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
            );
            await tester.ensureVisible(answerFinder);
            await tester.pumpAndSettle();
            await tester.tap(answerFinder);
            await tester.pump();
            expect(controller.state.responses[1001], 2);
            expect(find.text('1/2 respondidas'), findsOneWidget);

            // Botones de navegación alcanzables y >= 48 dp.
            for (final navLabel in ['Anterior', 'Siguiente']) {
              final navFinder = find.text(navLabel);
              await tester.ensureVisible(navFinder);
              await tester.pumpAndSettle();
              final navBtn = find.ancestor(
                of: navFinder,
                matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
              );
              expect(
                tester.getSize(navBtn.first).height,
                greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
              );
            }

            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('M12.10.5 EvaluationScreen functional regressions (A-L)', () {
    testWidgets(
      'A, B & H: loads fixture evaluation, verifies answer selection callback, and hides maturity levels',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final gateway = _TestEvalGateway();
        final controller = await _pumpEvaluationScreen(
          tester,
          gateway: gateway,
        );
        await tester.pumpAndSettle();

        expect(find.text('Pregunta 1 de 2'), findsOneWidget);
        expect(find.text('0/2 respondidas'), findsOneWidget);
        expect(find.text('Básico'), findsNothing);
        expect(find.text('Avanzado'), findsNothing);

        final answerFinder = find.text('Se mide y audita mensualmente');
        await tester.ensureVisible(answerFinder);
        await tester.pumpAndSettle();
        await tester.tap(answerFinder);
        await tester.pump(const Duration(milliseconds: 40));
        await tester.pumpAndSettle();

        expect(controller.state.responses[101], 1002);
        expect(gateway.saveDraftCalls, 1);
        expect(gateway.lastSavedResponses, {101: 1002});
        expect(find.text('Guardado'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'C: preserves selected answer and current indicator across resizes without duplicating load requests',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final gateway = _TestEvalGateway();
        final controller = await _pumpEvaluationScreen(
          tester,
          gateway: gateway,
          debounceDuration: const Duration(hours: 1),
        );
        await tester.pumpAndSettle();

        expect(gateway.getStructureCalls, 1);
        expect(gateway.getDraftCalls, 1);

        final answerFinder = find.text('Se mide y audita mensualmente');
        await tester.ensureVisible(answerFinder);
        await tester.pumpAndSettle();
        await tester.tap(answerFinder);
        await tester.pump();

        // Cambiar a 1205x753 y regresar a 753x1205.
        await tester.binding.setSurfaceSize(const Size(1205, 753));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('evaluation_two_region_layout')),
          findsOneWidget,
        );
        expect(controller.state.responses[101], 1002);
        expect(controller.state.currentQuestionNumber, 1);
        expect(gateway.getStructureCalls, 1);
        expect(gateway.getDraftCalls, 1);

        await tester.binding.setSurfaceSize(const Size(753, 1205));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('evaluation_single_column_layout')),
          findsOneWidget,
        );
        expect(controller.state.responses[101], 1002);
        expect(gateway.getStructureCalls, 1);
        expect(gateway.getDraftCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'D, E & I: displays saving/saved/error autosave states, locks evidence when not persisted, and recovers on retry',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final saveCompleter = Completer<EvaluationDraftSaveResult>();
        final gateway = _TestEvalGateway()..saveCompleter = saveCompleter;
        final controller = await _pumpEvaluationScreen(
          tester,
          gateway: gateway,
          debounceDuration: const Duration(milliseconds: 10),
        );
        await tester.pumpAndSettle();

        final answerFinder = find.text('Se mide y audita mensualmente');
        await tester.ensureVisible(answerFinder);
        await tester.pumpAndSettle();
        await tester.tap(answerFinder);
        await tester.pump();
        expect(find.text('Pendiente'), findsOneWidget);

        // I: mientras no está persistida, las evidencias permanecen bloqueadas.
        final panelBeforeSave = tester.widget<IndicatorEvidencesPanel>(
          find.byType(IndicatorEvidencesPanel),
        );
        expect(panelBeforeSave.canEdit, isFalse);

        // Dispara guardado en curso.
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.text('Guardando...'), findsOneWidget);

        // E: Error de autosave y recuperación mediante Reintentar.
        saveCompleter.completeError(
          ApiException(statusCode: 500, message: 'Error al guardar borrador'),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('evaluation_autosave_error_banner')),
          findsOneWidget,
        );
        expect(find.text('Error al guardar borrador'), findsOneWidget);

        gateway.saveCompleter = null;
        final retryBtn = find.descendant(
          of: find.byKey(const ValueKey('evaluation_autosave_error_banner')),
          matching: find.text('Reintentar'),
        );
        await tester.ensureVisible(retryBtn);
        await tester.pumpAndSettle();
        await tester.tap(retryBtn);
        await tester.pumpAndSettle();

        expect(find.text('Guardado'), findsOneWidget);
        expect(controller.state.autosaveStatus, AutosaveStatus.saved);
        final panelAfterSave = tester.widget<IndicatorEvidencesPanel>(
          find.byType(IndicatorEvidencesPanel),
        );
        expect(panelAfterSave.canEdit, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'F & G: supports previous/next boundary navigation and Indicator Navigator destination selection',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final gateway = _TestEvalGateway();
        await _pumpEvaluationScreen(tester, gateway: gateway);
        await tester.pumpAndSettle();

        // F: En el primer indicador, Anterior está deshabilitado.
        final prevBtn = tester.widget<OutlinedButton>(
          find.ancestor(
            of: find.text('Anterior'),
            matching: find.byWidgetPredicate((w) => w is OutlinedButton),
          ),
        );
        expect(prevBtn.onPressed, isNull);

        // Avanzar al segundo (último) indicador: aparece Finalizar y desaparece Siguiente.
        final nextFinder = find.text('Siguiente');
        await tester.ensureVisible(nextFinder);
        await tester.pumpAndSettle();
        await tester.tap(nextFinder);
        await tester.pumpAndSettle();

        expect(find.text('Pregunta 2 de 2'), findsOneWidget);
        expect(find.text('Siguiente'), findsNothing);
        expect(find.text('Finalizar'), findsOneWidget);

        // G: Abrir navegador de indicadores y regresar al primero.
        final indexFinder = find.text('Índice');
        await tester.ensureVisible(indexFinder);
        await tester.pumpAndSettle();
        await tester.tap(indexFinder);
        await tester.pumpAndSettle();
        expect(find.text('Indicadores del autodiagnóstico'), findsOneWidget);

        await tester.tap(find.text('Medición eléctrica'));
        await tester.pumpAndSettle();
        expect(find.text('Pregunta 1 de 2'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'J & K: enforces safe exit confirmation on unsaved changes, incomplete submit guard, and double-submit protection',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final submitCompleter = Completer<EvaluationSubmitResult>();
        final gateway = _TestEvalGateway()..submitCompleter = submitCompleter;
        final router = GoRouter(
          initialLocation: '/evaluation',
          routes: [
            GoRoute(
              path: '/evaluation',
              builder: (_, __) => const EvaluationScreen(),
            ),
            GoRoute(
              path: '/analysis',
              builder:
                  (_, __) => const Scaffold(body: Text('Análisis destino')),
            ),
          ],
        );
        addTearDown(router.dispose);

        await _pumpEvaluationScreen(
          tester,
          gateway: gateway,
          debounceDuration: const Duration(hours: 1),
          router: router,
        );
        await tester.pumpAndSettle();

        // Responder indicador 1 y verificar diálogo de salida segura.
        final ans1 = find.text('Se mide y audita mensualmente');
        await tester.ensureVisible(ans1);
        await tester.pumpAndSettle();
        await tester.tap(ans1);
        await tester.pump();

        await tester.tap(find.byTooltip('Volver'));
        await tester.pumpAndSettle();
        expect(find.text('Cambios pendientes'), findsOneWidget);
        await tester.tap(find.text('Seguir aquí'));
        await tester.pumpAndSettle();

        // Ir a indicador 2 sin responderlo aún y pulsar Finalizar -> Autodiagnóstico incompleto.
        final nextFinder = find.text('Siguiente');
        await tester.ensureVisible(nextFinder);
        await tester.pumpAndSettle();
        await tester.tap(nextFinder);
        await tester.pumpAndSettle();

        final finishFinder = find.text('Finalizar');
        await tester.ensureVisible(finishFinder);
        await tester.pumpAndSettle();
        await tester.tap(finishFinder);
        await tester.pumpAndSettle();
        expect(find.text('Autodiagnóstico incompleto'), findsOneWidget);
        await tester.tap(find.text('Cerrar'));
        await tester.pumpAndSettle();

        // Responder indicador 2 y confirmar envío oficial con protección de doble envío.
        final ans2 = find.text('Protocolo documentado');
        await tester.ensureVisible(ans2);
        await tester.pumpAndSettle();
        await tester.tap(ans2);
        await tester.pump();

        await tester.ensureVisible(finishFinder);
        await tester.pumpAndSettle();
        await tester.tap(finishFinder);
        await tester.pumpAndSettle();
        expect(find.text('Finalizar autodiagnóstico'), findsOneWidget);

        await tester.tap(find.text('Finalizar evaluación'));
        await tester.pump();
        expect(find.text('Enviando...'), findsOneWidget);
        expect(gateway.submitCalls, 1);

        submitCompleter.complete(
          const EvaluationSubmitResult(
            evaluationId: 77,
            globalScore: 9.0,
            globalMaturityLevelId: 2,
            status: 'COMPLETED',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Análisis destino'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'L: distinguishes loading, recoverable load error with retry, and empty indicators state',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final structureCompleter = Completer<EvaluationStructure>();
        final gateway =
            _TestEvalGateway()..structureCompleter = structureCompleter;
        await _pumpEvaluationScreen(tester, gateway: gateway);
        await tester.pump();

        expect(find.text('Cargando evaluación...'), findsOneWidget);
        expect(find.byType(AsgSkeletonList), findsOneWidget);

        structureCompleter.completeError('Fallo al cargar metodología');
        await tester.pumpAndSettle();

        expect(find.text('Evaluación no disponible'), findsOneWidget);
        expect(find.text('Reintentar'), findsOneWidget);

        gateway
          ..structureCompleter = null
          ..customStructure = const EvaluationStructure(ambits: []);
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();

        expect(find.text('Sin indicadores configurados'), findsOneWidget);
        expect(gateway.getStructureCalls, 2);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.10.5B AUD-M10-05 Indicator Navigator responsive at 2.0x', () {
    const navigatorViewports = <Size>[
      Size(320, 640),
      Size(390, 844),
      Size(753, 1205),
      Size(1205, 753),
      Size(640, 320),
    ];

    for (final viewport in navigatorViewports) {
      testWidgets(
        'opens Indicator Navigator at ${viewport.width.toInt()}x${viewport.height.toInt()} 2.0x, scrolls to bottom indicator, selects it, and closes cleanly',
        (tester) async {
          await tester.binding.setSurfaceSize(viewport);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final gateway =
              _TestEvalGateway()..customStructure = _longTextStructure();
          final controller = await _pumpEvaluationScreen(
            tester,
            gateway: gateway,
            textScale: 2.0,
            debounceDuration: const Duration(hours: 1),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byTooltip('Índice de preguntas y pendientes'));
          await tester.pumpAndSettle();

          expect(find.text('Indicadores del autodiagnóstico'), findsOneWidget);
          expect(find.text('0/2'), findsOneWidget);

          final sheetScrollable =
              find
                  .descendant(
                    of: find.byType(DraggableScrollableSheet),
                    matching: find.byType(Scrollable),
                  )
                  .last;

          final pendingCta = find.text('Ir a primera pregunta pendiente');
          await tester.scrollUntilVisible(
            pendingCta,
            120,
            scrollable: sheetScrollable,
          );
          expect(pendingCta, findsOneWidget);
          await tester.pumpAndSettle();

          // Desplazar hasta el indicador inferior y seleccionarlo.
          final targetIndicator = find.text('Programa preventivo laboral');
          await tester.scrollUntilVisible(
            targetIndicator,
            150,
            scrollable: sheetScrollable,
          );
          await tester.pumpAndSettle();
          await tester.tap(targetIndicator);
          await tester.pumpAndSettle();

          expect(find.text('Indicadores del autodiagnóstico'), findsNothing);
          expect(controller.state.currentQuestionNumber, 2);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group(
    'M12.10.5B AUD-M10-06 Evidence panel State identity & 896 dp threshold',
    () {
      testWidgets(
        'preserves exact IndicatorEvidencesPanel State identity across 390x844 -> 1205x753 -> 753x1205 resizes',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(390, 844));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final gateway = _TestEvalGateway();
          final controller = await _pumpEvaluationScreen(
            tester,
            gateway: gateway,
            debounceDuration: const Duration(milliseconds: 10),
          );
          await tester.pumpAndSettle();

          final answerFinder = find.text('Se mide y audita mensualmente');
          await tester.ensureVisible(answerFinder);
          await tester.pumpAndSettle();
          await tester.tap(answerFinder);
          await tester.pump(const Duration(milliseconds: 30));
          await tester.pumpAndSettle();

          final evidenceStateBefore = tester.state(
            find.byType(IndicatorEvidencesPanel),
          );
          final panelBefore = tester.widget<IndicatorEvidencesPanel>(
            find.byType(IndicatorEvidencesPanel),
          );
          expect(panelBefore.evaluationId, 77);
          expect(panelBefore.indicatorId, 101);
          expect(panelBefore.canEdit, isTrue);

          // 390x844 -> 1205x753 (dos regiones).
          await tester.binding.setSurfaceSize(const Size(1205, 753));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('evaluation_two_region_layout')),
            findsOneWidget,
          );
          expect(
            identical(
              tester.state(find.byType(IndicatorEvidencesPanel)),
              evidenceStateBefore,
            ),
            isTrue,
          );
          expect(controller.state.responses[101], 1002);
          expect(gateway.getStructureCalls, 1);
          expect(gateway.getDraftCalls, 1);

          // 1205x753 -> 753x1205 (una columna).
          await tester.binding.setSurfaceSize(const Size(753, 1205));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('evaluation_single_column_layout')),
            findsOneWidget,
          );
          expect(
            identical(
              tester.state(find.byType(IndicatorEvidencesPanel)),
              evidenceStateBefore,
            ),
            isTrue,
          );
          final panelAfter = tester.widget<IndicatorEvidencesPanel>(
            find.byType(IndicatorEvidencesPanel),
          );
          expect(panelAfter.evaluationId, 77);
          expect(panelAfter.indicatorId, 101);
          expect(panelAfter.canEdit, isTrue);
          expect(gateway.getStructureCalls, 1);
          expect(gateway.getDraftCalls, 1);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'activates two-region layout only at >= 896 dp effective width with >= 320 dp and >= 540 dp cards',
        (tester) async {
          addTearDown(() => tester.binding.setSurfaceSize(null));

          // Con padding horizontal AsgSpacing.xl * 2 = 48 dp:
          // ancho efectivo = 943 - 48 = 895 dp (< 896 dp) -> 1 columna.
          await tester.binding.setSurfaceSize(const Size(943, 800));
          final gateway = _TestEvalGateway();
          await _pumpEvaluationScreen(tester, gateway: gateway);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('evaluation_single_column_layout')),
            findsOneWidget,
          );

          // ancho efectivo = 944 - 48 = 896 dp (umbral exacto) -> 2 regiones.
          await tester.binding.setSurfaceSize(const Size(944, 800));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('evaluation_two_region_layout')),
            findsOneWidget,
          );
          final progressWidth =
              tester
                  .getSize(
                    find.byKey(const ValueKey('evaluation_progress_card')),
                  )
                  .width;
          final questionWidth =
              tester
                  .getSize(
                    find.byKey(const ValueKey('evaluation_question_card')),
                  )
                  .width;
          expect(progressWidth, greaterThanOrEqualTo(320.0));
          expect(questionWidth, greaterThanOrEqualTo(540.0));
          expect(tester.takeException(), isNull);
        },
      );
    },
  );

  group('M12.10.5B AUD-M10-07 pending submit lock & 48 dp touch targets', () {
    testWidgets(
      'locks Enviando button, prevents duplicate submit calls, and blocks navigation during pending submitEvaluation',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final router = GoRouter(
          initialLocation: '/',
          routes: [
            GoRoute(path: '/', builder: (_, _) => const EvaluationScreen()),
            GoRoute(
              path: '/analysis',
              builder: (_, _) => const Scaffold(body: Text('Análisis')),
            ),
          ],
        );

        final submitCompleter = Completer<EvaluationSubmitResult>();
        final gateway = _TestEvalGateway()..submitCompleter = submitCompleter;
        final controller = await _pumpEvaluationScreen(
          tester,
          gateway: gateway,
          debounceDuration: const Duration(hours: 1),
          router: router,
        );
        await tester.pumpAndSettle();

        // Responder 1 y avanzar al indicador 2.
        await tester.ensureVisible(find.text('Se mide y audita mensualmente'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Se mide y audita mensualmente'));
        await tester.pump();

        await tester.ensureVisible(find.text('Siguiente'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Protocolo documentado'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Protocolo documentado'));
        await tester.pump();

        await tester.ensureVisible(find.text('Finalizar'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Finalizar'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Finalizar evaluación'));
        await tester.pump();

        expect(find.text('Enviando...'), findsOneWidget);
        expect(gateway.submitCalls, 1);

        // Botón Enviando deshabilitado y segundo tap ignorado.
        final sendingBtn = tester.widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text('Enviando...'),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        );
        expect(sendingBtn.onPressed, isNull);
        await tester.tap(find.text('Enviando...'));
        await tester.pump();
        expect(gateway.submitCalls, 1);

        // Navegación bloqueada durante envío pendiente.
        final prevBtn = tester.widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text('Anterior'),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        );
        expect(prevBtn.onPressed, isNull);

        final indexChip = tester.widget<ActionChip>(
          find.ancestor(
            of: find.text('Índice'),
            matching: find.byType(ActionChip),
          ),
        );
        expect(indexChip.onPressed, isNull);

        await tester.ensureVisible(find.text('A · Ambiental'));
        await tester.pump();
        await tester.tap(find.text('A · Ambiental'));
        await tester.pump();
        expect(controller.state.currentQuestionNumber, 2);

        submitCompleter.complete(
          const EvaluationSubmitResult(
            evaluationId: 77,
            globalScore: 9.0,
            globalMaturityLevelId: 2,
            status: 'COMPLETED',
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'meets >= 48 dp touch targets at 1.0x and 2.0x for chips, AppBar navigator, autosave error chip, and navigator controls',
      (tester) async {
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final scale in [1.0, 2.0]) {
          await tester.binding.setSurfaceSize(const Size(390, 844));
          final gateway =
              _TestEvalGateway()
                ..saveError = ApiException(statusCode: 500, message: 'Error');
          await _pumpEvaluationScreen(
            tester,
            gateway: gateway,
            textScale: scale,
            debounceDuration: const Duration(milliseconds: 10),
          );
          await tester.pumpAndSettle();

          // Provocar error de autosave para medir chip de error en AppBar.
          await tester.ensureVisible(
            find.text('Se mide y audita mensualmente'),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Se mide y audita mensualmente'));
          await tester.pump(const Duration(milliseconds: 30));
          await tester.pumpAndSettle();

          // 1. Botón navegador en AppBar >= 48 dp.
          final appBarNavBtn = find.byTooltip(
            'Índice de preguntas y pendientes',
          );
          expect(
            tester.getSize(appBarNavBtn).height,
            greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
            reason: 'AppBar navigator button must be >= 48 dp at ${scale}x',
          );

          // 2. Chip de error de autosave >= 48 dp cuando admite reintento.
          final autosaveErrorInkWell = find.ancestor(
            of: find.text('Error'),
            matching: find.byType(InkWell),
          );
          expect(
            tester.getSize(autosaveErrorInkWell.first).height,
            greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
            reason: 'Autosave error retry chip must be >= 48 dp at ${scale}x',
          );

          // 3. Acción Índice y chips de ámbito >= 48 dp.
          final indexChip = find.ancestor(
            of: find.text('Índice'),
            matching: find.byType(ActionChip),
          );
          expect(
            tester.getSize(indexChip).height,
            greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
            reason: 'Índice chip must be >= 48 dp at ${scale}x',
          );

          final ambitChip = find.ancestor(
            of: find.text('A · Ambiental'),
            matching: find.byType(ChoiceChip),
          );
          expect(
            tester.getSize(ambitChip).height,
            greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
            reason: 'Ambit ChoiceChip must be >= 48 dp at ${scale}x',
          );

          // 4. Controles dentro del navegador de indicadores >= 48 dp.
          await tester.tap(appBarNavBtn);
          await tester.pumpAndSettle();

          final navSheetScrollable =
              find
                  .descendant(
                    of: find.byType(DraggableScrollableSheet),
                    matching: find.byType(Scrollable),
                  )
                  .last;

          final pendingBtn = find.ancestor(
            of: find.text('Ir a primera pregunta pendiente'),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          );
          await tester.scrollUntilVisible(
            pendingBtn,
            120,
            scrollable: navSheetScrollable,
          );
          await tester.pumpAndSettle();
          expect(
            tester.getSize(pendingBtn).height,
            greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
            reason: 'Navigator pending CTA must be >= 48 dp at ${scale}x',
          );

          final navTile = find.ancestor(
            of: find.text('Medición eléctrica'),
            matching: find.byType(ListTile),
          );
          await tester.scrollUntilVisible(
            navTile,
            120,
            scrollable: navSheetScrollable,
          );
          await tester.pumpAndSettle();
          expect(
            tester.getSize(navTile).height,
            greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
            reason: 'Navigator ListTile must be >= 48 dp at ${scale}x',
          );

          await tester.tap(navTile);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('M12.10.9C VIS-M10-04 ambit-based answer selection colors', () {
    void expectAnswerStyle(
      WidgetTester tester,
      String answerText, {
      required bool selected,
      required Color expectedBg,
      required Color expectedAccent,
    }) {
      final materialFinder = find.ancestor(
        of: find.text(answerText),
        matching: find.byWidgetPredicate(
          (w) => w is Material && w.shape is RoundedRectangleBorder,
        ),
      );
      final material = tester.widget<Material>(materialFinder);
      final border = (material.shape as RoundedRectangleBorder).side;
      final icon = tester.widget<Icon>(
        find.descendant(of: materialFinder, matching: find.byType(Icon)),
      );
      final textWidget = tester.widget<Text>(find.text(answerText));
      final textColor = textWidget.style?.color ?? AsgColors.textPrimary;

      if (selected) {
        expect(material.color, expectedBg);
        expect(border.color, expectedAccent);
        expect(border.width, 2);
        expect(icon.icon, Icons.radio_button_checked_rounded);
        expect(icon.color, expectedAccent);
        expect(
          calculateContrastRatio(textColor, material.color!),
          greaterThanOrEqualTo(4.5),
        );
      } else {
        expect(material.color, AsgColors.surfaceMuted);
        expect(border.color, AsgColors.borderSubtle);
        expect(border.width, 1);
        expect(icon.icon, Icons.radio_button_unchecked_rounded);
        expect(icon.color, AsgColors.textMuted);
      }
    }

    (Color bg, Color accent) expectedColorsFor(Color ambitColor) {
      final bg = compositeOver(
        ambitColor.withValues(alpha: 0.10),
        AsgColors.surfaceDefault,
      );
      final accent = resolveAccessibleForegroundColor(
        preferred: darkenAsgColor(ambitColor),
        background: bg,
        minContrast: 3.0,
        baseCanvas: AsgColors.surfaceDefault,
      );
      return (bg, accent);
    }

    testWidgets(
      'A, B, D, F & G: applies Ambiental/Social colors regardless of maturity/value and keeps unselected neutral',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final gateway = _TestEvalGateway();
        await _pumpEvaluationScreen(
          tester,
          gateway: gateway,
          debounceDuration: const Duration(hours: 1),
        );
        await tester.pumpAndSettle();

        final (envBg, envAccent) = expectedColorsFor(parseAsgColor('#37AB48'));
        final (socBg, socAccent) = expectedColorsFor(parseAsgColor('#1565C0'));
        expect(envAccent, isNot(socAccent));

        // A, F & G: Selecciona respuesta Básico (valor 6) en Ambiental -> verde; Avanzado queda neutro.
        await tester.ensureVisible(find.text('No se mide regularmente'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('No se mide regularmente'));
        await tester.pump();
        expectAnswerStyle(
          tester,
          'No se mide regularmente',
          selected: true,
          expectedBg: envBg,
          expectedAccent: envAccent,
        );
        expectAnswerStyle(
          tester,
          'Se mide y audita mensualmente',
          selected: false,
          expectedBg: envBg,
          expectedAccent: envAccent,
        );

        // F: Cambia a Avanzado (valor 10) dentro del mismo ámbito -> conserva el mismo color de ámbito.
        await tester.tap(find.text('Se mide y audita mensualmente'));
        await tester.pump();
        expectAnswerStyle(
          tester,
          'Se mide y audita mensualmente',
          selected: true,
          expectedBg: envBg,
          expectedAccent: envAccent,
        );
        expectAnswerStyle(
          tester,
          'No se mide regularmente',
          selected: false,
          expectedBg: envBg,
          expectedAccent: envAccent,
        );

        // B & D: Cambia a ámbito Social y selecciona respuesta -> azul (#1565C0).
        await tester.ensureVisible(find.text('Siguiente'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Protocolo documentado'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Protocolo documentado'));
        await tester.pump();
        expectAnswerStyle(
          tester,
          'Protocolo documentado',
          selected: true,
          expectedBg: socBg,
          expectedAccent: socAccent,
        );
      },
    );

    testWidgets(
      'C & E: applies Gobernanza purple, respects custom valid backend hex, and falls back on invalid color',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final customStructure = EvaluationStructure(
          ambits: [
            const EvaluationAmbit(
              id: 3,
              name: 'Gobernanza',
              letter: 'G',
              color: '#4527A0',
              components: [],
              indicators: [
                EvaluationIndicator(
                  id: 301,
                  title: 'Comité de ética',
                  question: '¿Existe comité de ética?',
                  answers: [
                    EvaluationIndicatorAnswer(
                      id: 3001,
                      maturityLevelId: 2,
                      maturityName: 'Intermedio',
                      text: 'Comité activo',
                    ),
                  ],
                ),
              ],
            ),
            const EvaluationAmbit(
              id: 4,
              name: 'Personalizado',
              letter: 'P',
              color: '#C62828',
              components: [],
              indicators: [
                EvaluationIndicator(
                  id: 401,
                  title: 'Indicador personalizado',
                  question: '¿Cumple criterio personalizado?',
                  answers: [
                    EvaluationIndicatorAnswer(
                      id: 4001,
                      maturityLevelId: 3,
                      maturityName: 'Avanzado',
                      text: 'Criterio cumplido',
                    ),
                  ],
                ),
              ],
            ),
            const EvaluationAmbit(
              id: 5,
              name: 'Respaldo',
              letter: 'R',
              color: 'not-a-color',
              components: [],
              indicators: [
                EvaluationIndicator(
                  id: 501,
                  title: 'Indicador fallback',
                  question: '¿Aplica fallback?',
                  answers: [
                    EvaluationIndicatorAnswer(
                      id: 5001,
                      maturityLevelId: 1,
                      maturityName: 'Básico',
                      text: 'Fallback aplicado',
                    ),
                  ],
                ),
              ],
            ),
          ],
        );

        final gateway = _TestEvalGateway()..customStructure = customStructure;
        await _pumpEvaluationScreen(
          tester,
          gateway: gateway,
          debounceDuration: const Duration(hours: 1),
        );
        await tester.pumpAndSettle();

        // C: Gobernanza (#4527A0).
        final (govBg, govAccent) = expectedColorsFor(parseAsgColor('#4527A0'));
        await tester.ensureVisible(find.text('Comité activo'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Comité activo'));
        await tester.pump();
        expectAnswerStyle(
          tester,
          'Comité activo',
          selected: true,
          expectedBg: govBg,
          expectedAccent: govAccent,
        );

        // E: Color dinámico válido distinto del fallback (#C62828).
        await tester.ensureVisible(find.text('Siguiente'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();

        final (customBg, customAccent) = expectedColorsFor(
          parseAsgColor('#C62828'),
        );
        await tester.ensureVisible(find.text('Criterio cumplido'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Criterio cumplido'));
        await tester.pump();
        expectAnswerStyle(
          tester,
          'Criterio cumplido',
          selected: true,
          expectedBg: customBg,
          expectedAccent: customAccent,
        );

        // Fallback ante color inválido ('not-a-color' -> AsgColors.brandPrimary).
        await tester.ensureVisible(find.text('Siguiente'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();

        final (fallbackBg, fallbackAccent) = expectedColorsFor(
          AsgColors.brandPrimary,
        );
        await tester.ensureVisible(find.text('Fallback aplicado'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Fallback aplicado'));
        await tester.pump();
        expectAnswerStyle(
          tester,
          'Fallback aplicado',
          selected: true,
          expectedBg: fallbackBg,
          expectedAccent: fallbackAccent,
        );
      },
    );
  });
}
