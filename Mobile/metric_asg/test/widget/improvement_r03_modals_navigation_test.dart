import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/network/api_exception.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/features/analysis/data/analysis_repository.dart';
import 'package:metric_asg/features/analysis/models/analysis_models.dart';
import 'package:metric_asg/features/analysis/models/evaluation_result.dart';
import 'package:metric_asg/features/analysis/presentation/analysis_screen.dart';
import 'package:metric_asg/features/improvement/data/improvement_repository.dart';
import 'package:metric_asg/features/improvement/models/improvement_models.dart';
import 'package:metric_asg/features/improvement/presentation/improvement_screen.dart';

import '../fixtures/api_fixtures.dart';

class _TestAuthNotifier extends AuthStateNotifier {
  _TestAuthNotifier(super.ref, AuthState initial) {
    state = initial;
  }
}

class _TestCompanyNotifier extends CompanyContextNotifier {
  _TestCompanyNotifier(super.ref, CompanyContextState initial) {
    state = initial;
  }

  @override
  Future<void> loadMemberships({int? preferredCompanyId}) async {}

  void switchCompany(int companyId) {
    state = state.copyWith(
      selectedCompanyId: companyId,
      contextRevision: state.contextRevision + 1,
    );
  }
}

class _RecordingImprovementRepo extends ImprovementRepository {
  _RecordingImprovementRepo({
    this.statusCompleter,
    this.generateCompleter,
    this.rejectCompleter,
    this.onCreate,
    this.onUpdate,
  }) : super(
         ApiClient(
           baseUri: Uri.parse('https://api.metricasg.test'),
           sessionStore: InMemorySessionStore(),
         ),
       );

  final Completer<ImprovementAction>? statusCompleter;
  final Completer<List<AiRecommendationItem>>? generateCompleter;
  final Completer<void>? rejectCompleter;
  final void Function(int? indicatorId)? onCreate;
  final void Function(int? indicatorId, bool clearIndicator)? onUpdate;

  bool statusStarted = false;
  bool generateStarted = false;
  bool rejectStarted = false;

  @override
  Future<ImprovementAction> updateActionStatus({
    required int evaluationId,
    required int actionId,
    required ImprovementStatus status,
  }) async {
    statusStarted = true;
    if (statusCompleter != null) {
      return statusCompleter!.future;
    }
    return ImprovementAction.fromJson({
      ...fixtureImprovementActionJson,
      'id': actionId,
      'evaluation_id': evaluationId,
      'status': status.apiValue,
    });
  }

  @override
  Future<ImprovementAction> createAction({
    required int evaluationId,
    required String title,
    required String gapDescription,
    required String description,
    required ImprovementPriority priority,
    required String responsible,
    required DateTime targetDate,
    int? indicatorId,
  }) async {
    onCreate?.call(indicatorId);
    return ImprovementAction.fromJson({
      ...fixtureImprovementActionJson,
      'evaluation_id': evaluationId,
      'title': title,
      'gap_description': gapDescription,
      'description': description,
      'priority': priority.apiValue,
      'responsible': responsible,
      'indicator_id': indicatorId,
    });
  }

  @override
  Future<ImprovementAction> updateAction({
    required int evaluationId,
    required int actionId,
    String? title,
    String? gapDescription,
    String? description,
    ImprovementPriority? priority,
    String? responsible,
    DateTime? targetDate,
    ImprovementStatus? status,
    int? indicatorId,
    bool clearIndicator = false,
  }) async {
    onUpdate?.call(indicatorId, clearIndicator);
    return ImprovementAction.fromJson({
      ...fixtureImprovementActionJson,
      'id': actionId,
      'evaluation_id': evaluationId,
      'indicator_id': clearIndicator ? null : indicatorId,
    });
  }

  @override
  Future<List<AiRecommendationItem>> generateAiRecommendations(
    int evaluationId,
  ) async {
    generateStarted = true;
    if (generateCompleter != null) {
      return generateCompleter!.future;
    }
    return const [];
  }

