import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/core/widgets/asg_design_system.dart';
import 'package:metric_asg/core/widgets/company_selector_sheet.dart';
import 'package:metric_asg/features/auth/presentation/register_screen.dart';
import 'package:metric_asg/features/company/data/company_repository.dart';
import 'package:metric_asg/features/company/models/company_models.dart';
import 'package:metric_asg/features/company/presentation/company_screen.dart';
import 'package:metric_asg/features/evaluation/data/evaluation_repository.dart';
import 'package:metric_asg/features/evaluation/models/evaluation_models.dart';
import 'package:metric_asg/features/evaluation/presentation/evaluation_controller.dart';
import 'package:metric_asg/features/evaluation/presentation/evaluation_screen.dart';
import 'package:metric_asg/features/improvement/data/improvement_repository.dart';
import 'package:metric_asg/features/improvement/models/improvement_models.dart';
import 'package:metric_asg/features/improvement/presentation/improvement_screen.dart';
import 'package:metric_asg/features/analysis/models/analysis_models.dart';

import '../fixtures/api_fixtures.dart';

class _TestAuthNotifier extends AuthStateNotifier {
  _TestAuthNotifier(super.ref) {
    state = const AuthState(
      status: AuthStatus.authenticated,
      user: StoredUserSummary(
        id: 1,
        name: 'Alex',
        email: 'alex@empresa.com',
        role: 'USER',
      ),
    );
  }
}

class _TestCompanyNotifier extends CompanyContextNotifier {
  _TestCompanyNotifier(super.ref, CompanyContextState initial)
    : super(initialState: initial);

  @override
  Future<void> loadMemberships({int? preferredCompanyId}) async {}
}

class _FakeEvalGateway implements EvaluationGateway {
  @override
  Future<EvaluationStructure> getStructure({dynamic cancelToken}) async =>
      EvaluationStructure.fromJson(fixtureEvaluationStructureJson);

  @override
  Future<EvaluationDraft?> getDraft(
    int companyId, {
    dynamic cancelToken,
  }) async => null;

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

  testWidgets(
    'BUG-MOB-004: AsgMaturityBadge renders dynamic maturity color independently from ambit accent',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAsgTheme(),
          home: const Scaffold(
            body: AsgMaturityBadge(label: 'Intermedio', colorHex: '#13b46e'),
          ),
        ),
      );
      expect(find.text('Intermedio'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'BUG-MOB-006 & BUG-MOB-007: CompanySelectorSheet and CompanyScreen expose Create Company and Accept Invitation even with existing memberships',
    (tester) async {
      final membership = UserCompanyMembership(
        membershipId: 1,
        companyId: 10,
        companyName: 'Plenumsoft',
        role: CompanyRole.companyAdmin,
        joinedAt: DateTime.utc(2026, 1, 1),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
            authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
            companyContextProvider.overrideWith(
              (ref) => _TestCompanyNotifier(
                ref,
                CompanyContextState(
                  memberships: [membership],
                  selectedCompanyId: 10,
                ),
              ),
            ),
            selectedCompanyDetailProvider.overrideWith(
              (ref) async => const CompanyDetail(
                id: 10,
                name: 'Plenumsoft',
                active: true,
                biannualEvaluation: false,
              ),
            ),
            companyMembersProvider.overrideWith((ref) async => const []),
            companySectorsProvider.overrideWith((ref) async => const []),
            companySizesProvider.overrideWith((ref) async => const []),
          ],
          child: MaterialApp(
            theme: buildAsgTheme(),
            home: Builder(
              builder:
                  (context) => Column(
                    children: [
                      const Expanded(child: CompanyScreen()),
                      TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector'),
                      ),
                    ],
                  ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Crear empresa'), findsOneWidget);
      expect(find.text('Ingresar invitación'), findsOneWidget);

      await tester.tap(find.text('Abrir selector'));
      await tester.pumpAndSettle();
      expect(find.text('Crear empresa'), findsNWidgets(2));
      expect(find.text('Ingresar invitación'), findsNWidgets(2));
    },
  );

  testWidgets(
    'M10.4: EvaluationScreen hides maturityName leak on answers and opens Indicator Navigator sheet',
    (tester) async {
      final membership = UserCompanyMembership(
        membershipId: 1,
        companyId: 10,
        companyName: 'Plenumsoft',
        role: CompanyRole.asgManager,
        joinedAt: DateTime.utc(2026, 1, 1),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
            authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
            companyContextProvider.overrideWith(
              (ref) => _TestCompanyNotifier(
                ref,
                CompanyContextState(
                  memberships: [membership],
                  selectedCompanyId: 10,
                ),
              ),
            ),
            evaluationControllerProvider.overrideWith((ref) {
              final ctrl = EvaluationController(
                gateway: _FakeEvalGateway(),
                companyId: 10,
                role: CompanyRole.asgManager,
                debounceDuration: Duration.zero,
              );
              ctrl.load();
              return ctrl;
            }),
          ],
          child: MaterialApp(
            theme: buildAsgTheme(),
            home: const EvaluationScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // No fuga de niveles de madurez en opciones de respuesta
      expect(find.text('Básico'), findsNothing);
      expect(find.text('Avanzado'), findsNothing);
      expect(find.text('No se mide regularmente'), findsOneWidget);

      // Navegador de indicadores
      await tester.tap(find.text('Índice'));
      await tester.pumpAndSettle();
      expect(find.text('Indicadores del autodiagnóstico'), findsOneWidget);
      expect(find.text('Ir a primera pregunta pendiente'), findsOneWidget);
    },
  );

  testWidgets(
    'M10.6 & BUG-MOB-008: ImprovementScreen renders search, tabs, Detail and Edit action',
    (tester) async {
      final membership = UserCompanyMembership(
        membershipId: 1,
        companyId: 10,
        companyName: 'Plenumsoft',
        role: CompanyRole.asgManager,
        joinedAt: DateTime.utc(2026, 1, 1),
      );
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

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
            authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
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
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Plan de mejora'), findsOneWidget);
      expect(find.text('Recomendaciones'), findsOneWidget);
      expect(find.text('Ver detalles'), findsOneWidget);
      expect(find.text('Buscar acciones'), findsOneWidget);
      expect(find.byIcon(Icons.more_vert_rounded), findsOneWidget);

      final menuTrigger = find.byIcon(Icons.more_vert_rounded);
      await tester.ensureVisible(menuTrigger);
      await tester.pumpAndSettle();
      await tester.tap(menuTrigger);
      await tester.pumpAndSettle();

      expect(find.text('Editar acción'), findsOneWidget);
      await tester.tap(find.text('Editar acción'));
      await tester.pumpAndSettle();
      expect(find.text('Editar acción de mejora'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('M10.3: RegisterScreen validates required registration fields', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
          apiClientProvider.overrideWithValue(
            ApiClient(
              baseUri: Uri.parse('https://api.metricasg.test'),
              sessionStore: InMemorySessionStore(),
            ),
          ),
        ],
        child: MaterialApp(
          theme: buildAsgTheme(),
          home: const RegisterScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.widgetWithText(FilledButton, 'Crear cuenta'),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Crear cuenta'));
    await tester.pump();
    expect(
      find.text('Nombre debe tener al menos 2 caracteres.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
