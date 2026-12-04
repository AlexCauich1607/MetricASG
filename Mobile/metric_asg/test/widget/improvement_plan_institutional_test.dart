import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/features/analysis/models/analysis_models.dart';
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
}

class _FakeImprovementRepository extends ImprovementRepository {
  _FakeImprovementRepository({this.onUpdateStatus})
    : super(
        ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: InMemorySessionStore(),
        ),
      );

  final void Function(int evaluationId, int actionId, ImprovementStatus status)?
  onUpdateStatus;

  @override
  Future<ImprovementAction> updateActionStatus({
    required int evaluationId,
    required int actionId,
    required ImprovementStatus status,
  }) async {
    onUpdateStatus?.call(evaluationId, actionId, status);
    return ImprovementAction.fromJson({
      ...fixtureImprovementActionJson,
      'id': actionId,
      'evaluation_id': evaluationId,
      'status': status.apiValue,
    });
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

  final membershipAuditor = UserCompanyMembership(
    membershipId: 2,
    companyId: 10,
    companyName: 'Plenumsoft',
    role: CompanyRole.auditor,
    joinedAt: DateTime(2026, 1, 1),
  );

  final sampleActions = [
    ImprovementAction.fromJson(fixtureImprovementActionJson),
    ImprovementAction(
      id: 8,
      evaluationId: 42,
      aiRecommendationId: 99,
      title: 'Programa de capacitación en seguridad laboral',
      gapDescription: 'Falta de inducciones periódicas',
      description: 'Capacitar trimestralmente al personal operativo.',
      priority: ImprovementPriority.medium,
      responsible: 'Recursos Humanos',
      targetDate: DateTime(2027, 4, 10),
      status: ImprovementStatus.pending,
      createdAt: DateTime.utc(2026, 11, 26),
      updatedAt: DateTime.utc(2026, 11, 27),
    ),
    ImprovementAction(
      id: 9,
      evaluationId: 42,
      aiRecommendationId: null,
      title: 'Política de ética y anticorrupción',
      gapDescription: 'Sin comité formalizado',
      description: 'Publicar código de conducta corporativo.',
      priority: ImprovementPriority.low,
      responsible: 'Dirección General',
      targetDate: DateTime(2027, 6, 1),
      status: ImprovementStatus.completed,
      createdAt: DateTime.utc(2026, 11, 20),
      updatedAt: DateTime.utc(2026, 11, 28),
    ),
  ];

  const sampleProgress = ImprovementProgress(
    evaluationId: 42,
    total: 5,
    pending: 1,
    inProgress: 2,
    completed: 1,
    cancelled: 1,
    progressPercentage: 25.0,
  );

  final evaluations = [
    HistoryEvaluationItem(
      evaluationId: 42,
      date: DateTime(2026, 11, 20),
      globalScore: 8.9,
      ambits: const [],
    ),
    HistoryEvaluationItem(
      evaluationId: 39,
      date: DateTime(2026, 8, 15),
      globalScore: null,
      ambits: const [],
    ),
  ];

  Widget buildSubject({
    required UserCompanyMembership membership,
    List<ImprovementAction>? actions,
    ImprovementProgress? progress,
    double textScale = 1.0,
    List<Override> extraOverrides = const [],
  }) {
    final resolvedActions = actions ?? sampleActions;
    final resolvedProgress = progress ?? sampleProgress;

    return ProviderScope(
      key: ValueKey(
        'scope_${membership.membershipId}_${membership.role.apiValue}_${extraOverrides.length}',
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
              memberships: [membership],
              selectedCompanyId: 10,
            ),
          ),
        ),
        completedEvaluationsForPlanProvider.overrideWith(
          (ref) async => evaluations,
        ),
        improvementPlanBundleProvider(42).overrideWith(
          (ref) async => ImprovementPlanBundle(
            evaluationId: 42,
            actions: resolvedActions,
            progress: resolvedProgress,
          ),
        ),
        improvementPlanBundleProvider(39).overrideWith(
          (ref) async => const ImprovementPlanBundle(
            evaluationId: 39,
            actions: [],
            progress: ImprovementProgress(
              evaluationId: 39,
              total: 0,
              pending: 0,
              inProgress: 0,
              completed: 0,
              cancelled: 0,
              progressPercentage: 0,
            ),
          ),
        ),
        aiRecommendationsProvider(
          42,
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
        home: const ImprovementScreen(initialTab: ImprovementInitialTab.plan),
      ),
    );
  }

  testWidgets(
    'M12.12-R01 renders tab order, institutional header, 5 KPIs, AI provenance, and evaluation selector',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(753, 1205));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildSubject(membership: membershipManager));
      await tester.pumpAndSettle();

      // Orden de pestañas: Recomendaciones primero, Plan de mejora segundo (activo inicialmente).
      final tabBar = tester.widget<TabBar>(find.byType(TabBar));
      expect((tabBar.tabs[0] as Tab).text, 'Recomendaciones');
      expect((tabBar.tabs[1] as Tab).text, 'Plan de mejora');
      expect(tabBar.controller?.index, 1);

      // Encabezado institucional.
      expect(find.text('MEJORA CONTINUA'), findsOneWidget);
      expect(find.text('Plan de mejora ASG'), findsOneWidget);
      expect(
        find.text(
          'Gestiona las acciones de mejora de tu empresa y da seguimiento a su cumplimiento.',
        ),
        findsOneWidget,
      );
      expect(find.text('Evaluación #42'), findsOneWidget);
      expect(find.text('Cambiar evaluación'), findsOneWidget);

      // Cinco KPI con datos reales del fixture y porcentaje oficial.
      expect(find.text('Progreso del plan de mejora'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('Pendientes'), findsOneWidget);
      expect(find.text('En progreso'), findsWidgets);
      expect(find.text('Completadas'), findsOneWidget);
      expect(find.text('Canceladas'), findsOneWidget);
      expect(find.text('Avance de acciones activas'), findsOneWidget);
      expect(find.text('25%'), findsOneWidget);
      expect(
        find.text(
          'El porcentaje se calcula excluyendo las acciones canceladas.',
        ),
        findsOneWidget,
      );

      // Procedencia IA exclusivamente cuando aiRecommendationId != null (1 de 3).
      expect(find.text('Originada mediante IA'), findsOneWidget);

      // Selector de evaluación operativo con N/D.
      await tester.tap(find.text('Cambiar evaluación'));
      await tester.pumpAndSettle();

      expect(find.text('Evaluación #39'), findsOneWidget);
      expect(find.text('20/11/2026 · 8.9/10'), findsOneWidget);
      expect(find.text('15/08/2026 · N/D'), findsOneWidget);

      await tester.tap(find.text('Evaluación #39'));
      await tester.pumpAndSettle();

      expect(find.text('Evaluación #39'), findsOneWidget);
      expect(
        find.text('No hay acciones de mejora registradas.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'M12.12-R01 filters by description, title, gap, responsible, status, clears filters, and keeps progress fixed',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildSubject(membership: membershipManager));
      await tester.pumpAndSettle();

      expect(find.text('Mostrando 3 de 3 acciones'), findsOneWidget);

      // Filtro por descripción (action.description).
      final searchField = find.byType(TextFormField);
      await tester.ensureVisible(searchField);
      await tester.enterText(searchField, 'trimestralmente');
      await tester.pumpAndSettle();

      expect(find.text('Mostrando 1 de 3 acciones'), findsOneWidget);
      expect(
        find.text('Programa de capacitación en seguridad laboral'),
        findsOneWidget,
      );
      expect(
        find.text('Implementar tablero de consumo eléctrico'),
        findsNothing,
      );
      // Progreso oficial conservado al filtrar.
      expect(find.text('25%'), findsOneWidget);

      // Filtro por brecha.
      await tester.enterText(searchField, 'comité formalizado');
      await tester.pumpAndSettle();
      expect(find.text('Mostrando 1 de 3 acciones'), findsOneWidget);
      expect(find.text('Política de ética y anticorrupción'), findsOneWidget);

      // Filtro por responsable.
      await tester.enterText(searchField, 'Responsable de Planta');
      await tester.pumpAndSettle();
      expect(find.text('Mostrando 1 de 3 acciones'), findsOneWidget);
      expect(
        find.text('Implementar tablero de consumo eléctrico'),
        findsOneWidget,
      );

      // Limpiar filtros.
      final clearButton = find.text('Limpiar filtros');
      await tester.ensureVisible(clearButton);
      await tester.pumpAndSettle();
      await tester.tap(clearButton);
      await tester.pumpAndSettle();
      expect(find.text('Mostrando 3 de 3 acciones'), findsOneWidget);

      // Filtro por estado sin coincidencias -> estado vacío diferenciado.
      final statusDropdown = find.text('Todos los estados');
      await tester.ensureVisible(statusDropdown);
      await tester.pumpAndSettle();
      await tester.tap(statusDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelada').last);
      await tester.pumpAndSettle();

      expect(find.text('Mostrando 0 de 3 acciones'), findsOneWidget);
      expect(find.text('No se encontraron acciones'), findsOneWidget);
      expect(find.text('25%'), findsOneWidget);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'M12.12-R01 hides Nueva acción in Recomendaciones, restricts read-only, and updates status from menu',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      ImprovementStatus? updatedTo;
      final fakeRepo = _FakeImprovementRepository(
        onUpdateStatus: (_, __, status) => updatedTo = status,
      );

      await tester.pumpWidget(
        buildSubject(
          membership: membershipManager,
          actions: [sampleActions.first],
          extraOverrides: [
            improvementRepositoryProvider.overrideWithValue(fakeRepo),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nueva acción'), findsOneWidget);

      // Actualizar estado desde el menú contextual.
      final menuTrigger = find.byIcon(Icons.more_vert_rounded);
      await tester.ensureVisible(menuTrigger);
      await tester.pumpAndSettle();
      await tester.tap(menuTrigger);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Completada').last);
      await tester.pumpAndSettle();
      expect(updatedTo, ImprovementStatus.completed);

      // Cambiar a Recomendaciones -> botón Nueva acción ausente.
      await tester.tap(find.text('Recomendaciones'));
      await tester.pumpAndSettle();
      expect(find.text('Nueva acción'), findsNothing);

      // Usuario AUDITOR: sin Nueva acción ni menú, pero con acceso a Ver detalles.
      await tester.pumpWidget(
        buildSubject(
          membership: membershipAuditor,
          actions: [sampleActions.first],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nueva acción'), findsNothing);
      expect(find.byIcon(Icons.more_vert_rounded), findsNothing);

      final detailBtn = find.text('Ver detalles');
      await tester.ensureVisible(detailBtn);
      await tester.pumpAndSettle();
      await tester.tap(detailBtn);
      await tester.pumpAndSettle();
      expect(find.text('Brecha identificada'), findsOneWidget);
      expect(find.text('Editar acción'), findsNothing);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('M12.12-R01 preserves error state with retry', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      buildSubject(
        membership: membershipManager,
        extraOverrides: [
          improvementPlanBundleProvider(42).overrideWith(
            (ref) async => throw Exception('Error de red simulado'),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No se pudo cargar el plan de mejora'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in const [
    Size(320, 640),
    Size(390, 844),
    Size(753, 1205),
    Size(1205, 753),
    Size(640, 320),
  ]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets(
        'M12.12-R01 responsive layout has zero overflow at ${size.width.toInt()}x${size.height.toInt()} (${scale}x)',
        (tester) async {
          await tester.binding.setSurfaceSize(size);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            buildSubject(membership: membershipManager, textScale: scale),
          );
          await tester.pumpAndSettle();

          expect(find.text('Plan de mejora ASG'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
