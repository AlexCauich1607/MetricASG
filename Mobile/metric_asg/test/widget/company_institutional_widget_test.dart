import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metric_asg/app/router/app_router.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/app/theme/asg_tokens.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/network/api_exception.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/core/widgets/asg_design_system.dart';
import 'package:metric_asg/features/company/data/company_repository.dart';
import 'package:metric_asg/features/company/models/company_models.dart';
import 'package:metric_asg/features/company/presentation/company_screen.dart';
import 'package:metric_asg/features/dashboard/data/dashboard_repository.dart';
import 'package:metric_asg/features/dashboard/presentation/dashboard_screen.dart';

class _TestAuthNotifier extends AuthStateNotifier {
  _TestAuthNotifier(super.ref) {
    state = const AuthState(
      status: AuthStatus.authenticated,
      user: StoredUserSummary(
        id: 7,
        name: 'Alex Cauich',
        email: 'alex@metricasg.com',
        role: 'USER',
      ),
    );
  }

  void setTestState(AuthState next) {
    state = next;
  }
}

class _TestCompanyNotifier extends CompanyContextNotifier {
  _TestCompanyNotifier(
    super.ref, {
    CompanyContextState? initialState,
    this.onLoadMemberships,
  }) : super(
         initialState:
             initialState ??
             CompanyContextState(
               memberships: [
                 UserCompanyMembership(
                   membershipId: 1,
                   companyId: 10,
                   companyName:
                       'Corporativo Industrial Sostenible del Sureste S.A. de C.V.',
                   role: CompanyRole.companyAdmin,
                   joinedAt: DateTime.utc(2026, 1, 10),
                 ),
                 UserCompanyMembership(
                   membershipId: 2,
                   companyId: 20,
                   companyName: 'EcoNorte Logística',
                   role: CompanyRole.collaborator,
                   joinedAt: DateTime.utc(2026, 2, 15),
                 ),
               ],
               selectedCompanyId: 10,
             ),
       );

  final Future<void> Function(int? preferredCompanyId)? onLoadMemberships;
  final List<int?> loadedPreferredCompanyIds = [];
  int loadMembershipsCalls = 0;

  void setTestState(CompanyContextState next) {
    state = next;
  }

  @override
  Future<void> loadMemberships({int? preferredCompanyId}) async {
    loadMembershipsCalls++;
    loadedPreferredCompanyIds.add(preferredCompanyId);
    if (onLoadMemberships != null) {
      await onLoadMemberships!(preferredCompanyId);
    }
  }
}

class _FixtureCompanyRepository extends CompanyRepository {
  _FixtureCompanyRepository(super.client);

  int detailCalls = 0;
  int membersCalls = 0;
  int acceptCalls = 0;
  int createCalls = 0;
  String? lastAcceptedToken;

  Completer<CompanyDetail>? detailCompleter;
  Completer<List<CompanyMember>>? membersCompleter;
  Completer<int>? acceptCompleter;
  Object? detailError;
  Object? membersError;
  Object? acceptError;
  bool returnEmptyMembers = false;
  CompanyDetail? customDetail;
  List<CompanyMember>? customMembers;

  @override
  Future<List<CompanyCatalogOption>> listSectors() async => const [
    CompanyCatalogOption(
      id: 1,
      name: 'Manufactura industrial avanzada y cadena de suministro sostenible',
    ),
    CompanyCatalogOption(id: 2, name: 'Servicios profesionales'),
  ];

  @override
  Future<List<CompanyCatalogOption>> listSizes() async => const [
    CompanyCatalogOption(
      id: 1,
      name: 'Gran empresa corporativa (más de 250 colaboradores)',
    ),
    CompanyCatalogOption(id: 2, name: 'Mediana empresa'),
  ];

  @override
  Future<CompanyDetail> getCompany(
    int companyId, {
    CancelToken? cancelToken,
  }) async {
    detailCalls++;
    if (detailCompleter != null) {
      return detailCompleter!.future;
    }
    if (detailError != null) {
      throw detailError!;
    }
    return customDetail ??
        CompanyDetail(
          id: companyId,
          name: 'Corporativo Industrial Sostenible del Sureste S.A. de C.V.',
          sectorId: 1,
          sizeId: 1,
          active: true,
          biannualEvaluation: true,
          nextEvaluation: DateTime.utc(2026, 12, 15),
        );
  }

  @override
  Future<List<CompanyMember>> listMembers(
    int companyId, {
    CancelToken? cancelToken,
  }) async {
    membersCalls++;
    if (membersCompleter != null) {
      return membersCompleter!.future;
    }
    if (membersError != null) {
      throw membersError!;
    }
    if (returnEmptyMembers) {
      return const [];
    }
    return customMembers ??
        [
          CompanyMember(
            membershipId: 1001,
            userId: 1,
            name: 'María Fernanda',
            lastname: 'Rodríguez Castellanos',
            email:
                'maria.fernanda.rodriguez.castellanos@corporativo-industrial-sureste.com.mx',
            position:
                'Directora de Sostenibilidad Corporativa y Cumplimiento ASG',
            role: CompanyRole.companyAdmin,
            status: 'ACTIVE',
            joinedAt: DateTime.utc(2026, 1, 10),
          ),
          CompanyMember(
            membershipId: 1002,
            userId: 2,
            name: 'Carlos',
            lastname: 'Méndez',
            email: 'carlos.mendez@corporativo.com',
            position: null,
            role: CompanyRole.auditor,
            status: 'INACTIVE',
            joinedAt: DateTime.utc(2026, 2, 1),
          ),
        ];
  }

