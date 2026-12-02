import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:metric_asg/app/router/app_router.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/app/theme/asg_tokens.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/core/widgets/asg_company_context_card.dart';
import 'package:metric_asg/core/widgets/asg_design_system.dart';
import 'package:metric_asg/features/analysis/data/analysis_repository.dart';
import 'package:metric_asg/features/analysis/models/analysis_models.dart';
import 'package:metric_asg/features/analysis/models/evaluation_result.dart';
import 'package:metric_asg/features/analysis/presentation/analysis_screen.dart';
import 'package:metric_asg/features/auth/data/auth_repository.dart';
import 'package:metric_asg/features/auth/models/auth_models.dart';
import 'package:metric_asg/features/company/data/company_repository.dart';
import 'package:metric_asg/features/company/models/company_models.dart';
import 'package:metric_asg/features/company/presentation/company_screen.dart';
import 'package:metric_asg/features/dashboard/data/dashboard_repository.dart';
import 'package:metric_asg/features/dashboard/presentation/dashboard_screen.dart';
import 'package:metric_asg/features/dashboard/presentation/widgets/dashboard_performance_chart_card.dart';
import 'package:metric_asg/features/dashboard/presentation/widgets/dashboard_schedule_card.dart';
import 'package:metric_asg/features/dashboard/presentation/widgets/dashboard_state_views.dart';
import 'package:metric_asg/features/evaluation/data/evaluation_repository.dart';
import 'package:metric_asg/features/evaluation/models/evaluation_models.dart';
import 'package:metric_asg/features/evaluation/presentation/evaluation_controller.dart';
import 'package:metric_asg/features/evaluation/presentation/evaluation_screen.dart';
import 'package:metric_asg/features/improvement/data/improvement_repository.dart';
import 'package:metric_asg/features/notifications/data/notifications_provider.dart';

import '../fixtures/api_fixtures.dart';

class _TestAuthNotifier extends AuthStateNotifier {
  _TestAuthNotifier(super.ref, AuthState initial) {
    state = initial;
  }
}

class _TestCompanyNotifier extends CompanyContextNotifier {
  _TestCompanyNotifier(super.ref, CompanyContextState initial)
    : super(initialState: initial);

  int loadCalls = 0;

  @override
  Future<void> loadMemberships({int? preferredCompanyId}) async {
    loadCalls++;
  }
}

class _FakeEvalGateway implements EvaluationGateway {
  @override
  Future<EvaluationDraft?> getDraft(
    int companyId, {
    CancelToken? cancelToken,
  }) async => null;

  @override
  Future<EvaluationStructure> getStructure({CancelToken? cancelToken}) async =>
      EvaluationStructure.fromJson(fixtureEvaluationStructureJson);

  @override
  Future<EvaluationDraftSaveResult> saveDraft({
    required int companyId,
    required Map<int, int> responses,
  }) async =>
      const EvaluationDraftSaveResult(evaluationId: 77, status: 'DRAFT');

  @override
  Future<EvaluationSubmitResult> submitEvaluation({
    required int companyId,
    required Map<int, int> responses,
  }) async => const EvaluationSubmitResult(
    evaluationId: 77,
    globalScore: 8.5,
    globalMaturityLevelId: 2,
    status: 'COMPLETED',
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  final baseMembership = UserCompanyMembership(
    membershipId: 1,
    companyId: 10,
    companyName: 'Plenumsoft Organización de Sostenibilidad',
    role: CompanyRole.companyAdmin,
    joinedAt: DateTime.utc(2026, 1, 1),
  );

  const baseUser = StoredUserSummary(
    id: 1,
    name: 'Alex',
    email: 'alex@empresa.com',
    role: 'user',
  );

  EvaluationResult fixtureResult() =>
      EvaluationResult.fromJson(fixtureLatestResultsJson);

  DashboardData buildDashboardData({
    String companyName = 'Plenumsoft Organización de Sostenibilidad',
    CompanyRole role = CompanyRole.companyAdmin,
    CompanyDetail? companyDetail,
    EvaluationResult? latestResult,
    bool omitResult = false,
    EvaluationAvailability? availability,
  }) {
    final effectiveDetail =
        companyDetail ??
        CompanyDetail(
          id: 10,
          name: companyName,
          active: true,
          biannualEvaluation: false,
          nextEvaluation: DateTime(2027, 5, 24),
        );
    return DashboardData(
      companyId: 10,
      companyName: companyName,
      role: role,
      companyDetail: effectiveDetail,
      latestResult: omitResult ? null : (latestResult ?? fixtureResult()),
      availability:
          availability ??
          EvaluationAvailability.evaluate(
            company: effectiveDetail,
            role: role,
            now: DateTime(2026, 12, 1),
          ),
    );
  }

  Widget wrapDashboard({
    Key? scopeKey,
    StoredUserSummary? user = baseUser,
    CompanyContextState? companyState,
    Future<DashboardData?> Function(Ref ref)? dashboardLoader,
    double textScale = 1.0,
    void Function(_TestCompanyNotifier notifier)? onCompanyNotifier,
  }) {
    final effectiveCompanyState =
        companyState ??
        CompanyContextState(
          memberships: [baseMembership],
          selectedCompanyId: 10,
        );

    return ProviderScope(
      key: scopeKey,
      overrides: [
        sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
        authStateProvider.overrideWith(
          (ref) => _TestAuthNotifier(
            ref,
            AuthState(status: AuthStatus.authenticated, user: user),
          ),
        ),
        companyContextProvider.overrideWith((ref) {
          final notifier = _TestCompanyNotifier(ref, effectiveCompanyState);
          onCompanyNotifier?.call(notifier);
          return notifier;
        }),
        dashboardProvider.overrideWith(
          dashboardLoader ?? (ref) async => buildDashboardData(),
        ),
        unreadNotificationsCountProvider.overrideWith((ref) async => 2),
      ],
      child: MaterialApp(
        theme: buildAsgTheme(),
        home: Builder(
          builder:
              (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: const DashboardScreen(),
              ),
        ),
      ),
    );
  }

  group('M12.06 Responsive layout resolver & boundary rules', () {
    test(
      'classifies 599/600, 839/840, 1199/1200 and never creates 2+1 orphan row for 3 ambits',
      () {
        // Compacto (< 600)
        final w599 = resolveDashboardLayoutConfig(
          availableWidth: 599,
          textScale: 1.0,
          ambitCount: 3,
        );
        expect(w599.screenSize, AsgScreenSize.compact);
        expect(w599.kpiMode, DashboardKpiLayoutMode.stackedSingleColumn);
        expect(w599.sideBySideInsights, isFalse);

        // Límite 600 (medium estrecho): 600 - 48 = 552 < 3*180 + 32 (572) -> apila 1 col (sin 2+1)
        final w600 = resolveDashboardLayoutConfig(
          availableWidth: 600,
          textScale: 1.0,
          ambitCount: 3,
        );
        expect(w600.screenSize, AsgScreenSize.medium);
        expect(w600.kpiMode, DashboardKpiLayoutMode.stackedSingleColumn);

        // Medium 753: 753 - 48 = 705 >= 572 -> Hero ancho completo + 3 ámbitos en una fila
        final w753 = resolveDashboardLayoutConfig(
          availableWidth: 753,
          textScale: 1.0,
          ambitCount: 3,
        );
        expect(w753.screenSize, AsgScreenSize.medium);
        expect(w753.kpiMode, DashboardKpiLayoutMode.heroAboveThreeAmbitsRow);

        // Medium 753 a 2.0x -> apila verticalmente para priorizar legibilidad
        final w753Scaled2x = resolveDashboardLayoutConfig(
          availableWidth: 753,
          textScale: 2.0,
          ambitCount: 3,
        );
        expect(
          w753Scaled2x.kpiMode,
          DashboardKpiLayoutMode.stackedSingleColumn,
        );
        expect(w753Scaled2x.sideBySideInsights, isFalse);

        // Límites 839 / 840
        final w839 = resolveDashboardLayoutConfig(
          availableWidth: 839,
          textScale: 1.0,
          ambitCount: 3,
        );
        final w840 = resolveDashboardLayoutConfig(
          availableWidth: 840,
          textScale: 1.0,
          ambitCount: 3,
        );
        expect(w839.screenSize, AsgScreenSize.medium);
        expect(w840.screenSize, AsgScreenSize.expanded);
        expect(w840.kpiMode, DashboardKpiLayoutMode.heroAboveThreeAmbitsRow);
        expect(w840.sideBySideInsights, isTrue);

        // Límites 1199 / 1200 -> 4 tarjetas horizontales y 60/40 insights
        final w1199 = resolveDashboardLayoutConfig(
          availableWidth: 1199,
          textScale: 1.0,
          ambitCount: 3,
        );
        final w1200 = resolveDashboardLayoutConfig(
          availableWidth: 1200,
          textScale: 1.0,
          ambitCount: 3,
        );
        expect(w1199.screenSize, AsgScreenSize.expanded);
        expect(w1200.screenSize, AsgScreenSize.large);
        expect(w1199.kpiMode, DashboardKpiLayoutMode.fourCardRow);
        expect(w1200.kpiMode, DashboardKpiLayoutMode.fourCardRow);
        expect(w1200.sideBySideInsights, isTrue);

        // 1205 dp a 2.0x nunca fuerza 4 tarjetas en fila
        final w1205Scaled2x = resolveDashboardLayoutConfig(
          availableWidth: 1205,
          textScale: 2.0,
          ambitCount: 3,
        );
        expect(
          w1205Scaled2x.kpiMode,
          isNot(DashboardKpiLayoutMode.fourCardRow),
        );
        expect(w1205Scaled2x.sideBySideInsights, isFalse);
      },
    );
  });

  group('M12.06 Responsive matrix with loaded results (1.0x, 1.3x, 2.0x)', () {
    const matrixWidths = [
      320.0,
      390.0,
      430.0,
      599.0,
      600.0,
      753.0,
      839.0,
      840.0,
      1199.0,
      1200.0,
      1205.0,
    ];

    for (final width in matrixWidths) {
      testWidgets(
        'renders Dashboard with results cleanly at ${width.toInt()} dp (1.0x and 1.3x) without overflow',
        (tester) async {
          for (final scale in const [1.0, 1.3]) {
            await tester.binding.setSurfaceSize(Size(width, 840));
            addTearDown(() => tester.binding.setSurfaceSize(null));

            await tester.pumpWidget(wrapDashboard(textScale: scale));
            await tester.pumpAndSettle();

            expect(find.byType(AsgCompanyContextCard), findsOneWidget);
            expect(find.byType(AsgGlobalHeroCard), findsOneWidget);
            expect(find.byType(AsgAmbitMetricCard), findsNWidgets(3));
            expect(find.byType(DashboardPerformanceChartCard), findsOneWidget);
            expect(find.byType(DashboardScheduleCard), findsOneWidget);
            expect(
              tester.takeException(),
              isNull,
              reason: 'Unexpected exception at width=$width scale=$scale',
            );
          }
        },
      );
    }

    for (final criticalWidth in const [320.0, 390.0, 753.0, 1205.0]) {
      testWidgets(
        'renders Dashboard with loaded results cleanly at ${criticalWidth.toInt()} dp and 2.0x text scale',
        (tester) async {
          await tester.binding.setSurfaceSize(Size(criticalWidth, 840));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(wrapDashboard(textScale: 2.0));
          await tester.pumpAndSettle();

          expect(find.text('¡Bienvenido, Alex!'), findsOneWidget);
          expect(find.text('8.9'), findsOneWidget);
          expect(find.text('/10'), findsOneWidget);
          expect(find.byType(AsgAmbitMetricCard), findsNWidgets(3));
          expect(find.text('Perfil de desempeño ASG'), findsOneWidget);
          expect(find.text('Próximo autodiagnóstico'), findsOneWidget);
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow or exception at width=$criticalWidth scale=2.0',
          );
        },
      );
    }
  });

