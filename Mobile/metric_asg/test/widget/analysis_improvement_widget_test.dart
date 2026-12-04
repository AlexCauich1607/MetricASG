import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/core/widgets/asg_design_system.dart';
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

  testWidgets(
    'AnalysisScreen renders latest results, ambit recommendations, and PDF button at 320 dp',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final result = EvaluationResult.fromJson(fixtureLatestResultsJson);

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
            latestAnalysisResultProvider.overrideWith((ref) async => result),
            evaluationEvidencesReadOnlyProvider(
              42,
            ).overrideWith((ref) async => const []),
          ],
          child: MaterialApp(
            theme: buildAsgTheme(),
            home: const AnalysisScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Resultados de tu evaluación ASG'), findsOneWidget);

      final pdfBtn = find.text('Descargar reporte ASG');

      await tester.scrollUntilVisible(
        pdfBtn,
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(pdfBtn);
      await tester.pumpAndSettle();

      expect(pdfBtn, findsOneWidget);

      final hero = find.byType(AsgGlobalHeroCard);

      await tester.scrollUntilVisible(
        hero,
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(hero);
      await tester.pumpAndSettle();

      expect(hero, findsOneWidget);

      expect(
        find.descendant(of: hero, matching: find.text('8.9')),
        findsOneWidget,
      );

      expect(
        find.descendant(of: hero, matching: find.text('/10')),
        findsOneWidget,
      );

      final ambiental = find.descendant(
        of: find.byType(AsgAmbitMetricCard),
        matching: find.text('Ambiental'),
      );

      await tester.scrollUntilVisible(
        ambiental,
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(ambiental);
      await tester.pumpAndSettle();

      expect(ambiental, findsOneWidget);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ImprovementScreen enforces role permissions for AUDITOR vs ASG_MANAGER at 390 dp',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final action = ImprovementAction.fromJson(fixtureImprovementActionJson);
      final progress = ImprovementProgress.fromJson(
        fixtureImprovementProgressJson,
      );
      final evalItem = HistoryEvaluationItem(
        evaluationId: 42,
        date: DateTime(2026, 11, 20),
        globalScore: 8.9,
        ambits: const [],
      );

      Widget buildPlan(UserCompanyMembership membership) {
        return ProviderScope(
          key: ValueKey(
            'scope_${membership.membershipId}_${membership.role.apiValue}',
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
              (ref) async => [evalItem],
            ),
            improvementPlanBundleProvider(42).overrideWith(
              (ref) async => ImprovementPlanBundle(
                evaluationId: 42,
                actions: [action],
                progress: progress,
              ),
            ),
          ],
          child: MaterialApp(
            theme: buildAsgTheme(),
            home: const ImprovementScreen(
              initialTab: ImprovementInitialTab.plan,
            ),
          ),
        );
      }

      // AUDITOR -> solo lectura (sin botón Nueva acción ni menú contextual de gestión)
      await tester.pumpWidget(buildPlan(membershipAuditor));
      await tester.pumpAndSettle();

      expect(
        find.text('Implementar tablero de consumo eléctrico'),
        findsOneWidget,
      );
      expect(find.text('Nueva acción'), findsNothing);
      expect(find.byIcon(Icons.more_vert_rounded), findsNothing);
      expect(find.text('Actualizar estado'), findsNothing);
      expect(find.text('Ver detalles'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // ASG_MANAGER -> puede gestionar acciones desde encabezado y menú contextual
      await tester.pumpWidget(buildPlan(membershipManager));
      await tester.pumpAndSettle();

      expect(find.text('Nueva acción'), findsOneWidget);
      final menuTrigger = find.byIcon(Icons.more_vert_rounded);
      expect(menuTrigger, findsOneWidget);
      await tester.ensureVisible(menuTrigger);
      await tester.pumpAndSettle();
      await tester.tap(menuTrigger);
      await tester.pumpAndSettle();

      expect(find.text('Editar acción'), findsOneWidget);
      expect(find.text('Actualizar estado'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
