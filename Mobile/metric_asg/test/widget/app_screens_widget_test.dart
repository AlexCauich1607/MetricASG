import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/core/widgets/asg_design_system.dart';
import 'package:metric_asg/features/analysis/models/evaluation_result.dart';
import 'package:metric_asg/features/auth/presentation/login_screen.dart';
import 'package:metric_asg/features/company/models/company_models.dart';
import 'package:metric_asg/features/dashboard/data/dashboard_repository.dart';
import 'package:metric_asg/features/dashboard/presentation/dashboard_screen.dart';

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

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  group('LoginScreen widget tests', () {
    testWidgets(
      'validates empty fields and toggles password visibility at 320 dp',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const LoginScreen(),
            ),
          ),
        );

        expect(find.text('MetricASG'), findsOneWidget);
        await tester.ensureVisible(find.text('Iniciar sesión'));
        await tester.tap(find.text('Iniciar sesión'));
        await tester.pump();

        expect(find.text('Ingresa tu correo electrónico.'), findsOneWidget);
        expect(find.text('Ingresa tu contraseña.'), findsOneWidget);

        // Verificar alternancia de visibilidad de contraseña
        final passwordFieldFinder = find.descendant(
          of: find.widgetWithText(AsgTextField, 'Contraseña'),
          matching: find.byType(TextFormField),
        );
        expect(passwordFieldFinder, findsOneWidget);
        final toggleFinder = find.byTooltip('Mostrar contraseña');
        expect(toggleFinder, findsOneWidget);
        await tester.ensureVisible(toggleFinder);
        await tester.tap(toggleFinder);
        await tester.pump();
        expect(find.byTooltip('Ocultar contraseña'), findsOneWidget);

        expect(tester.takeException(), isNull);
      },
    );
  });

  group('DashboardScreen responsive & state tests (320 and 390 dp)', () {
    Widget buildDashboard({
      required CompanyContextState companyState,
      required AsyncValue<DashboardData?> dashboardAsync,
      double textScale = 1.0,
    }) {
      return ProviderScope(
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
            (ref) => _TestCompanyNotifier(ref, companyState),
          ),
          dashboardProvider.overrideWith(
            (ref) => dashboardAsync.when(
              data: (d) => Future.value(d),
              loading:
                  () => Future<DashboardData?>.delayed(const Duration(days: 1)),
              error: (e, st) => Future<DashboardData?>.error(e, st),
            ),
          ),
        ],
        child: MaterialApp(
          theme: buildAsgTheme(),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: const DashboardScreen(),
          ),
        ),
      );
    }

    testWidgets('renders 0-company state without overflow at 320 dp', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildDashboard(
          companyState: const CompanyContextState(memberships: []),
          dashboardAsync: const AsyncData(null),
          textScale: 1.3,
        ),
      );
      await tester.pump();

      expect(find.text('Configura tu primera empresa'), findsOneWidget);
      expect(find.text('Crear una empresa'), findsOneWidget);
      expect(find.text('Aceptar una invitación'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders error state with retry action at 390 dp', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final membership = UserCompanyMembership(
        membershipId: 1,
        companyId: 10,
        companyName: 'Plenumsoft',
        role: CompanyRole.asgManager,
        joinedAt: DateTime(2026, 1, 1),
      );

      await tester.pumpWidget(
        buildDashboard(
          companyState: CompanyContextState(
            memberships: [membership],
            selectedCompanyId: 10,
          ),
          dashboardAsync: AsyncError('Fallo de red', StackTrace.empty),
        ),
      );
      await tester.pump();

      expect(find.text('No se pudieron cargar los resultados'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'renders global score, 3 ambits, and CTA at 320 dp with 1.3x scale',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final membership = UserCompanyMembership(
          membershipId: 1,
          companyId: 10,
          companyName: 'Plenumsoft',
          role: CompanyRole.auditor,
          joinedAt: DateTime(2026, 1, 1),
        );

        final result = EvaluationResult.fromJson(fixtureLatestResultsJson);

        await tester.pumpWidget(
          buildDashboard(
            companyState: CompanyContextState(
              memberships: [membership],
              selectedCompanyId: 10,
            ),
            dashboardAsync: AsyncData(
              DashboardData(
                companyId: 10,
                companyName: 'Plenumsoft',
                role: CompanyRole.auditor,
                companyDetail: const CompanyDetail(
                  id: 10,
                  name: 'Plenumsoft',
                  active: true,
                  biannualEvaluation: false,
                ),
                latestResult: result,
                availability: const EvaluationAvailability(
                  canStart: false,
                  actionLabel: 'Acceso de solo lectura',
                  unavailableReason:
                      'Tu rol no permite iniciar un autodiagnóstico.',
                ),
              ),
            ),
            textScale: 1.3,
          ),
        );
        await tester.pump();

        expect(find.text('8.9'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AsgAmbitMetricCard),
            matching: find.text('Ambiental'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(AsgAmbitMetricCard),
            matching: find.text('Social'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(AsgAmbitMetricCard),
            matching: find.text('Gobernanza'),
          ),
          findsOneWidget,
        );
        expect(find.text('Acceso de solo lectura'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
