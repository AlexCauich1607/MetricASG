import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:metric_asg/app/router/app_router.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/app/theme/asg_tokens.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/core/widgets/asg_app_bar.dart';
import 'package:metric_asg/core/widgets/company_selector_sheet.dart';
import 'package:metric_asg/features/analysis/data/analysis_repository.dart';
import 'package:metric_asg/features/analysis/models/analysis_models.dart';
import 'package:metric_asg/features/analysis/models/evaluation_result.dart';
import 'package:metric_asg/features/analysis/presentation/analysis_screen.dart';
import 'package:metric_asg/features/auth/data/auth_repository.dart';
import 'package:metric_asg/features/auth/models/auth_models.dart';
import 'package:metric_asg/features/auth/presentation/profile_screen.dart';
import 'package:metric_asg/features/company/data/company_repository.dart';
import 'package:metric_asg/features/company/models/company_models.dart';
import 'package:metric_asg/features/company/presentation/company_screen.dart';
import 'package:metric_asg/features/dashboard/data/dashboard_repository.dart';
import 'package:metric_asg/features/dashboard/presentation/dashboard_screen.dart';
import 'package:metric_asg/features/evaluation/data/evaluation_repository.dart';
import 'package:metric_asg/features/evaluation/models/evaluation_models.dart';
import 'package:metric_asg/features/evaluation/presentation/evaluation_controller.dart';
import 'package:metric_asg/features/evaluation/presentation/evaluation_screen.dart';
import 'package:metric_asg/features/improvement/data/improvement_repository.dart';
import 'package:metric_asg/features/improvement/models/improvement_models.dart';
import 'package:metric_asg/features/notifications/data/notifications_provider.dart';
import 'package:metric_asg/features/notifications/presentation/notifications_screen.dart';

import '../fixtures/api_fixtures.dart';

// Imagen PNG transparente válida 1x1 para verificar renderizado de fotografía sin red.
final String _validTestPhotoDataUri =
    'data:image/png;base64,${base64Encode(Uint8List.fromList(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82]))}';

class _ShellAuthNotifier extends AuthStateNotifier {
  _ShellAuthNotifier(super.ref, AuthState initial) {
    state = initial;
  }
}

class _ShellCompanyNotifier extends CompanyContextNotifier {
  _ShellCompanyNotifier(super.ref, CompanyContextState initial)
    : super(initialState: initial);

  int loadCalls = 0;
  int? lastPreferredCompanyId;

  @override
  Future<void> loadMemberships({int? preferredCompanyId}) async {
    loadCalls++;
    lastPreferredCompanyId = preferredCompanyId;
    if (preferredCompanyId != null &&
        state.memberships.any((m) => m.companyId == preferredCompanyId)) {
      state = state.copyWith(
        selectedCompanyId: preferredCompanyId,
        contextRevision: state.contextRevision + 1,
      );
    }
  }