  @override
  Future<void> reviewAiRecommendation({
    required int evaluationId,
    required int recommendationId,
    required String decision,
    String? description,
    ImprovementPriority? priority,
    String? responsible,
    DateTime? targetDate,
  }) async {
    if (decision == 'REJECT') {
      rejectStarted = true;
      if (rejectCompleter != null) {
        return rejectCompleter!.future;
      }
    }
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  final membershipManager = UserCompanyMembership(
    membershipId: 1,
    companyId: 10,
    companyName: 'Plenumsoft',
    role: CompanyRole.asgManager,
    joinedAt: DateTime(2026, 1, 1),
  );

  final membershipCompany20 = UserCompanyMembership(
    membershipId: 2,
    companyId: 20,
    companyName: 'EcoTech',
    role: CompanyRole.asgManager,
    joinedAt: DateTime(2026, 2, 1),
  );

  final membershipAuditor = UserCompanyMembership(
    membershipId: 3,
    companyId: 10,
    companyName: 'Plenumsoft',
    role: CompanyRole.auditor,
    joinedAt: DateTime(2026, 1, 1),
  );

  final evalResult42 = EvaluationResult.fromJson({
    ...fixtureLatestResultsJson,
    'ambits': [
      {
        'ambit_id': 1,
        'ambit_name': 'Ambiental',
        'score': 9.8,
        'letter': 'A',
        'color': '#32A344',
        'maturity_level': 'Avanzado',
        'maturity_color': '#0a4057',
        'feedback': 'Mantener auditorías energéticas trimestrales.',
        'components': [
          {
            'component_id': 10,
            'name': 'Gestión energética',
            'description': 'Consumo y eficiencia',
            'display_order': 1,
            'score': 9.8,
            'indicator_count': 1,
            'answered_count': 1,
            'indicators': [
              {
                'indicator_id': 101,
                'title': 'Medición eléctrica',
                'question': '¿Mide su consumo eléctrico?',
                'score': 9.8,
              },
            ],
          },
        ],
        'unassigned_indicators': const [],
      },
    ],
  });

  final manualActionWithIndicator = ImprovementAction.fromJson({
    ...fixtureImprovementActionJson,
    'id': 7,
    'indicator_id': 101,
    'ai_recommendation_id': null,
  });

  final aiActionWithoutIndicator = ImprovementAction.fromJson({
    ...fixtureImprovementActionJson,
    'id': 8,
    'title': 'Acción originada por IA',
    'indicator_id': null,
    'ai_recommendation_id': 55,
  });

  final aiActionFallbackIndicator = ImprovementAction.fromJson({
    ...fixtureImprovementActionJson,
    'id': 9,
    'title': 'Acción con indicador sin catálogo',
    'indicator_id': 999,
    'ai_recommendation_id': null,
  });

  final evaluations10 = [
    HistoryEvaluationItem(
      evaluationId: 42,
      date: DateTime(2026, 11, 20),
      globalScore: 8.9,
      ambits: const [],
    ),
    HistoryEvaluationItem(
      evaluationId: 39,
      date: DateTime(2026, 8, 15),
      globalScore: 7.5,
      ambits: const [],
    ),
  ];

  final evaluations20 = [
    HistoryEvaluationItem(
      evaluationId: 77,
      date: DateTime(2026, 12, 1),
      globalScore: 6.5,
      ambits: const [],
    ),
  ];

  const emptyProgress = ImprovementProgress(
    evaluationId: 42,
    total: 3,
    pending: 1,
    inProgress: 1,
    completed: 1,
    cancelled: 0,
    progressPercentage: 33.3,
  );

  Widget buildImprovement({
    required UserCompanyMembership membership,
    ImprovementInitialTab initialTab = ImprovementInitialTab.recommendations,
    int? initialEvaluationId,
    List<ImprovementAction>? actions,
    List<AiRecommendationItem>? aiItems,
    double textScale = 1.0,
    List<Override> extraOverrides = const [],
  }) {
    final resolvedActions =
        actions ??
        [
          manualActionWithIndicator,
          aiActionWithoutIndicator,
          aiActionFallbackIndicator,
        ];

    return ProviderScope(
      key: ValueKey(
        'r03_scope_${membership.membershipId}_${initialTab.name}_${initialEvaluationId ?? 0}_${extraOverrides.length}',
      ),
      overrides: [
        sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
        authStateProvider.overrideWith(
          (ref) => _TestAuthNotifier(
            ref,
            const AuthState(
              status: AuthStatus.authenticated,
              user: StoredUserSummary(
                id: 1,
                name: 'Alex',
                email: 'alex@empresa.com',
                role: 'user',
              ),
            ),
          ),
        ),
        companyContextProvider.overrideWith(
          (ref) => _TestCompanyNotifier(
            ref,
            CompanyContextState(
              memberships: [membership, membershipCompany20],
              selectedCompanyId: membership.companyId,
            ),
          ),
        ),
        completedEvaluationsForPlanProvider.overrideWith((ref) async {
          final cid = ref.watch(
            companyContextProvider.select((s) => s.selectedCompanyId),
          );
          return cid == 20 ? evaluations20 : evaluations10;
        }),
        latestAnalysisResultProvider.overrideWith((ref) async => evalResult42),
        evaluationResultByIdProvider(
          42,
        ).overrideWith((ref) async => evalResult42),
        evaluationResultByIdProvider(39).overrideWith((ref) async => null),
        evaluationResultByIdProvider(77).overrideWith((ref) async => evalResult42),
        improvementPlanBundleProvider(42).overrideWith(
          (ref) async => ImprovementPlanBundle(
            evaluationId: 42,
            actions: resolvedActions,
            progress: emptyProgress,
          ),
        ),
        improvementPlanBundleProvider(39).overrideWith(
          (ref) async => const ImprovementPlanBundle(
            evaluationId: 39,
            actions: [],
            progress: emptyProgress,
          ),
        ),
        improvementPlanBundleProvider(77).overrideWith(
          (ref) async => const ImprovementPlanBundle(
            evaluationId: 77,
            actions: [],
            progress: emptyProgress,
          ),
        ),
        aiRecommendationsProvider(42).overrideWith(
          (ref) async =>
              aiItems ??
              const [
                AiRecommendationItem(
                  id: 55,
                  indicatorId: 101,
                  gapDescription: 'Brecha IA',
                  title: 'Propuesta IA de prueba',
                  description: 'Descripción propuesta IA',
                  justification: 'Justificación IA',
                  priority: ImprovementPriority.high,
                  status: AiRecommendationStatus.pending,
                ),
              ],
        ),
        aiRecommendationsProvider(
          77,
        ).overrideWith((ref) async => const <AiRecommendationItem>[]),
        ...extraOverrides,
      ],
      child: MaterialApp(
        theme: buildAsgTheme(),
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          );
        },
        home: ImprovementScreen(
          initialTab: initialTab,
          initialEvaluationId: initialEvaluationId,
        ),
      ),
    );
  }

  testWidgets(
    'M12.12-R03 opens Recomendaciones by default with compact methodological cards and homologated AI acceptance modal',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(753, 1205));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildImprovement(membership: membershipManager));
      await tester.pumpAndSettle();

      // Pestaña inicial Recomendaciones (índice 0).
      final tabBar = tester.widget<TabBar>(find.byType(TabBar));
      expect(tabBar.controller?.index, 0);
      expect(find.text('Recomendaciones ASG'), findsOneWidget);

      // Tarjeta metodológica compacta sin etiqueta redundante "Nivel de madurez".
      expect(find.text('Nivel de madurez'), findsNothing);
      expect(find.text('Recomendaciones del ámbito'), findsOneWidget);
      expect(find.text('9.8 /10'), findsOneWidget);
      expect(find.text('Avanzado'), findsOneWidget);

      // Modal de aceptación IA homologado con propuesta precargada.
      final acceptBtn = find.text('Aceptar propuesta');
      await tester.ensureVisible(acceptBtn);
      await tester.pumpAndSettle();
      await tester.tap(acceptBtn);
      await tester.pumpAndSettle();

      expect(find.text('Integrar al plan de mejora'), findsOneWidget);
      expect(find.text('Propuesta IA de prueba'), findsWidgets);
      expect(find.text('Descripción propuesta IA'), findsWidgets);

      // Validación de campos obligatorios.
      await tester.tap(find.text('Agregar al plan'));
      await tester.pumpAndSettle();
      expect(
        find.text('Descripción y responsable son obligatorios.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'M12.12-R03 homologates action detail modal (manual vs IA, real indicator vs fallback vs absent) and role permissions',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(753, 1205));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildImprovement(
          membership: membershipManager,
          initialTab: ImprovementInitialTab.plan,
        ),
      );
      await tester.pumpAndSettle();

      // 1. Acción manual con indicador real (#101 -> Medición eléctrica).
      final detailButtons = find.text('Ver detalles');
      await tester.ensureVisible(detailButtons.at(0));
      await tester.pumpAndSettle();
      await tester.tap(detailButtons.at(0));
      await tester.pumpAndSettle();

      expect(find.text('Detalles de la acción'), findsOneWidget);
      expect(find.text('Procedencia de la acción'), findsOneWidget);
      expect(find.text('Sin recomendación IA asociada.'), findsOneWidget);
      expect(find.text('Descripción de la acción'), findsOneWidget);
      expect(find.text('Medición eléctrica'), findsOneWidget);
      expect(find.text('Editar acción'), findsOneWidget);

      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      // 2. Acción IA (#55) sin indicador asociado.
      await tester.ensureVisible(detailButtons.at(1));
      await tester.pumpAndSettle();
      await tester.tap(detailButtons.at(1));
      await tester.pumpAndSettle();

      expect(find.text('Recomendación IA #55'), findsOneWidget);
      expect(find.text('Sin indicador asociado'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      // 3. Acción con indicador sin catálogo (#999 -> Indicador #999).
      await tester.ensureVisible(detailButtons.at(2));
      await tester.pumpAndSettle();
      await tester.tap(detailButtons.at(2));
      await tester.pumpAndSettle();

      expect(find.text('Indicador #999'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      // 4. Usuario AUDITOR no ve Editar acción en detalle.
      await tester.pumpWidget(
        buildImprovement(
          membership: membershipAuditor,
          initialTab: ImprovementInitialTab.plan,
          actions: [manualActionWithIndicator],
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Ver detalles'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver detalles'));
      await tester.pumpAndSettle();
      expect(find.text('Editar acción'), findsNothing);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'M12.12-R03 create and edit forms handle indicatorId preservation and explicit unlinking (clearIndicator)',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(753, 1205));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      int? createdIndicatorId;
      int? updatedIndicatorId;
      bool updatedClearIndicator = false;
      final fakeRepo = _RecordingImprovementRepo(
        onCreate: (id) => createdIndicatorId = id,
        onUpdate: (id, clear) {
          updatedIndicatorId = id;
          updatedClearIndicator = clear;
        },
      );

      await tester.pumpWidget(
        buildImprovement(
          membership: membershipManager,
          initialTab: ImprovementInitialTab.plan,
          actions: [manualActionWithIndicator],
          extraOverrides: [
            improvementRepositoryProvider.overrideWithValue(fakeRepo),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Crear acción seleccionando indicador #101.
      await tester.tap(find.text('Nueva acción'));
      await tester.pumpAndSettle();

      expect(find.text('Nueva acción de mejora'), findsOneWidget);
      expect(
        find.text(
          'Define una acción para fortalecer el desempeño de tu empresa.',
        ),
        findsOneWidget,
      );

      final fields = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(fields.at(0), 'Nueva acción prueba');
      await tester.enterText(fields.at(1), 'Brecha prueba');
      await tester.enterText(fields.at(2), 'Propuesta prueba');
      await tester.enterText(fields.at(3), 'Equipo ASG');

      final indicatorDropdown = find.text('Sin indicador asociado');
      await tester.ensureVisible(indicatorDropdown);
      await tester.pumpAndSettle();
      await tester.tap(indicatorDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ambiental · Medición eléctrica').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Crear'));
      await tester.pumpAndSettle();
      expect(createdIndicatorId, 101);

      // Editar sin cambiar indicador -> omite indicatorId (clearIndicator = false).
      final menuTrigger = find.byIcon(Icons.more_vert_rounded);
      await tester.ensureVisible(menuTrigger);
      await tester.pumpAndSettle();
      await tester.tap(menuTrigger);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Editar acción'));
      await tester.pumpAndSettle();

      expect(find.text('Editar acción de mejora'), findsOneWidget);
      expect(
        find.text('Actualiza la información y el seguimiento de esta acción.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();
      expect(updatedIndicatorId, isNull);
      expect(updatedClearIndicator, isFalse);

      // Editar desvinculando indicador -> clearIndicator = true.
      await tester.ensureVisible(menuTrigger);
      await tester.pumpAndSettle();
      await tester.tap(menuTrigger);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Editar acción'));
      await tester.pumpAndSettle();

      final currentIndicator = find.text('Ambiental · Medición eléctrica');
      await tester.ensureVisible(currentIndicator);
      await tester.pumpAndSettle();
      await tester.tap(currentIndicator);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sin indicador asociado').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();
      expect(updatedIndicatorId, isNull);
      expect(updatedClearIndicator, isTrue);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'M12.12-R03 differentiates navigation from Resultados to Recomendaciones vs Plan de mejora with historical evaluation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(753, 1205));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final historicalResult39 = EvaluationResult.fromJson({
        ...fixtureLatestResultsJson,
        'evaluation_id': 39,
        'date': '2026-08-15',
      });

      final router = GoRouter(
        initialLocation: '/analysis',
        routes: [
          GoRoute(
            path: '/analysis',
            builder: (_, __) => const AnalysisScreen(),
          ),
          GoRoute(
            path: '/improvement',
            builder: (context, state) {
              final tabParam = state.uri.queryParameters['tab'];
              final evalParam = int.tryParse(
                state.uri.queryParameters['evaluationId'] ?? '',
              );
              final initialTab = switch (tabParam) {
                'plan' => ImprovementInitialTab.plan,
                'recommendations' => ImprovementInitialTab.recommendations,
                _ => ImprovementInitialTab.recommendations,
              };
              return ImprovementScreen(
                initialTab: initialTab,
                initialEvaluationId: evalParam,
              );
            },
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
            authStateProvider.overrideWith(
              (ref) => _TestAuthNotifier(
                ref,
                const AuthState(
                  status: AuthStatus.authenticated,
                  user: StoredUserSummary(
                    id: 1,
                    name: 'Alex',
                    email: 'alex@empresa.com',
                    role: 'user',
                  ),
                ),
              ),
            ),
            companyContextProvider.overrideWith(
              (ref) => _TestCompanyNotifier(
                ref,
                CompanyContextState(
                  memberships: [membershipManager],
                  selectedCompanyId: 10,
                ),
              ),
            ),
            latestAnalysisResultProvider.overrideWith(
              (ref) async => historicalResult39,
            ),
            historicalDashboardProvider.overrideWith(
              (ref) async => evaluations10,
            ),
            evaluationEvidencesReadOnlyProvider.overrideWith(
              (ref, id) async => const [],
            ),
            completedEvaluationsForPlanProvider.overrideWith(
              (ref) async => evaluations10,
            ),
            improvementPlanBundleProvider(39).overrideWith(
              (ref) async => const ImprovementPlanBundle(
                evaluationId: 39,
                actions: [],
                progress: emptyProgress,
              ),
            ),
            aiRecommendationsProvider(
              39,
            ).overrideWith((ref) async => const <AiRecommendationItem>[]),
          ],
          child: MaterialApp.router(
            theme: buildAsgTheme(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Acceso "Ver recomendaciones" abre pestaña Recomendaciones.
      final recBtn = find.text('Ver recomendaciones');
      await tester.scrollUntilVisible(
        recBtn,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(recBtn);
      await tester.pumpAndSettle();
      await tester.tap(recBtn);
      await tester.pumpAndSettle();

      expect(find.text('Recomendaciones ASG'), findsOneWidget);

      // 2. Volver a /analysis y pulsar "Ver plan de mejora" -> abre Plan de mejora en evaluación #39.
      router.go('/analysis');
      await tester.pumpAndSettle();

      final planBtn = find.text('Ver plan de mejora');
      await tester.scrollUntilVisible(
        planBtn,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(planBtn);
      await tester.pumpAndSettle();
      await tester.tap(planBtn);
      await tester.pumpAndSettle();

      expect(find.text('Plan de mejora ASG'), findsOneWidget);
      expect(find.text('Evaluación #39'), findsOneWidget);

      // 3. Evaluación ajena o inexistente (#9999) cae con seguridad a la evaluación por defecto (#42).
      router.go('/improvement?tab=plan&evaluationId=9999');
      await tester.pumpAndSettle();
      expect(find.text('Evaluación #42'), findsOneWidget);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'M12.12-R03 isolates pending async status, generate, and reject operations across company switch',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(753, 1205));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final statusCompleter = Completer<ImprovementAction>();
      final generateCompleter = Completer<List<AiRecommendationItem>>();
      final rejectCompleter = Completer<void>();

      final fakeRepo = _RecordingImprovementRepo(
        statusCompleter: statusCompleter,
        generateCompleter: generateCompleter,
        rejectCompleter: rejectCompleter,
      );

      await tester.pumpWidget(
        buildImprovement(
          membership: membershipManager,
          initialTab: ImprovementInitialTab.plan,
          actions: [manualActionWithIndicator],
          extraOverrides: [
            improvementRepositoryProvider.overrideWithValue(fakeRepo),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // 1. Iniciar _updateStatus y cambiar de empresa antes de que responda con error.
      final menuTrigger = find.byIcon(Icons.more_vert_rounded);
      await tester.ensureVisible(menuTrigger);
      await tester.pumpAndSettle();
      await tester.tap(menuTrigger);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Completada').last);
      await tester.pump();
      expect(fakeRepo.statusStarted, isTrue);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ImprovementScreen)),
      );
      final notifier =
          container.read(companyContextProvider.notifier)
              as _TestCompanyNotifier;
      notifier.switchCompany(20);
      await tester.pumpAndSettle();

      statusCompleter.completeError(
        const ApiException(message: 'Error obsoleto status'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Error obsoleto status'), findsNothing);

      // 2. Iniciar _generate en empresa 20 y volver a empresa 10 antes de que falle.
      await tester.tap(find.text('Recomendaciones'));
      await tester.pumpAndSettle();

      final genBtn = find.text('Generar recomendaciones IA');
      await tester.ensureVisible(genBtn);
      await tester.pumpAndSettle();
      await tester.tap(genBtn);
      await tester.pump();
      expect(fakeRepo.generateStarted, isTrue);

      notifier.switchCompany(10);
      await tester.pumpAndSettle();

      generateCompleter.completeError(
        const ApiException(message: 'Error obsoleto IA'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Error obsoleto IA'), findsNothing);

      // 3. Iniciar _rejectRecommendation en empresa 10 y cambiar a empresa 20 antes de que falle.
      final rejectBtn = find.text('Rechazar');
      await tester.ensureVisible(rejectBtn);
      await tester.pumpAndSettle();
      await tester.tap(rejectBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rechazar').last);
      await tester.pump();
      expect(fakeRepo.rejectStarted, isTrue);

      notifier.switchCompany(20);
      await tester.pumpAndSettle();

      rejectCompleter.completeError(
        const ApiException(message: 'Error obsoleto reject'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Error obsoleto reject'), findsNothing);

      expect(tester.takeException(), isNull);
    },
  );

  for (final size in const [
    Size(320, 640),
    Size(390, 844),
    Size(753, 1205),
    Size(1205, 753),
    Size(640, 320),
  ]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets(
        'M12.12-R03 modals render cleanly without overflow at ${size.width.toInt()}x${size.height.toInt()} (${scale}x)',
        (tester) async {
          await tester.binding.setSurfaceSize(size);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            buildImprovement(
              membership: membershipManager,
              initialTab: ImprovementInitialTab.plan,
              textScale: scale,
              actions: [manualActionWithIndicator],
            ),
          );
          await tester.pumpAndSettle();

          final listScrollable =
              find
                  .descendant(
                    of: find.byType(RefreshIndicator),
                    matching: find.byType(Scrollable),
                  )
                  .first;

          // Abrir modal de creación.
          final newBtn = find.text('Nueva acción');
          await tester.scrollUntilVisible(
            newBtn,
            160,
            scrollable: listScrollable,
          );
          await tester.ensureVisible(newBtn);
          await tester.pumpAndSettle();
          await tester.tap(newBtn);
          await tester.pumpAndSettle();

          expect(find.text('Nueva acción de mejora'), findsOneWidget);
          final cancelBtn = find.text('Cancelar');
          await tester.ensureVisible(cancelBtn);
          await tester.pumpAndSettle();
          await tester.tap(cancelBtn);
          await tester.pumpAndSettle();

          // Abrir modal de detalle.
          final detailBtn = find.text('Ver detalles');
          await tester.scrollUntilVisible(
            detailBtn,
            160,
            scrollable: listScrollable,
          );
          await tester.ensureVisible(detailBtn);
          await tester.pumpAndSettle();
          await tester.tap(detailBtn);
          await tester.pumpAndSettle();

          expect(find.text('Detalles de la acción'), findsOneWidget);
          final closeBtn = find.text('Cerrar');
          await tester.ensureVisible(closeBtn);
          await tester.pumpAndSettle();
          await tester.tap(closeBtn);
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'HU-076 T02 DT-M12-01: indicadores sin título usan pregunta metodológica, con ambos muestran ambos textos en detalle y preservan desvinculación',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final resultWithMixedIndicators = EvaluationResult.fromJson({
        'evaluation_id': 42,
        'company_id': 10,
        'date': '2026-10-12',
        'global_score': 8.4,
        'ambits': [
          {
            'ambit_id': 1,
            'ambit_name': 'Ambiental',
            'score': 8.4,
            'components': [
              {
                'component_id': 11,
                'name': 'Energía',
                'display_order': 1,
                'indicator_count': 2,
                'answered_count': 2,
                'indicators': [
                  {
                    'indicator_id': 101,
                    'title': 'Medición eléctrica',
                    'question': '¿La empresa mide su consumo eléctrico mensual?',
                    'score': 9.0,
                  },
                  {
                    'indicator_id': 102,
                    'title': null,
                    'question': '¿Cuenta con política formal de gestión ambiental?',
                    'score': 7.5,
                  },
                ],
              },
            ],
            'unassigned_indicators': [
              {
                'indicator_id': 103,
                'title': '',
                'question': '',
                'score': 6.0,
              },
            ],
          },
        ],
      });

      final actionBoth = ImprovementAction.fromJson({
        ...fixtureImprovementActionJson,
        'id': 201,
        'evaluation_id': 42,
        'title': 'Acción con título y pregunta',
        'indicator_id': 101,
      });
      final actionQuestionOnly = ImprovementAction.fromJson({
        ...fixtureImprovementActionJson,
        'id': 202,
        'evaluation_id': 42,
        'title': 'Acción solo pregunta',
        'indicator_id': 102,
      });
      final actionFallbackId = ImprovementAction.fromJson({
        ...fixtureImprovementActionJson,
        'id': 203,
        'evaluation_id': 42,
        'title': 'Acción fallback ID',
        'indicator_id': 103,
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
            authStateProvider.overrideWith(
              (ref) => _TestAuthNotifier(
                ref,
                const AuthState(
                  status: AuthStatus.authenticated,
                  user: StoredUserSummary(
                    id: 1,
                    name: 'Alex',
                    email: 'alex@empresa.com',
                    role: 'user',
                  ),
                ),
              ),
            ),
            companyContextProvider.overrideWith(
              (ref) => _TestCompanyNotifier(
                ref,
                CompanyContextState(
                  memberships: [membershipManager],
                  selectedCompanyId: 10,
                ),
              ),
            ),
            completedEvaluationsForPlanProvider.overrideWith(
              (ref) async => [evaluations10.first],
            ),
            latestAnalysisResultProvider.overrideWith(
              (ref) async => resultWithMixedIndicators,
            ),
            evaluationResultByIdProvider(42).overrideWith(
              (ref) async => resultWithMixedIndicators,
            ),
            improvementPlanBundleProvider(42).overrideWith(
              (ref) async => ImprovementPlanBundle(
                evaluationId: 42,
                actions: [actionBoth, actionQuestionOnly, actionFallbackId],
                progress: emptyProgress,
              ),
            ),
            aiRecommendationsProvider(42).overrideWith(
              (ref) async => const <AiRecommendationItem>[],
            ),
          ],
          child: MaterialApp(
            theme: buildAsgTheme(),
            home: const ImprovementScreen(
              initialTab: ImprovementInitialTab.plan,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Detalle con título y pregunta distintos -> muestra ambos textos.
      final detailButtons = find.text('Ver detalles');
      await tester.ensureVisible(detailButtons.at(0));
      await tester.pumpAndSettle();
      await tester.tap(detailButtons.at(0));
      await tester.pumpAndSettle();
      expect(find.text('Medición eléctrica'), findsOneWidget);
      expect(
        find.text('¿La empresa mide su consumo eléctrico mensual?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      // 2. Detalle sin título con pregunta -> muestra la pregunta (no Indicador #102).
      await tester.ensureVisible(detailButtons.at(1));
      await tester.pumpAndSettle();
      await tester.tap(detailButtons.at(1));
      await tester.pumpAndSettle();
      expect(
        find.text('¿Cuenta con política formal de gestión ambiental?'),
        findsOneWidget,
      );
      expect(find.text('Indicador #102'), findsNothing);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      // 3. Detalle sin título ni pregunta -> fallback Indicador #103.
      await tester.ensureVisible(detailButtons.at(2));
      await tester.pumpAndSettle();
      await tester.tap(detailButtons.at(2));
      await tester.pumpAndSettle();
      expect(find.text('Indicador #103'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      // 4. Selector de indicadores en modal de nueva acción: usa pregunta cuando falta título y conserva desvinculación.
      final newBtn = find.text('Nueva acción');
      await tester.ensureVisible(newBtn);
      await tester.pumpAndSettle();
      await tester.tap(newBtn);
      await tester.pumpAndSettle();

      final indicatorDropdown = find.byType(DropdownButtonFormField<int?>);
      await tester.ensureVisible(indicatorDropdown);
      await tester.pumpAndSettle();
      await tester.tap(indicatorDropdown);
      await tester.pumpAndSettle();

      expect(find.text('Sin indicador asociado'), findsWidgets);
      expect(find.text('Ambiental · Medición eléctrica'), findsWidgets);
      expect(
        find.text('Ambiental · ¿Cuenta con política formal de gestión ambiental?'),
        findsWidgets,
      );
      expect(find.text('Ambiental · Indicador #103'), findsWidgets);

      // Seleccionar #102 y luego desvincular explícitamente.
      await tester
          .tap(
            find
                .text('Ambiental · ¿Cuenta con política formal de gestión ambiental?')
                .last,
          );
      await tester.pumpAndSettle();
      await tester.tap(indicatorDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sin indicador asociado').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'HU-076 T02 DT-M12-13: ImprovementScreen propaga initialEvaluationId histórico a RecommendationsTab y conserva fallback',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(753, 1205));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final historicalResult39 = EvaluationResult.fromJson({
        ...fixtureLatestResultsJson,
        'evaluation_id': 39,
        'date': '2026-08-15',
      });
      final historicalRec39 = AiRecommendationItem(
        id: 390,
        title: 'Recomendación histórica eval 39',
        description: 'Detalle histórico 39',
        gapDescription: 'Brecha 39',
        priority: ImprovementPriority.high,
        status: AiRecommendationStatus.pending,
      );
      final latestRec42 = AiRecommendationItem(
        id: 420,
        title: 'Recomendación reciente eval 42',
        description: 'Detalle reciente 42',
        gapDescription: 'Brecha 42',
        priority: ImprovementPriority.low,
        status: AiRecommendationStatus.pending,
      );

      Widget buildForEval(int? evalId) => ProviderScope(
        overrides: [
          sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
          authStateProvider.overrideWith(
            (ref) => _TestAuthNotifier(
              ref,
              const AuthState(
                status: AuthStatus.authenticated,
                user: StoredUserSummary(
                  id: 1,
                  name: 'Alex',
                  email: 'alex@empresa.com',
                  role: 'user',
                ),
              ),
            ),
          ),
          companyContextProvider.overrideWith(
            (ref) => _TestCompanyNotifier(
              ref,
              CompanyContextState(
                memberships: [membershipManager],
                selectedCompanyId: 10,
              ),
            ),
          ),
          completedEvaluationsForPlanProvider.overrideWith(
            (ref) async => evaluations10,
          ),
          latestAnalysisResultProvider.overrideWith(
            (ref) async => evalResult42,
          ),
          evaluationResultByIdProvider(42).overrideWith(
            (ref) async => evalResult42,
          ),
          evaluationResultByIdProvider(39).overrideWith(
            (ref) async => historicalResult39,
          ),
          aiRecommendationsProvider(42).overrideWith(
            (ref) async => [latestRec42],
          ),
          aiRecommendationsProvider(39).overrideWith(
            (ref) async => [historicalRec39],
          ),
        ],
        child: MaterialApp(
          theme: buildAsgTheme(),
          home: ImprovementScreen(
            initialTab: ImprovementInitialTab.recommendations,
            initialEvaluationId: evalId,
          ),
        ),
      );

      // 1. Evaluación histórica 39 -> muestra recomendación de 39, NO de 42.
      await tester.pumpWidget(buildForEval(39));
      await tester.pumpAndSettle();
      expect(find.text('Recomendación histórica eval 39'), findsOneWidget);
      expect(find.text('Recomendación reciente eval 42'), findsNothing);

      // 2. Evaluación inexistente 999 -> fallback a evaluación más reciente (42).
      await tester.pumpWidget(buildForEval(999));
      await tester.pumpAndSettle();
      expect(find.text('Recomendación reciente eval 42'), findsOneWidget);
      expect(find.text('Recomendación histórica eval 39'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
