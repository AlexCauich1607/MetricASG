import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/features/analysis/data/analysis_repository.dart';
import 'package:metric_asg/features/analysis/models/analysis_models.dart';
import 'package:metric_asg/features/analysis/models/evaluation_result.dart';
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

class _FakeImprovementRepository extends ImprovementRepository {
  _FakeImprovementRepository({this.onGenerate})
    : super(
        ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: InMemorySessionStore(),
        ),
      );

  final VoidCallback? onGenerate;

  @override
  Future<List<AiRecommendationItem>> generateAiRecommendations(
    int evaluationId,
  ) async {
    onGenerate?.call();
    return const [];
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

  final membershipManagerCompany20 = UserCompanyMembership(
    membershipId: 3,
    companyId: 20,
    companyName: 'EcoTech',
    role: CompanyRole.asgManager,
    joinedAt: DateTime(2026, 2, 1),
  );

  final membershipAuditor = UserCompanyMembership(
    membershipId: 2,
    companyId: 10,
    companyName: 'Plenumsoft',
    role: CompanyRole.auditor,
    joinedAt: DateTime(2026, 1, 1),
  );

  final officialResult42 = EvaluationResult.fromJson({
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
        'components': const [],
        'unassigned_indicators': const [],
      },
      {
        'ambit_id': 2,
        'ambit_name': 'Social',
        'score': 8.6,
        'letter': 'S',
        'color': '#1464BC',
        'maturity_level': 'Intermedio',
        'maturity_color': '#13b46e',
        'feedback': 'Ampliar capacitación anual.',
        'components': const [],
        'unassigned_indicators': const [],
      },
      {
        'ambit_id': 3,
        'ambit_name': 'Gobernanza',
        'score': 8.3,
        'letter': 'G',
        'color': '#442398',
        'maturity_level': 'Intermedio',
        'maturity_color': '#13b46e',
        'feedback': 'Formalizar comité de ética.',
        'components': const [],
        'unassigned_indicators': const [],
      },
    ],
  });

  final officialResult55Company20 = EvaluationResult.fromJson({
    ...fixtureLatestResultsJson,
    'evaluation_id': 55,
    'date': '2026-12-01',
    'ambits': [
      {
        'ambit_id': 1,
        'ambit_name': 'Ambiental',
        'score': 6.4,
        'letter': 'A',
        'color': '#32A344',
        'maturity_level': 'Básico',
        'maturity_color': '#b77914',
        'feedback': 'Implementar inventario de emisiones.',
        'components': const [],
        'unassigned_indicators': const [],
      },
    ],
  });

  final sampleAiItems = [
    const AiRecommendationItem(
      id: 101,
      indicatorId: 12,
      gapDescription: 'Falta de monitoreo continuo de energía eléctrica.',
      title: 'Instalar submedidores inteligentes',
      description: 'Colocar submedidores por línea productiva.',
      justification: 'Permite detectar picos de consumo oportunamente.',
      priority: ImprovementPriority.high,
      status: AiRecommendationStatus.pending,
    ),
    const AiRecommendationItem(
      id: 102,
      indicatorId: null,
      gapDescription: 'Capacitación incompleta en seguridad laboral.',
      title: 'Programa anual de inducción SST',
      description: 'Calendarizar capacitaciones trimestrales.',
      justification: 'Reduce incidentes en planta.',
      priority: ImprovementPriority.medium,
      status: AiRecommendationStatus.accepted,
      improvementActionId: 8,
    ),
    const AiRecommendationItem(
      id: 103,
      indicatorId: null,
      gapDescription: 'Falta de política de compras verdes.',
      title: 'Guía de compras sostenibles',
      description: 'Documentar criterios ambientales para proveedores.',
      justification: null,
      priority: ImprovementPriority.low,
      status: AiRecommendationStatus.rejected,
    ),
  ];

  final linkedAction8 = ImprovementAction(
    id: 8,
    evaluationId: 42,
    aiRecommendationId: 102,
    title: 'Programa anual de inducción SST',
    gapDescription: 'Capacitación incompleta en seguridad laboral.',
    description: 'Calendarizar capacitaciones trimestrales.',
    priority: ImprovementPriority.medium,
    responsible: 'Recursos Humanos',
    targetDate: DateTime(2027, 4, 10),
    status: ImprovementStatus.inProgress,
    createdAt: DateTime.utc(2026, 11, 26),
    updatedAt: DateTime.utc(2026, 11, 27),
  );

  final evaluationsCompany10 = [
    HistoryEvaluationItem(
      evaluationId: 42,
      date: DateTime(2026, 11, 20),
      globalScore: 8.9,
      ambits: const [],
    ),
    HistoryEvaluationItem(
      evaluationId: 39,
      date: DateTime(2026, 8, 15),
      globalScore: 7.4,
      ambits: const [],
    ),
  ];

  final evaluationsCompany20 = [
    HistoryEvaluationItem(
      evaluationId: 55,
      date: DateTime(2026, 12, 1),
      globalScore: 6.4,
      ambits: const [],
    ),
  ];

  Widget buildSubject({
    required UserCompanyMembership membership,
    EvaluationResult? latestResult,
    List<AiRecommendationItem>? aiItems,
    List<ImprovementAction>? planActions42,
    double textScale = 1.0,
    ImprovementInitialTab initialTab = ImprovementInitialTab.recommendations,
    List<Override> extraOverrides = const [],
  }) {
    final resolvedResult = latestResult ?? officialResult42;
    final resolvedAi = aiItems ?? sampleAiItems;
    final resolvedActions = planActions42 ?? [linkedAction8];

    return ProviderScope(
      key: ValueKey(
        'rec_scope_${membership.membershipId}_${membership.role.apiValue}_${extraOverrides.length}',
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
              memberships: [membership, membershipManagerCompany20],
              selectedCompanyId: membership.companyId,
            ),
          ),
        ),
        completedEvaluationsForPlanProvider.overrideWith((ref) async {
          final companyId = ref.watch(
            companyContextProvider.select((s) => s.selectedCompanyId),
          );
          if (companyId == 20) return evaluationsCompany20;
          return evaluationsCompany10;
        }),
        latestAnalysisResultProvider.overrideWith((ref) async {
          final companyId = ref.watch(
            companyContextProvider.select((s) => s.selectedCompanyId),
          );
          if (companyId == 20) return officialResult55Company20;
          return resolvedResult;
        }),
        evaluationResultByIdProvider(42).overrideWith((ref) async => resolvedResult),
        evaluationResultByIdProvider(39).overrideWith((ref) async => resolvedResult),
        evaluationResultByIdProvider(55).overrideWith((ref) async => officialResult55Company20),
        improvementPlanBundleProvider(42).overrideWith(
          (ref) async => ImprovementPlanBundle(
            evaluationId: 42,
            actions: resolvedActions,
            progress: const ImprovementProgress(
              evaluationId: 42,
              total: 1,
              pending: 0,
              inProgress: 1,
              completed: 0,
              cancelled: 0,
              progressPercentage: 100,
            ),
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
        improvementPlanBundleProvider(55).overrideWith(
          (ref) async => const ImprovementPlanBundle(
            evaluationId: 55,
            actions: [],
            progress: ImprovementProgress(
              evaluationId: 55,
              total: 0,
              pending: 0,
              inProgress: 0,
              completed: 0,
              cancelled: 0,
              progressPercentage: 0,
            ),
          ),
        ),
        aiRecommendationsProvider(42).overrideWith((ref) async => resolvedAi),
        aiRecommendationsProvider(
          55,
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
        home: ImprovementScreen(initialTab: initialTab),
      ),
    );
  }

  testWidgets(
    'M12.12-R02 renders institutional header, methodological ambits before AI, 4 KPIs, states, and explicit generation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(753, 1205));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var generatedCount = 0;
      final fakeRepo = _FakeImprovementRepository(
        onGenerate: () => generatedCount++,
      );

      await tester.pumpWidget(
        buildSubject(
          membership: membershipManager,
          extraOverrides: [
            improvementRepositoryProvider.overrideWithValue(fakeRepo),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Navegar a Recomendaciones.
      await tester.tap(find.text('Recomendaciones'));
      await tester.pumpAndSettle();

      // No auto-genera IA al entrar y no hay botón Nueva acción.
      expect(generatedCount, 0);
      expect(find.text('Nueva acción'), findsNothing);

      // Encabezado institucional y fecha oficial.
      expect(find.text('MEJORA CONTINUA'), findsOneWidget);
      expect(find.text('Recomendaciones ASG'), findsOneWidget);
      expect(find.text('Última evaluación: 20/11/2026'), findsOneWidget);

      // Recomendaciones metodológicas antes del bloque IA.
      final ambitPos = tester.getTopLeft(find.text('Ambiental')).dy;
      final aiHeaderPos =
          tester.getTopLeft(find.text('Recomendaciones generadas con IA')).dy;
      expect(ambitPos, lessThan(aiHeaderPos));

      expect(find.text('Recomendaciones del ámbito'), findsNWidgets(3));
      expect(
        find.text('Mantener auditorías energéticas trimestrales.'),
        findsOneWidget,
      );
      expect(find.text('9.8 /10'), findsOneWidget);
      expect(find.text('8.6 /10'), findsOneWidget);
      expect(find.text('8.3 /10'), findsOneWidget);

      // 4 KPIs de IA.
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('Pendientes'), findsOneWidget);
      expect(find.text('Aceptadas'), findsOneWidget);
      expect(find.text('Rechazadas'), findsOneWidget);

      // Estados pendiente, aceptada y rechazada.
      expect(find.text('Pendiente de revisión'), findsOneWidget);
      expect(find.text('Aceptada'), findsOneWidget);
      expect(find.text('Rechazada'), findsOneWidget);
      expect(find.text('Incorporada al plan de mejora.'), findsOneWidget);
      expect(
        find.text('Rechazada. No incorporada al plan de mejora.'),
        findsOneWidget,
      );
      expect(find.text('Indicador asociado: 12'), findsOneWidget);

      // Generación explícita al pulsar el botón.
      final generateBtn = find.text('Generar recomendaciones IA');
      await tester.ensureVisible(generateBtn);
      await tester.pumpAndSettle();
      await tester.tap(generateBtn);
      await tester.pumpAndSettle();
      expect(generatedCount, 1);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'M12.12-R02 keeps Plan de mejora historical selection independent, navigates via CTA & linked action, and handles company switch',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(753, 1205));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildSubject(
          membership: membershipManager,
          initialTab: ImprovementInitialTab.plan,
        ),
      );
      await tester.pumpAndSettle();

      // Seleccionar evaluación histórica #39 en Plan de mejora.
      await tester.tap(find.text('Cambiar evaluación'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Evaluación #39'));
      await tester.pumpAndSettle();
      expect(find.text('Evaluación #39'), findsOneWidget);

      // Cambiar a Recomendaciones -> sigue mostrando última evaluación oficial #42 (20/11/2026).
      await tester.tap(find.text('Recomendaciones'));
      await tester.pumpAndSettle();
      expect(find.text('Última evaluación: 20/11/2026'), findsOneWidget);

      // Volver manualmente a Plan de mejora -> conserva #39.
      await tester.tap(find.text('Plan de mejora'));
      await tester.pumpAndSettle();
      expect(find.text('Evaluación #39'), findsOneWidget);

      // Ir a Recomendaciones y pulsar "Ver acción de mejora" -> cambia a #42 y abre detalle de acción #8.
      await tester.tap(find.text('Recomendaciones'));
      await tester.pumpAndSettle();
      final viewActionBtn = find.text('Ver acción de mejora');
      await tester.ensureVisible(viewActionBtn);
      await tester.pumpAndSettle();
      await tester.tap(viewActionBtn);
      await tester.pumpAndSettle();

      expect(find.text('Evaluación #42'), findsOneWidget);
      expect(find.text('Brecha identificada'), findsOneWidget);
      expect(find.text('Recursos Humanos'), findsWidgets);

      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      // Volver a #39, luego usar tarjeta inferior "Consultar plan de mejora" -> lleva a #42.
      await tester.tap(find.text('Cambiar evaluación'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Evaluación #39'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Recomendaciones'));
      await tester.pumpAndSettle();
      final ctaBtn = find.text('Consultar plan de mejora');
      await tester.ensureVisible(ctaBtn);
      await tester.pumpAndSettle();
      await tester.tap(ctaBtn);
      await tester.pumpAndSettle();
      expect(find.text('Evaluación #42'), findsOneWidget);

      // Cambio de empresa reinicia ambos contextos sin datos obsoletos.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ImprovementScreen)),
      );
      final notifier =
          container.read(companyContextProvider.notifier)
              as _TestCompanyNotifier;
      notifier.switchCompany(20);
      await tester.pumpAndSettle();

      expect(find.text('Evaluación #55'), findsOneWidget);
      await tester.tap(find.text('Recomendaciones'));
      await tester.pumpAndSettle();
      expect(find.text('Última evaluación: 01/12/2026'), findsOneWidget);
      expect(find.text('Implementar inventario de emisiones.'), findsOneWidget);
      expect(
        find.text('Mantener auditorías energéticas trimestrales.'),
        findsNothing,
      );

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'M12.12-R02 handles missing linked action, AUDITOR role restrictions, and AI error preserving methodological feedback',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Acción vinculada inexistente en el plan -> aviso recuperable sin abrir otra acción.
      await tester.pumpWidget(
        buildSubject(membership: membershipManager, planActions42: const []),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recomendaciones'));
      await tester.pumpAndSettle();

      final viewActionBtn = find.text('Ver acción de mejora');
      await tester.ensureVisible(viewActionBtn);
      await tester.pumpAndSettle();
      await tester.tap(viewActionBtn);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'No fue posible localizar la acción vinculada en esta evaluación.',
        ),
        findsOneWidget,
      );
      expect(find.text('Última actualización'), findsNothing);

      // Error de servicio IA -> recomendaciones metodológicas siguen visibles.
      await tester.pumpWidget(
        buildSubject(
          membership: membershipManager,
          extraOverrides: [
            aiRecommendationsProvider(
              42,
            ).overrideWith((ref) async => throw Exception('Falla temporal IA')),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recomendaciones'));
      await tester.pumpAndSettle();

      expect(
        find.text('Mantener auditorías energéticas trimestrales.'),
        findsOneWidget,
      );
      expect(
        find.text('No pudimos consultar las recomendaciones IA.'),
        findsOneWidget,
      );
      expect(find.text('Reintentar consulta'), findsOneWidget);

      // Rol AUDITOR -> ve recomendaciones metodológicas, sin botón generar IA y acceso restringido.
      await tester.pumpWidget(buildSubject(membership: membershipAuditor));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recomendaciones'));
      await tester.pumpAndSettle();

      expect(
        find.text('Mantener auditorías energéticas trimestrales.'),
        findsOneWidget,
      );
      expect(find.text('Generar recomendaciones IA'), findsNothing);
      expect(find.text('Acceso restringido'), findsOneWidget);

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
        'M12.12-R02 responsive layout has zero overflow at ${size.width.toInt()}x${size.height.toInt()} (${scale}x)',
        (tester) async {
          await tester.binding.setSurfaceSize(size);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            buildSubject(membership: membershipManager, textScale: scale),
          );
          await tester.pumpAndSettle();

          final recTab = find.text('Recomendaciones');
          await tester.ensureVisible(recTab);
          await tester.pumpAndSettle();
          await tester.tap(recTab);
          await tester.pumpAndSettle();

          expect(find.text('Recomendaciones ASG'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'HU-076 T01: botón Generar recomendaciones IA favorece una línea cuando hay espacio y se adapta sin overflow a 320dp 2.0x',
    (tester) async {
      for (final config in const [
        (size: Size(390, 844), scale: 1.0, expectSingleLine: false),
        (size: Size(753, 1205), scale: 1.0, expectSingleLine: true),
        (size: Size(320, 640), scale: 2.0, expectSingleLine: false),
      ]) {
        await tester.binding.setSurfaceSize(config.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildSubject(
            membership: membershipManager,
            textScale: config.scale,
            aiItems: const [],
          ),
        );
        await tester.pumpAndSettle();

        final recTab = find.text('Recomendaciones');
        await tester.ensureVisible(recTab);
        await tester.pumpAndSettle();
        await tester.tap(recTab);
        await tester.pumpAndSettle();

        final labelFinder = find.text('Generar recomendaciones IA');
        await tester.ensureVisible(labelFinder);
        await tester.pumpAndSettle();
        expect(labelFinder, findsOneWidget);

        final buttonFinder = find.ancestor(
          of: labelFinder,
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        );
        final buttonSize = tester.getSize(buttonFinder);
        expect(
          buttonSize.height,
          greaterThanOrEqualTo(48.0),
        );

        final textSize = tester.getSize(labelFinder);
        if (config.expectSingleLine) {
          // A 1.0x (15px * ~1.4 = ~21px), una sola línea debe medir <= 30 dp de alto.
          expect(
            textSize.height,
            lessThanOrEqualTo(30.0),
            reason:
                'Generar recomendaciones IA debe permanecer en una línea en ${config.size}',
          );
        }
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'DT-M12-03: tarjeta IA completa y sus estados relevantes se renderizan sin overflow a 320x640 con escala 2.0',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. Con tarjetas IA en estados pendiente, aceptada (con acción vinculada) y rechazada.
      await tester.pumpWidget(
        buildSubject(
          membership: membershipManager,
          textScale: 2.0,
          aiItems: sampleAiItems,
        ),
      );
      await tester.pumpAndSettle();

      final recTab = find.text('Recomendaciones');
      await tester.ensureVisible(recTab);
      await tester.pumpAndSettle();
      await tester.tap(recTab);
      await tester.pumpAndSettle();

      final scrollableFinder = find.byType(Scrollable).last;
      for (final targetText in const [
        'Recomendaciones generadas con IA',
        'Generar recomendaciones IA',
        'Instalar submedidores inteligentes',
        'Aceptar propuesta',
        'Rechazar',
        'Ver acción de mejora',
        'Rechazada. No incorporada al plan de mejora.',
      ]) {
        final finder = find.text(targetText);
        if (finder.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            finder,
            250,
            scrollable: scrollableFinder,
          );
        }
        await tester.ensureVisible(finder.first);
        await tester.pumpAndSettle();
        expect(finder, findsWidgets, reason: 'Debe renderizarse "$targetText"');
        expect(tester.takeException(), isNull);
      }

      // 2. Estado vacío sin recomendaciones IA.
      await tester.pumpWidget(
        buildSubject(
          membership: membershipManager,
          textScale: 2.0,
          aiItems: const [],
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Recomendaciones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recomendaciones'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 3. Estado de error en generación/carga IA.
      await tester.pumpWidget(
        buildSubject(
          membership: membershipManager,
          textScale: 2.0,
          extraOverrides: [
            aiRecommendationsProvider(42).overrideWith(
              (ref) async => throw StateError('AI unavailable'),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Recomendaciones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recomendaciones'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