  @override
  Future<int> acceptInvitation(String token) async {
    acceptCalls++;
    lastAcceptedToken = token;
    if (acceptCompleter != null) {
      return acceptCompleter!.future;
    }
    if (acceptError != null) {
      throw acceptError!;
    }
    return 55;
  }

  @override
  Future<int> createCompany({
    required String name,
    int? sectorId,
    int? sizeId,
  }) async {
    createCalls++;
    return 77;
  }
}

ApiClient _dummyClient() => ApiClient(
  baseUri: Uri.parse('https://api.example.com'),
  sessionStore: InMemorySessionStore(),
);

Future<_TestCompanyNotifier> _pumpCompanyScreen(
  WidgetTester tester, {
  required _FixtureCompanyRepository repo,
  CompanyContextState? initialState,
  Future<void> Function(int? preferredCompanyId)? onLoadMemberships,
  double textScale = 1.0,
}) async {
  late _TestCompanyNotifier companyNotifier;

  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
        authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
        companyRepositoryProvider.overrideWithValue(repo),
        companyContextProvider.overrideWith((ref) {
          companyNotifier = _TestCompanyNotifier(
            ref,
            initialState: initialState,
            onLoadMemberships: onLoadMemberships,
          );
          return companyNotifier;
        }),
      ],
      child: MaterialApp(
        theme: buildAsgTheme(),
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
        home: const CompanyScreen(),
      ),
    ),
  );
  return companyNotifier;
}