  group('M12.06 Institutional composition, gauge, iconography, chart & contrast', () {
    testWidgets(
      'verifies institutional copy, fallback greeting, context card, gauge logo, semantic ambit icons, blue scores, and 0-10 chart',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1205, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // 1. Con nombre real de usuario
        await tester.pumpWidget(wrapDashboard(user: baseUser));
        await tester.pumpAndSettle();

        expect(find.text('RESUMEN DE SOSTENIBILIDAD'), findsOneWidget);
        expect(find.text('¡Bienvenido, Alex!'), findsOneWidget);
        expect(
          find.text(
            'Consulta y da seguimiento al desempeño ASG de tus organizaciones.',
          ),
          findsOneWidget,
        );
        expect(find.text('Empresa activa'), findsOneWidget);
        expect(find.text('Contexto empresarial seleccionado'), findsOneWidget);
        expect(find.text('Periodo evaluado'), findsOneWidget);
        expect(find.text('Última evaluación empresarial'), findsOneWidget);
        expect(find.text('Desempeño ASG'), findsOneWidget);
        expect(
          find.text('Indicadores de la última evaluación.'),
          findsOneWidget,
        );
        expect(find.text('Desempeño global ASG'), findsOneWidget);
        expect(find.text('Consultar resultados'), findsOneWidget);
        expect(find.text('Perfil de desempeño ASG'), findsOneWidget);
        expect(
          find.text('Puntuación obtenida por ámbito en una escala de 0 a 10.'),
          findsOneWidget,
        );
        expect(find.text('Próximo autodiagnóstico'), findsOneWidget);
        expect(
          find.text('Planificación del ciclo de evaluación'),
          findsOneWidget,
        );
        expect(find.text('Fecha programada'), findsOneWidget);
        expect(find.text('24/05/2027'), findsOneWidget);

        // Layout de 4 tarjetas en fila a 1205 dp 1.0x
        expect(
          find.byKey(const ValueKey('dashboard_kpi_four_row')),
          findsOneWidget,
        );

        // Puntuación principal fuera de AsgScoreGauge e isotipo original dentro
        final gaugeFinder = find.byType(AsgScoreGauge);
        expect(gaugeFinder, findsOneWidget);
        expect(
          find.descendant(of: gaugeFinder, matching: find.text('8.9')),
          findsNothing,
        );
        final gaugeImage = tester.widget<Image>(
          find.descendant(of: gaugeFinder, matching: find.byType(Image)),
        );
        expect(
          (gaugeImage.image as AssetImage).assetName,
          'assets/images/logo_white.png',
        );
        expect(gaugeImage.color, AsgColors.gaugeAccent);
        expect(gaugeImage.colorBlendMode, BlendMode.srcIn);

        // Iconos semánticos por ámbito (Ambiental, Social, Gobernanza)
        expect(find.byIcon(Icons.park_outlined), findsOneWidget);
        expect(find.byIcon(Icons.groups_outlined), findsOneWidget);
        expect(find.byIcon(Icons.account_balance_outlined), findsOneWidget);

        // Puntuaciones de ámbito en azul institucional #00245D
        final ambitScoreTexts =
            tester
                .widgetList<Text>(
                  find.descendant(
                    of: find.byType(AsgAmbitMetricCard),
                    matching: find.byWidgetPredicate(
                      (w) => w is Text && w.textSpan != null,
                    ),
                  ),
                )
                .toList();
        expect(ambitScoreTexts.length, 3);
        for (final scoreWidget in ambitScoreTexts) {
          final rootSpan = scoreWidget.textSpan! as TextSpan;
          final numericSpan = rootSpan.children!.first as TextSpan;
          expect(numericSpan.style?.color, AsgColors.brandPrimary);
        }

        // Escala fija 0 a 10 y barras proporcionales en la gráfica
        final chartFinder = find.byType(DashboardPerformanceChartCard);
        for (final tick in const ['0', '2', '4', '6', '8', '10']) {
          expect(
            find.descendant(of: chartFinder, matching: find.text(tick)),
            findsOneWidget,
          );
        }
        final envBar = tester.widget<FractionallySizedBox>(
          find.byKey(const ValueKey('dashboard_chart_bar_1')),
        );
        final socBar = tester.widget<FractionallySizedBox>(
          find.byKey(const ValueKey('dashboard_chart_bar_2')),
        );
        final govBar = tester.widget<FractionallySizedBox>(
          find.byKey(const ValueKey('dashboard_chart_bar_3')),
        );
        expect(envBar.widthFactor, closeTo(0.98, 0.001));
        expect(socBar.widthFactor, closeTo(0.86, 0.001));
        expect(govBar.widthFactor, closeTo(0.83, 0.001));

        // Alternativa tabular accesible desplegable
        final toggleFinder = find.text('Consultar datos de la gráfica');
        expect(toggleFinder, findsOneWidget);
        await tester.ensureVisible(toggleFinder);
        await tester.tap(toggleFinder);
        await tester.pumpAndSettle();
        expect(find.text('Ocultar datos de la gráfica'), findsOneWidget);
        expect(find.text('9.8 / 10'), findsOneWidget);
        expect(find.text('8.6 / 10'), findsOneWidget);
        expect(find.text('8.3 / 10'), findsOneWidget);

        // 2. Fallback de bienvenida cuando no hay nombre
        await tester.pumpWidget(
          wrapDashboard(
            scopeKey: const ValueKey('fallback_greeting_scope'),
            user: const StoredUserSummary(
              id: 2,
              name: '',
              email: 'sin.nombre@empresa.com',
              role: 'user',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('¡Bienvenido a MetricASG!'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'keeps Dashboard gauge decorative (no duplicate score semantics) and guards non-finite scores as N/D',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.binding.setSurfaceSize(const Size(753, 840));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            wrapDashboard(scopeKey: const ValueKey('semantics_gauge_scope')),
          );
          await tester.pumpAndSettle();

          expect(
            find.bySemanticsLabel('Puntuación global 8.9 de 10'),
            findsOneWidget,
          );
          expect(find.bySemanticsLabel('Puntuación 8.9 de 10'), findsNothing);

          // Resultado inválido (NaN) no se presenta como 0.0 real
          final invalidResult = EvaluationResult(
            evaluationId: 100,
            date: DateTime(2026, 11, 20),
            globalScore: double.nan,
            globalMaturityLevel: '',
            ambits: const [
              ResultAmbit(
                ambitId: 1,
                ambitName: 'Ambiental',
                score: double.nan,
                letter: 'A',
                color: '#37AB48',
                maturityLevel: '',
                maturityColor: '',
              ),
            ],
          );
          await tester.pumpWidget(
            wrapDashboard(
              scopeKey: const ValueKey('nan_guard_scope'),
              dashboardLoader:
                  (ref) async =>
                      buildDashboardData(latestResult: invalidResult),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('N/D'), findsWidgets);
          expect(find.text('0.0'), findsNothing);
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    test(
      'AsgScoreGaugePainter.shouldRepaint reacts to strokeWidth and visual props',
      () {
        const base = AsgScoreGaugePainter(
          progress: 0.8,
          progressColor: AsgColors.gaugeAccent,
          trackColor: Color(0x26FFFFFF),
          strokeWidth: 7,
        );
        const identical = AsgScoreGaugePainter(
          progress: 0.8,
          progressColor: AsgColors.gaugeAccent,
          trackColor: Color(0x26FFFFFF),
          strokeWidth: 7,
        );
        const thicker = AsgScoreGaugePainter(
          progress: 0.8,
          progressColor: AsgColors.gaugeAccent,
          trackColor: Color(0x26FFFFFF),
          strokeWidth: 10,
        );

        expect(base.shouldRepaint(identical), isFalse);
        expect(base.shouldRepaint(thicker), isTrue);
      },
    );

    test(
      'resolveAsgAmbitIcon identifies ambits by model fields with neutral fallback',
      () {
        expect(
          resolveAsgAmbitIcon(letter: 'A', name: 'Otro'),
          Icons.park_outlined,
        );
        expect(
          resolveAsgAmbitIcon(letter: '', name: 'Dimensión Ambiental'),
          Icons.park_outlined,
        );
        expect(
          resolveAsgAmbitIcon(letter: 'S', name: 'Personas'),
          Icons.groups_outlined,
        );
        expect(
          resolveAsgAmbitIcon(letter: '', name: 'Gobernanza Corporativa'),
          Icons.account_balance_outlined,
        );
        expect(
          resolveAsgAmbitIcon(letter: 'X', name: 'Innovación Tecnológica'),
          Icons.bar_chart_rounded,
        );
      },
    );

    test(
      'AsgMaturityBadge contrast meets >= 4.5:1 text and >= 3:1 dot across light, dark, semi-transparent, and fallback colors',
      () {
        const testColors = <String?>[
          '#a6074c',
          '#13b46e',
          '#0a4057',
          '#fde68a',
          '#e9f25a',
          '#ffffff',
          '#000000',
          '#0b132b',
          '#13b46e80',
          '#ffffff40',
          '#a6074c66',
          null,
          'not-a-color',
        ];

        for (final hex in testColors) {
          for (final onDark in const [false, true]) {
            final palette = resolveAsgMaturityBadgePalette(
              colorHex: hex,
              onDarkBackground: onDark,
            );
            final textContrast = calculateContrastRatio(
              palette.textColor,
              palette.effectiveSurface,
            );
            final dotContrast = calculateContrastRatio(
              palette.dotColor,
              palette.effectiveSurface,
            );
            expect(
              textContrast,
              greaterThanOrEqualTo(4.5),
              reason: 'Text contrast failed for hex=$hex onDark=$onDark',
            );
            expect(
              dotContrast,
              greaterThanOrEqualTo(3.0),
              reason: 'Dot contrast failed for hex=$hex onDark=$onDark',
            );
          }
        }
      },
    );
  });

  group('M12.06 Data edge cases & Dashboard states', () {
    testWidgets(
      'handles 0.0 score, 10.0 score, decimal score, unknown ambit, and long strings at 320 dp 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final longCompanyName =
            'Corporación Latinoamericana de Sostenibilidad Energética, Social y Gobernanza S.A. de C.V.';
        final customResult = EvaluationResult(
          evaluationId: 99,
          methodologyVersion: '2.1.0',
          date: DateTime(2026, 11, 15),
          globalScore: 0.0,
          globalMaturityLevel:
              'Nivel de madurez institucional inicial con plan de transición',
          globalMaturityColor: '#a6074c',
          ambits: const [
            ResultAmbit(
              ambitId: 11,
              ambitName: 'Gestión Ambiental y Descarbonización Industrial',
              score: 0.0,
              letter: 'A',
              color: '#37AB48',
              maturityLevel: 'Inicial en consolidación operativa',
              maturityColor: '#a6074c',
            ),
            ResultAmbit(
              ambitId: 22,
              ambitName: 'Impacto Social Comunitario',
              score: 10.0,
              letter: 'S',
              color: '#1565C0',
              maturityLevel: 'Avanzado de referencia sectorial',
              maturityColor: '#0a4057',
            ),
            ResultAmbit(
              ambitId: 33,
              ambitName: 'Innovación y Ética Corporativa',
              score: 7.4,
              letter: 'X',
              color: '#13b46e80',
              maturityLevel: 'Intermedio en desarrollo',
              maturityColor: '#13b46e',
            ),
          ],
        );

        await tester.pumpWidget(
          wrapDashboard(
            textScale: 2.0,
            companyState: CompanyContextState(
              memberships: [
                UserCompanyMembership(
                  membershipId: 1,
                  companyId: 10,
                  companyName: longCompanyName,
                  role: CompanyRole.companyAdmin,
                  joinedAt: DateTime.utc(2026, 1, 1),
                ),
              ],
              selectedCompanyId: 10,
            ),
            dashboardLoader:
                (ref) async => buildDashboardData(
                  companyName: longCompanyName,
                  latestResult: customResult,
                ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('0.0'), findsWidgets);
        expect(find.text('10.0'), findsOneWidget);
        expect(find.text('7.4'), findsOneWidget);
        expect(find.text(longCompanyName), findsOneWidget);
        expect(find.text('Inicial en consolidación operativa'), findsOneWidget);
        expect(find.byIcon(Icons.bar_chart_rounded), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renders empty results state without fake zero scores and preserves evaluation CTA',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          wrapDashboard(
            dashboardLoader:
                (ref) async => buildDashboardData(omitResult: true),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AsgCompanyContextCard), findsOneWidget);
        expect(find.text('Periodo evaluado'), findsNothing);
        expect(
          find.text('Aún no hay resultados empresariales'),
          findsOneWidget,
        );
        expect(
          find.text(
            'Esta empresa todavía no cuenta con una evaluación ASG completada. Una vez realizada, podrás conocer su desempeño en sostenibilidad.',
          ),
          findsOneWidget,
        );
        expect(find.byType(AsgGlobalHeroCard), findsNothing);
        expect(find.byType(AsgAmbitMetricCard), findsNothing);
        expect(find.text('Realizar autodiagnóstico'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'distinguishes context loading, results loading, membership error, and results error',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(753, 840));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // 1. Cargando membresías
        await tester.pumpWidget(
          wrapDashboard(
            scopeKey: const ValueKey('state_loading_context'),
            companyState: const CompanyContextState(loading: true),
          ),
        );
        await tester.pump();
        expect(find.byType(DashboardSkeleton), findsOneWidget);
        expect(find.text('Aún no hay resultados empresariales'), findsNothing);

        // 2. Error cargando membresías + reintento funcional
        _TestCompanyNotifier? notifier;
        await tester.pumpWidget(
          wrapDashboard(
            scopeKey: const ValueKey('state_error_context'),
            companyState: const CompanyContextState(
              errorMessage: 'Sin conexión a membresías',
            ),
            onCompanyNotifier: (n) => notifier = n,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('No se pudieron cargar tus empresas'), findsOneWidget);
        expect(find.text('Sin conexión a membresías'), findsOneWidget);
        await tester.tap(find.text('Reintentar'));
        await tester.pump();
        expect(notifier?.loadCalls, 1);

        // 3. Error cargando resultados (no se confunde con empresa sin evaluaciones)
        await tester.pumpWidget(
          wrapDashboard(
            scopeKey: const ValueKey('state_error_results'),
            dashboardLoader:
                (ref) => Future<DashboardData?>.error('Timeout del servidor'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('No se pudieron cargar los resultados'),
          findsOneWidget,
        );
        expect(find.text('Timeout del servidor'), findsOneWidget);
        expect(find.text('Aún no hay resultados empresariales'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renders 0-companies institutional onboarding and opens CreateCompany and AcceptInvitation dialogs',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(840, 840));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: baseUser,
                  ),
                ),
              ),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(
                  ref,
                  const CompanyContextState(memberships: []),
                ),
              ),
              dashboardProvider.overrideWith((ref) async => null),
              companySectorsProvider.overrideWith((ref) async => const []),
              companySizesProvider.overrideWith((ref) async => const []),
              unreadNotificationsCountProvider.overrideWith((ref) async => 0),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const DashboardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(DashboardNoCompaniesView),
            matching: find.text('Configura tu primera empresa'),
          ),
          findsOneWidget,
        );
        expect(
          find.text('Selecciona cómo deseas comenzar a utilizar MetricASG.'),
          findsOneWidget,
        );
        expect(find.text('Crear una empresa'), findsOneWidget);
        expect(
          find.text(
            'Registra tu organización y comienza a gestionar sus evaluaciones ASG.',
          ),
          findsOneWidget,
        );
        expect(find.text('Aceptar una invitación'), findsOneWidget);
        expect(
          find.text(
            'Incorpórate a una organización existente mediante tu token de acceso.',
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsOneWidget);
        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Aceptar invitación'));
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsOneWidget);
        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group(
    'M12.06 Functional safety: roles, availability, navigation & resize state',
    () {
      testWidgets(
        'enforces COMPANY_ADMIN, COLLABORATOR, AUDITOR, and biannual locked-date rules',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(390, 844));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          // 1. Collaborator -> Trabajar en borrador habilitado
          await tester.pumpWidget(
            wrapDashboard(
              scopeKey: const ValueKey('role_collaborator_scope'),
              dashboardLoader:
                  (ref) async =>
                      buildDashboardData(role: CompanyRole.collaborator),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Disponible'), findsOneWidget);
          expect(find.text('Trabajar en borrador'), findsOneWidget);
          expect(
            find.text(
              'Puedes preparar tu borrador, pero no enviar la evaluación.',
            ),
            findsOneWidget,
          );
          final collabButton = tester.widget<ButtonStyleButton>(
            find.ancestor(
              of: find.text('Trabajar en borrador'),
              matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
            ),
          );
          expect(collabButton.onPressed, isNotNull);

          // 2. Auditor -> Acceso de solo lectura deshabilitado
          await tester.pumpWidget(
            wrapDashboard(
              scopeKey: const ValueKey('role_auditor_scope'),
              dashboardLoader:
                  (ref) async => buildDashboardData(role: CompanyRole.auditor),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Solo lectura'), findsOneWidget);
          expect(find.text('Acceso de solo lectura'), findsOneWidget);
          final auditorButton = tester.widget<ButtonStyleButton>(
            find.ancestor(
              of: find.text('Acceso de solo lectura'),
              matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
            ),
          );
          expect(auditorButton.onPressed, isNull);

          // 3. Fecha semestral futura -> No disponible deshabilitado
          final lockedCompany = CompanyDetail(
            id: 10,
            name: 'Plenumsoft',
            active: true,
            biannualEvaluation: true,
            nextEvaluation: DateTime(2027, 8, 15),
          );
          await tester.pumpWidget(
            wrapDashboard(
              scopeKey: const ValueKey('role_locked_date_scope'),
              dashboardLoader:
                  (ref) async => buildDashboardData(
                    role: CompanyRole.companyAdmin,
                    companyDetail: lockedCompany,
                  ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('15/08/2027'), findsOneWidget);
          expect(find.text('No disponible'), findsOneWidget);
          expect(find.text('Autodiagnóstico no disponible'), findsOneWidget);
          final lockedButton = tester.widget<ButtonStyleButton>(
            find.ancestor(
              of: find.text('Autodiagnóstico no disponible'),
              matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
            ),
          );
          expect(lockedButton.onPressed, isNull);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'navigates to /analysis via Consultar resultados, /evaluation via schedule CTA, and preserves company context across resizes',
        (tester) async {
          final result = fixtureResult();
          final evalItem = HistoryEvaluationItem(
            evaluationId: 42,
            date: DateTime(2026, 11, 20),
            globalScore: 8.9,
            ambits: const [],
          );

          final container = ProviderContainer(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: baseUser,
                  ),
                ),
              ),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: [baseMembership],
                    selectedCompanyId: 10,
                  ),
                ),
              ),
              dashboardProvider.overrideWith(
                (ref) async => buildDashboardData(),
              ),
              latestAnalysisResultProvider.overrideWith((ref) async => result),
              historicalDashboardProvider.overrideWith(
                (ref) async => [evalItem],
              ),
              completedEvaluationsForPlanProvider.overrideWith(
                (ref) async => [evalItem],
              ),
              evaluationEvidencesReadOnlyProvider(
                42,
              ).overrideWith((ref) async => const []),
              unreadNotificationsCountProvider.overrideWith((ref) async => 1),
              notificationCenterProvider.overrideWith((ref) async => const []),
              userProfileProvider.overrideWith(
                (ref) async => const UserProfile(
                  id: 1,
                  name: 'Alex',
                  lastname: 'Cauich',
                  email: 'alex@empresa.com',
                  role: 'user',
                  active: true,
                ),
              ),
              evaluationControllerProvider.overrideWith((ref) {
                final ctrl = EvaluationController(
                  gateway: _FakeEvalGateway(),
                  companyId: 10,
                  role: CompanyRole.companyAdmin,
                  debounceDuration: const Duration(seconds: 10),
                );
                ctrl.load();
                return ctrl;
              }),
            ],
          );
          addTearDown(container.dispose);

          await tester.binding.setSurfaceSize(const Size(390, 844));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final router = container.read(appRouterProvider);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp.router(
                theme: buildAsgTheme(),
                routerConfig: router,
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Redimensionar entre 390 -> 753 -> 1205 dp preserva contexto empresarial
          for (final size in const [
            Size(753, 844),
            Size(1205, 844),
            Size(390, 844),
          ]) {
            await tester.binding.setSurfaceSize(size);
            await tester.pumpAndSettle();
            expect(
              container.read(companyContextProvider).selectedCompanyId,
              10,
            );
            expect(tester.takeException(), isNull);
          }

          // Consultar resultados -> /analysis
          final resultsCta = find.text('Consultar resultados');
          await tester.ensureVisible(resultsCta);
          await tester.tap(resultsCta);
          await tester.pumpAndSettle();
          expect(find.byType(AnalysisScreen), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Regresar a Inicio y navegar a /evaluation
          await tester.tap(find.text('Inicio'));
          await tester.pumpAndSettle();
          final evalCta = find.text('Realizar autodiagnóstico');
          await tester.ensureVisible(evalCta);
          await tester.tap(evalCta);
          await tester.pumpAndSettle();
          expect(find.byType(EvaluationScreen), findsOneWidget);
          expect(
            router.routerDelegate.currentConfiguration.last.matchedLocation,
            '/evaluation',
          );
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
      );
    },
  );

  group('M12.06 Shared components backwards compatibility', () {
    testWidgets(
      'AsgGlobalHeroCard default standard variant and AsgAmbitMetricCard with feedbackSummary/onTap render cleanly at 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final result = fixtureResult();
        var cardTapped = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAsgTheme(),
            home: Builder(
              builder:
                  (context) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: const TextScaler.linear(2.0)),
                    child: Scaffold(
                      body: SingleChildScrollView(
                        padding: const EdgeInsets.all(AsgSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AsgGlobalHeroCard(
                              result: result,
                              periodLabel: 'Periodo: Junio – Noviembre 2026',
                            ),
                            const SizedBox(height: AsgSpacing.md),
                            AsgAmbitMetricCard(
                              ambit: result.ambits.first,
                              feedbackSummary: result.ambits.first.feedback,
                              onTap: () => cardTapped++,
                            ),
                            const SizedBox(height: AsgSpacing.md),
                            const AsgChartCard(
                              title: 'Gráfica compatible',
                              subtitle: 'Subtítulo compatible',
                              chart: SizedBox(height: 80),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Madurez: Intermedio'), findsOneWidget);
        expect(
          find.text('Mantener auditorías energéticas trimestrales.'),
          findsOneWidget,
        );
        await tester.ensureVisible(find.byType(AsgAmbitMetricCard));
        await tester.tap(find.byType(AsgAmbitMetricCard));
        await tester.pump();
        expect(cardTapped, 1);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.06.3 Score validation contract (0..10 inclusive)', () {
    test(
      'isValidAsgScore accepts 0, 10, and decimals, and rejects negative, >10, NaN, infinities, and null',
      () {
        expect(isValidAsgScore(0.0), isTrue);
        expect(isValidAsgScore(10.0), isTrue);
        expect(isValidAsgScore(0.01), isTrue);
        expect(isValidAsgScore(7.4), isTrue);
        expect(isValidAsgScore(9.99), isTrue);

        expect(isValidAsgScore(-0.01), isFalse);
        expect(isValidAsgScore(-5.0), isFalse);
        expect(isValidAsgScore(10.01), isFalse);
        expect(isValidAsgScore(15.0), isFalse);
        expect(isValidAsgScore(double.nan), isFalse);
        expect(isValidAsgScore(double.infinity), isFalse);
        expect(isValidAsgScore(double.negativeInfinity), isFalse);
        expect(isValidAsgScore(null), isFalse);
      },
    );

    testWidgets(
      'keeps hero (dashboard & standard), gauge, ambit cards, chart, and data table consistent for invalid scores vs valid 0 and 10',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.binding.setSurfaceSize(const Size(840, 960));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final invalidCases = <({String label, double value})>[
            (label: 'negativo', value: -1.5),
            (label: 'mayor a 10', value: 11.2),
            (label: 'NaN', value: double.nan),
            (label: 'infinito positivo', value: double.infinity),
            (label: 'infinito negativo', value: double.negativeInfinity),
          ];

          for (var i = 0; i < invalidCases.length; i++) {
            final entry = invalidCases[i];
            final invalidResult = EvaluationResult(
              evaluationId: 200 + i,
              methodologyVersion: '1.0.0',
              date: DateTime(2026, 11, 20),
              globalScore: entry.value,
              globalMaturityLevel: 'Nivel recibido',
              globalMaturityColor: '#13b46e',
              ambits: [
                ResultAmbit(
                  ambitId: 1,
                  ambitName: 'Ambiental',
                  score: entry.value,
                  letter: 'A',
                  color: '#37AB48',
                  maturityLevel: 'Madurez original',
                  maturityColor: '#0a4057',
                ),
                const ResultAmbit(
                  ambitId: 2,
                  ambitName: 'Social',
                  score: 0.0,
                  letter: 'S',
                  color: '#1565C0',
                  maturityLevel: 'Inicial',
                  maturityColor: '#a6074c',
                ),
                const ResultAmbit(
                  ambitId: 3,
                  ambitName: 'Gobernanza',
                  score: 10.0,
                  letter: 'G',
                  color: '#4527A0',
                  maturityLevel: 'Avanzado',
                  maturityColor: '#0a4057',
                ),
              ],
            );

            await tester.pumpWidget(
              wrapDashboard(
                scopeKey: ValueKey('invalid_score_case_$i'),
                dashboardLoader:
                    (ref) async =>
                        buildDashboardData(latestResult: invalidResult),
              ),
            );
            await tester.pumpAndSettle();

            // 1. Hero dashboard: muestra N/D, sin /10, sin AsgScoreGauge, preserva madurez
            final heroFinder = find.byType(AsgGlobalHeroCard);
            expect(
              find.descendant(of: heroFinder, matching: find.text('N/D')),
              findsOneWidget,
              reason: 'Hero dashboard debe mostrar N/D para ${entry.label}',
            );
            expect(
              find.descendant(of: heroFinder, matching: find.text('/10')),
              findsNothing,
            );
            expect(
              find.descendant(
                of: heroFinder,
                matching: find.byType(AsgScoreGauge),
              ),
              findsNothing,
            );
            expect(
              find.descendant(
                of: heroFinder,
                matching: find.text('Nivel recibido'),
              ),
              findsOneWidget,
            );
            expect(
              find.bySemanticsLabel('Puntuación global no disponible'),
              findsOneWidget,
            );

            // 2. Ambit cards: inválido sin barra ni /10; 0.0 y 10.0 válidos sí con barra
            final envCard = find.byType(AsgAmbitMetricCard).at(0);
            final socCard = find.byType(AsgAmbitMetricCard).at(1);
            final govCard = find.byType(AsgAmbitMetricCard).at(2);

            expect(
              find.descendant(
                of: envCard,
                matching: find.byType(LinearProgressIndicator),
              ),
              findsNothing,
            );
            expect(
              find.descendant(
                of: envCard,
                matching: find.text('Madurez original'),
              ),
              findsOneWidget,
            );
            expect(
              tester.getSemantics(envCard).label,
              contains('Puntuación no disponible'),
            );

            // Cero válido se diferencia del dato inválido: muestra barra y 0.0 de 10
            expect(
              find.descendant(
                of: socCard,
                matching: find.byType(LinearProgressIndicator),
              ),
              findsOneWidget,
            );
            expect(
              tester.getSemantics(socCard).label,
              contains('Puntuación 0.0 de 10'),
            );
            expect(
              find.descendant(
                of: govCard,
                matching: find.byType(LinearProgressIndicator),
              ),
              findsOneWidget,
            );
            expect(
              tester.getSemantics(govCard).label,
              contains('Puntuación 10.0 de 10'),
            );

            // 3. Gráfica horizontal: sin barra cuantitativa para inválido, sí para 0.0 y 10.0
            expect(
              find.byKey(const ValueKey('dashboard_chart_invalid_1')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('dashboard_chart_bar_1')),
              findsNothing,
            );
            expect(
              find.byKey(const ValueKey('dashboard_chart_bar_2')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('dashboard_chart_bar_3')),
              findsOneWidget,
            );
            final chartCard = find.byType(DashboardPerformanceChartCard);
            final chartSemanticsLabel = tester.getSemantics(chartCard).label;
            expect(
              chartSemanticsLabel,
              contains('Ambiental: puntuación no disponible'),
            );
            expect(chartSemanticsLabel, contains('Social: 0.0 de 10'));
            expect(chartSemanticsLabel, contains('Gobernanza: 10.0 de 10'));

            // 4. Alternativa tabular accesible: N/D sin /10 para inválido, 0.0 / 10 y 10.0 / 10 para válidos
            final toggleFinder = find.text('Consultar datos de la gráfica');
            await tester.ensureVisible(toggleFinder);
            await tester.tap(toggleFinder);
            await tester.pumpAndSettle();

            expect(
              find.descendant(of: chartCard, matching: find.text('0.0 / 10')),
              findsOneWidget,
            );
            expect(
              find.descendant(of: chartCard, matching: find.text('10.0 / 10')),
              findsOneWidget,
            );
            expect(
              find.descendant(of: chartCard, matching: find.text('N/D / 10')),
              findsNothing,
            );
            expect(tester.takeException(), isNull);
          }

          // 5. Variante estándar de AsgGlobalHeroCard y AsgScoreGauge directo con dato inválido vs 0.0
          final standardInvalid = EvaluationResult(
            evaluationId: 300,
            date: DateTime(2026, 11, 20),
            globalScore: -3.0,
            globalMaturityLevel: 'Original',
            ambits: const [],
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: Column(
                  children: [
                    AsgGlobalHeroCard(result: standardInvalid),
                    const AsgScoreGauge(score: 12.5),
                    const AsgScoreGauge(score: 0.0),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('N/D'), findsNWidgets(2));
          expect(find.text('0.0'), findsOneWidget);
          expect(find.text('/ 10'), findsOneWidget);
          expect(
            find.bySemanticsLabel('Puntuación no disponible'),
            findsNWidgets(2),
          );
          expect(find.bySemanticsLabel('Puntuación 0.0 de 10'), findsOneWidget);

          final painters =
              tester
                  .widgetList<CustomPaint>(
                    find.descendant(
                      of: find.byType(AsgScoreGauge),
                      matching: find.byType(CustomPaint),
                    ),
                  )
                  .map((cp) => cp.painter! as AsgScoreGaugePainter)
                  .toList();
          expect(painters.length, 3);
          expect(painters[0].showTrack, isFalse);
          expect(painters[1].showTrack, isFalse);
          expect(painters[2].showTrack, isTrue);

          // 6. Gráfica con todos los ámbitos inválidos omite el eje cuantitativo 0..10
          const allInvalidAmbits = [
            ResultAmbit(
              ambitId: 1,
              ambitName: 'Ambiental',
              score: -2.0,
              letter: 'A',
              color: '#37AB48',
              maturityLevel: 'N/A',
              maturityColor: '#a6074c',
            ),
            ResultAmbit(
              ambitId: 2,
              ambitName: 'Social',
              score: 14.0,
              letter: 'S',
              color: '#1565C0',
              maturityLevel: 'N/A',
              maturityColor: '#13b46e',
            ),
          ];
          await tester.pumpWidget(
            MaterialApp(
              theme: buildAsgTheme(),
              home: const Scaffold(
                body: DashboardPerformanceChartCard(ambits: allInvalidAmbits),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('10'), findsNothing);
          expect(find.text('Puntuación no disponible'), findsNWidgets(2));
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });

  group('M12.06.3 Dark maturity badge contrast over global gradient', () {
    test(
      'dark badge uses an explicit opaque surface invariant across #00245D, midpoint, and #123D73 gradient stops',
      () {
        const testColors = <String?>[
          '#a6074c',
          '#13b46e',
          '#0a4057',
          '#fde68a',
          '#ffffff',
          '#000000',
          '#13b46e80',
          '#ffffff40',
          null,
          'invalid',
        ];
        final gradientStops = <Color>[
          AsgColors.brandPrimary,
          Color.lerp(AsgColors.brandPrimary, AsgColors.brandNavyLight, 0.5)!,
          AsgColors.brandNavyLight,
        ];

        for (final hex in testColors) {
          final palette = resolveAsgMaturityBadgePalette(
            colorHex: hex,
            onDarkBackground: true,
          );
          // Superficie explícitamente opaca: igual a la pintada en pantalla
          expect(palette.fillColor.a, 1.0);
          expect(palette.fillColor, palette.effectiveSurface);

          for (final stop in gradientStops) {
            final paintedOverGradient = compositeOver(palette.fillColor, stop);
            expect(paintedOverGradient, palette.effectiveSurface);
            expect(
              calculateContrastRatio(palette.textColor, paintedOverGradient),
              greaterThanOrEqualTo(4.5),
              reason: 'Text contrast < 4.5 for hex=$hex over stop=$stop',
            );
            expect(
              calculateContrastRatio(palette.dotColor, paintedOverGradient),
              greaterThanOrEqualTo(3.0),
              reason: 'Dot contrast < 3.0 for hex=$hex over stop=$stop',
            );
          }
        }
      },
    );

    testWidgets(
      'AsgMaturityBadge inside AsgGlobalHeroCard paints an opaque fill matching resolved effectiveSurface',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAsgTheme(),
            home: Scaffold(
              body: AsgGlobalHeroCard(
                result: fixtureResult(),
                variant: AsgGlobalHeroVariant.dashboard,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final badgeFinder = find.byType(AsgMaturityBadge);
        expect(badgeFinder, findsOneWidget);
        final pillContainer = tester.widget<Container>(
          find
              .descendant(of: badgeFinder, matching: find.byType(Container))
              .first,
        );
        final decoration = pillContainer.decoration! as BoxDecoration;
        final expectedPalette = resolveAsgMaturityBadgePalette(
          colorHex: fixtureResult().globalMaturityColor,
          onDarkBackground: true,
        );
        expect(decoration.color!.a, 1.0);
        expect(decoration.color, expectedPalette.effectiveSurface);
        expect(
          calculateContrastRatio(expectedPalette.textColor, decoration.color!),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          calculateContrastRatio(expectedPalette.dotColor, decoration.color!),
          greaterThanOrEqualTo(3.0),
        );
      },
    );
  });

  group('M12.06.3 Four-card individual minimum widths & NavigationRail tablet', () {
    test(
      'enforces exact individual hero (>=300) and ambit (>=180) minimums for 165:100:100:100 split at 1.0x and 1.3x',
      () {
        // A 1.0x en rango expanded (padding 48 + 3*gap 48 = 96):
        // umbral exacto hero >= 300 -> 96 + 300*(465/165) = 941.4545 dp.
        // El antiguo chequeo por suma (936 dp) ya NO activa fourCardRow.
        final oldSumEdge = resolveDashboardLayoutConfig(
          availableWidth: 936,
          textScale: 1.0,
          ambitCount: 3,
        );
        expect(oldSumEdge.fourCardHeroWidth, lessThan(300.0));
        expect(
          oldSumEdge.kpiMode,
          DashboardKpiLayoutMode.heroAboveThreeAmbitsRow,
        );

        final justBelow1x = resolveDashboardLayoutConfig(
          availableWidth: 941,
          textScale: 1.0,
          ambitCount: 3,
        );
        expect(justBelow1x.fourCardHeroWidth, lessThan(300.0));
        expect(
          justBelow1x.kpiMode,
          DashboardKpiLayoutMode.heroAboveThreeAmbitsRow,
        );

        final justAbove1x = resolveDashboardLayoutConfig(
          availableWidth: 942,
          textScale: 1.0,
          ambitCount: 3,
        );
        expect(justAbove1x.fourCardHeroWidth, greaterThanOrEqualTo(300.0));
        expect(justAbove1x.fourCardAmbitWidth, greaterThanOrEqualTo(180.0));
        expect(justAbove1x.kpiMode, DashboardKpiLayoutMode.fourCardRow);

        // A 1.3x (scaleWeight = 1.105 -> minHero = 331.5, minAmbit = 198.9):
        // umbral exacto en expanded = 96 + 331.5*(465/165) = 1030.227 dp.
        final justBelow13x = resolveDashboardLayoutConfig(
          availableWidth: 1030,
          textScale: 1.3,
          ambitCount: 3,
        );
        expect(justBelow13x.fourCardHeroWidth, lessThan(331.5));
        expect(
          justBelow13x.kpiMode,
          DashboardKpiLayoutMode.heroAboveThreeAmbitsRow,
        );

        final justAbove13x = resolveDashboardLayoutConfig(
          availableWidth: 1031,
          textScale: 1.3,
          ambitCount: 3,
        );
        expect(justAbove13x.fourCardHeroWidth, greaterThanOrEqualTo(331.5));
        expect(justAbove13x.fourCardAmbitWidth, greaterThanOrEqualTo(198.9));
        expect(justAbove13x.kpiMode, DashboardKpiLayoutMode.fourCardRow);
      },
    );

    testWidgets(
      'switches cleanly between heroAboveThreeAmbitsRow (941 dp) and fourCardRow (942 dp) with accurate maxWidthHint',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(941, 840));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          wrapDashboard(scopeKey: const ValueKey('four_row_below_941')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('dashboard_kpi_hero_above_three')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('dashboard_kpi_four_row')),
          findsNothing,
        );

        await tester.binding.setSurfaceSize(const Size(942, 840));
        await tester.pumpWidget(
          wrapDashboard(scopeKey: const ValueKey('four_row_above_942')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('dashboard_kpi_four_row')),
          findsOneWidget,
        );

        final heroFinder = find.byType(AsgGlobalHeroCard);
        final heroWidget = tester.widget<AsgGlobalHeroCard>(heroFinder);
        final heroRenderedSize = tester.getSize(heroFinder);
        expect(heroRenderedSize.width, greaterThanOrEqualTo(300.0));
        expect(heroWidget.maxWidthHint, isNotNull);
        expect(
          heroWidget.maxWidthHint!,
          lessThanOrEqualTo(heroRenderedSize.width - (AsgSpacing.lg * 2) + 0.1),
        );

        for (var i = 0; i < 3; i++) {
          final ambitWidth =
              tester.getSize(find.byType(AsgAmbitMetricCard).at(i)).width;
          expect(ambitWidth, greaterThanOrEqualTo(180.0));
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'horizontal tablet with NavigationRail respects reduced effective width before activating fourCardRow',
      (tester) async {
        final result = fixtureResult();
        final container = ProviderContainer(
          overrides: [
            sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
            authStateProvider.overrideWith(
              (ref) => _TestAuthNotifier(
                ref,
                const AuthState(
                  status: AuthStatus.authenticated,
                  user: baseUser,
                ),
              ),
            ),
            companyContextProvider.overrideWith(
              (ref) => _TestCompanyNotifier(
                ref,
                CompanyContextState(
                  memberships: [baseMembership],
                  selectedCompanyId: 10,
                ),
              ),
            ),
            dashboardProvider.overrideWith((ref) async => buildDashboardData()),
            latestAnalysisResultProvider.overrideWith((ref) async => result),
            unreadNotificationsCountProvider.overrideWith((ref) async => 1),
          ],
        );
        addTearDown(container.dispose);

        final router = container.read(appRouterProvider);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // Tablet horizontal 1000x720: NavigationRail compacto reduce el ancho
        // útil por debajo de 941.45 dp -> debe usar heroAboveThreeAmbitsRow.
        await tester.binding.setSurfaceSize(const Size(1000, 720));
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: buildAsgTheme(),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(NavigationRail), findsOneWidget);
        final railWidth = tester.getSize(find.byType(NavigationRail)).width;
        expect(1000 - railWidth - 1, lessThan(941.45));
        expect(
          find.byKey(const ValueKey('dashboard_kpi_hero_above_three')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('dashboard_kpi_four_row')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);

        // Tablet horizontal amplia con NavigationRail: al superar 941.45 dp
        // de ancho útil efectivo, activa fourCardRow con hero >= 300 y ámbitos >= 180.
        final wideTabletWidth = (railWidth + 1 + 950).ceilToDouble();
        await tester.binding.setSurfaceSize(Size(wideTabletWidth, 720));
        await tester.pumpAndSettle();

        expect(find.byType(NavigationRail), findsOneWidget);
        expect(
          find.byKey(const ValueKey('dashboard_kpi_four_row')),
          findsOneWidget,
        );
        expect(
          tester.getSize(find.byType(AsgGlobalHeroCard)).width,
          greaterThanOrEqualTo(300.0),
        );
        for (var i = 0; i < 3; i++) {
          expect(
            tester.getSize(find.byType(AsgAmbitMetricCard).at(i)).width,
            greaterThanOrEqualTo(180.0),
          );
        }
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });

  group('M12.08 VIS-M12-002 Hero CTA arrow icon effective contrast', () {
    testWidgets(
      'renders Consultar resultados arrow icon with light foreground color meeting >= 3:1 contrast against hero CTA surface',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(753, 840));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          wrapDashboard(scopeKey: const ValueKey('cta_icon_contrast_scope')),
        );
        await tester.pumpAndSettle();

        final ctaButtonFinder = find.ancestor(
          of: find.text('Consultar resultados'),
          matching: find.byType(OutlinedButton),
        );
        expect(ctaButtonFinder, findsOneWidget);

        final ctaButton = tester.widget<OutlinedButton>(ctaButtonFinder);
        expect(
          ctaButton.style?.iconColor?.resolve(const <WidgetState>{}),
          AsgColors.textInverse,
        );

        final arrowIconFinder = find.descendant(
          of: ctaButtonFinder,
          matching: find.byIcon(Icons.arrow_forward_rounded),
        );
        expect(arrowIconFinder, findsOneWidget);

        // Inspecciona el color efectivo renderizado del glifo (RichText interno del Icon),
        // no únicamente el token nominal del tema.
        final iconRichText = tester.widget<RichText>(
          find.descendant(of: arrowIconFinder, matching: find.byType(RichText)),
        );
        final renderedIconColor = iconRichText.text.style?.color;
        expect(renderedIconColor, isNotNull);
        expect(renderedIconColor, AsgColors.textInverse);
        expect(renderedIconColor, isNot(AsgColors.brandPrimary));

        // Valida contraste >= 3.0:1 frente a la superficie efectiva del CTA sobre todo el gradiente hero.
        final ctaOverlay = Colors.white.withValues(alpha: 0.08);
        final gradientStops = <Color>[
          AsgColors.brandPrimary,
          Color.lerp(AsgColors.brandPrimary, AsgColors.brandNavyLight, 0.5)!,
          AsgColors.brandNavyLight,
        ];
        for (final stop in gradientStops) {
          final effectiveButtonSurface = compositeOver(ctaOverlay, stop);
          final contrast = calculateContrastRatio(
            renderedIconColor!,
            effectiveButtonSurface,
          );
          expect(
            contrast,
            greaterThanOrEqualTo(3.0),
            reason: 'CTA arrow contrast ($contrast) below 3:1 over stop $stop',
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.08 VIS-M12-003 Ambit card vertical distribution in fourCardRow', () {
    testWidgets(
      'aligns all four cards evenly and distributes internal ambit blocks without dead bottom space in fourCardRow (1205 dp, 1.0x and 1.3x)',
      (tester) async {
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final scale in const [1.0, 1.3]) {
          await tester.binding.setSurfaceSize(const Size(1205, 900));
          await tester.pumpWidget(
            wrapDashboard(
              scopeKey: ValueKey('four_row_geometry_$scale'),
              textScale: scale,
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('dashboard_kpi_four_row')),
            findsOneWidget,
          );

          final heroRect = tester.getRect(find.byType(AsgGlobalHeroCard));
          for (var i = 0; i < 3; i++) {
            final cardFinder = find.byType(AsgAmbitMetricCard).at(i);
            final cardWidget = tester.widget<AsgAmbitMetricCard>(cardFinder);
            expect(cardWidget.expandVerticalDistribution, isTrue);

            final cardRect = tester.getRect(cardFinder);
            // Alineación exterior uniforme con el hero global.
            expect(cardRect.top, closeTo(heroRect.top, 0.5));
            expect(cardRect.bottom, closeTo(heroRect.bottom, 0.5));
            expect(cardRect.height, closeTo(heroRect.height, 0.5));

            // Geometría interna: encabezado arriba, puntuación+barra al centro y madurez al fondo.
            final headerRect = tester.getRect(
              find.descendant(
                of: cardFinder,
                matching: find.byType(AsgIconTile),
              ),
            );
            final scoreRect = tester.getRect(
              find.descendant(
                of: cardFinder,
                matching: find.byWidgetPredicate(
                  (w) => w is Text && w.textSpan != null,
                ),
              ),
            );
            final progressRect = tester.getRect(
              find.descendant(
                of: cardFinder,
                matching: find.byType(LinearProgressIndicator),
              ),
            );
            final maturityLabelRect = tester.getRect(
              find.descendant(
                of: cardFinder,
                matching: find.text('Nivel de madurez'),
              ),
            );
            final maturityBadgeRect = tester.getRect(
              find.descendant(
                of: cardFinder,
                matching: find.byType(AsgMaturityBadge),
              ),
            );

            // Orden estricto sin superposición.
            expect(scoreRect.top, greaterThanOrEqualTo(headerRect.bottom));
            expect(progressRect.top, greaterThanOrEqualTo(scoreRect.bottom));
            expect(
              maturityLabelRect.top,
              greaterThanOrEqualTo(progressRect.bottom),
            );
            expect(
              maturityBadgeRect.top,
              greaterThanOrEqualTo(maturityLabelRect.bottom),
            );

            // El bloque de madurez cierra la tarjeta junto al padding inferior (sin hueco muerto residual).
            final bottomResidualSpace =
                cardRect.bottom - maturityBadgeRect.bottom;
            expect(
              bottomResidualSpace,
              lessThanOrEqualTo(AsgSpacing.lg + 6.0),
              reason:
                  'Ambit card $i at scale=$scale still has large residual bottom gap: $bottomResidualSpace',
            );

            // Espacio vertical equilibrado arriba y abajo del bloque puntuación+barra.
            final upperGap = scoreRect.top - headerRect.bottom;
            final lowerGap = maturityLabelRect.top - progressRect.bottom;
            expect(upperGap, greaterThanOrEqualTo(AsgSpacing.md - 1.0));
            expect(lowerGap, greaterThanOrEqualTo(AsgSpacing.md - 1.0));
            expect(
              (upperGap - lowerGap).abs(),
              lessThanOrEqualTo(8.0),
              reason:
                  'Vertical spacing imbalance on card $i (scale=$scale): upper=$upperGap lower=$lowerGap',
            );
          }

          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'preserves natural compact height in heroAboveThreeAmbitsRow and stackedSingleColumn, and handles N/D, long labels, non-3 ambits, and unbounded constraints cleanly',
      (tester) async {
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // 1. heroAboveThreeAmbitsRow (753 dp) y stackedSingleColumn (390 dp) mantienen expandVerticalDistribution == false.
        for (final entry in const [
          (width: 753.0, key: 'dashboard_kpi_hero_above_three'),
          (width: 390.0, key: 'dashboard_kpi_stacked'),
        ]) {
          await tester.binding.setSurfaceSize(Size(entry.width, 840));
          await tester.pumpWidget(
            wrapDashboard(scopeKey: ValueKey('natural_layout_${entry.width}')),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(ValueKey(entry.key)), findsOneWidget);
          for (var i = 0; i < 3; i++) {
            final widget = tester.widget<AsgAmbitMetricCard>(
              find.byType(AsgAmbitMetricCard).at(i),
            );
            expect(widget.expandVerticalDistribution, isFalse);
          }
          expect(tester.takeException(), isNull);
        }

        // 2. fourCardRow con puntuación inválida (N/D), nombres largos y niveles largos no produce overflow ni error.
        final edgeResult = EvaluationResult(
          evaluationId: 505,
          methodologyVersion: '1.0.0',
          date: DateTime(2026, 11, 20),
          globalScore: 7.5,
          globalMaturityLevel: 'Intermedio en consolidación institucional',
          globalMaturityColor: '#13b46e',
          ambits: const [
            ResultAmbit(
              ambitId: 1,
              ambitName: 'Gestión Ambiental y Cambio Climático Corporativo',
              score: double.nan,
              letter: 'A',
              color: '#37AB48',
              maturityLevel: 'Nivel en transición operativa continua',
              maturityColor: '#a6074c',
            ),
            ResultAmbit(
              ambitId: 2,
              ambitName: 'Responsabilidad Social y Talento',
              score: 8.2,
              letter: 'S',
              color: '#1565C0',
              maturityLevel: 'Intermedio',
              maturityColor: '#13b46e',
            ),
            ResultAmbit(
              ambitId: 3,
              ambitName: 'Gobernanza y Cumplimiento Ético',
              score: 9.1,
              letter: 'G',
              color: '#4527A0',
              maturityLevel: 'Avanzado',
              maturityColor: '#0a4057',
            ),
          ],
        );

        await tester.binding.setSurfaceSize(const Size(1205, 900));
        await tester.pumpWidget(
          wrapDashboard(
            scopeKey: const ValueKey('four_row_edge_cases'),
            dashboardLoader:
                (ref) async => buildDashboardData(latestResult: edgeResult),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('dashboard_kpi_four_row')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(AsgAmbitMetricCard).first,
            matching: find.text('N/D'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // 3. Cantidad distinta de tres ámbitos (2 ámbitos) cae a stackedSingleColumn sin expandVerticalDistribution.
        final twoAmbitResult = EvaluationResult(
          evaluationId: 506,
          date: DateTime(2026, 11, 20),
          globalScore: 8.0,
          globalMaturityLevel: 'Intermedio',
          ambits: edgeResult.ambits.sublist(1),
        );
        await tester.pumpWidget(
          wrapDashboard(
            scopeKey: const ValueKey('two_ambits_case'),
            dashboardLoader:
                (ref) async => buildDashboardData(latestResult: twoAmbitResult),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('dashboard_kpi_stacked')),
          findsOneWidget,
        );
        expect(find.byType(AsgAmbitMetricCard), findsNWidgets(2));
        expect(tester.takeException(), isNull);

        // 4. Seguridad bajo restricciones verticales no acotadas incluso con expandVerticalDistribution: true.
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAsgTheme(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    AsgAmbitMetricCard(
                      ambit: fixtureResult().ambits.first,
                      expandVerticalDistribution: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AsgAmbitMetricCard), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