  @override
  Future<bool> selectCompany(int companyId) async {
    if (state.lockedByEvaluation) {
      return false;
    }
    if (!state.memberships.any((m) => m.companyId == companyId)) {
      return false;
    }
    state = state.copyWith(
      selectedCompanyId: companyId,
      contextRevision: state.contextRevision + 1,
    );
    return true;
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

List<Override> _buildShellOverrides({
  required AuthState authState,
  required CompanyContextState companyState,
  _ShellCompanyNotifier? Function(_ShellCompanyNotifier)? onCompanyNotifier,
  int unreadCount = 2,
  CompanyRole effectiveRole = CompanyRole.companyAdmin,
  String companyName = 'Plenumsoft Organización de Sostenibilidad',
  List<CompanyMember> members = const [],
}) {
  final result = EvaluationResult.fromJson(fixtureLatestResultsJson);
  final action = ImprovementAction.fromJson(fixtureImprovementActionJson);
  final progress = ImprovementProgress.fromJson(fixtureImprovementProgressJson);
  final evalItem = HistoryEvaluationItem(
    evaluationId: 42,
    date: DateTime(2026, 11, 20),
    globalScore: 8.9,
    ambits: const [],
  );

  return [
    sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
    authStateProvider.overrideWith((ref) => _ShellAuthNotifier(ref, authState)),
    companyContextProvider.overrideWith((ref) {
      final notifier = _ShellCompanyNotifier(ref, companyState);
      onCompanyNotifier?.call(notifier);
      return notifier;
    }),
    dashboardProvider.overrideWith(
      (ref) async =>
          companyState.selectedMembership == null
              ? null
              : DashboardData(
                companyId: companyState.selectedMembership!.companyId,
                companyName: companyName,
                role: effectiveRole,
                companyDetail: CompanyDetail(
                  id: companyState.selectedMembership!.companyId,
                  name: companyName,
                  active: true,
                  biannualEvaluation: false,
                ),
                latestResult: result,
                availability: EvaluationAvailability(
                  canStart: effectiveRole.canEditDraft,
                  actionLabel:
                      effectiveRole.canEditDraft
                          ? 'Realizar autodiagnóstico'
                          : 'Acceso de solo lectura',
                ),
              ),
    ),
    selectedCompanyDetailProvider.overrideWith(
      (ref) async => CompanyDetail(
        id: companyState.selectedCompanyId ?? 10,
        name: companyName,
        active: true,
        biannualEvaluation: false,
      ),
    ),
    companyMembersProvider.overrideWith((ref) async => members),
    companySectorsProvider.overrideWith((ref) async => const []),
    companySizesProvider.overrideWith((ref) async => const []),
    latestAnalysisResultProvider.overrideWith((ref) async => result),
    historicalDashboardProvider.overrideWith((ref) async => [evalItem]),
    completedEvaluationsForPlanProvider.overrideWith((ref) async => [evalItem]),
    improvementPlanBundleProvider(42).overrideWith(
      (ref) async => ImprovementPlanBundle(
        evaluationId: 42,
        actions: [action],
        progress: progress,
      ),
    ),
    evaluationEvidencesReadOnlyProvider(
      42,
    ).overrideWith((ref) async => const []),
    unreadNotificationsCountProvider.overrideWith((ref) async => unreadCount),
    notificationCenterProvider.overrideWith((ref) async => const []),
    userProfileProvider.overrideWith(
      (ref) async => UserProfile(
        id: authState.user?.id ?? 1,
        name: authState.user?.name ?? 'Alex',
        lastname: 'Cauich',
        position: 'Responsable ASG',
        email: authState.user?.email ?? 'alex@empresa.com',
        role: authState.user?.role ?? 'user',
        active: true,
        profilePhoto: authState.user?.profilePhoto,
      ),
    ),
  ];
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  final adminMembership = UserCompanyMembership(
    membershipId: 1,
    companyId: 10,
    companyName: 'Plenumsoft',
    role: CompanyRole.companyAdmin,
    joinedAt: DateTime.utc(2026, 1, 1),
  );

  const baseAuth = AuthState(
    status: AuthStatus.authenticated,
    user: StoredUserSummary(
      id: 1,
      name: 'Alex Cauich',
      email: 'alex@empresa.com',
      role: 'user',
    ),
  );

  group('M12.05 Adaptive navigation shell tests', () {
    testWidgets(
      'switches cleanly across 599/600, 839/840, 899, 900, 1199/1200, and 1205 dp with correct bar/rail modes',
      (tester) async {
        final container = ProviderContainer(
          overrides: _buildShellOverrides(
            authState: baseAuth,
            companyState: CompanyContextState(
              memberships: [adminMembership],
              selectedCompanyId: 10,
            ),
          ),
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: buildAsgTheme(),
              routerConfig: container.read(appRouterProvider),
            ),
          ),
        );

        Future<void> verifyAtWidth(
          double width, {
          required bool expectBar,
          bool expectExtendedRail = false,
          double textScale = 1.0,
        }) async {
          await tester.binding.setSurfaceSize(Size(width, 760));
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp.router(
                theme: buildAsgTheme(),
                routerConfig: container.read(appRouterProvider),
                builder:
                    (context, child) => MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: TextScaler.linear(textScale)),
                      child: child!,
                    ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            tester.takeException(),
            isNull,
            reason: 'width=$width scale=$textScale',
          );
          if (expectBar) {
            expect(
              find.byType(NavigationBar),
              findsOneWidget,
              reason: 'width=$width should show NavigationBar',
            );
            expect(find.byType(NavigationRail), findsNothing);
          } else {
            expect(
              find.byType(NavigationBar),
              findsNothing,
              reason: 'width=$width should hide NavigationBar',
            );
            expect(
              find.byType(NavigationRail),
              findsOneWidget,
              reason: 'width=$width should show NavigationRail',
            );
            final rail = tester.widget<NavigationRail>(
              find.byType(NavigationRail),
            );
            expect(rail.extended, expectExtendedRail);
          }
        }

        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final barWidth in [320.0, 390.0, 599.0, 600.0, 753.0, 839.0]) {
          await verifyAtWidth(barWidth, expectBar: true, textScale: 1.3);
        }
        for (final compactRailWidth in [840.0, 899.0, 900.0, 1199.0]) {
          await verifyAtWidth(
            compactRailWidth,
            expectBar: false,
            expectExtendedRail: false,
            textScale: 1.3,
          );
        }
        for (final largeWidth in [1200.0, 1205.0]) {
          await verifyAtWidth(
            largeWidth,
            expectBar: false,
            expectExtendedRail: true,
            textScale: 1.3,
          );
        }

        // A 1200 dp y 320 dp con texto 2.0x el shell adaptativo (NavigationBar /
        // NavigationRail compacto) y AsgAppBar no desbordan ni fuerzan Rail 200 dp.
        final scaledContainer = ProviderContainer(
          overrides: _buildShellOverrides(
            authState: baseAuth,
            companyState: const CompanyContextState(memberships: []),
          ),
        );
        addTearDown(scaledContainer.dispose);

        for (final critical in [
          (width: 320.0, expectBar: true),
          (width: 1200.0, expectBar: false),
        ]) {
          await tester.binding.setSurfaceSize(Size(critical.width, 760));
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: scaledContainer,
              child: MaterialApp.router(
                theme: buildAsgTheme(),
                routerConfig: scaledContainer.read(appRouterProvider),
                builder:
                    (context, child) => MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: const TextScaler.linear(2.0)),
                      child: child!,
                    ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (critical.expectBar) {
            expect(find.byType(NavigationBar), findsOneWidget);
          } else {
            expect(find.byType(NavigationRail), findsOneWidget);
            expect(
              tester
                  .widget<NavigationRail>(find.byType(NavigationRail))
                  .extended,
              isFalse,
            );
          }
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'preserves selected destination, scroll state, company context, and Auditor permissions when rotating/resizing',
      (tester) async {
        final auditorMembership = UserCompanyMembership(
          membershipId: 2,
          companyId: 22,
          companyName: 'Grupo Verde S.A.',
          role: CompanyRole.auditor,
          joinedAt: DateTime.utc(2026, 2, 1),
        );

        final members = List<CompanyMember>.generate(
          12,
          (i) => CompanyMember(
            membershipId: 100 + i,
            userId: 200 + i,
            name: 'Integrante ${i + 1}',
            lastname: 'Prueba',
            email: 'integrante${i + 1}@empresa.com',
            role: CompanyRole.collaborator,
            status: 'ACTIVE',
            joinedAt: DateTime.utc(2026, 1, 1),
          ),
        );

        final container = ProviderContainer(
          overrides: _buildShellOverrides(
            authState: baseAuth,
            companyState: CompanyContextState(
              memberships: [auditorMembership],
              selectedCompanyId: 22,
            ),
            effectiveRole: CompanyRole.auditor,
            companyName: auditorMembership.companyName,
            members: members,
          ),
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

        // Navega a la pestaña Empresa (índice 1) y realiza scroll.
        await tester.tap(find.text('Empresa'));
        await tester.pumpAndSettle();
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          1,
        );

        final companyScrollableFinder = find.descendant(
          of: find.byType(RefreshIndicator),
          matching: find.byType(Scrollable),
        );
        await tester.drag(companyScrollableFinder, const Offset(0, -180));
        await tester.pumpAndSettle();
        final scrollBeforeRotate =
            tester
                .state<ScrollableState>(companyScrollableFinder)
                .position
                .pixels;
        expect(scrollBeforeRotate, greaterThan(0));

        // Rota a horizontal / tablet grande (1205 dp -> NavigationRail).
        await tester.binding.setSurfaceSize(const Size(1205, 800));
        await tester.pumpAndSettle();

        expect(find.byType(NavigationRail), findsOneWidget);
        expect(
          tester
              .widget<NavigationRail>(find.byType(NavigationRail))
              .selectedIndex,
          1,
        );
        expect(container.read(companyContextProvider).selectedCompanyId, 22);
        expect(
          container.read(companyContextProvider).selectedRole,
          CompanyRole.auditor,
        );
        expect(
          container.read(companyContextProvider).selectedRole!.canEditDraft,
          isFalse,
        );
        expect(
          tester
              .state<ScrollableState>(companyScrollableFinder)
              .position
              .pixels,
          closeTo(scrollBeforeRotate, 2.0),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.05 Institutional header, selector, notifications & profile tests', () {
    testWidgets(
      'AsgAppBar shows original logo, compact/full adaptive selector <= 280 dp, long names/roles, and 48 dp touch targets',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final longCompanyMembership = UserCompanyMembership(
            membershipId: 3,
            companyId: 30,
            companyName:
                'Corporación Internacional de Sostenibilidad Industrial y Gobernanza S.A. de C.V.',
            role: CompanyRole.companyAdmin,
            joinedAt: DateTime.utc(2026, 3, 1),
          );

          final container = ProviderContainer(
            overrides: _buildShellOverrides(
              authState: baseAuth,
              companyState: CompanyContextState(
                memberships: [longCompanyMembership],
                selectedCompanyId: 30,
              ),
              unreadCount: 5,
            ),
          );
          addTearDown(container.dispose);

          Future<void> pumpHeaderAt(double width, {double scale = 1.0}) async {
            await tester.binding.setSurfaceSize(Size(width, 640));
            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp(
                  theme: buildAsgTheme(),
                  home: Builder(
                    builder:
                        (context) => MediaQuery(
                          data: MediaQuery.of(
                            context,
                          ).copyWith(textScaler: TextScaler.linear(scale)),
                          child: const Scaffold(
                            appBar: AsgAppBar(),
                            body: SizedBox.shrink(),
                          ),
                        ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
          }

          addTearDown(() => tester.binding.setSurfaceSize(null));

          // Compacto 320 dp (2.0x): logo original, selector compacto, objetivos 48 dp.
          await pumpHeaderAt(320, scale: 2.0);
          final logoImage = tester.widget<Image>(find.byType(Image).first);
          expect(
            (logoImage.image as AssetImage).assetName,
            'assets/images/logo_nav.png',
          );
          expect(find.text(longCompanyMembership.companyName), findsNothing);
          expect(
            find.bySemanticsLabel('Notificaciones, 5 sin leer'),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel('Mi perfil, Alex Cauich'),
            findsOneWidget,
          );

          final notifSize = tester.getSize(
            find.bySemanticsLabel('Notificaciones, 5 sin leer'),
          );
          final profileSize = tester.getSize(
            find.bySemanticsLabel('Mi perfil, Alex Cauich'),
          );
          expect(notifSize.width, greaterThanOrEqualTo(48));
          expect(notifSize.height, greaterThanOrEqualTo(48));
          expect(profileSize.width, greaterThanOrEqualTo(48));
          expect(profileSize.height, greaterThanOrEqualTo(48));
          expect(tester.takeException(), isNull);

          // Medio/Expandido 753 dp (1.3x): selector completo <= 280 dp con nombre y rol diferenciados.
          await pumpHeaderAt(753, scale: 1.3);
          expect(find.text(longCompanyMembership.companyName), findsOneWidget);
          expect(find.text('Administrador empresarial'), findsOneWidget);
          final selectorFinder = find.bySemanticsLabel(
            RegExp('^Empresa activa '),
          );
          expect(selectorFinder, findsOneWidget);
          final selectorSize = tester.getSize(selectorFinder);
          expect(selectorSize.width, lessThanOrEqualTo(280.1));
          expect(selectorSize.height, greaterThanOrEqualTo(48));
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'AsgAppBar preserves loading, empty (with create/invite sheet), error+retry, and photo/blue-fallback profile states',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.binding.setSurfaceSize(const Size(753, 760));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          // 1. Cargando
          final loadingContainer = ProviderContainer(
            overrides: _buildShellOverrides(
              authState: baseAuth,
              companyState: const CompanyContextState(loading: true),
            ),
          );
          addTearDown(loadingContainer.dispose);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: loadingContainer,
              child: MaterialApp(
                theme: buildAsgTheme(),
                home: const Scaffold(appBar: AsgAppBar(), body: SizedBox()),
              ),
            ),
          );
          expect(find.text('Cargando empresas...'), findsOneWidget);
          expect(find.bySemanticsLabel('Cargando empresas'), findsOneWidget);

          // 2. Error con reintento real
          _ShellCompanyNotifier? errorNotifier;
          final errorContainer = ProviderContainer(
            overrides: _buildShellOverrides(
              authState: baseAuth,
              companyState: const CompanyContextState(
                errorMessage: 'Fallo de red',
              ),
              onCompanyNotifier: (n) => errorNotifier = n,
            ),
          );
          addTearDown(errorContainer.dispose);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: errorContainer,
              child: MaterialApp(
                theme: buildAsgTheme(),
                home: const Scaffold(appBar: AsgAppBar(), body: SizedBox()),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Error al cargar empresas'), findsOneWidget);
          final retryFinder = find.bySemanticsLabel(
            'No se pudieron cargar las empresas. Toca para reintentar.',
          );
          await tester.tap(retryFinder);
          await tester.pump();
          expect(errorNotifier?.loadCalls, 1);

          // 3. Sin membresías -> abre hoja con Crear empresa e Ingresar invitación
          final emptyContainer = ProviderContainer(
            overrides: _buildShellOverrides(
              authState: AuthState(
                status: AuthStatus.authenticated,
                user: StoredUserSummary(
                  id: 1,
                  name: 'Alex Cauich',
                  email: 'alex@empresa.com',
                  role: 'user',
                  profilePhoto: _validTestPhotoDataUri,
                ),
              ),
              companyState: const CompanyContextState(memberships: []),
            ),
          );
          addTearDown(emptyContainer.dispose);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: emptyContainer,
              child: MaterialApp(
                theme: buildAsgTheme(),
                home: const Scaffold(appBar: AsgAppBar(), body: SizedBox()),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Sin empresa'), findsOneWidget);
          expect(find.text('Configura tu primera empresa'), findsOneWidget);
          // Foto cargada en memoria para el avatar cuando existe profilePhoto válido.
          expect(
            find.byWidgetPredicate((w) => w is Image && w.image is MemoryImage),
            findsOneWidget,
          );

          await tester.tap(find.text('Sin empresa'));
          await tester.pumpAndSettle();
          expect(find.text('Crear empresa'), findsOneWidget);
          expect(find.text('Ingresar invitación'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'navigates to Notifications and Profile from header actions and preserves active Evaluation route + exit guard on resize',
      (tester) async {
        final container = ProviderContainer(
          overrides: [
            ..._buildShellOverrides(
              authState: baseAuth,
              companyState: CompanyContextState(
                memberships: [adminMembership],
                selectedCompanyId: 10,
                lockedByEvaluation: true,
              ),
              unreadCount: 3,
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

        // Bloqueado en header mientras lockedByEvaluation == true.
        await tester.tap(find.byTooltip('Plenumsoft'));
        await tester.pumpAndSettle();
        expect(find.text('Crear empresa'), findsNothing);

        // Acceso a notificaciones desde encabezado.
        await tester.tap(find.byTooltip('Notificaciones'));
        await tester.pumpAndSettle();
        expect(find.byType(NotificationsScreen), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('Notificaciones'),
          ),
          findsOneWidget,
        );
        router.pop();
        await tester.pumpAndSettle();

        // Acceso a perfil desde encabezado (fallback azul institucional sin foto).
        final avatarCircle = tester.widget<Container>(
          find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color ==
                    AsgColors.brandPrimary &&
                (w.decoration as BoxDecoration).shape == BoxShape.circle,
          ),
        );
        expect(avatarCircle, isNotNull);
        await tester.tap(find.byTooltip('Mi perfil'));
        await tester.pumpAndSettle();
        expect(find.byType(ProfileScreen), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('Configuración de cuenta'),
          ),
          findsOneWidget,
        );
        expect(find.text('Mi cuenta'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Cerrar sesión'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Cerrar sesión'), findsOneWidget);

        // Ruta activa /evaluation mantiene estado y bloqueo tras redimensionamiento.
        router.pop();
        await tester.pumpAndSettle();
        router.push('/evaluation');
        await tester.pumpAndSettle();
        await tester.tap(find.text('No se mide regularmente'));
        await tester.pump();

        await tester.binding.setSurfaceSize(const Size(1205, 800));
        await tester.pumpAndSettle();
        expect(find.byType(EvaluationScreen), findsOneWidget);
        expect(
          router.routerDelegate.currentConfiguration.last.matchedLocation,
          '/evaluation',
        );
        expect(
          container.read(evaluationControllerProvider).responses,
          isNotEmpty,
        );
        expect(
          container.read(companyContextProvider).lockedByEvaluation,
          isTrue,
        );

        await tester.tap(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byIcon(Icons.arrow_back_rounded),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Cambios pendientes'), findsOneWidget);
        expect(find.text('Seguir aquí'), findsOneWidget);
        await tester.tap(find.text('Seguir aquí'));
        await tester.pumpAndSettle();
        expect(find.byType(EvaluationScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        container.dispose();
      },
    );
  });

  group('M12.05.3 Semantic actions & CompanySelectorSheet state tests', () {
    testWidgets(
      'AsgAppBar controls expose single button semantics, 48 dp rects, and execute SemanticsAction.tap cleanly (and omit tap when locked)',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.binding.setSurfaceSize(const Size(753, 800));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          // 1. Controles habilitados desde el shell con GoRouter: selector, notificaciones y perfil.
          final container = ProviderContainer(
            overrides: _buildShellOverrides(
              authState: baseAuth,
              companyState: CompanyContextState(
                memberships: [adminMembership],
                selectedCompanyId: 10,
              ),
              unreadCount: 3,
            ),
          );
          addTearDown(container.dispose);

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

          void assertSingleButtonNode(
            SemanticsNode node, {
            required String expectedLabel,
            required bool expectEnabled,
          }) {
            expect(node.label, expectedLabel);
            expect(node.hasFlag(SemanticsFlag.isButton), isTrue);
            expect(node.hasFlag(SemanticsFlag.hasEnabledState), isTrue);
            expect(node.hasFlag(SemanticsFlag.isEnabled), expectEnabled);
            expect(
              node.getSemanticsData().hasAction(SemanticsAction.tap),
              expectEnabled,
            );
            expect(node.rect.width, greaterThanOrEqualTo(48));
            expect(node.rect.height, greaterThanOrEqualTo(48));
            expect(node.childrenCount, 0);
          }

          // Selector empresarial habilitado -> activa SemanticsAction.tap y abre hoja.
          const selectorLabel =
              'Empresa activa Plenumsoft, rol Administrador empresarial. Toca para cambiar.';
          final selectorFinder = find.bySemanticsLabel(selectorLabel);
          expect(selectorFinder, findsOneWidget);
          final selectorNode = tester.getSemantics(selectorFinder);
          assertSingleButtonNode(
            selectorNode,
            expectedLabel: selectorLabel,
            expectEnabled: true,
          );
          tester.semantics.tap(find.semantics.byLabel(selectorLabel));
          await tester.pumpAndSettle();
          expect(find.text('Seleccionar empresa'), findsOneWidget);
          expect(find.text('Crear empresa'), findsOneWidget);
          expect(find.text('Ingresar invitación'), findsOneWidget);

          // Cierra hoja antes de probar Notificaciones y Perfil.
          Navigator.of(tester.element(find.text('Seleccionar empresa'))).pop();
          await tester.pumpAndSettle();

          // Notificaciones -> activa SemanticsAction.tap y navega a /notifications.
          const notifLabel = 'Notificaciones, 3 sin leer';
          final notifFinder = find.bySemanticsLabel(notifLabel);
          expect(notifFinder, findsOneWidget);
          final notifNode = tester.getSemantics(notifFinder);
          assertSingleButtonNode(
            notifNode,
            expectedLabel: notifLabel,
            expectEnabled: true,
          );
          tester.semantics.tap(find.semantics.byLabel(notifLabel));
          await tester.pumpAndSettle();
          expect(find.byType(NotificationsScreen), findsOneWidget);
          router.pop();
          await tester.pumpAndSettle();

          // Perfil -> activa SemanticsAction.tap y navega a /profile.
          const profileLabel = 'Mi perfil, Alex Cauich';
          final profileFinder = find.bySemanticsLabel(profileLabel);
          expect(profileFinder, findsOneWidget);
          final profileNode = tester.getSemantics(profileFinder);
          assertSingleButtonNode(
            profileNode,
            expectedLabel: profileLabel,
            expectEnabled: true,
          );
          tester.semantics.tap(find.semantics.byLabel(profileLabel));
          await tester.pumpAndSettle();
          expect(find.byType(ProfileScreen), findsOneWidget);
          router.pop();
          await tester.pumpAndSettle();

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();

          // 2. Estado de error sin membresías -> Reintentar ejecuta exactamente 1 vez vía SemanticsAction.tap.
          _ShellCompanyNotifier? retryNotifier;
          final errorContainer = ProviderContainer(
            overrides: _buildShellOverrides(
              authState: baseAuth,
              companyState: const CompanyContextState(
                errorMessage: 'Error de red',
              ),
              onCompanyNotifier: (n) => retryNotifier = n,
            ),
          );
          addTearDown(errorContainer.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: errorContainer,
              child: MaterialApp(
                theme: buildAsgTheme(),
                home: const Scaffold(appBar: AsgAppBar(), body: SizedBox()),
              ),
            ),
          );
          await tester.pumpAndSettle();

          const retryLabel =
              'No se pudieron cargar las empresas. Toca para reintentar.';
          final retryFinder = find.bySemanticsLabel(retryLabel);
          expect(retryFinder, findsOneWidget);
          final retryNode = tester.getSemantics(retryFinder);
          assertSingleButtonNode(
            retryNode,
            expectedLabel: retryLabel,
            expectEnabled: true,
          );
          tester.semantics.tap(find.semantics.byLabel(retryLabel));
          await tester.pump();
          expect(retryNotifier?.loadCalls, 1);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();

          // 3. Selector bloqueado durante evaluación -> conserva descripción, sin SemanticsAction.tap.
          final lockedContainer = ProviderContainer(
            overrides: _buildShellOverrides(
              authState: baseAuth,
              companyState: CompanyContextState(
                memberships: [adminMembership],
                selectedCompanyId: 10,
                lockedByEvaluation: true,
              ),
            ),
          );
          addTearDown(lockedContainer.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: lockedContainer,
              child: MaterialApp(
                theme: buildAsgTheme(),
                home: const Scaffold(appBar: AsgAppBar(), body: SizedBox()),
              ),
            ),
          );
          await tester.pumpAndSettle();

          const lockedLabel =
              'Empresa activa Plenumsoft, rol Administrador empresarial. Cambio bloqueado durante evaluación activa.';
          final lockedFinder = find.bySemanticsLabel(lockedLabel);
          expect(lockedFinder, findsOneWidget);
          final lockedNode = tester.getSemantics(lockedFinder);
          assertSingleButtonNode(
            lockedNode,
            expectedLabel: lockedLabel,
            expectEnabled: false,
          );
          expect(
            () => tester.semantics.tap(find.semantics.byLabel(lockedLabel)),
            throwsStateError,
          );
          tester.semantics.performAction(
            find.semantics.byLabel(lockedLabel),
            SemanticsAction.tap,
            checkForAction: false,
          );
          await tester.pumpAndSettle();
          expect(find.text('Seleccionar empresa'), findsNothing);
          expect(
            lockedContainer.read(companyContextProvider).selectedCompanyId,
            10,
          );

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'CompanySelectorSheet distinguishes loading, empty success, error without memberships, error with cached memberships, and locked evaluation states',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(600, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        Future<void> openSheetWithState(
          CompanyContextState state, {
          void Function(_ShellCompanyNotifier)? onNotifier,
        }) async {
          final container = ProviderContainer(
            overrides: _buildShellOverrides(
              authState: baseAuth,
              companyState: state,
              onCompanyNotifier:
                  onNotifier == null
                      ? null
                      : (n) {
                        onNotifier(n);
                        return n;
                      },
            ),
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: buildAsgTheme(),
                home: Builder(
                  builder:
                      (context) => Scaffold(
                        body: Center(
                          child: TextButton(
                            onPressed: () => showCompanySelectorSheet(context),
                            child: const Text('Abrir selector'),
                          ),
                        ),
                      ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Abrir selector'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
        }

        // 1. Carga inicial: spinner sin afirmar ausencia de membresías.
        await openSheetWithState(const CompanyContextState(loading: true));
        expect(find.text('Cargando empresas...'), findsOneWidget);
        expect(
          find.text('Todavía no perteneces a ninguna empresa activa.'),
          findsNothing,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        // 2. Consulta exitosa sin membresías: mensaje real + Crear/Invitación.
        await openSheetWithState(const CompanyContextState(memberships: []));
        expect(
          find.text('Todavía no perteneces a ninguna empresa activa.'),
          findsOneWidget,
        );
        expect(find.text('Crear empresa'), findsOneWidget);
        expect(find.text('Ingresar invitación'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        // 3. Consulta fallida sin membresías: muestra error + Reintentar, NO dice que carece de empresas.
        _ShellCompanyNotifier? retrySheetNotifier;
        await openSheetWithState(
          const CompanyContextState(
            memberships: [],
            errorMessage: 'No se pudieron cargar tus empresas.',
          ),
          onNotifier: (n) => retrySheetNotifier = n,
        );
        expect(
          find.text('No se pudieron cargar tus empresas.'),
          findsOneWidget,
        );
        expect(find.text('Reintentar'), findsOneWidget);
        expect(
          find.text('Todavía no perteneces a ninguna empresa activa.'),
          findsNothing,
        );
        expect(find.text('Crear empresa'), findsOneWidget);
        expect(find.text('Ingresar invitación'), findsOneWidget);
        await tester.tap(find.text('Reintentar'));
        await tester.pump();
        expect(retrySheetNotifier?.loadCalls, 1);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        // 4. Consulta fallida con membresías cacheadas: muestra error/reintento Y preserva lista previa.
        await openSheetWithState(
          CompanyContextState(
            memberships: [adminMembership],
            selectedCompanyId: 10,
            errorMessage: 'Error temporal al actualizar empresas',
          ),
        );
        expect(
          find.text('Error temporal al actualizar empresas'),
          findsOneWidget,
        );
        expect(find.text('Reintentar'), findsOneWidget);
        expect(find.text('Plenumsoft'), findsOneWidget);
        expect(
          find.text('Todavía no perteneces a ninguna empresa activa.'),
          findsNothing,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        // 5. Bloqueo por evaluación activa: muestra aviso y oculta selector/alta/invitación.
        await openSheetWithState(
          CompanyContextState(
            memberships: [adminMembership],
            selectedCompanyId: 10,
            lockedByEvaluation: true,
          ),
        );
        expect(
          find.text(
            'Finaliza o sal de la evaluación activa antes de cambiar de empresa.',
          ),
          findsOneWidget,
        );
        expect(find.text('Crear empresa'), findsNothing);
        expect(find.text('Ingresar invitación'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });

  group('M12.08 BUG-MOB-014 Root modal barrier & full shell confinement', () {
    final secondMembership = UserCompanyMembership(
      membershipId: 2,
      companyId: 20,
      companyName: 'EcoNorte Sostenible S.A.',
      role: CompanyRole.asgManager,
      joinedAt: DateTime.utc(2026, 2, 10),
    );

    Future<({ProviderContainer container, _ShellCompanyNotifier notifier})>
    pumpRealShell(
      WidgetTester tester, {
      required Size surfaceSize,
      double textScale = 1.0,
      bool lockedByEvaluation = false,
      List<UserCompanyMembership>? memberships,
    }) async {
      await tester.binding.setSurfaceSize(surfaceSize);
      late _ShellCompanyNotifier capturedNotifier;
      final effectiveMemberships =
          memberships ?? [adminMembership, secondMembership];
      final container = ProviderContainer(
        overrides: _buildShellOverrides(
          authState: baseAuth,
          companyState: CompanyContextState(
            memberships: effectiveMemberships,
            selectedCompanyId:
                effectiveMemberships.isNotEmpty
                    ? effectiveMemberships.first.companyId
                    : null,
            lockedByEvaluation: lockedByEvaluation,
          ),
          onCompanyNotifier: (n) {
            capturedNotifier = n;
            return n;
          },
          unreadCount: 4,
        ),
      );

      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: buildAsgTheme(),
            routerConfig: router,
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(textScale)),
                  child: child!,
                ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (container: container, notifier: capturedNotifier);
    }

    Rect findCoveringModalBarrierRect(WidgetTester tester) {
      final barriers = tester.widgetList<ModalBarrier>(
        find.byType(ModalBarrier),
      );
      expect(barriers, isNotEmpty);
      var widestRect = Rect.zero;
      for (final element in find.byType(ModalBarrier).evaluate()) {
        final box = element.renderObject as RenderBox?;
        if (box == null || !box.hasSize) continue;
        final rect = box.localToGlobal(Offset.zero) & box.size;
        if (rect.width * rect.height >= widestRect.width * widestRect.height) {
          widestRect = rect;
        }
      }
      return widestRect;
    }

    testWidgets(
      'covers full shell over NavigationBar at 753 dp, blocks underlying nav/header taps without simultaneous activation, supports Back, selection, dialogs, and semantic confinement',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        addTearDown(() => tester.binding.setSurfaceSize(null));
        try {
          const size753 = Size(753, 900);
          final env = await pumpRealShell(tester, surfaceSize: size753);
          addTearDown(env.container.dispose);

          expect(find.byType(NavigationBar), findsOneWidget);
          expect(find.byType(DashboardScreen), findsOneWidget);

          final navBarRect = tester.getRect(find.byType(NavigationBar));
          final appBarRect = tester.getRect(find.byType(AsgAppBar));
          final companyTabCenter = tester.getCenter(
            find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text('Empresa'),
            ),
          );
          final notificationsCenter = tester.getCenter(
            find.byTooltip('Notificaciones'),
          );

          // 1. Abrir selector empresarial desde el encabezado institucional.
          final selectorFinder = find.bySemanticsLabel(
            RegExp('^Empresa activa Plenumsoft'),
          );
          await tester.tap(selectorFinder);
          await tester.pumpAndSettle();
          expect(find.text('Seleccionar empresa'), findsOneWidget);

          // 2. Comprobar alcance efectivo real del ModalBarrier sobre todo el shell.
          final barrierRect = findCoveringModalBarrierRect(tester);
          expect(barrierRect.left, closeTo(0, 0.5));
          expect(barrierRect.top, closeTo(0, 0.5));
          expect(barrierRect.width, closeTo(size753.width, 0.5));
          expect(barrierRect.height, closeTo(size753.height, 0.5));
          expect(barrierRect.contains(companyTabCenter), isTrue);
          expect(barrierRect.contains(navBarRect.center), isTrue);
          expect(barrierRect.contains(appBarRect.center), isTrue);

          // 3. Confinamiento semántico: acciones subyacentes quedan fuera del ámbito modal.
          expect(find.semantics.byLabel('Seleccionar empresa'), findsOneWidget);
          expect(
            find.semantics.byLabel('Notificaciones, 4 sin leer'),
            findsNothing,
          );
          expect(
            find.semantics.byLabel('Mi perfil, Alex Cauich'),
            findsNothing,
          );
          expect(find.semantics.byLabel('Consultar resultados'), findsNothing);

          // 4. Pulsación física en coordenadas de NavigationBar ("Empresa"):
          // el sheet + barrera bloquean la navegación subyacente (la rama sigue en 0).
          await tester.tapAt(companyTabCenter);
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<NavigationBar>(find.byType(NavigationBar))
                .selectedIndex,
            0,
          );
          expect(find.byType(DashboardScreen), findsOneWidget);
          expect(find.byType(CompanyScreen), findsNothing);
          expect(
            env.container.read(companyContextProvider).selectedCompanyId,
            10,
          );

          // 4b. Pulsación sobre la zona de barrera que cubre NavigationBar fuera de
          // la superficie centrada de la hoja (ancho 753 > maxWidth 640 del sheet):
          // cierra la hoja por barrera sin activar simultáneamente ningún destino.
          if (find.text('Seleccionar empresa').evaluate().isNotEmpty) {
            final navBarrierEdge = Offset(
              navBarRect.right - 16,
              navBarRect.center.dy,
            );
            await tester.tapAt(navBarrierEdge);
            await tester.pumpAndSettle();
          }
          expect(find.text('Seleccionar empresa'), findsNothing);
          expect(
            tester
                .widget<NavigationBar>(find.byType(NavigationBar))
                .selectedIndex,
            0,
          );
          expect(find.byType(DashboardScreen), findsOneWidget);
          expect(find.byType(CompanyScreen), findsNothing);

          // 5. Reabrir y pulsar coordenadas del encabezado subyacente (Notificaciones):
          // cierra hoja por barrera sin abrir NotificationsScreen.
          await tester.tap(selectorFinder);
          await tester.pumpAndSettle();
          expect(find.text('Seleccionar empresa'), findsOneWidget);
          await tester.tapAt(notificationsCenter);
          await tester.pumpAndSettle();
          expect(find.text('Seleccionar empresa'), findsNothing);
          expect(find.byType(NotificationsScreen), findsNothing);
          expect(find.byType(DashboardScreen), findsOneWidget);

          // 6. Reabrir y cerrar mediante Atrás del sistema.
          await tester.tap(selectorFinder);
          await tester.pumpAndSettle();
          expect(find.text('Seleccionar empresa'), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text('Seleccionar empresa'), findsNothing);
          expect(
            tester
                .widget<NavigationBar>(find.byType(NavigationBar))
                .selectedIndex,
            0,
          );
          expect(
            env.container.read(companyContextProvider).selectedCompanyId,
            10,
          );

          // 7. Reabrir y probar apertura/cierre de diálogos de Crear empresa e Invitación.
          await tester.tap(selectorFinder);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Crear empresa'));
          await tester.pumpAndSettle();
          expect(find.byType(CreateCompanyDialog), findsOneWidget);
          await tester.tap(find.text('Cancelar'));
          await tester.pumpAndSettle();
          expect(find.byType(CreateCompanyDialog), findsNothing);
          expect(find.text('Seleccionar empresa'), findsOneWidget);

          await tester.tap(find.text('Ingresar invitación'));
          await tester.pumpAndSettle();
          expect(find.byType(AcceptInvitationDialog), findsOneWidget);
          await tester.tap(find.text('Cancelar'));
          await tester.pumpAndSettle();
          expect(find.byType(AcceptInvitationDialog), findsNothing);
          expect(find.text('Seleccionar empresa'), findsOneWidget);

          // 8. Seleccionar la segunda empresa y verificar cierre y actualización de contexto.
          await tester.tap(find.text('EcoNorte Sostenible S.A.'));
          await tester.pumpAndSettle();
          expect(find.text('Seleccionar empresa'), findsNothing);
          expect(
            env.container.read(companyContextProvider).selectedCompanyId,
            20,
          );
          expect(find.byType(DashboardScreen), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'covers full shell over NavigationRail at 1205 dp (1.0x and 1.3x), blocks rail taps without switching branch, supports Back, and confines semantics',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        addTearDown(() => tester.binding.setSurfaceSize(null));
        try {
          const size1205 = Size(1205, 800);
          final env = await pumpRealShell(
            tester,
            surfaceSize: size1205,
            textScale: 1.3,
          );
          addTearDown(env.container.dispose);

          expect(find.byType(NavigationRail), findsOneWidget);
          expect(find.byType(NavigationBar), findsNothing);

          final railRect = tester.getRect(find.byType(NavigationRail));
          final analysisRailCenter = tester.getCenter(
            find.descendant(
              of: find.byType(NavigationRail),
              matching: find.text('Análisis'),
            ),
          );
          final companyRailCenter = tester.getCenter(
            find.descendant(
              of: find.byType(NavigationRail),
              matching: find.text('Empresa'),
            ),
          );

          final selectorFinder = find.bySemanticsLabel(
            RegExp('^Empresa activa Plenumsoft'),
          );
          await tester.tap(selectorFinder);
          await tester.pumpAndSettle();
          expect(find.text('Seleccionar empresa'), findsOneWidget);

          // Barrera cubre físicamente el NavigationRail y el ancho completo 1205 dp.
          final barrierRect = findCoveringModalBarrierRect(tester);
          expect(barrierRect.left, closeTo(0, 0.5));
          expect(barrierRect.top, closeTo(0, 0.5));
          expect(barrierRect.width, closeTo(size1205.width, 0.5));
          expect(barrierRect.height, closeTo(size1205.height, 0.5));
          expect(barrierRect.contains(railRect.center), isTrue);
          expect(barrierRect.contains(companyRailCenter), isTrue);
          expect(barrierRect.contains(analysisRailCenter), isTrue);

          // Confinamiento semántico activo sobre NavigationRail y header.
          expect(
            find.semantics.byLabel('Notificaciones, 4 sin leer'),
            findsNothing,
          );
          expect(
            find.semantics.byLabel('Mi perfil, Alex Cauich'),
            findsNothing,
          );

          // Pulsación física sobre coordenada de "Análisis" en NavigationRail:
          // cierra la hoja pero NO navega a Análisis ni cambia la rama 0.
          await tester.tapAt(analysisRailCenter);
          await tester.pumpAndSettle();
          expect(find.text('Seleccionar empresa'), findsNothing);
          expect(
            tester
                .widget<NavigationRail>(find.byType(NavigationRail))
                .selectedIndex,
            0,
          );
          expect(find.byType(AnalysisScreen), findsNothing);
          expect(find.byType(DashboardScreen), findsOneWidget);
          expect(
            env.container.read(companyContextProvider).selectedCompanyId,
            10,
          );

          // Reabrir y verificar cierre mediante Atrás a 1205 dp.
          await tester.tap(selectorFinder);
          await tester.pumpAndSettle();
          expect(find.text('Seleccionar empresa'), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text('Seleccionar empresa'), findsNothing);
          expect(
            tester
                .widget<NavigationRail>(find.byType(NavigationRail))
                .selectedIndex,
            0,
          );
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'preserves company lock during active evaluation and renders selector cleanly at 753 and 1205 dp with 2.0x text scale and loaded memberships',
      (tester) async {
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // 1. Bloqueo durante evaluación activa a 1205 dp con shell real.
        final lockedEnv = await pumpRealShell(
          tester,
          surfaceSize: const Size(1205, 800),
          lockedByEvaluation: true,
        );
        addTearDown(lockedEnv.container.dispose);

        await tester.tap(find.byTooltip('Plenumsoft'));
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsNothing);
        expect(
          lockedEnv.container.read(companyContextProvider).selectedCompanyId,
          10,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        // 2. Dashboard cargado + selector empresarial a 753 y 1205 dp en 2.0x sin overflow.
        for (final viewport in const [Size(753, 900), Size(1205, 800)]) {
          final env = await pumpRealShell(
            tester,
            surfaceSize: viewport,
            textScale: 2.0,
          );
          addTearDown(env.container.dispose);

          expect(tester.takeException(), isNull);
          await tester.tap(find.byTooltip('Plenumsoft'));
          await tester.pumpAndSettle();
          expect(find.text('Seleccionar empresa'), findsOneWidget);
          expect(find.text('EcoNorte Sostenible S.A.'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text('Seleccionar empresa'), findsNothing);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        }
      },
    );
  });

  group('M12.08 VIS-M12-001 Institutional header brand identity & fallback', () {
    test(
      'resolveAsgHeaderLayout adapts full brand name vs compact isotype fallback based on width, textScale, and controls',
      () {
        // 320 dp compacto: nunca fuerza el nombre si no hay espacio suficiente.
        final compact320 = resolveAsgHeaderLayout(
          availableWidth: 320,
          maxHeight: AsgBreakpoints.headerBaseHeight,
          textScale: 1.0,
          brandWordmarkWidth: 108,
          brandWordmarkHeight: 25,
        );
        expect(compact320.showBrandName, isFalse);
        expect(compact320.useFullSelector, isFalse);

        // 390 dp con escala 1.0x (tipografía realista) sí muestra marca + selector compacto.
        final phone390 = resolveAsgHeaderLayout(
          availableWidth: 390,
          maxHeight: AsgBreakpoints.headerBaseHeight,
          textScale: 1.0,
          brandWordmarkWidth: 108,
          brandWordmarkHeight: 25,
        );
        expect(phone390.showBrandName, isTrue);
        expect(phone390.useFullSelector, isFalse);

        // 390 dp con escala 2.0x degrada limpiamente a solo isotipo.
        final phone390Scaled2x = resolveAsgHeaderLayout(
          availableWidth: 390,
          maxHeight: AsgBreakpoints.headerBaseHeight,
          textScale: 2.0,
          brandWordmarkWidth: 216,
          brandWordmarkHeight: 50,
        );
        expect(phone390Scaled2x.showBrandName, isFalse);
        expect(phone390Scaled2x.useFullSelector, isFalse);

        // 753 dp y 1004 dp (1205 con NavigationRail) a 1.0x y 1.3x muestran marca completa y selector completo.
        for (final width in const [753.0, 1004.0]) {
          final layout = resolveAsgHeaderLayout(
            availableWidth: width,
            maxHeight: AsgBreakpoints.headerBaseHeight,
            textScale: 1.3,
            brandWordmarkWidth: 145,
            brandWordmarkHeight: 33,
          );
          expect(layout.showBrandName, isTrue);
          expect(layout.useFullSelector, isTrue);
        }

        // Medio ajustado donde no caben ambos simultáneamente: prioriza operabilidad del selector.
        final tightMedium = resolveAsgHeaderLayout(
          availableWidth: 600,
          maxHeight: AsgBreakpoints.headerBaseHeight,
          textScale: 1.3,
          brandWordmarkWidth: 240,
          brandWordmarkHeight: 33,
        );
        expect(tightMedium.useFullSelector, isTrue);
        expect(tightMedium.showBrandName, isFalse);
      },
    );

    testWidgets(
      'shows full MetricASG brand on left with right-grouped controls at 753 and 1205 dp, single semantic announcement, and clean compact fallback at 320 dp',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        addTearDown(() => tester.binding.setSurfaceSize(null));
        try {
          final container = ProviderContainer(
            overrides: _buildShellOverrides(
              authState: baseAuth,
              companyState: CompanyContextState(
                memberships: [adminMembership],
                selectedCompanyId: 10,
              ),
              unreadCount: 2,
            ),
          );
          addTearDown(container.dispose);

          Future<void> pumpHeader(double width, {double scale = 1.0}) async {
            await tester.binding.setSurfaceSize(Size(width, 700));
            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp(
                  theme: buildAsgTheme(),
                  home: Builder(
                    builder:
                        (context) => MediaQuery(
                          data: MediaQuery.of(
                            context,
                          ).copyWith(textScaler: TextScaler.linear(scale)),
                          child: const Scaffold(
                            appBar: AsgAppBar(),
                            body: SizedBox.shrink(),
                          ),
                        ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
          }

          // 1. Ancho suficiente (753 dp 1.0x y 1.3x, 1205 dp 1.0x): marca completa izquierda, controles agrupados derecha.
          for (final entry in const [
            (width: 753.0, scale: 1.0),
            (width: 753.0, scale: 1.3),
            (width: 1205.0, scale: 1.0),
          ]) {
            await pumpHeader(entry.width, scale: entry.scale);
            expect(tester.takeException(), isNull);

            final logoImage = tester.widget<Image>(find.byType(Image).first);
            expect(
              (logoImage.image as AssetImage).assetName,
              'assets/images/logo_nav.png',
            );
            expect(find.text('MetricASG'), findsOneWidget);
            // Un único anuncio semántico institucional (sin duplicar nombre).
            expect(find.bySemanticsLabel('MetricASG'), findsOneWidget);
            expect(find.semantics.byLabel('MetricASG'), findsOneWidget);

            // Nombre empresarial y rol en líneas independientes.
            final nameRect = tester.getRect(find.text('Plenumsoft'));
            final roleRect = tester.getRect(
              find.text('Administrador empresarial'),
            );
            expect(roleRect.top, greaterThanOrEqualTo(nameRect.bottom - 1.0));

            // Identidad a la izquierda; selector, notificaciones y perfil agrupados hacia la derecha.
            final brandRect = tester.getRect(
              find.bySemanticsLabel('MetricASG'),
            );
            final selectorRect = tester.getRect(
              find.bySemanticsLabel(RegExp('^Empresa activa Plenumsoft')),
            );
            final notifRect = tester.getRect(
              find.bySemanticsLabel('Notificaciones, 2 sin leer'),
            );
            final profileRect = tester.getRect(
              find.bySemanticsLabel('Mi perfil, Alex Cauich'),
            );

            expect(brandRect.right, lessThan(selectorRect.left));
            expect(selectorRect.right, lessThanOrEqualTo(notifRect.left));
            expect(notifRect.right, lessThanOrEqualTo(profileRect.left));
            // Espacio flexible entre marca y grupo derecho > separación interna del grupo derecho.
            expect(
              selectorRect.left - brandRect.right,
              greaterThan(notifRect.left - selectorRect.right),
            );
            expect(notifRect.width, greaterThanOrEqualTo(48));
            expect(notifRect.height, greaterThanOrEqualTo(48));
            expect(profileRect.width, greaterThanOrEqualTo(48));
            expect(profileRect.height, greaterThanOrEqualTo(48));
          }

          // 2. Fallback compacto (320 dp a 1.0x y 2.0x): solo isotipo, sin overflow, controles visibles >= 48 dp.
          for (final scale in const [1.0, 2.0]) {
            await pumpHeader(320, scale: scale);
            expect(tester.takeException(), isNull);
            final logoImage = tester.widget<Image>(find.byType(Image).first);
            expect(
              (logoImage.image as AssetImage).assetName,
              'assets/images/logo_nav.png',
            );
            expect(find.text('MetricASG'), findsNothing);
            expect(find.bySemanticsLabel('MetricASG'), findsOneWidget);
            expect(
              tester
                  .getSize(find.bySemanticsLabel('Notificaciones, 2 sin leer'))
                  .width,
              greaterThanOrEqualTo(48),
            );
            expect(
              tester
                  .getSize(find.bySemanticsLabel('Mi perfil, Alex Cauich'))
                  .width,
              greaterThanOrEqualTo(48),
            );
          }

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });
}