void main() {
  group(
    'M12.10.4 CompanyScreen responsive matrix (12 combinations + tablet shell)',
    () {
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
            'renders CompanyScreen cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()} with ${scale}x text scale',
            (tester) async {
              await tester.binding.setSurfaceSize(viewport);
              addTearDown(() => tester.binding.setSurfaceSize(null));

              final repo = _FixtureCompanyRepository(_dummyClient());
              await _pumpCompanyScreen(tester, repo: repo, textScale: scale);
              await tester.pumpAndSettle();

              // Encabezado institucional.
              expect(find.text('GESTIÓN EMPRESARIAL'), findsOneWidget);
              expect(find.text('Empresa'), findsOneWidget);
              expect(
                find.text(
                  'Consulta la información y los integrantes de la empresa seleccionada.',
                ),
                findsOneWidget,
              );

              // Geometría de tarjetas y máximo de 1120 dp.
              final infoCardFinder = find.byKey(
                const ValueKey('company_general_info_card'),
              );
              final membersCardFinder = find.byKey(
                const ValueKey('company_members_card'),
              );
              expect(infoCardFinder, findsOneWidget);
              expect(membersCardFinder, findsOneWidget);

              final infoRect = tester.getRect(infoCardFinder);
              final membersRect = tester.getRect(membersCardFinder);
              expect(infoRect.width, lessThanOrEqualTo(1120));
              expect(membersRect.width, lessThanOrEqualTo(1120));

              // Regla explícita de 1 vs 2 columnas.
              final expectTwoColumns = viewport.width == 1205 && scale < 1.8;
              if (expectTwoColumns) {
                expect(
                  find.byKey(const ValueKey('company_two_column_layout')),
                  findsOneWidget,
                );
                expect(infoRect.right, lessThan(membersRect.left));
                expect(infoRect.top, membersRect.top);
              } else {
                expect(
                  find.byKey(const ValueKey('company_single_column_layout')),
                  findsOneWidget,
                );
                expect(membersRect.top, greaterThanOrEqualTo(infoRect.bottom));
              }

              // Áreas táctiles >= 48 dp y alcanzables mediante scroll.
              for (final label in [
                'Crear empresa',
                'Ingresar invitación',
                'Cambiar de empresa',
              ]) {
                final finder = find.text(label);
                await tester.ensureVisible(finder);
                await tester.pumpAndSettle();
                final buttonFinder = find.ancestor(
                  of: finder,
                  matching: find.byWidgetPredicate(
                    (w) => w is ButtonStyleButton,
                  ),
                );
                expect(
                  tester.getSize(buttonFinder.first).height,
                  greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
                  reason: '$label must meet 48 dp touch target',
                );
              }

              // Textos extensos visibles sin recorte ni excepciones.
              expect(
                find.text('María Fernanda Rodríguez Castellanos'),
                findsOneWidget,
              );
              expect(
                find.text(
                  'Directora de Sostenibilidad Corporativa y Cumplimiento ASG',
                ),
                findsOneWidget,
              );
              expect(tester.takeException(), isNull);
            },
          );
        }
      }

      testWidgets(
        'renders CompanyScreen inside real AdaptiveShell + NavigationRail at 1205x753 (1.0x and 1.3x) within 1120 dp maxWidth',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(1205, 753));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          for (final scale in [1.0, 1.3]) {
            final repo = _FixtureCompanyRepository(_dummyClient());

            await tester.pumpWidget(
              ProviderScope(
                key: ValueKey(scale),
                overrides: [
                  sessionStoreProvider.overrideWithValue(
                    InMemorySessionStore(),
                  ),
                  authStateProvider.overrideWith(
                    (ref) => _TestAuthNotifier(ref),
                  ),
                  companyRepositoryProvider.overrideWithValue(repo),
                  dashboardProvider.overrideWith((ref) async => null),
                  companyContextProvider.overrideWith(
                    (ref) => _TestCompanyNotifier(ref),
                  ),
                ],
                child: Consumer(
                  builder:
                      (context, ref, _) => MaterialApp.router(
                        theme: buildAsgTheme(),
                        routerConfig: ref.watch(appRouterProvider),
                        builder:
                            (context, child) => MediaQuery(
                              data: MediaQuery.of(
                                context,
                              ).copyWith(textScaler: TextScaler.linear(scale)),
                              child: child!,
                            ),
                      ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(find.byType(NavigationRail), findsOneWidget);
            expect(find.byType(DashboardScreen), findsOneWidget);

            // Navegar a Empresa desde NavigationRail.
            await tester.tap(find.text('Empresa').first);
            await tester.pumpAndSettle();

            expect(find.byType(CompanyScreen), findsOneWidget);
            expect(
              find.byKey(const ValueKey('company_two_column_layout')),
              findsOneWidget,
            );

            final infoRect = tester.getRect(
              find.byKey(const ValueKey('company_general_info_card')),
            );
            final membersRect = tester.getRect(
              find.byKey(const ValueKey('company_members_card')),
            );
            final railRect = tester.getRect(find.byType(NavigationRail));

            expect(infoRect.left, greaterThanOrEqualTo(railRect.right));
            expect(membersRect.right - infoRect.left, lessThanOrEqualTo(1120));
            expect(tester.takeException(), isNull);
          }
        },
      );
    },
  );

  group('M12.10.4 CompanyScreen functional regressions (A-K)', () {
    testWidgets(
      'A & B: renders all company fields with catalogs, and handles null optional fields & unknown catalog fallback',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // Caso A: catálogos conocidos y fecha definida.
        final repoA = _FixtureCompanyRepository(_dummyClient());
        await _pumpCompanyScreen(tester, repo: repoA);
        await tester.pumpAndSettle();

        expect(find.text('Nombre de la empresa'), findsOneWidget);
        expect(find.text('Sector económico'), findsOneWidget);
        expect(find.text('Tamaño de la empresa'), findsOneWidget);
        expect(find.text('Rol empresarial'), findsOneWidget);
        expect(find.text('Estado de la empresa'), findsOneWidget);
        expect(find.text('Ciclo semestral'), findsOneWidget);
        expect(find.text('Próxima evaluación'), findsOneWidget);
        expect(find.text('15/12/2026'), findsOneWidget);
        expect(find.text('Activa'), findsOneWidget);
        expect(find.text('2 integrantes'), findsOneWidget);

        // Caso B: opcionales nulos y catálogos desconocidos.
        final repoB = _FixtureCompanyRepository(_dummyClient())
          ..customDetail = const CompanyDetail(
            id: 10,
            name: 'Empresa Catálogo Desconocido',
            sectorId: 999,
            sizeId: null,
            active: false,
            biannualEvaluation: false,
            nextEvaluation: null,
          );
        await _pumpCompanyScreen(tester, repo: repoB);
        await tester.pumpAndSettle();

        expect(find.text('Empresa Catálogo Desconocido'), findsOneWidget);
        expect(find.text('Sector #999'), findsOneWidget);
        expect(find.text('Sin especificar'), findsOneWidget);
        expect(find.text('Inactiva'), findsOneWidget);
        expect(find.text('Primera evaluación pendiente'), findsOneWidget);
        expect(find.text('Disponible inmediatamente'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'C: distinguishes memberships loading and recoverable error with retry',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _FixtureCompanyRepository(_dummyClient());
        final notifier = await _pumpCompanyScreen(
          tester,
          repo: repo,
          initialState: const CompanyContextState(loading: true),
        );
        await tester.pump();
        expect(find.byType(AsgSkeletonList), findsOneWidget);

        notifier.setTestState(
          const CompanyContextState(
            loading: false,
            errorMessage: 'Error de red en membresías',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('No se pudieron cargar tus empresas'), findsOneWidget);
        expect(find.text('Error de red en membresías'), findsOneWidget);
        await tester.tap(find.text('Reintentar'));
        await tester.pump();
        expect(notifier.loadMembershipsCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'D: handles detail & members loading, error with retry, null detail, and empty members',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final detailCompleter = Completer<CompanyDetail>();
        final membersCompleter = Completer<List<CompanyMember>>();
        final repo =
            _FixtureCompanyRepository(_dummyClient())
              ..detailCompleter = detailCompleter
              ..membersCompleter = membersCompleter;

        await _pumpCompanyScreen(tester, repo: repo);
        await tester.pump();

        expect(find.byType(AsgSkeletonList), findsNWidgets(2));

        detailCompleter.completeError('Fallo al obtener detalle');
        membersCompleter.completeError('Fallo al obtener integrantes');
        await tester.pumpAndSettle();

        expect(find.text('No pudimos cargar la información'), findsOneWidget);
        expect(
          find.text('No se pudieron cargar los integrantes'),
          findsOneWidget,
        );

        // Reintentar ambos hacia éxito e integrantes vacíos.
        repo
          ..detailCompleter = null
          ..membersCompleter = null
          ..detailError = null
          ..membersError = null
          ..returnEmptyMembers = true;

        final retries = find.text('Reintentar');
        expect(retries, findsNWidgets(2));
        await tester.ensureVisible(retries.first);
        await tester.tap(retries.first);
        await tester.ensureVisible(retries.last);
        await tester.tap(retries.last);
        await tester.pumpAndSettle();

        expect(find.text('Nombre de la empresa'), findsOneWidget);
        expect(find.text('Sin integrantes registrados'), findsOneWidget);
        expect(repo.detailCalls, 2);
        expect(repo.membersCalls, 2);

        // Detalle nulo desde selectedCompanyDetailProvider.
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyRepositoryProvider.overrideWithValue(repo),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(ref),
              ),
              selectedCompanyDetailProvider.overrideWith((ref) async => null),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const CompanyScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Información no disponible'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'E, F & G: renders onboarding without companies, supports inline invite with double-submit lock & trim, and modal create/cancel',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final acceptCompleter = Completer<int>();
        final repo = _FixtureCompanyRepository(_dummyClient())
          ..acceptCompleter = acceptCompleter;
        final notifier = await _pumpCompanyScreen(
          tester,
          repo: repo,
          initialState: const CompanyContextState(memberships: []),
        );
        await tester.pumpAndSettle();

        expect(find.text('Configura tu primera empresa'), findsOneWidget);
        expect(find.text('Crear una empresa'), findsOneWidget);
        expect(find.byType(AsgTextField), findsOneWidget);

        // F: Abrir y cancelar CreateCompanyDialog desde onboarding.
        await tester.tap(find.text('Crear una empresa'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsOneWidget);
        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsNothing);

        // G: Aceptación integrada con trim() y bloqueo de doble envío.
        final tokenEditable = find.descendant(
          of: find.byType(AsgTextField),
          matching: find.byType(EditableText),
        );
        await tester.ensureVisible(tokenEditable);
        await tester.enterText(tokenEditable, '  INV-TOKEN-55  ');
        await tester.pump();

        final acceptBtn = find.text('Aceptar invitación').last;
        await tester.ensureVisible(acceptBtn);
        await tester.tap(acceptBtn);
        await tester.pump();
        expect(find.text('Aceptando invitación...'), findsOneWidget);

        // Segundo tap durante procesamiento debe ser ignorado.
        await tester.tap(find.text('Aceptando invitación...'));
        await tester.pump();
        expect(repo.acceptCalls, 1);
        expect(repo.lastAcceptedToken, 'INV-TOKEN-55');

        acceptCompleter.complete(55);
        await tester.pumpAndSettle();

        expect(notifier.loadedPreferredCompanyIds, [55]);
        expect(find.text('Invitación aceptada correctamente.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'H & I: enforces active evaluation lock and role-based action availability',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _FixtureCompanyRepository(_dummyClient());
        final notifier = await _pumpCompanyScreen(
          tester,
          repo: repo,
          initialState: CompanyContextState(
            memberships: [
              UserCompanyMembership(
                membershipId: 1,
                companyId: 10,
                companyName: 'Empresa A',
                role: CompanyRole.auditor,
                joinedAt: DateTime.utc(2026, 1, 1),
              ),
              UserCompanyMembership(
                membershipId: 2,
                companyId: 20,
                companyName: 'Empresa B',
                role: CompanyRole.collaborator,
                joinedAt: DateTime.utc(2026, 1, 2),
              ),
            ],
            selectedCompanyId: 10,
            lockedByEvaluation: true,
          ),
        );
        await tester.pumpAndSettle();

        // Con evaluación activa: sin botones de alta en header, con banner de bloqueo
        // y botón Cambiar de empresa deshabilitado.
        expect(find.text('Crear empresa'), findsNothing);
        expect(find.text('Ingresar invitación'), findsNothing);
        expect(
          find.byKey(const ValueKey('company_evaluation_lock_banner')),
          findsOneWidget,
        );
        final changeBtn = tester.widget<OutlinedButton>(
          find.ancestor(
            of: find.text('Cambiar de empresa'),
            matching: find.byWidgetPredicate((w) => w is OutlinedButton),
          ),
        );
        expect(changeBtn.onPressed, isNull);

        // Al desbloquearse, recupera acciones con rol AUDITOR/COLLABORATOR.
        notifier.setTestState(
          notifier.state.copyWith(lockedByEvaluation: false),
        );
        await tester.pumpAndSettle();
        expect(find.text('Crear empresa'), findsOneWidget);
        expect(find.text('Ingresar invitación'), findsOneWidget);
        final unlockedChangeBtn = tester.widget<OutlinedButton>(
          find.ancestor(
            of: find.text('Cambiar de empresa'),
            matching: find.byWidgetPredicate((w) => w is OutlinedButton),
          ),
        );
        expect(unlockedChangeBtn.onPressed, isNotNull);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'J & K: supports pull-to-refresh and preserves selected company without duplicating requests across resizes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _FixtureCompanyRepository(_dummyClient());
        final notifier = await _pumpCompanyScreen(tester, repo: repo);
        await tester.pumpAndSettle();

        expect(repo.detailCalls, 1);
        expect(repo.membersCalls, 1);

        // K: Redimensionar 390x844 -> 1205x753 -> 753x1205 sin duplicar peticiones.
        await tester.binding.setSurfaceSize(const Size(1205, 753));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('company_two_column_layout')),
          findsOneWidget,
        );
        expect(notifier.state.selectedCompanyId, 10);
        expect(repo.detailCalls, 1);
        expect(repo.membersCalls, 1);

        await tester.binding.setSurfaceSize(const Size(753, 1205));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('company_single_column_layout')),
          findsOneWidget,
        );
        expect(notifier.state.selectedCompanyId, 10);
        expect(repo.detailCalls, 1);
        expect(repo.membersCalls, 1);

        // J: Pull-to-refresh recarga membresías e invalida detalle e integrantes.
        await tester.fling(
          find.byType(SingleChildScrollView),
          const Offset(0, 320),
          1000,
        );
        await tester.pumpAndSettle();

        expect(notifier.loadMembershipsCalls, 1);
        expect(repo.detailCalls, 2);
        expect(repo.membersCalls, 2);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.10.4B AUD-M10-02 integrated onboarding safety', () {
    testWidgets(
      'AUD-M10-02 A: disposes CompanyScreen while inline acceptInvitation is pending without controller/ref exceptions and reconciles same session',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final acceptCompleter = Completer<int>();
        final repo = _FixtureCompanyRepository(_dummyClient())
          ..acceptCompleter = acceptCompleter;
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyRepositoryProvider.overrideWithValue(repo),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(
                  ref,
                  initialState: const CompanyContextState(memberships: []),
                );
                return companyNotifier;
              }),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const CompanyScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tokenEditable = find.descendant(
          of: find.byType(AsgTextField),
          matching: find.byType(EditableText),
        );
        await tester.ensureVisible(tokenEditable);
        await tester.enterText(tokenEditable, 'INV-DISPOSE-1');
        await tester.tap(find.text('Aceptar invitación').last);
        await tester.pump();
        expect(repo.acceptCalls, 1);

        // Desmontar CompanyScreen (manteniendo el ProviderScope padre vivo).
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyRepositoryProvider.overrideWithValue(repo),
              companyContextProvider.overrideWith((ref) => companyNotifier),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const Scaffold(body: Text('Otra pantalla')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Completar escritura pendiente tras dispose de CompanyScreen.
        acceptCompleter.complete(55);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(companyNotifier.loadedPreferredCompanyIds, [55]);
      },
    );

    testWidgets(
      'AUD-M10-02 B: blocks reconciliation of inline acceptInvitation on user change or authGeneration change',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final sameUserReauth in [false, true]) {
          final acceptCompleter = Completer<int>();
          final repo = _FixtureCompanyRepository(_dummyClient())
            ..acceptCompleter = acceptCompleter;
          late _TestAuthNotifier authNotifier;
          late _TestCompanyNotifier companyNotifier;
          late ProviderContainer container;

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey(sameUserReauth),
              overrides: [
                sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
                authStateProvider.overrideWith((ref) {
                  authNotifier = _TestAuthNotifier(ref);
                  return authNotifier;
                }),
                companyRepositoryProvider.overrideWithValue(repo),
                companyContextProvider.overrideWith((ref) {
                  companyNotifier = _TestCompanyNotifier(
                    ref,
                    initialState: const CompanyContextState(memberships: []),
                  );
                  return companyNotifier;
                }),
              ],
              child: Consumer(
                builder: (context, ref, _) {
                  container = ProviderScope.containerOf(context, listen: false);
                  return MaterialApp(
                    theme: buildAsgTheme(),
                    home: const CompanyScreen(),
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          final tokenEditable = find.descendant(
            of: find.byType(AsgTextField),
            matching: find.byType(EditableText),
          );
          await tester.ensureVisible(tokenEditable);
          await tester.enterText(tokenEditable, 'INV-SESSION-1');
          await tester.tap(find.text('Aceptar invitación').last);
          await tester.pump();

          // Cambio de sesión (userId distinto o logout + reauth con authGeneration bumped).
          container.read(apiClientProvider).beginLogout();
          authNotifier.setTestState(
            const AuthState(status: AuthStatus.unauthenticated),
          );
          container.read(apiClientProvider).finishLogout();
          container.read(apiClientProvider).bumpGeneration();
          authNotifier.setTestState(
            AuthState(
              status: AuthStatus.authenticated,
              user: StoredUserSummary(
                id: sameUserReauth ? 7 : 99,
                name: sameUserReauth ? 'Alex Cauich' : 'Otro Usuario',
                email:
                    sameUserReauth
                        ? 'alex@metricasg.com'
                        : 'otro@metricasg.com',
                role: 'USER',
              ),
            ),
          );
          await tester.pump();

          acceptCompleter.complete(55);
          await tester.pumpAndSettle();

          expect(
            companyNotifier.loadedPreferredCompanyIds,
            isEmpty,
            reason:
                'Must not apply inline acceptInvitation result to a different session or authGeneration',
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'AUD-M10-02 C & D: blocks create dialog during pending inline acceptInvitation and during pending post-invite reload, and preserves token on error',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final acceptCompleter = Completer<int>();
        final reloadCompleter = Completer<void>();
        final repo = _FixtureCompanyRepository(_dummyClient())
          ..acceptCompleter = acceptCompleter;
        final notifier = await _pumpCompanyScreen(
          tester,
          repo: repo,
          initialState: const CompanyContextState(memberships: []),
          onLoadMemberships: (_) => reloadCompleter.future,
        );
        await tester.pumpAndSettle();

        final tokenEditable = find.descendant(
          of: find.byType(AsgTextField),
          matching: find.byType(EditableText),
        );
        await tester.ensureVisible(tokenEditable);
        await tester.enterText(tokenEditable, 'INV-LOCK-1');
        await tester.tap(find.text('Aceptar invitación').last);
        await tester.pump();

        // C: durante escritura pendiente, crear empresa está deshabilitado y bloqueado.
        final createBtnDuringWrite = tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('Crear una empresa'),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        expect(createBtnDuringWrite.onPressed, isNull);
        await tester.tap(find.text('Crear una empresa'));
        await tester.pump();
        expect(find.byType(CreateCompanyDialog), findsNothing);

        // D: completar escritura mientras recarga de membresías sigue pendiente.
        acceptCompleter.complete(55);
        await tester.pump();
        expect(notifier.loadedPreferredCompanyIds, [55]);

        final createBtnDuringReload = tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('Crear una empresa'),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        expect(createBtnDuringReload.onPressed, isNull);
        await tester.tap(find.text('Crear una empresa'));
        await tester.pump();
        expect(find.byType(CreateCompanyDialog), findsNothing);

        reloadCompleter.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AUD-M10-02 error & reload failure: preserves token on ApiException and does not repeat acceptInvitation when post-success reload fails',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _FixtureCompanyRepository(_dummyClient())
          ..acceptError = ApiException(
            statusCode: 400,
            message: 'Token inválido',
          );
        late _TestCompanyNotifier notifier;
        notifier = await _pumpCompanyScreen(
          tester,
          repo: repo,
          initialState: const CompanyContextState(memberships: []),
          onLoadMemberships: (_) async {
            notifier.setTestState(
              const CompanyContextState(
                memberships: [],
                errorMessage: 'Error temporal al recargar',
              ),
            );
          },
        );
        await tester.pumpAndSettle();

        final tokenEditable = find.descendant(
          of: find.byType(AsgTextField),
          matching: find.byType(EditableText),
        );
        await tester.ensureVisible(tokenEditable);
        await tester.enterText(tokenEditable, 'INV-RETRY-55');
        await tester.tap(find.text('Aceptar invitación').last);
        await tester.pumpAndSettle();

        expect(find.text('Token inválido'), findsOneWidget);
        expect(
          tester.state<EditableTextState>(tokenEditable).textEditingValue.text,
          'INV-RETRY-55',
        );

        // Reintentar con éxito de invitación pero fallo de recarga: no repite escritura ni muestra SnackBar de éxito.
        repo.acceptError = null;
        await tester.tap(find.text('Aceptar invitación').last);
        await tester.pumpAndSettle();

        expect(repo.acceptCalls, 2);
        expect(notifier.loadedPreferredCompanyIds, [55]);
        expect(find.text('Invitación aceptada correctamente.'), findsNothing);
        expect(find.text('Error temporal al recargar'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group(
    'M12.10.4B AUD-M10-03 & AUD-M10-04 detail independence & geometry threshold',
    () {
      testWidgets(
        'AUD-M10-03: preserves companyName and role.label without duplication during detail loading, error, null detail, and loaded detail',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(390, 844));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final detailCompleter = Completer<CompanyDetail>();
          final repo = _FixtureCompanyRepository(_dummyClient())
            ..detailCompleter = detailCompleter;

          await _pumpCompanyScreen(tester, repo: repo);
          await tester.pump();

          // 1. Carga de detalle: nombre y rol visibles una sola vez.
          expect(
            find.text(
              'Corporativo Industrial Sostenible del Sureste S.A. de C.V.',
            ),
            findsOneWidget,
          );
          expect(
            find.text('Administrador empresarial'),
            findsAtLeastNWidgets(1),
          );
          expect(find.text('Rol empresarial'), findsOneWidget);

          // 2. Error de detalle: nombre y rol siguen visibles.
          detailCompleter.completeError('Fallo de red');
          await tester.pumpAndSettle();
          expect(find.text('No pudimos cargar la información'), findsOneWidget);
          expect(
            find.text(
              'Corporativo Industrial Sostenible del Sureste S.A. de C.V.',
            ),
            findsOneWidget,
          );
          expect(find.text('Rol empresarial'), findsOneWidget);

          // 3. Detalle disponible: sin duplicación de Nombre de la empresa ni Rol empresarial.
          repo.detailCompleter = null;
          final callsBeforeRetry = repo.detailCalls;
          final retryBtn = find.descendant(
            of: find.byKey(const ValueKey('company_general_info_card')),
            matching: find.text('Reintentar'),
          );
          expect(retryBtn, findsOneWidget);
          await tester.ensureVisible(retryBtn);
          await tester.pumpAndSettle();
          await tester.tap(retryBtn);
          await tester.pumpAndSettle();
          expect(repo.detailCalls, callsBeforeRetry + 1);
          expect(find.text('No pudimos cargar la información'), findsNothing);
          expect(find.text('Sector económico'), findsOneWidget);
          expect(find.text('Tamaño de la empresa'), findsOneWidget);
          expect(find.text('15/12/2026'), findsOneWidget);
          expect(find.text('Nombre de la empresa'), findsOneWidget);
          expect(find.text('Rol empresarial'), findsOneWidget);
          expect(
            find.text(
              'Corporativo Industrial Sostenible del Sureste S.A. de C.V.',
            ),
            findsOneWidget,
          );

          // 4. Detalle nulo: nombre y rol siguen visibles sin duplicación.
          await tester.pumpWidget(
            ProviderScope(
              key: UniqueKey(),
              overrides: [
                sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
                authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
                companyRepositoryProvider.overrideWithValue(repo),
                companyContextProvider.overrideWith(
                  (ref) => _TestCompanyNotifier(ref),
                ),
                selectedCompanyDetailProvider.overrideWith((ref) async => null),
              ],
              child: MaterialApp(
                theme: buildAsgTheme(),
                home: const CompanyScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Información no disponible'), findsOneWidget);
          expect(
            find.text(
              'Corporativo Industrial Sostenible del Sureste S.A. de C.V.',
            ),
            findsOneWidget,
          );
          expect(find.text('Rol empresarial'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'AUD-M10-04: activates two-column layout only when effective width guarantees 360 dp and 420 dp under 5:6 flex',
        (tester) async {
          addTearDown(() => tester.binding.setSurfaceSize(null));

          // Con padding horizontal AsgSpacing.xl * 2 = 48 dp:
          // ancho efectivo = 855 - 48 = 807 dp (< 808 dp requeridos) -> 1 columna.
          await tester.binding.setSurfaceSize(const Size(855, 800));
          final repoBelow = _FixtureCompanyRepository(_dummyClient());
          await _pumpCompanyScreen(tester, repo: repoBelow);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('company_single_column_layout')),
            findsOneWidget,
          );

          // ancho efectivo = 856 - 48 = 808 dp (== umbral exacto) -> 2 columnas
          // con detailCard >= 360 dp y membersCard >= 420 dp reales.
          await tester.binding.setSurfaceSize(const Size(856, 800));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('company_two_column_layout')),
            findsOneWidget,
          );
          final detailWidth =
              tester
                  .getSize(
                    find.byKey(const ValueKey('company_general_info_card')),
                  )
                  .width;
          final membersWidth =
              tester
                  .getSize(find.byKey(const ValueKey('company_members_card')))
                  .width;
          expect(detailWidth, greaterThanOrEqualTo(360.0));
          expect(membersWidth, greaterThanOrEqualTo(420.0));
          expect(tester.takeException(), isNull);
        },
      );
    },
  );

  group('M12.10.4D AUD-M10-02 residual visual side-effect isolation', () {
    testWidgets(
      'AUD-M10-02 residual A: does not clear controller, show SnackBar, or reload when user or authGeneration changes while acceptInvitation is pending on mounted CompanyScreen',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final sameUserReauth in [false, true]) {
          final acceptCompleter = Completer<int>();
          final repo = _FixtureCompanyRepository(_dummyClient())
            ..acceptCompleter = acceptCompleter;
          late _TestAuthNotifier authNotifier;
          late _TestCompanyNotifier companyNotifier;
          late ProviderContainer container;

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('residual_a_$sameUserReauth'),
              overrides: [
                sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
                authStateProvider.overrideWith((ref) {
                  authNotifier = _TestAuthNotifier(ref);
                  return authNotifier;
                }),
                companyRepositoryProvider.overrideWithValue(repo),
                companyContextProvider.overrideWith((ref) {
                  companyNotifier = _TestCompanyNotifier(
                    ref,
                    initialState: const CompanyContextState(memberships: []),
                  );
                  return companyNotifier;
                }),
              ],
              child: Consumer(
                builder: (context, ref, _) {
                  container = ProviderScope.containerOf(context, listen: false);
                  return MaterialApp(
                    theme: buildAsgTheme(),
                    home: const CompanyScreen(),
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          final tokenEditable = find.descendant(
            of: find.byType(AsgTextField),
            matching: find.byType(EditableText),
          );
          await tester.ensureVisible(tokenEditable);
          await tester.enterText(tokenEditable, 'INV-KEEP-TEXT');
          await tester.tap(find.text('Aceptar invitación').last);
          await tester.pump();

          container.read(apiClientProvider).beginLogout();
          authNotifier.setTestState(
            const AuthState(status: AuthStatus.unauthenticated),
          );
          container.read(apiClientProvider).finishLogout();
          container.read(apiClientProvider).bumpGeneration();
          authNotifier.setTestState(
            AuthState(
              status: AuthStatus.authenticated,
              user: StoredUserSummary(
                id: sameUserReauth ? 7 : 99,
                name: sameUserReauth ? 'Alex Cauich' : 'Otro Usuario',
                email:
                    sameUserReauth
                        ? 'alex@metricasg.com'
                        : 'otro@metricasg.com',
                role: 'USER',
              ),
            ),
          );
          await tester.pump();

          acceptCompleter.complete(55);
          await tester.pumpAndSettle();

          expect(
            tester
                .state<EditableTextState>(tokenEditable)
                .textEditingValue
                .text,
            'INV-KEEP-TEXT',
            reason:
                'Must not clear controller from a stale session after session change',
          );
          expect(find.text('Invitación aceptada correctamente.'), findsNothing);
          expect(companyNotifier.loadedPreferredCompanyIds, isEmpty);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'AUD-M10-02 residual B: does not show success SnackBar when session changes while loadMemberships is pending after acceptInvitation',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final acceptCompleter = Completer<int>();
        final reloadCompleter = Completer<void>();
        final repo = _FixtureCompanyRepository(_dummyClient())
          ..acceptCompleter = acceptCompleter;
        late _TestAuthNotifier authNotifier;
        late ProviderContainer container;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) {
                authNotifier = _TestAuthNotifier(ref);
                return authNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(repo),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(
                  ref,
                  initialState: const CompanyContextState(memberships: []),
                  onLoadMemberships: (_) => reloadCompleter.future,
                ),
              ),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context, listen: false);
                return MaterialApp(
                  theme: buildAsgTheme(),
                  home: const CompanyScreen(),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tokenEditable = find.descendant(
          of: find.byType(AsgTextField),
          matching: find.byType(EditableText),
        );
        await tester.ensureVisible(tokenEditable);
        await tester.enterText(tokenEditable, 'INV-RELOAD-SESSION');
        await tester.tap(find.text('Aceptar invitación').last);
        await tester.pump();

        acceptCompleter.complete(55);
        await tester.pump();

        container.read(apiClientProvider).beginLogout();
        authNotifier.setTestState(
          const AuthState(status: AuthStatus.unauthenticated),
        );
        container.read(apiClientProvider).finishLogout();
        container.read(apiClientProvider).bumpGeneration();
        authNotifier.setTestState(
          const AuthState(
            status: AuthStatus.authenticated,
            user: StoredUserSummary(
              id: 88,
              name: 'Nueva Sesión',
              email: 'nueva@metricasg.com',
              role: 'USER',
            ),
          ),
        );
        await tester.pump();

        reloadCompleter.complete();
        await tester.pumpAndSettle();

        expect(
          find.text('Invitación aceptada correctamente.'),
          findsNothing,
          reason:
              'Must not display success SnackBar for a stale session after loadMemberships',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AUD-M10-02 residual C: does not surface ApiException or unexpected error from a stale session after session change',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final isApiError in [true, false]) {
          final acceptCompleter = Completer<int>();
          final repo = _FixtureCompanyRepository(_dummyClient())
            ..acceptCompleter = acceptCompleter;
          late _TestAuthNotifier authNotifier;
          late ProviderContainer container;

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('residual_c_$isApiError'),
              overrides: [
                sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
                authStateProvider.overrideWith((ref) {
                  authNotifier = _TestAuthNotifier(ref);
                  return authNotifier;
                }),
                companyRepositoryProvider.overrideWithValue(repo),
                companyContextProvider.overrideWith(
                  (ref) => _TestCompanyNotifier(
                    ref,
                    initialState: const CompanyContextState(memberships: []),
                  ),
                ),
              ],
              child: Consumer(
                builder: (context, ref, _) {
                  container = ProviderScope.containerOf(context, listen: false);
                  return MaterialApp(
                    theme: buildAsgTheme(),
                    home: const CompanyScreen(),
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          final tokenEditable = find.descendant(
            of: find.byType(AsgTextField),
            matching: find.byType(EditableText),
          );
          await tester.ensureVisible(tokenEditable);
          await tester.enterText(tokenEditable, 'INV-ERR-SESSION');
          await tester.tap(find.text('Aceptar invitación').last);
          await tester.pump();

          container.read(apiClientProvider).beginLogout();
          authNotifier.setTestState(
            const AuthState(status: AuthStatus.unauthenticated),
          );
          container.read(apiClientProvider).finishLogout();
          container.read(apiClientProvider).bumpGeneration();
          authNotifier.setTestState(
            const AuthState(
              status: AuthStatus.authenticated,
              user: StoredUserSummary(
                id: 99,
                name: 'Otro Usuario',
                email: 'otro@metricasg.com',
                role: 'USER',
              ),
            ),
          );
          await tester.pump();

          if (isApiError) {
            acceptCompleter.completeError(
              ApiException(statusCode: 400, message: 'Error sesión previa'),
            );
          } else {
            acceptCompleter.completeError(
              StateError('Fallo inesperado previo'),
            );
          }
          await tester.pumpAndSettle();

          expect(find.text('Error sesión previa'), findsNothing);
          expect(
            find.text('No fue posible aceptar la invitación.'),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
