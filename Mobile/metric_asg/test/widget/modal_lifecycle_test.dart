import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/app/theme/asg_tokens.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/network/api_exception.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/core/widgets/app_dialog.dart';
import 'package:metric_asg/core/widgets/asg_design_system.dart';
import 'package:metric_asg/core/widgets/company_selector_sheet.dart';
import 'package:metric_asg/features/analysis/data/analysis_repository.dart';
import 'package:metric_asg/features/auth/data/auth_repository.dart';
import 'package:metric_asg/features/auth/models/auth_models.dart';
import 'package:metric_asg/features/auth/presentation/profile_screen.dart';
import 'package:metric_asg/features/company/data/company_repository.dart';
import 'package:metric_asg/features/company/models/company_models.dart';
import 'package:metric_asg/features/company/presentation/company_screen.dart';
import 'package:metric_asg/features/improvement/data/improvement_repository.dart';
import 'package:metric_asg/features/improvement/models/improvement_models.dart';
import 'package:metric_asg/features/improvement/presentation/improvement_screen.dart';
import 'package:metric_asg/features/improvement/presentation/recommendations_tab.dart';

class _TestAuthNotifier extends AuthStateNotifier {
  _TestAuthNotifier(super.ref, {AuthState? initialState}) {
    state =
        initialState ??
        const AuthState(
          status: AuthStatus.authenticated,
          user: StoredUserSummary(
            id: 7,
            name: 'Alex',
            email: 'alex@empresa.com',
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
    this.loadMembershipsCompleter,
    this.selectCompanyCompleter,
    this.selectCompanyError,
    this.loadMembershipsErrorMessage,
  }) : super(
         initialState:
             initialState ??
             CompanyContextState(
               selectedCompanyId: 10,
               memberships: [
                 UserCompanyMembership(
                   membershipId: 1,
                   companyId: 10,
                   companyName: 'Plenumsoft',
                   role: CompanyRole.companyAdmin,
                   joinedAt: DateTime.utc(2026, 1, 1),
                 ),
                 UserCompanyMembership(
                   membershipId: 2,
                   companyId: 20,
                   companyName: 'EcoNorte S.A.',
                   role: CompanyRole.asgManager,
                   joinedAt: DateTime.utc(2026, 2, 1),
                 ),
               ],
             ),
       );

  Completer<void>? loadMembershipsCompleter;
  Completer<bool>? selectCompanyCompleter;
  Object? selectCompanyError;
  String? loadMembershipsErrorMessage;
  final List<int?> loadedPreferredCompanyIds = [];
  final List<int> selectedCompanyCalls = [];

  void setTestState(CompanyContextState next) {
    state = next;
  }

  @override
  Future<void> loadMemberships({int? preferredCompanyId}) async {
    loadedPreferredCompanyIds.add(preferredCompanyId);
    if (loadMembershipsCompleter != null) {
      await loadMembershipsCompleter!.future;
    }
    if (loadMembershipsErrorMessage != null) {
      state = state.copyWith(
        loading: false,
        errorMessage: loadMembershipsErrorMessage,
      );
      return;
    }
    state = state.copyWith(loading: false, clearErrorMessage: true);
  }

  @override
  Future<bool> selectCompany(int companyId) async {
    selectedCompanyCalls.add(companyId);
    if (selectCompanyError != null) {
      final err = selectCompanyError!;
      selectCompanyError = null;
      throw err;
    }
    if (selectCompanyCompleter != null) {
      final result = await selectCompanyCompleter!.future;
      if (result) {
        state = state.copyWith(selectedCompanyId: companyId);
      }
      return result;
    }
    state = state.copyWith(selectedCompanyId: companyId);
    return true;
  }
}

class _FakeAuthRepo extends AuthRepository {
  _FakeAuthRepo(
    super.client, {
    this.failNextUpdate = false,
    this.updateCompleter,
    this.changePasswordCompleter,
  });

  bool failNextUpdate;
  Completer<UserProfile>? updateCompleter;
  Completer<void>? changePasswordCompleter;
  int updateCalls = 0;
  int changePasswordCalls = 0;

  @override
  Future<UserProfile> updateProfile({
    String? name,
    String? lastname,
    String? position,
    bool clearPosition = false,
    String? phone,
    bool clearPhone = false,
    String? profilePhoto,
  }) async {
    updateCalls++;
    if (updateCompleter != null) {
      return updateCompleter!.future;
    }
    if (failNextUpdate) {
      failNextUpdate = false;
      throw const ApiException(statusCode: 400, message: 'Teléfono inválido');
    }
    return UserProfile(
      id: 7,
      name: name,
      lastname: lastname,
      position: position,
      phone: phone,
      email: 'alex@empresa.com',
      role: 'USER',
      active: true,
    );
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    changePasswordCalls++;
    if (changePasswordCompleter != null) {
      await changePasswordCompleter!.future;
      return;
    }
  }
}

class _FakeCompanyRepo extends CompanyRepository {
  _FakeCompanyRepo(
    super.client, {
    this.createCompleter,
    this.inviteCompleter,
    this.failNextCreate = false,
  });

  Completer<int>? createCompleter;
  Completer<int>? inviteCompleter;
  bool failNextCreate;
  int createCalls = 0;
  int inviteCalls = 0;
  String? lastCreatedName;
  int? lastSectorId;
  int? lastSizeId;

  @override
  Future<List<CompanyCatalogOption>> listSectors() async => const [
    CompanyCatalogOption(id: 1, name: 'Tecnología'),
    CompanyCatalogOption(id: 2, name: 'Energía renovable'),
  ];

  @override
  Future<List<CompanyCatalogOption>> listSizes() async => const [
    CompanyCatalogOption(id: 1, name: 'Mediana'),
    CompanyCatalogOption(id: 2, name: 'Grande'),
  ];

  @override
  Future<int> createCompany({
    required String name,
    int? sectorId,
    int? sizeId,
  }) async {
    createCalls++;
    lastCreatedName = name;
    lastSectorId = sectorId;
    lastSizeId = sizeId;
    if (createCompleter != null) {
      return createCompleter!.future;
    }
    if (failNextCreate) {
      failNextCreate = false;
      throw const ApiException(
        statusCode: 409,
        message: 'Ya existe una empresa con ese nombre en tu cuenta.',
      );
    }
    return 88;
  }

  @override
  Future<int> acceptInvitation(String token) async {
    inviteCalls++;
    if (inviteCompleter != null) {
      return inviteCompleter!.future;
    }
    return 99;
  }
}

class _FakeImprovementRepo extends ImprovementRepository {
  _FakeImprovementRepo(
    super.client, {
    this.createCompleter,
    this.updateCompleter,
    this.reviewCompleter,
  });

  Completer<ImprovementAction>? createCompleter;
  Completer<ImprovementAction>? updateCompleter;
  Completer<void>? reviewCompleter;
  int createCalls = 0;
  int patchCalls = 0;
  int reviewCalls = 0;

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
    createCalls++;
    if (createCompleter != null) {
      return createCompleter!.future;
    }
    return ImprovementAction(
      id: 11,
      evaluationId: evaluationId,
      title: title,
      gapDescription: gapDescription,
      description: description,
      priority: priority,
      responsible: responsible,
      targetDate: targetDate,
      status: ImprovementStatus.pending,
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
    );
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
    patchCalls++;
    if (updateCompleter != null) {
      return updateCompleter!.future;
    }
    return ImprovementAction(
      id: actionId,
      evaluationId: evaluationId,
      title: title ?? '',
      gapDescription: gapDescription ?? '',
      description: description ?? '',
      priority: priority ?? ImprovementPriority.medium,
      responsible: responsible ?? '',
      targetDate: targetDate ?? DateTime.utc(2026, 12, 30),
      status: status ?? ImprovementStatus.pending,
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
    );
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
    reviewCalls++;
    if (reviewCompleter != null) {
      await reviewCompleter!.future;
    }
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  ApiClient dummyClient() => ApiClient(
    baseUri: Uri.parse('https://api.metricasg.test'),
    sessionStore: InMemorySessionStore(),
    onSessionExpired: () async {},
  );

  testWidgets(
    'BUG-MOB-005: ProfileScreen Edit Profile modal survives error retry and close animation without disposed TextEditingController errors',
    (tester) async {
      final fakeAuthRepo = _FakeAuthRepo(dummyClient(), failNextUpdate: true);
      const profile = UserProfile(
        id: 7,
        name: 'Alex',
        lastname: 'Cortés',
        position: 'Ingeniero',
        phone: '+529991112233',
        email: 'alex@empresa.com',
        role: 'USER',
        active: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
            authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
            companyContextProvider.overrideWith(
              (ref) => _TestCompanyNotifier(ref),
            ),
            authRepositoryProvider.overrideWithValue(fakeAuthRepo),
            userProfileProvider.overrideWith((ref) async => profile),
          ],
          child: MaterialApp(
            theme: buildAsgTheme(),
            home: const ProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Información personal'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.descendant(
          of: find.widgetWithText(AsgTextField, 'Nombre *'),
          matching: find.byType(TextFormField),
        ),
        'Alejandro',
      );

      // Error recuperable mantiene el modal abierto sin perder cambios.
      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();
      expect(find.text('Teléfono inválido'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);

      // Segundo guardado cierra el modal y espera animación de salida completa.
      await tester.tap(find.text('Guardar cambios'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(fakeAuthRepo.updateCalls, 2);
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'BUG-MOB-005 & BUG-MOB-008: CreateCompanyDialog and ImprovementActionFormDialog dispose controllers safely after exit animation',
    (tester) async {
      final companyRepo = _FakeCompanyRepo(dummyClient());
      final improvementRepo = _FakeImprovementRepo(dummyClient());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
            companyRepositoryProvider.overrideWithValue(companyRepo),
            improvementRepositoryProvider.overrideWithValue(improvementRepo),
          ],
          child: MaterialApp(
            theme: buildAsgTheme(),
            home: Builder(
              builder:
                  (context) => Scaffold(
                    body: Column(
                      children: [
                        TextButton(
                          onPressed:
                              () => showDialog<int>(
                                context: context,
                                builder: (_) => const CreateCompanyDialog(),
                              ),
                          child: const Text('Abrir crear empresa'),
                        ),
                        TextButton(
                          onPressed:
                              () => showDialog<bool>(
                                context: context,
                                builder:
                                    (_) => ImprovementActionFormDialog(
                                      evaluationId: 50,
                                      initialAction: ImprovementAction(
                                        id: 1,
                                        evaluationId: 50,
                                        title: 'Acción original',
                                        gapDescription: 'Brecha',
                                        description: 'Descripción',
                                        priority: ImprovementPriority.high,
                                        responsible: 'María',
                                        targetDate: DateTime.utc(2026, 12, 30),
                                        status: ImprovementStatus.pending,
                                        createdAt: DateTime.utc(2026, 12, 1),
                                        updatedAt: DateTime.utc(2026, 12, 1),
                                      ),
                                    ),
                              ),
                          child: const Text('Abrir editar acción'),
                        ),
                      ],
                    ),
                  ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir crear empresa'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(CreateCompanyDialog),
          matching: find.byType(EditableText),
        ),
        'Empresa Nueva',
      );
      await tester.tap(
        find.descendant(
          of: find.byType(CreateCompanyDialog),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CreateCompanyDialog), findsNothing);

      await tester.tap(find.text('Abrir editar acción'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find
            .descendant(
              of: find.byType(ImprovementActionFormDialog),
              matching: find.byType(TextFormField),
            )
            .first,
        'Acción actualizada',
      );
      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();
      expect(improvementRepo.patchCalls, 1);
      expect(find.text('Editar acción de mejora'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  group('M12.09.3 BUG-MOB-015 & modal route lifecycle safety', () {
    testWidgets(
      'BUG-MOB-015: pending async write in CreateCompanyDialog blocks barrier tap, close button, double submit, and Back; resolves result cleanly',
      (tester) async {
        final createCompleter = Completer<int>();
        final companyRepo = _FakeCompanyRepo(
          dummyClient(),
          createCompleter: createCompleter,
        );
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(ref);
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
              selectedCompanyDetailProvider.overrideWith((ref) async => null),
              companyMembersProvider.overrideWith((ref) async => const []),
              companySectorsProvider.overrideWith((ref) async => const []),
              companySizesProvider.overrideWith((ref) async => const []),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const CompanyScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsOneWidget);

        // Barrera institucional con cierre exterior desactivado incluso antes de enviar.
        final barrier = tester.widget<ModalBarrier>(
          find.byType(ModalBarrier).last,
        );
        expect(barrier.color, AsgColors.backdropScrim);
        expect(barrier.dismissible, isFalse);

        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsOneWidget);

        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Sostenible',
        );

        final submitBtn = find.descendant(
          of: find.byType(CreateCompanyDialog),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        );
        await tester.tap(submitBtn);
        await tester.pump(const Duration(milliseconds: 50));

        // Protección contra doble envío mientras está pendiente.
        await tester.tap(submitBtn, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 50));
        expect(companyRepo.createCalls, 1);

        // Botón explícito de cierre y cancelar deshabilitados mientras está ocupado.
        final closeBtn = tester.widget<IconButton>(
          find.byKey(const ValueKey('app_form_dialog_close_button')),
        );
        expect(closeBtn.onPressed, isNull);

        // Cierre exterior bloqueado durante escritura pendiente.
        await tester.tapAt(const Offset(4, 4));
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.byType(CreateCompanyDialog),
          findsOneWidget,
          reason: 'Exterior tap must not dismiss dialog while write is pending',
        );

        // Navegación Atrás del sistema bloqueada durante escritura pendiente.
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.byType(CreateCompanyDialog),
          findsOneWidget,
          reason: 'System Back must not dismiss dialog while write is pending',
        );

        // Al resolverse la escritura, el diálogo cierra devolviendo el id sin
        // quedar bloqueado por PopScope(canPop: false).
        createCompleter.complete(88);
        await tester.pumpAndSettle();

        expect(find.byType(CreateCompanyDialog), findsNothing);
        expect(companyNotifier.loadedPreferredCompanyIds, [88]);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CreateCompanyDialog recoverable error preserves form values and selected catalogs across retry',
      (tester) async {
        final companyRepo = _FakeCompanyRepo(
          dummyClient(),
          failNextCreate: true,
        );
        int? returnedId;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () async {
                          returnedId = await showAppFormDialog<int>(
                            context: context,
                            builder: (_) => const CreateCompanyDialog(),
                          );
                        },
                        child: const Text('Abrir'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Abrir'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Plenumsoft Verde',
        );

        // Seleccionar Sector económico = Energía renovable (id 2).
        final sectorField = find.descendant(
          of: find.widgetWithText(AsgSelectField<int?>, 'Sector económico'),
          matching: find.byType(DropdownButtonFormField<int?>),
        );
        await tester.tap(sectorField);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Energía renovable').last);
        await tester.pumpAndSettle();

        // Primer intento falla de forma recuperable.
        final submitBtn = find.descendant(
          of: find.byType(CreateCompanyDialog),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        );
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(find.byType(CreateCompanyDialog), findsOneWidget);
        expect(
          find.text('Ya existe una empresa con ese nombre en tu cuenta.'),
          findsOneWidget,
        );
        // Valores preservados tras el error.
        expect(find.text('Plenumsoft Verde'), findsOneWidget);
        expect(find.text('Energía renovable'), findsOneWidget);

        // Reintento exitoso devuelve 88 con mismo payload.
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(find.byType(CreateCompanyDialog), findsNothing);
        expect(returnedId, 88);
        expect(companyRepo.createCalls, 2);
        expect(companyRepo.lastCreatedName, 'Plenumsoft Verde');
        expect(companyRepo.lastSectorId, 2);
        expect(companyRepo.lastSizeId, isNull);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AcceptInvitationDialog blocks Back while busy, allows Back when idle, and handles error retry',
      (tester) async {
        final inviteCompleter = Completer<int>();
        final companyRepo = _FakeCompanyRepo(
          dummyClient(),
          inviteCompleter: inviteCompleter,
        );
        int? returnedCompanyId;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () async {
                          returnedCompanyId = await showAppFormDialog<int>(
                            context: context,
                            builder: (_) => const AcceptInvitationDialog(),
                          );
                        },
                        child: const Text('Abrir invitación'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Cuando no está ocupado, Atrás cancela explícitamente.
        await tester.tap(find.text('Abrir invitación'));
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsNothing);
        expect(returnedCompanyId, isNull);

        // Reabrir y probar escritura pendiente.
        await tester.tap(find.text('Abrir invitación'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.descendant(
            of: find.byType(AcceptInvitationDialog),
            matching: find.byType(EditableText),
          ),
          'inv_token_123',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(AcceptInvitationDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        // Bloquea Atrás y cierre exterior mientras procesa.
        await tester.tapAt(const Offset(5, 5));
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(AcceptInvitationDialog), findsOneWidget);

        // Error recuperable libera estado ocupado y permite reintentar.
        inviteCompleter.completeError(
          const ApiException(
            statusCode: 400,
            message: 'Token de invitación expirado.',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Token de invitación expirado.'), findsOneWidget);
        expect(find.text('inv_token_123'), findsOneWidget);

        // Segundo intento con respuesta exitosa.
        companyRepo.inviteCompleter = null;
        await tester.tap(
          find.descendant(
            of: find.byType(AcceptInvitationDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsNothing);
        expect(returnedCompanyId, 99);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Route identity: delayed write completing while another route is on top does NOT pop foreign route and delivers result once revealed',
      (tester) async {
        final createCompleter = Completer<int>();
        final companyRepo = _FakeCompanyRepo(
          dummyClient(),
          createCompleter: createCompleter,
        );
        final navigatorKey = GlobalKey<NavigatorState>();
        int? receivedCompanyId;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () async {
                          receivedCompanyId = await showAppFormDialog<int>(
                            context: context,
                            builder: (_) => const CreateCompanyDialog(),
                          );
                        },
                        child: const Text('Lanzar modal'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Lanzar modal'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Organización Demorada',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        // Otra ruta se abre encima mientras la escritura sigue en curso.
        navigatorKey.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder:
                (ctx) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Ruta ajena superior'),
                    ),
                  ),
                ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Ruta ajena superior'), findsOneWidget);

        // La escritura finaliza mientras la ruta ajena sigue arriba.
        createCompleter.complete(77);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // La ruta ajena NO fue cerrada indiscriminadamente.
        expect(find.text('Ruta ajena superior'), findsOneWidget);

        // Cuando el usuario cierra la ruta ajena, el diálogo entrega su resultado
        // pendiente automáticamente sin quedar bloqueado ni perder el resultado.
        await tester.tap(find.text('Ruta ajena superior'));
        await tester.pumpAndSettle();

        expect(find.text('Ruta ajena superior'), findsNothing);
        expect(find.byType(CreateCompanyDialog), findsNothing);
        expect(receivedCompanyId, 77);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Route identity: delayed write completing after dialog route was removed does NOT pop remaining routes or throw',
      (tester) async {
        final createCompleter = Completer<int>();
        final companyRepo = _FakeCompanyRepo(
          dummyClient(),
          createCompleter: createCompleter,
        );
        final navigatorKey = GlobalKey<NavigatorState>();
        ModalRoute<dynamic>? capturedDialogRoute;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: Column(
                        children: [
                          const Text('Pantalla base protegida'),
                          TextButton(
                            onPressed: () {
                              showAppFormDialog<int>(
                                context: context,
                                builder: (dialogContext) {
                                  capturedDialogRoute = ModalRoute.of(
                                    dialogContext,
                                  );
                                  return const CreateCompanyDialog();
                                },
                              );
                            },
                            child: const Text('Abrir modal'),
                          ),
                        ],
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Abrir modal'));
        await tester.pumpAndSettle();
        expect(capturedDialogRoute, isNotNull);

        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Removida',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        // La ruta del diálogo se elimina externamente mientras el Future sigue pendiente.
        navigatorKey.currentState!.removeRoute(capturedDialogRoute!);
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsNothing);
        expect(find.text('Pantalla base protegida'), findsOneWidget);

        // El Future resuelve después: no debe hacer pop ni lanzar excepción.
        createCompleter.complete(55);
        await tester.pumpAndSettle();

        expect(find.text('Pantalla base protegida'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ProfileScreen EditProfile & ChangePassword dialogs block exterior tap and Back while saving and return result safely',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final updateCompleter = Completer<UserProfile>();
        final passwordCompleter = Completer<void>();
        final fakeAuthRepo = _FakeAuthRepo(
          dummyClient(),
          updateCompleter: updateCompleter,
          changePasswordCompleter: passwordCompleter,
        );
        const profile = UserProfile(
          id: 7,
          name: 'Alex',
          lastname: 'Cortés',
          position: 'Ingeniero',
          phone: '+529991112233',
          email: 'alex@empresa.com',
          role: 'USER',
          active: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(ref),
              ),
              authRepositoryProvider.overrideWithValue(fakeAuthRepo),
              userProfileProvider.overrideWith((ref) async => profile),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const ProfileScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Información personal
        await tester.tap(find.text('Información personal'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Guardar cambios'));
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tapAt(const Offset(4, 4));
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Guardando...'), findsOneWidget);

        updateCompleter.complete(
          const UserProfile(
            id: 7,
            name: 'Alex Actualizado',
            lastname: 'Cortés',
            email: 'alex@empresa.com',
            role: 'USER',
            active: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        expect(fakeAuthRepo.updateCalls, 1);

        // 2. Seguridad de la cuenta (Cambiar contraseña)
        await tester.ensureVisible(find.text('Seguridad de la cuenta'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Seguridad de la cuenta'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.widgetWithText(AsgTextField, 'Contraseña actual *'),
            matching: find.byType(TextFormField),
          ),
          'Actual123!',
        );
        await tester.enterText(
          find.descendant(
            of: find.widgetWithText(AsgTextField, 'Nueva contraseña *'),
            matching: find.byType(TextFormField),
          ),
          'Nueva123!A',
        );
        await tester.enterText(
          find.descendant(
            of: find.widgetWithText(AsgTextField, 'Confirmar contraseña *'),
            matching: find.byType(TextFormField),
          ),
          'Nueva123!A',
        );
        await tester.tap(find.text('Cambiar contraseña'));
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tapAt(const Offset(4, 4));
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Actualizando...'), findsOneWidget);

        passwordCompleter.complete();
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        expect(
          find.text('Contraseña actualizada correctamente.'),
          findsOneWidget,
        );
        expect(fakeAuthRepo.changePasswordCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ImprovementActionFormDialog (create & edit) and AcceptAiRecommendationDialog block dismissal during pending write and resolve cleanly',
      (tester) async {
        final createCompleter = Completer<ImprovementAction>();
        final updateCompleter = Completer<ImprovementAction>();
        final reviewCompleter = Completer<void>();
        final improvementRepo = _FakeImprovementRepo(
          dummyClient(),
          createCompleter: createCompleter,
          updateCompleter: updateCompleter,
          reviewCompleter: reviewCompleter,
        );
        bool? createdResult;
        bool? editedResult;

        final existingAction = ImprovementAction(
          id: 11,
          evaluationId: 50,
          title: 'Reducir residuos',
          gapDescription: 'Sin separación',
          description: 'Implementar puntos limpios',
          priority: ImprovementPriority.medium,
          responsible: 'Laura',
          targetDate: DateTime.utc(2026, 12, 30),
          status: ImprovementStatus.pending,
          createdAt: DateTime.utc(2026, 12, 1),
          updatedAt: DateTime.utc(2026, 12, 1),
        );

        final recommendation = AiRecommendationItem(
          id: 42,
          title: 'Plan de eficiencia energética',
          gapDescription: 'Consumo elevado en oficinas',
          description: 'Instalar luminarias LED y sensores.',
          priority: ImprovementPriority.high,
          status: AiRecommendationStatus.pending,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(ref),
              ),
              improvementRepositoryProvider.overrideWithValue(improvementRepo),
              aiRecommendationsProvider(
                50,
              ).overrideWith((ref) async => [recommendation]),
              evaluationResultByIdProvider(
                50,
              ).overrideWith((ref) async => null),
              improvementPlanBundleProvider(
                50,
              ).overrideWith((ref) async => null),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: Column(
                  children: [
                    Builder(
                      builder:
                          (context) => Row(
                            children: [
                              TextButton(
                                onPressed: () async {
                                  createdResult = await showAppFormDialog<bool>(
                                    context: context,
                                    builder:
                                        (_) =>
                                            const ImprovementActionFormDialog(
                                              evaluationId: 50,
                                            ),
                                  );
                                },
                                child: const Text('Crear acción'),
                              ),
                              TextButton(
                                onPressed: () async {
                                  editedResult = await showAppFormDialog<bool>(
                                    context: context,
                                    builder:
                                        (_) => ImprovementActionFormDialog(
                                          evaluationId: 50,
                                          initialAction: existingAction,
                                        ),
                                  );
                                },
                                child: const Text('Editar acción'),
                              ),
                            ],
                          ),
                    ),
                    const Expanded(
                      child: RecommendationsTab(
                        evaluationId: 50,
                        canManage: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. ImprovementActionFormDialog creación
        await tester.tap(find.text('Crear acción'));
        await tester.pumpAndSettle();
        final actionFields = find.descendant(
          of: find.byType(ImprovementActionFormDialog),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(actionFields.at(0), 'Reducir residuos');
        await tester.enterText(actionFields.at(1), 'Sin separación');
        await tester.enterText(
          actionFields.at(2),
          'Implementar puntos limpios',
        );
        await tester.enterText(actionFields.at(3), 'Laura');
        await tester.tap(find.text('Crear'));
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tapAt(const Offset(4, 4));
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(ImprovementActionFormDialog), findsOneWidget);

        createCompleter.complete(existingAction);
        await tester.pumpAndSettle();
        expect(find.byType(ImprovementActionFormDialog), findsNothing);
        expect(createdResult, isTrue);

        // 2. ImprovementActionFormDialog edición
        await tester.tap(find.text('Editar acción'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Guardar cambios'));
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tapAt(const Offset(4, 4));
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(ImprovementActionFormDialog), findsOneWidget);

        updateCompleter.complete(existingAction);
        await tester.pumpAndSettle();
        expect(find.byType(ImprovementActionFormDialog), findsNothing);
        expect(editedResult, isTrue);
        expect(improvementRepo.patchCalls, 1);

        // 3. Aceptación de recomendación IA
        await tester.ensureVisible(find.text('Aceptar propuesta'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Aceptar propuesta'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find
              .descendant(
                of: find.byKey(const ValueKey('app_form_dialog_body')),
                matching: find.byType(TextFormField),
              )
              .first,
          'Carlos',
        );
        await tester.tap(find.text('Agregar al plan'));
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tapAt(const Offset(4, 4));
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Integrar al plan de mejora'), findsOneWidget);

        reviewCompleter.complete();
        await tester.pumpAndSettle();
        expect(find.text('Integrar al plan de mejora'), findsNothing);
        expect(
          find.text('Recomendación aceptada e integrada al plan de mejora.'),
          findsOneWidget,
        );
        expect(improvementRepo.reviewCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CompanySelectorSheet prevents repeated activations, preserves company reload on async creation, and protects foreign routes',
      (tester) async {
        final selectCompleter = Completer<bool>();
        final loadCompleter = Completer<void>();
        final companyRepo = _FakeCompanyRepo(dummyClient());
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(
                  ref,
                  selectCompanyCompleter: selectCompleter,
                  loadMembershipsCompleter: loadCompleter,
                );
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector empresas'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Selección empresarial con protección contra pulsación repetida y ruta ajena.
        await tester.tap(find.text('Abrir selector empresas'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('EcoNorte S.A.'));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.text('EcoNorte S.A.'), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 50));
        expect(companyNotifier.selectedCompanyCalls, [20]);

        // Mientras está ocupado, Back está bloqueado.
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        // Se abre una ruta ajena encima mientras selectCompany sigue pendiente.
        navigatorKey.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder:
                (ctx) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Notificación emergente'),
                  ),
                ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Notificación emergente'), findsOneWidget);

        selectCompleter.complete(true);
        await tester.pump(const Duration(milliseconds: 100));

        // La ruta ajena permanece intacta.
        expect(find.text('Notificación emergente'), findsOneWidget);

        // Al cerrar la ruta ajena, la hoja se cierra automáticamente.
        await tester.tap(find.text('Notificación emergente'));
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsNothing);

        // 2. Creación de empresa desde selector recarga membresías con preferredCompanyId
        //    y mantiene bloqueo hasta concluir la recarga.
        companyNotifier.selectCompanyCompleter = null;
        await tester.tap(find.text('Abrir selector empresas'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsOneWidget);

        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Nueva Corp ASG',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 300));

        // La recarga asíncrona fue invocada con preferredCompanyId = 88.
        expect(companyNotifier.loadedPreferredCompanyIds, [88]);
        // Hoja ocupada mientras loadMemberships no concluya.
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        loadCompleter.complete();
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.09.4A AUD-M09-01 CompanySelectorSheet dismissal protection', () {
    testWidgets(
      'AUD-M09-01: blocks downward drag and exterior barrier tap during pending selectCompany',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final selectCompleter = Completer<bool>();
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(
                  ref,
                  selectCompanyCompleter: selectCompleter,
                );
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(
                _FakeCompanyRepo(dummyClient()),
              ),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        // Iniciar selección empresarial pendiente.
        await tester.tap(find.text('EcoNorte S.A.'));
        await tester.pump(const Duration(milliseconds: 50));
        expect(companyNotifier.selectedCompanyCalls, [20]);

        // 1. Pulsación exterior sobre la barrera durante selección pendiente.
        await tester.tapAt(const Offset(195, 60));
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.text('Seleccionar empresa'),
          findsOneWidget,
          reason:
              'Exterior barrier tap must not close CompanySelectorSheet during pending selectCompany',
        );

        // 2. Arrastre descendente durante selección pendiente (gesto + animación completa).
        await tester.fling(
          find.text('Seleccionar empresa'),
          const Offset(0, 420),
          1200,
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          find.text('Seleccionar empresa'),
          findsOneWidget,
          reason:
              'Downward drag must not close CompanySelectorSheet during pending selectCompany',
        );

        // Al completarse selectCompany, la hoja cierra normalmente.
        selectCompleter.complete(true);
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AUD-M09-01: blocks downward drag and exterior barrier tap during pending loadMemberships after createCompany and acceptInvitation',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final createLoadCompleter = Completer<void>();
        final inviteLoadCompleter = Completer<void>();
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(
                  ref,
                  loadMembershipsCompleter: createLoadCompleter,
                );
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(
                _FakeCompanyRepo(dummyClient()),
              ),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // A. Tras CreateCompanyDialog -> loadMemberships pendiente
        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Drag Guard',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 300));
        expect(companyNotifier.loadedPreferredCompanyIds, [88]);

        // Pulsación exterior durante loadMemberships tras creación.
        await tester.tapAt(const Offset(195, 60));
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.text('Seleccionar empresa'),
          findsOneWidget,
          reason:
              'Exterior barrier tap must not close sheet during post-create loadMemberships',
        );

        // Arrastre descendente durante loadMemberships tras creación.
        await tester.fling(
          find.text('Seleccionar empresa'),
          const Offset(0, 420),
          1200,
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          find.text('Seleccionar empresa'),
          findsOneWidget,
          reason:
              'Downward drag must not close sheet during post-create loadMemberships',
        );

        createLoadCompleter.complete();
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsNothing);

        // B. Tras AcceptInvitationDialog -> loadMemberships pendiente
        companyNotifier.loadMembershipsCompleter = inviteLoadCompleter;
        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ingresar invitación'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(AcceptInvitationDialog),
            matching: find.byType(EditableText),
          ),
          'inv_drag_guard',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(AcceptInvitationDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 300));
        expect(companyNotifier.loadedPreferredCompanyIds, [88, 99]);

        // Pulsación exterior durante loadMemberships tras invitación.
        await tester.tapAt(const Offset(195, 60));
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.text('Seleccionar empresa'),
          findsOneWidget,
          reason:
              'Exterior barrier tap must not close sheet during post-invite loadMemberships',
        );

        // Arrastre descendente durante loadMemberships tras invitación.
        await tester.fling(
          find.text('Seleccionar empresa'),
          const Offset(0, 420),
          1200,
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          find.text('Seleccionar empresa'),
          findsOneWidget,
          reason:
              'Downward drag must not close sheet during post-invite loadMemberships',
        );

        inviteLoadCompleter.complete();
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AUD-M09-01: preserves idle dismissal via Back, exterior barrier tap, and downward drag while locking barrierDismissible during busy',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final selectCompleter = Completer<bool>();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(
                  ref,
                  selectCompanyCompleter: selectCompleter,
                ),
              ),
              companyRepositoryProvider.overrideWithValue(
                _FakeCompanyRepo(dummyClient()),
              ),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. En reposo: Back cierra la hoja.
        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ModalBarrier>(find.byType(ModalBarrier).last)
              .dismissible,
          isTrue,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsNothing);

        // 2. En reposo: pulsación exterior cierra la hoja.
        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(195, 60));
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsNothing);

        // 3. En reposo: arrastre descendente cierra la hoja.
        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        await tester.fling(
          find.text('Seleccionar empresa'),
          const Offset(0, 420),
          1200,
        );
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsNothing);

        // 4. Al iniciar selección pendiente, barrierDismissible pasa a false.
        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('EcoNorte S.A.'));
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          tester
              .widget<ModalBarrier>(find.byType(ModalBarrier).last)
              .dismissible,
          isFalse,
        );

        selectCompleter.complete(true);
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group(
    'M12.09.4A AUD-M09-02 & AUD-M09-03 deferred results & cancellation contract',
    () {
      testWidgets(
        'AUD-M09-02: deferred successful write in CreateCompanyDialog stops spinner, locks resubmission/Back/cancel, and delivers once on reveal',
        (tester) async {
          final createCompleter = Completer<int>();
          final companyRepo = _FakeCompanyRepo(
            dummyClient(),
            createCompleter: createCompleter,
          );
          final navigatorKey = GlobalKey<NavigatorState>();
          final deliveredResults = <int?>[];

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
                authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
                companyContextProvider.overrideWith(
                  (ref) => _TestCompanyNotifier(ref),
                ),
                companyRepositoryProvider.overrideWithValue(companyRepo),
              ],
              child: MaterialApp(
                navigatorKey: navigatorKey,
                theme: buildAsgTheme(),
                home: Builder(
                  builder:
                      (context) => Scaffold(
                        body: TextButton(
                          onPressed: () async {
                            final result = await showAppFormDialog<int>(
                              context: context,
                              builder: (_) => const CreateCompanyDialog(),
                            );
                            deliveredResults.add(result);
                          },
                          child: const Text('Abrir crear'),
                        ),
                      ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Abrir crear'));
          await tester.pumpAndSettle();

          await tester.enterText(
            find.descendant(
              of: find.byType(CreateCompanyDialog),
              matching: find.byType(EditableText),
            ),
            'Empresa Diferida',
          );
          final submitFinder = find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          );
          await tester.tap(submitFinder);
          await tester.pump(const Duration(milliseconds: 50));
          expect(companyRepo.createCalls, 1);

          // Ruta ajena encima mientras la escritura está en vuelo.
          navigatorKey.currentState!.push<void>(
            MaterialPageRoute<void>(
              builder:
                  (ctx) => Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Cerrar ruta ajena'),
                    ),
                  ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Cerrar ruta ajena'), findsOneWidget);

          // Escritura concluye con éxito mientras el diálogo está cubierto.
          createCompleter.complete(77);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));

          // Inspeccionar el estado del diálogo cubierto (offstage):
          // - Sin spinner indefinido de escritura.
          // - Botón primario, cancelar y cerrar deshabilitados (sin reenvío posible).
          // - PopScope bloquea Atrás.
          final offstageDialog = find.byType(
            CreateCompanyDialog,
            skipOffstage: false,
          );
          expect(offstageDialog, findsOneWidget);
          expect(
            find.descendant(
              of: offstageDialog,
              matching: find.byType(
                CircularProgressIndicator,
                skipOffstage: false,
              ),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: offstageDialog,
              matching: find.text('Empresa creada', skipOffstage: false),
            ),
            findsOneWidget,
          );
          final primaryBtn = tester.widget<FilledButton>(
            find.descendant(
              of: offstageDialog,
              matching: find.byWidgetPredicate(
                (w) => w is FilledButton,
                skipOffstage: false,
              ),
            ),
          );
          expect(primaryBtn.onPressed, isNull);
          final cancelBtn = tester.widget<OutlinedButton>(
            find.descendant(
              of: offstageDialog,
              matching: find.byType(OutlinedButton, skipOffstage: false),
            ),
          );
          expect(cancelBtn.onPressed, isNull);
          final closeBtn = tester.widget<IconButton>(
            find.byKey(
              const ValueKey('app_form_dialog_close_button'),
              skipOffstage: false,
            ),
          );
          expect(closeBtn.onPressed, isNull);
          final popScope = tester.widget<PopScope>(
            find.descendant(
              of: offstageDialog,
              matching: find.byType(PopScope, skipOffstage: false),
            ),
          );
          expect(popScope.canPop, isFalse);

          // La ruta ajena sigue intacta y no hubo escritura duplicada.
          expect(find.text('Cerrar ruta ajena'), findsOneWidget);
          expect(companyRepo.createCalls, 1);

          // Al cerrar la ruta ajena, la ruta propietaria vuelve a ser superior y
          // entrega el resultado exactamente una vez.
          await tester.tap(find.text('Cerrar ruta ajena'));
          await tester.pumpAndSettle();

          expect(find.byType(CreateCompanyDialog), findsNothing);
          expect(deliveredResults, [77]);
          expect(companyRepo.createCalls, 1);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'AUD-M09-02 & AUD-M09-03: cancelOwnedModalRoute never discards deferred result while covered, duplicate completions are ignored, and result delivers once',
        (tester) async {
          final navigatorKey = GlobalKey<NavigatorState>();
          final delivered = <int?>[];
          final probeKey = GlobalKey<_LifecycleProbeDialogState>();

          await tester.pumpWidget(
            MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () async {
                          final res = await showAppFormDialog<int>(
                            context: context,
                            builder:
                                (_) => _LifecycleProbeDialog(key: probeKey),
                          );
                          delivered.add(res);
                        },
                        child: const Text('Abrir sonda'),
                      ),
                    ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Abrir sonda'));
          await tester.pumpAndSettle();

          final state = probeKey.currentState!;
          expect(state.modalWritePhase, AsgModalWritePhase.idle);
          expect(state.beginModalWrite(), isTrue);
          expect(state.modalWritePhase, AsgModalWritePhase.submitting);
          // No permite reentrada mientras envía.
          expect(state.beginModalWrite(), isFalse);
          // Cancelar durante envío está bloqueado.
          expect(state.cancelOwnedModalRoute(), isFalse);

          // Error recuperable permite reintento legítimo.
          state.markModalWriteRecoverableError();
          expect(state.modalWritePhase, AsgModalWritePhase.recoverableError);
          expect(state.canStartModalWrite, isTrue);
          expect(state.beginModalWrite(), isTrue);

          // Abrir ruta ajena encima.
          navigatorKey.currentState!.push<void>(
            MaterialPageRoute<void>(
              builder:
                  (ctx) => Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Cerrar cubierta'),
                    ),
                  ),
            ),
          );
          await tester.pumpAndSettle();

          // Completar mientras está cubierto -> deferredUntilCurrent.
          expect(
            state.completeOwnedModalRoute(91),
            AsgModalRouteCompletionStatus.deferredUntilCurrent,
          );
          expect(state.modalWritePhase, AsgModalWritePhase.deferredCompletion);
          expect(state.hasDeferredModalResult, isTrue);
          expect(state.canStartModalWrite, isFalse);
          expect(state.beginModalWrite(), isFalse);

          // Segundo intento de completar NO sobrescribe 91.
          expect(
            state.completeOwnedModalRoute(999),
            AsgModalRouteCompletionStatus.alreadyCompleted,
          );

          // AUD-M09-03: cancelOwnedModalRoute mientras está cubierto retorna false
          // y NO limpia ni descarta el resultado diferido 91.
          expect(state.cancelOwnedModalRoute(null), isFalse);
          expect(state.hasDeferredModalResult, isTrue);
          expect(state.modalWritePhase, AsgModalWritePhase.deferredCompletion);

          // Al cerrar la ruta superior, entrega 91 exactamente una vez.
          await tester.tap(find.text('Cerrar cubierta'));
          await tester.pumpAndSettle();

          expect(delivered, [91]);
          expect(state.modalWritePhase, AsgModalWritePhase.delivered);
          expect(
            state.completeOwnedModalRoute(500),
            AsgModalRouteCompletionStatus.alreadyCompleted,
          );
          expect(tester.takeException(), isNull);
        },
      );
    },
  );

  group('M12.09.4A External route removal scoped reconciliation', () {
    testWidgets(
      'reconciles company context on external route removal for same session and skips reconciliation after session change',
      (tester) async {
        final completerSameSession = Completer<int>();
        final completerChangedSession = Completer<int>();
        final companyRepo = _FakeCompanyRepo(
          dummyClient(),
          createCompleter: completerSameSession,
        );
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestAuthNotifier authNotifier;
        late _TestCompanyNotifier companyNotifier;
        ModalRoute<dynamic>? capturedRoute;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) {
                authNotifier = _TestAuthNotifier(ref);
                return authNotifier;
              }),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(ref);
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () {
                          showAppFormDialog<int>(
                            context: context,
                            builder: (dialogContext) {
                              capturedRoute = ModalRoute.of(dialogContext);
                              return const CreateCompanyDialog();
                            },
                          );
                        },
                        child: const Text('Lanzar crear'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // A. Misma sesión -> reconcilia loadMemberships(55) exactamente una vez.
        await tester.tap(find.text('Lanzar crear'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Reconciliada',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        navigatorKey.currentState!.removeRoute(capturedRoute!);
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsNothing);

        completerSameSession.complete(55);
        await tester.pumpAndSettle();
        expect(companyNotifier.loadedPreferredCompanyIds, [55]);

        // B. Sesión cambiada/cerrada -> NO aplica resultado a otra sesión.
        companyRepo.createCompleter = completerChangedSession;
        await tester.tap(find.text('Lanzar crear'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Otra Sesion',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        navigatorKey.currentState!.removeRoute(capturedRoute!);
        authNotifier.setTestState(
          const AuthState(
            status: AuthStatus.authenticated,
            user: StoredUserSummary(
              id: 99,
              name: 'Otro Usuario',
              email: 'otro@empresa.com',
              role: 'USER',
            ),
          ),
        );
        await tester.pumpAndSettle();

        completerChangedSession.complete(66);
        await tester.pumpAndSettle();
        expect(companyNotifier.loadedPreferredCompanyIds, [55]);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'reconciles profile summary/invalidation on external route removal for same session and blocks cross-session leak',
      (tester) async {
        final updateCompleter1 = Completer<UserProfile>();
        final updateCompleter2 = Completer<UserProfile>();
        final fakeAuthRepo = _FakeAuthRepo(
          dummyClient(),
          updateCompleter: updateCompleter1,
        );
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestAuthNotifier authNotifier;
        var profileProviderBuilds = 0;

        const profile = UserProfile(
          id: 7,
          name: 'Alex',
          lastname: 'Cortés',
          position: 'Ingeniero',
          phone: '+529991112233',
          email: 'alex@empresa.com',
          role: 'USER',
          active: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) {
                authNotifier = _TestAuthNotifier(ref);
                return authNotifier;
              }),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(ref),
              ),
              authRepositoryProvider.overrideWithValue(fakeAuthRepo),
              userProfileProvider.overrideWith((ref) async {
                profileProviderBuilds++;
                return profile;
              }),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: const ProfileScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final initialBuilds = profileProviderBuilds;

        // A. Misma sesión: se remueve la ruta del diálogo durante el guardado.
        await tester.tap(find.text('Información personal'));
        await tester.pumpAndSettle();
        final dialogRoute1 =
            ModalRoute.of(tester.element(find.text('Guardar cambios')))!;
        await tester.tap(find.text('Guardar cambios'));
        await tester.pump(const Duration(milliseconds: 50));

        navigatorKey.currentState!.removeRoute(dialogRoute1);
        await tester.pumpAndSettle();

        updateCompleter1.complete(
          const UserProfile(
            id: 7,
            name: 'Alex Reconciliado',
            lastname: 'Cortés',
            email: 'alex@empresa.com',
            role: 'USER',
            active: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(authNotifier.state.user?.name, 'Alex Reconciliado');
        expect(profileProviderBuilds, greaterThan(initialBuilds));

        // B. Sesión distinta: NO sobrescribe resumen ni invalida.
        final buildsBeforeSecond = profileProviderBuilds;
        fakeAuthRepo.updateCompleter = updateCompleter2;
        await tester.tap(find.text('Información personal'));
        await tester.pumpAndSettle();
        final dialogRoute2 =
            ModalRoute.of(tester.element(find.text('Guardar cambios')))!;
        await tester.tap(find.text('Guardar cambios'));
        await tester.pump(const Duration(milliseconds: 50));

        navigatorKey.currentState!.removeRoute(dialogRoute2);
        authNotifier.setTestState(
          const AuthState(
            status: AuthStatus.authenticated,
            user: StoredUserSummary(
              id: 88,
              name: 'Usuario Distinto',
              email: 'distinto@empresa.com',
              role: 'USER',
            ),
          ),
        );
        await tester.pumpAndSettle();

        updateCompleter2.complete(
          const UserProfile(
            id: 7,
            name: 'No Debe Filtrarse',
            lastname: 'Cortés',
            email: 'alex@empresa.com',
            role: 'USER',
            active: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(authNotifier.state.user?.id, 88);
        expect(authNotifier.state.user?.name, 'Usuario Distinto');
        expect(profileProviderBuilds, buildsBeforeSecond);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'reconciles improvement plan invalidation on external route removal only within original session and company',
      (tester) async {
        final createCompleterSameCompany = Completer<ImprovementAction>();
        final createCompleterOtherCompany = Completer<ImprovementAction>();
        final improvementRepo = _FakeImprovementRepo(
          dummyClient(),
          createCompleter: createCompleterSameCompany,
        );
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestCompanyNotifier companyNotifier;
        var bundleBuilds = 0;

        final dummyAction = ImprovementAction(
          id: 11,
          evaluationId: 50,
          title: 'Acción',
          gapDescription: 'Brecha',
          description: 'Desc',
          priority: ImprovementPriority.medium,
          responsible: 'Ana',
          targetDate: DateTime.utc(2026, 12, 30),
          status: ImprovementStatus.pending,
          createdAt: DateTime.utc(2026, 12, 1),
          updatedAt: DateTime.utc(2026, 12, 1),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(ref);
                return companyNotifier;
              }),
              improvementRepositoryProvider.overrideWithValue(improvementRepo),
              improvementPlanBundleProvider(50).overrideWith((ref) async {
                bundleBuilds++;
                return null;
              }),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: Consumer(
                builder: (context, ref, _) {
                  ref.watch(improvementPlanBundleProvider(50));
                  return Scaffold(
                    body: TextButton(
                      onPressed: () {
                        showAppFormDialog<bool>(
                          context: context,
                          builder:
                              (_) => const ImprovementActionFormDialog(
                                evaluationId: 50,
                              ),
                        );
                      },
                      child: const Text('Abrir plan'),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final initialBuilds = bundleBuilds;

        // A. Misma sesión y misma empresa (10) -> invalida plan al removerse la ruta.
        await tester.tap(find.text('Abrir plan'));
        await tester.pumpAndSettle();
        final route1 = ModalRoute.of(tester.element(find.text('Crear')))!;
        final actionFields1 = find.descendant(
          of: find.byType(ImprovementActionFormDialog),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(actionFields1.at(0), 'A');
        await tester.enterText(actionFields1.at(1), 'B');
        await tester.enterText(actionFields1.at(2), 'C');
        await tester.enterText(actionFields1.at(3), 'D');
        await tester.tap(find.text('Crear'));
        await tester.pump(const Duration(milliseconds: 50));

        navigatorKey.currentState!.removeRoute(route1);
        await tester.pumpAndSettle();

        createCompleterSameCompany.complete(dummyAction);
        await tester.pumpAndSettle();
        expect(bundleBuilds, greaterThan(initialBuilds));

        // B. Empresa cambiada a 20 -> NO invalida datos de empresa 10.
        final buildsBeforeCompanySwitch = bundleBuilds;
        improvementRepo.createCompleter = createCompleterOtherCompany;
        await tester.tap(find.text('Abrir plan'));
        await tester.pumpAndSettle();
        final route2 = ModalRoute.of(tester.element(find.text('Crear')))!;
        final actionFields2 = find.descendant(
          of: find.byType(ImprovementActionFormDialog),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(actionFields2.at(0), 'A2');
        await tester.enterText(actionFields2.at(1), 'B2');
        await tester.enterText(actionFields2.at(2), 'C2');
        await tester.enterText(actionFields2.at(3), 'D2');
        await tester.tap(find.text('Crear'));
        await tester.pump(const Duration(milliseconds: 50));

        navigatorKey.currentState!.removeRoute(route2);
        companyNotifier.setTestState(
          companyNotifier.state.copyWith(selectedCompanyId: 20),
        );
        await tester.pumpAndSettle();

        createCompleterOtherCompany.complete(dummyAction);
        await tester.pumpAndSettle();
        expect(bundleBuilds, buildsBeforeCompanySwitch);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.09.4A AUD-M09-04 CompanySelectorSheet error visibility', () {
    testWidgets(
      'AUD-M09-04: surfaces unexpected selectCompany error and keeps sheet open with provider error banner when post-create reload fails',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(
                  ref,
                  selectCompanyError: Exception('Fallo de almacenamiento'),
                );
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(
                _FakeCompanyRepo(dummyClient()),
              ),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Error en selectCompany queda visible en la hoja (sin fallo silencioso).
        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('EcoNorte S.A.'));
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsOneWidget);
        expect(
          find.text('No fue posible cambiar de empresa. Intenta nuevamente.'),
          findsOneWidget,
        );

        // 2. Fallo en loadMemberships tras crear empresa mantiene hoja abierta
        //    con el error del provider y botón Reintentar sin duplicar mensajes.
        companyNotifier.loadMembershipsErrorMessage =
            'Error de red al recargar membresías.';
        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Error Recarga',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Seleccionar empresa'), findsOneWidget);
        expect(
          find.text('Error de red al recargar membresías.'),
          findsOneWidget,
        );
        expect(
          find.text('No fue posible cambiar de empresa. Intenta nuevamente.'),
          findsNothing,
        );
        expect(find.text('Reintentar'), findsOneWidget);

        // Reintento limpio recupera estado sin error.
        companyNotifier.loadMembershipsErrorMessage = null;
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();
        expect(find.text('Error de red al recargar membresías.'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.09.4C AUD-M09-06 CompanySelectorSheet reload retry preservation', () {
    testWidgets(
      'AUD-M09-06: retry after failed post-create and post-invite loadMemberships preserves preferredCompanyId, locks dismissal, and completes without re-writing',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final companyRepo = _FakeCompanyRepo(dummyClient());
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(
                  ref,
                  loadMembershipsErrorMessage: 'Fallo temporal de red.',
                );
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // A. Fallo de recarga posterior a CreateCompanyDialog (id 88)
        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Reintento',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pumpAndSettle();

        expect(companyRepo.createCalls, 1);
        expect(companyNotifier.loadedPreferredCompanyIds, [88]);
        expect(find.text('Fallo temporal de red.'), findsOneWidget);
        expect(find.text('Reintentar'), findsOneWidget);

        // Reintento controlado con Completer: debe conservar preferredCompanyId 88
        // y proteger contra cierre exterior/arrastre/Atrás sin repetir createCompany.
        final retryCompleter1 = Completer<void>();
        companyNotifier.loadMembershipsCompleter = retryCompleter1;
        companyNotifier.loadMembershipsErrorMessage = null;

        await tester.tap(find.text('Reintentar'));
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          companyNotifier.loadedPreferredCompanyIds,
          [88, 88],
          reason: 'Retry must preserve preferredCompanyId=88',
        );
        expect(companyRepo.createCalls, 1);

        // Durante el reintento pendiente, barrera, arrastre y Atrás están bloqueados.
        await tester.tapAt(const Offset(195, 60));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        await tester.fling(
          find.text('Seleccionar empresa'),
          const Offset(0, 420),
          1200,
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        // Al completar el reintento exitosamente, el flujo cierra la hoja.
        retryCompleter1.complete();
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsNothing);
        expect(companyRepo.createCalls, 1);

        // B. Fallo de recarga posterior a AcceptInvitationDialog (id 99)
        companyNotifier.loadMembershipsCompleter = null;
        companyNotifier.loadMembershipsErrorMessage =
            'Error de sincronización.';

        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ingresar invitación'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(AcceptInvitationDialog),
            matching: find.byType(EditableText),
          ),
          'inv_retry_99',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(AcceptInvitationDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pumpAndSettle();

        expect(companyRepo.inviteCalls, 1);
        expect(companyNotifier.loadedPreferredCompanyIds, [88, 88, 99]);
        expect(find.text('Error de sincronización.'), findsOneWidget);

        final retryCompleter2 = Completer<void>();
        companyNotifier.loadMembershipsCompleter = retryCompleter2;
        companyNotifier.loadMembershipsErrorMessage = null;

        await tester.tap(find.text('Reintentar'));
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          companyNotifier.loadedPreferredCompanyIds,
          [88, 88, 99, 99],
          reason: 'Retry must preserve preferredCompanyId=99',
        );
        expect(companyRepo.inviteCalls, 1);

        retryCompleter2.complete();
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsNothing);
        expect(companyRepo.inviteCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AUD-M09-06: keeps error visible on repeated retry failure and blocks accidental write re-trigger while post-write reload is pending recovery',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final companyRepo = _FakeCompanyRepo(dummyClient());
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(
                  ref,
                  loadMembershipsErrorMessage: 'Primer fallo de recarga.',
                );
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Doble Fallo',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Primer fallo de recarga.'), findsOneWidget);
        // Mientras la recarga post-escritura está pendiente de recuperación,
        // no permite abrir Crear empresa ni Ingresar invitación ni seleccionar.
        await tester.tap(find.text('Crear empresa'), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsNothing);
        expect(companyRepo.createCalls, 1);

        // Segundo fallo de recarga mantiene el error visible y el preferredCompanyId.
        companyNotifier.loadMembershipsErrorMessage =
            'Segundo fallo de recarga.';
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();

        expect(companyNotifier.loadedPreferredCompanyIds, [88, 88]);
        expect(find.text('Seleccionar empresa'), findsOneWidget);
        expect(find.text('Segundo fallo de recarga.'), findsOneWidget);
        expect(companyRepo.createCalls, 1);

        // Tercer intento exitoso cierra la hoja.
        companyNotifier.loadMembershipsErrorMessage = null;
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();
        expect(companyNotifier.loadedPreferredCompanyIds, [88, 88, 88]);
        expect(find.text('Seleccionar empresa'), findsNothing);
        expect(companyRepo.createCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.09.4C AUD-M09-07 Scope identity & re-authentication', () {
    test(
      'AsgModalOperationScope rejects unauthenticated scopes, null original userId, user change, company change, and same-user re-authentication',
      () {
        const unauthScope = AsgModalOperationScope(
          isAuthenticated: false,
          userId: 7,
          authGeneration: 1,
          companyId: 10,
        );
        expect(unauthScope.hasVerifiableIdentity, isFalse);
        expect(
          unauthScope.matchesSession(
            isAuthenticated: false,
            userId: 7,
            authGeneration: 1,
          ),
          isFalse,
        );
        expect(
          unauthScope.matchesSession(
            isAuthenticated: true,
            userId: 7,
            authGeneration: 1,
          ),
          isFalse,
        );

        const nullUserScope = AsgModalOperationScope(
          isAuthenticated: true,
          userId: null,
          authGeneration: 1,
          companyId: 10,
        );
        expect(nullUserScope.hasVerifiableIdentity, isFalse);
        expect(
          nullUserScope.matchesSession(
            isAuthenticated: true,
            userId: null,
            authGeneration: 1,
          ),
          isFalse,
        );

        const validScope = AsgModalOperationScope(
          isAuthenticated: true,
          userId: 7,
          authGeneration: 2,
          companyId: 10,
        );
        expect(validScope.hasVerifiableIdentity, isTrue);
        // Misma sesión (p. ej. tras actualizar perfil o refrescar token)
        expect(
          validScope.matchesSession(
            isAuthenticated: true,
            userId: 7,
            authGeneration: 2,
          ),
          isTrue,
        );
        // Cambio de usuario
        expect(
          validScope.matchesSession(
            isAuthenticated: true,
            userId: 8,
            authGeneration: 2,
          ),
          isFalse,
        );
        // Reautenticación del mismo usuario (authGeneration incrementado)
        expect(
          validScope.matchesSession(
            isAuthenticated: true,
            userId: 7,
            authGeneration: 3,
          ),
          isFalse,
        );
        // Cambio de empresa
        expect(
          validScope.matchesSessionAndCompany(
            isAuthenticated: true,
            userId: 7,
            authGeneration: 2,
            companyId: 20,
          ),
          isFalse,
        );
        expect(
          validScope.matchesSessionAndCompany(
            isAuthenticated: true,
            userId: 7,
            authGeneration: 2,
            companyId: 10,
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'AUD-M09-07: blocks late reconciliation when same user logs out and re-authenticates (authGeneration bumped)',
      (tester) async {
        final createCompleter = Completer<int>();
        final companyRepo = _FakeCompanyRepo(
          dummyClient(),
          createCompleter: createCompleter,
        );
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestAuthNotifier authNotifier;
        late _TestCompanyNotifier companyNotifier;
        late ProviderContainer container;
        ModalRoute<dynamic>? capturedRoute;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) {
                authNotifier = _TestAuthNotifier(ref);
                return authNotifier;
              }),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(ref);
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context, listen: false);
                ref.watch(companyContextProvider);
                return MaterialApp(
                  navigatorKey: navigatorKey,
                  theme: buildAsgTheme(),
                  home: Builder(
                    builder:
                        (ctx) => Scaffold(
                          body: TextButton(
                            onPressed: () {
                              showAppFormDialog<int>(
                                context: ctx,
                                builder: (dialogContext) {
                                  capturedRoute = ModalRoute.of(dialogContext);
                                  return const CreateCompanyDialog();
                                },
                              );
                            },
                            child: const Text('Abrir crear'),
                          ),
                        ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Abrir crear'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Reauth',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        // Se remueve la ruta y el mismo usuario A (id 7) cierra sesión y vuelve a iniciar.
        navigatorKey.currentState!.removeRoute(capturedRoute!);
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
              id: 7,
              name: 'Alex',
              email: 'alex@empresa.com',
              role: 'USER',
            ),
          ),
        );
        await tester.pumpAndSettle();

        createCompleter.complete(88);
        await tester.pumpAndSettle();

        expect(companyNotifier.loadedPreferredCompanyIds, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.09.4C AUD-M09-08 & deferred route removal reconciliation', () {
    testWidgets(
      'AUD-M09-08: reconciles AI recommendation form invalidations (aiRecommendationsProvider and improvementPlanBundleProvider) on external route removal only within original session and company',
      (tester) async {
        final reviewCompleterSameScope = Completer<void>();
        final reviewCompleterOtherCompany = Completer<void>();
        final improvementRepo = _FakeImprovementRepo(
          dummyClient(),
          reviewCompleter: reviewCompleterSameScope,
        );
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestCompanyNotifier companyNotifier;
        var aiBuilds = 0;
        var planBuilds = 0;

        final recommendation = AiRecommendationItem(
          id: 42,
          title: 'Plan de eficiencia energética',
          gapDescription: 'Consumo elevado en oficinas',
          description: 'Instalar luminarias LED y sensores.',
          priority: ImprovementPriority.high,
          status: AiRecommendationStatus.pending,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(ref);
                return companyNotifier;
              }),
              improvementRepositoryProvider.overrideWithValue(improvementRepo),
              aiRecommendationsProvider(50).overrideWith((ref) async {
                aiBuilds++;
                return [recommendation];
              }),
              improvementPlanBundleProvider(50).overrideWith((ref) async {
                planBuilds++;
                return null;
              }),
              evaluationResultByIdProvider(
                50,
              ).overrideWith((ref) async => null),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: Consumer(
                builder: (context, ref, _) {
                  ref.watch(improvementPlanBundleProvider(50));
                  return const Scaffold(
                    body: RecommendationsTab(evaluationId: 50, canManage: true),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final initialAiBuilds = aiBuilds;
        final initialPlanBuilds = planBuilds;

        // A. Mismo ámbito (sesión y empresa 10): abrir formulario real de IA,
        // iniciar escritura, remover ruta modal externamente y completar.
        await tester.ensureVisible(find.text('Aceptar propuesta'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Aceptar propuesta'));
        await tester.pumpAndSettle();
        final aiRoute1 =
            ModalRoute.of(tester.element(find.text('Agregar al plan')))!;
        await tester.enterText(
          find
              .descendant(
                of: find.byKey(const ValueKey('app_form_dialog_body')),
                matching: find.byType(TextFormField),
              )
              .first,
          'Carlos',
        );
        await tester.tap(find.text('Agregar al plan'));
        await tester.pump(const Duration(milliseconds: 50));
        expect(improvementRepo.reviewCalls, 1);

        // Abrir una ruta ajena en el navegador no debe cerrarse tras remover el modal.
        navigatorKey.currentState!.removeRoute(aiRoute1);
        navigatorKey.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder:
                (ctx) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Ruta ajena IA'),
                  ),
                ),
          ),
        );
        await tester.pumpAndSettle();

        reviewCompleterSameScope.complete();
        await tester.pumpAndSettle();

        expect(find.text('Ruta ajena IA'), findsOneWidget);
        expect(improvementRepo.reviewCalls, 1);
        expect(aiBuilds, greaterThan(initialAiBuilds));
        expect(planBuilds, greaterThan(initialPlanBuilds));

        await tester.tap(find.text('Ruta ajena IA'));
        await tester.pumpAndSettle();

        // B. Cambio de empresa a 20: no invalida datos de empresa 10.
        final aiBuildsBeforeSwitch = aiBuilds;
        final planBuildsBeforeSwitch = planBuilds;
        improvementRepo.reviewCompleter = reviewCompleterOtherCompany;

        await tester.ensureVisible(find.text('Aceptar propuesta'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Aceptar propuesta'));
        await tester.pumpAndSettle();
        final aiRoute2 =
            ModalRoute.of(tester.element(find.text('Agregar al plan')))!;
        await tester.enterText(
          find
              .descendant(
                of: find.byKey(const ValueKey('app_form_dialog_body')),
                matching: find.byType(TextFormField),
              )
              .first,
          'Elena',
        );
        await tester.tap(find.text('Agregar al plan'));
        await tester.pump(const Duration(milliseconds: 50));
        expect(improvementRepo.reviewCalls, 2);

        navigatorKey.currentState!.removeRoute(aiRoute2);
        companyNotifier.setTestState(
          companyNotifier.state.copyWith(selectedCompanyId: 20),
        );
        await tester.pumpAndSettle();

        reviewCompleterOtherCompany.complete();
        await tester.pumpAndSettle();

        expect(aiBuilds, aiBuildsBeforeSwitch);
        expect(planBuilds, planBuildsBeforeSwitch);
        expect(improvementRepo.reviewCalls, 2);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'external route removal AFTER storing a deferred successful result safely reconciles via microtask without throwing or popping foreign route',
      (tester) async {
        final createCompleter = Completer<int>();
        final companyRepo = _FakeCompanyRepo(
          dummyClient(),
          createCompleter: createCompleter,
        );
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestCompanyNotifier companyNotifier;
        ModalRoute<dynamic>? capturedRoute;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(ref);
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                ref.watch(companyContextProvider);
                return MaterialApp(
                  navigatorKey: navigatorKey,
                  theme: buildAsgTheme(),
                  home: Builder(
                    builder:
                        (context) => Scaffold(
                          body: TextButton(
                            onPressed: () {
                              showAppFormDialog<int>(
                                context: context,
                                builder: (dialogContext) {
                                  capturedRoute = ModalRoute.of(dialogContext);
                                  return const CreateCompanyDialog();
                                },
                              );
                            },
                            child: const Text('Lanzar diferido'),
                          ),
                        ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Lanzar diferido'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Diferida Removida',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        // 1. Se abre ruta ajena encima.
        navigatorKey.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder:
                (ctx) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Ruta superior activa'),
                  ),
                ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // 2. La escritura concluye con éxito mientras está cubierta ->
        //    almacena resultado diferido 88.
        createCompleter.complete(88);
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Ruta superior activa'), findsOneWidget);
        expect(companyNotifier.loadedPreferredCompanyIds, isEmpty);

        // 3. La ruta del diálogo es removida externamente DESPUÉS de guardar el
        //    resultado diferido, mientras la ruta ajena sigue arriba.
        navigatorKey.currentState!.removeRoute(capturedRoute!);
        await tester.pumpAndSettle();

        // La reconciliación diferida se ejecutó de forma segura tras dispose()
        // sin excepciones de fase de desmontaje y sin cerrar la ruta ajena.
        expect(find.text('Ruta superior activa'), findsOneWidget);
        expect(companyNotifier.loadedPreferredCompanyIds, [88]);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.09.4E CompanySelectorSheet child dialog external removal', () {
    testWidgets(
      'M12.09.4E: recovers CompanySelectorSheet interaction when CreateCompanyDialog or AcceptInvitationDialog route is externally removed, and reconciles pending write without duplicates or closing foreign routes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final createCompleter = Completer<int>();
        final companyRepo = _FakeCompanyRepo(dummyClient());
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(ref);
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Abrir selector empresarial y luego CreateCompanyDialog.
        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsOneWidget);

        // 2. Eliminar externamente la ruta de CreateCompanyDialog manteniendo abierta la hoja.
        final createRoute =
            ModalRoute.of(tester.element(find.byType(CreateCompanyDialog)))!;
        navigatorKey.currentState!.removeRoute(createRoute);
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsNothing);
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        // 3. Comprobar que el selector recupera la interacción (puede abrir AcceptInvitationDialog).
        await tester.tap(find.text('Ingresar invitación'));
        await tester.pumpAndSettle();
        expect(
          find.byType(AcceptInvitationDialog),
          findsOneWidget,
          reason:
              'CompanySelectorSheet must recover interaction after CreateCompanyDialog route removal',
        );

        // 4. Eliminar externamente AcceptInvitationDialog y verificar recuperación.
        final inviteRoute =
            ModalRoute.of(tester.element(find.byType(AcceptInvitationDialog)))!;
        navigatorKey.currentState!.removeRoute(inviteRoute);
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsNothing);
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        // 5. Iniciar escritura pendiente en CreateCompanyDialog, remover su ruta
        //    y abrir una ruta ajena; al completar la escritura, reconcilia sin
        //    duplicar escrituras ni cerrar rutas ajenas.
        companyRepo.createCompleter = createCompleter;
        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsOneWidget);

        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Selector Removida',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(companyRepo.createCalls, 1);

        final pendingCreateRoute =
            ModalRoute.of(tester.element(find.byType(CreateCompanyDialog)))!;
        navigatorKey.currentState!.removeRoute(pendingCreateRoute);
        navigatorKey.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder:
                (ctx) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Ruta ajena selector'),
                  ),
                ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Ruta ajena selector'), findsOneWidget);

        createCompleter.complete(88);
        await tester.pumpAndSettle();

        expect(find.text('Ruta ajena selector'), findsOneWidget);
        expect(companyNotifier.loadedPreferredCompanyIds, [88]);
        expect(companyRepo.createCalls, 1);

        // Al cerrar la ruta ajena, la hoja sigue operable (puede seleccionar empresa).
        await tester.tap(find.text('Ruta ajena selector'));
        await tester.pumpAndSettle();
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        await tester.tap(find.text('EcoNorte S.A.'));
        await tester.pumpAndSettle();
        expect(companyNotifier.selectedCompanyCalls, [20]);
        expect(find.text('Seleccionar empresa'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.09.7 BUG-MOB-016 landscape keyboard & focus preservation', () {
    testWidgets(
      'preserves EditableTextState, FocusNode, text, and IME connection when viewInsets transitions AppFormDialog to integral scroll in 1205x753',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1205, 753));
        addTearDown(() {
          tester.view.resetViewInsets();
          return tester.binding.setSurfaceSize(null);
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(ref),
              ),
              companyRepositoryProvider.overrideWithValue(
                _FakeCompanyRepo(dummyClient()),
              ),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Abrir CompanySelectorSheet y luego CreateCompanyDialog.
        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();

        final createSheetBtn = find.text('Crear empresa');
        await tester.tap(createSheetBtn);
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsOneWidget);

        // Antes del teclado en 1205x753, usa scroll de 3 regiones.
        expect(
          find.byKey(const ValueKey('app_form_dialog_body_scroll')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('app_form_dialog_integral_scroll')),
          findsNothing,
        );

        // 2. Enfocar Nombre de la empresa e introducir texto.
        final editableFinder = find.descendant(
          of: find.byType(CreateCompanyDialog),
          matching: find.byType(EditableText),
        );
        await tester.tap(editableFinder);
        await tester.pump();
        await tester.enterText(editableFinder, 'MetricASG Landscape');
        await tester.pump();

        final stateBefore = tester.state<EditableTextState>(editableFinder);
        expect(stateBefore.widget.focusNode.hasFocus, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);

        // 3. Simular aparición del teclado mediante viewInsets (360 dp).
        final dpr = tester.view.devicePixelRatio;
        tester.view.viewInsets = FakeViewPadding(bottom: 360.0 * dpr);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // 4. Debe transicionar a scroll integral sin desmontar EditableTextState ni cerrar el IME.
        expect(
          find.byKey(const ValueKey('app_form_dialog_integral_scroll')),
          findsOneWidget,
        );
        final stateAfter = tester.state<EditableTextState>(editableFinder);
        expect(
          identical(stateAfter, stateBefore),
          isTrue,
          reason:
              'AppFormDialog must reparent the same EditableTextState instead of disposing it when switching scroll layout',
        );
        expect(stateAfter.widget.focusNode.hasFocus, isTrue);
        expect(stateAfter.textEditingValue.text, 'MetricASG Landscape');
        expect(
          tester.testTextInput.isVisible,
          isTrue,
          reason:
              'IME connection must stay active across viewInsets transition',
        );

        // 5. Reconstrucciones posteriores mantienen foco, texto y conexión.
        tester.view.viewInsets = FakeViewPadding(bottom: 380.0 * dpr);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          identical(
            tester.state<EditableTextState>(editableFinder),
            stateBefore,
          ),
          isTrue,
        );
        expect(stateAfter.widget.focusNode.hasFocus, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);

        // 6. Cierre voluntario del teclado conserva el texto capturado.
        tester.view.resetViewInsets();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.byKey(const ValueKey('app_form_dialog_body_scroll')),
          findsOneWidget,
        );
        expect(
          identical(
            tester.state<EditableTextState>(editableFinder),
            stateBefore,
          ),
          isTrue,
        );
        expect(stateAfter.textEditingValue.text, 'MetricASG Landscape');
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.10.3 DT-M09-01 external route removal during pending write', () {
    testWidgets(
      'DT-M09-01 CreateCompanyDialog: keeps CompanySelectorSheet locked after external route removal while createCompany is pending, then reconciles once',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final createCompleter = Completer<int>();
        final companyRepo = _FakeCompanyRepo(dummyClient())
          ..createCompleter = createCompleter;
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(ref);
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Abrir CompanySelectorSheet y CreateCompanyDialog.
        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsOneWidget);

        // 2. Introducir datos válidos e iniciar escritura pendiente.
        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa DT-M09-01',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(companyRepo.createCalls, 1);

        // 3. Eliminar externamente la ruta de CreateCompanyDialog mientras la escritura sigue pendiente.
        final dialogRoute =
            ModalRoute.of(tester.element(find.byType(CreateCompanyDialog)))!;
        navigatorKey.currentState!.removeRoute(dialogRoute);
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsNothing);
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        // 4. Intentar abrir otro formulario (no debe abrirse).
        await tester.tap(find.text('Ingresar invitación'));
        await tester.pumpAndSettle();
        expect(
          find.byType(AcceptInvitationDialog),
          findsNothing,
          reason:
              'CompanySelectorSheet must stay locked against opening AcceptInvitationDialog while pending createCompany is in flight',
        );

        // 5. Intentar seleccionar otra empresa (no debe ejecutarse).
        await tester.tap(find.text('EcoNorte S.A.'));
        await tester.pumpAndSettle();
        expect(
          companyNotifier.selectedCompanyCalls,
          isEmpty,
          reason:
              'CompanySelectorSheet must block selectCompany while pending createCompany is in flight',
        );

        // 6. Intentar cerrar mediante barrera, Atrás y arrastre (no debe cerrarse).
        await tester.tapAt(const Offset(195, 60));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        await navigatorKey.currentState!.maybePop();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        await tester.fling(
          find.text('Seleccionar empresa'),
          const Offset(0, 420),
          1200,
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          find.text('Seleccionar empresa'),
          findsOneWidget,
          reason:
              'CompanySelectorSheet must block dismissal while pending createCompany is in flight',
        );

        // 7. Completar escritura original y verificar reconciliación única.
        createCompleter.complete(88);
        await tester.pumpAndSettle();

        expect(companyRepo.createCalls, 1);
        expect(companyNotifier.loadedPreferredCompanyIds, [88]);
        expect(companyNotifier.selectedCompanyCalls, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DT-M09-01 AcceptInvitationDialog: keeps CompanySelectorSheet locked after external route removal while acceptInvitation is pending, then reconciles once',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final inviteCompleter = Completer<int>();
        final companyRepo = _FakeCompanyRepo(dummyClient())
          ..inviteCompleter = inviteCompleter;
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(ref);
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ingresar invitación'));
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsOneWidget);

        await tester.enterText(
          find.descendant(
            of: find.byType(AcceptInvitationDialog),
            matching: find.byType(EditableText),
          ),
          'INV-DT-M09-01',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(AcceptInvitationDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(companyRepo.inviteCalls, 1);

        final dialogRoute =
            ModalRoute.of(tester.element(find.byType(AcceptInvitationDialog)))!;
        navigatorKey.currentState!.removeRoute(dialogRoute);
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsNothing);
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        // Intentar abrir otro formulario, seleccionar empresa y cerrar.
        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsNothing);

        await tester.tap(find.text('EcoNorte S.A.'));
        await tester.pumpAndSettle();
        expect(companyNotifier.selectedCompanyCalls, isEmpty);

        await tester.tapAt(const Offset(195, 60));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        inviteCompleter.complete(99);
        await tester.pumpAndSettle();

        expect(companyRepo.inviteCalls, 1);
        expect(companyNotifier.loadedPreferredCompanyIds, [99]);
        expect(companyNotifier.selectedCompanyCalls, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DT-M09-01 CompanyScreen: keeps _openingCompanyDialog locked after external route removal while createCompany is pending, then releases after reconciliation',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final createCompleter = Completer<int>();
        final companyRepo = _FakeCompanyRepo(dummyClient())
          ..createCompleter = createCompleter;
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(ref);
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: const CompanyScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsOneWidget);

        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Screen DT-M09-01',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(companyRepo.createCalls, 1);

        final dialogRoute =
            ModalRoute.of(tester.element(find.byType(CreateCompanyDialog)))!;
        navigatorKey.currentState!.removeRoute(dialogRoute);
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsNothing);

        // Intentar abrir otro diálogo mientras la escritura sigue pendiente.
        await tester.tap(find.text('Ingresar invitación'));
        await tester.pumpAndSettle();
        expect(
          find.byType(AcceptInvitationDialog),
          findsNothing,
          reason:
              'CompanyScreen must block opening another company dialog while pending write is in flight',
        );

        createCompleter.complete(77);
        await tester.pumpAndSettle();

        expect(companyRepo.createCalls, 1);
        expect(companyNotifier.loadedPreferredCompanyIds, [77]);

        // Después de finalizar la reconciliación, CompanyScreen debe recuperar la interacción.
        await tester.tap(find.text('Ingresar invitación'));
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DT-M09-01 E: releases CompanySelectorSheet guards when pending write fails after external route removal',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final createCompleter = Completer<int>();
        final companyRepo = _FakeCompanyRepo(dummyClient())
          ..createCompleter = createCompleter;
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(ref);
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Fallida',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        final dialogRoute =
            ModalRoute.of(tester.element(find.byType(CreateCompanyDialog)))!;
        navigatorKey.currentState!.removeRoute(dialogRoute);
        await tester.pumpAndSettle();

        // Mientras la escritura está pendiente, el selector permanece bloqueado.
        await tester.tap(find.text('EcoNorte S.A.'));
        await tester.pumpAndSettle();
        expect(companyNotifier.selectedCompanyCalls, isEmpty);

        // Al fallar definitivamente la escritura, las guardas se liberan sin bloqueo permanente.
        createCompleter.completeError(
          ApiException(statusCode: 500, message: 'Error de servidor'),
        );
        await tester.pumpAndSettle();

        expect(companyNotifier.loadedPreferredCompanyIds, isEmpty);
        await tester.tap(find.text('EcoNorte S.A.'));
        await tester.pumpAndSettle();
        expect(companyNotifier.selectedCompanyCalls, [20]);
        expect(find.text('Seleccionar empresa'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DT-M09-01 F: preserves preferredCompanyId for retry-only reload when post-removal reconciliation fails',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final createCompleter = Completer<int>();
        final companyRepo = _FakeCompanyRepo(dummyClient())
          ..createCompleter = createCompleter;
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(
                  ref,
                  loadMembershipsErrorMessage: 'Error temporal de recarga',
                );
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Recarga Fallida',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        final dialogRoute =
            ModalRoute.of(tester.element(find.byType(CreateCompanyDialog)))!;
        navigatorKey.currentState!.removeRoute(dialogRoute);
        await tester.pumpAndSettle();

        createCompleter.complete(88);
        await tester.pumpAndSettle();

        expect(companyRepo.createCalls, 1);
        expect(companyNotifier.loadedPreferredCompanyIds, [88]);
        expect(find.text('Reintentar'), findsOneWidget);

        // Reintentar recarga: conserva preferredCompanyId=88 y NO repite createCompany.
        companyNotifier.loadMembershipsErrorMessage = null;
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();

        expect(companyRepo.createCalls, 1);
        expect(companyNotifier.loadedPreferredCompanyIds, [88, 88]);
        expect(find.text('Seleccionar empresa'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DT-M09-01 G & H: blocks reconciliation on user change and authGeneration change after external route removal, and releases guards',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final sameUserReauth in [false, true]) {
          final createCompleter = Completer<int>();
          final companyRepo = _FakeCompanyRepo(dummyClient())
            ..createCompleter = createCompleter;
          final navigatorKey = GlobalKey<NavigatorState>();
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
                companyContextProvider.overrideWith((ref) {
                  companyNotifier = _TestCompanyNotifier(ref);
                  return companyNotifier;
                }),
                companyRepositoryProvider.overrideWithValue(companyRepo),
              ],
              child: Consumer(
                builder: (context, ref, _) {
                  container = ProviderScope.containerOf(context, listen: false);
                  return MaterialApp(
                    navigatorKey: navigatorKey,
                    theme: buildAsgTheme(),
                    home: Builder(
                      builder:
                          (ctx) => Scaffold(
                            body: TextButton(
                              onPressed: () => showCompanySelectorSheet(ctx),
                              child: const Text('Abrir selector'),
                            ),
                          ),
                    ),
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Abrir selector'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Crear empresa'));
          await tester.pumpAndSettle();

          await tester.enterText(
            find.descendant(
              of: find.byType(CreateCompanyDialog),
              matching: find.byType(EditableText),
            ),
            'Empresa Sesion',
          );
          await tester.tap(
            find.descendant(
              of: find.byType(CreateCompanyDialog),
              matching: find.byWidgetPredicate((w) => w is FilledButton),
            ),
          );
          await tester.pump(const Duration(milliseconds: 50));

          final dialogRoute =
              ModalRoute.of(tester.element(find.byType(CreateCompanyDialog)))!;
          navigatorKey.currentState!.removeRoute(dialogRoute);
          await tester.pumpAndSettle();

          // Cambio de sesión (G) o logout+reauth mismo usuario (H).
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
                name: sameUserReauth ? 'Alex' : 'Otro Usuario',
                email: sameUserReauth ? 'alex@empresa.com' : 'otro@empresa.com',
                role: 'USER',
              ),
            ),
          );
          await tester.pumpAndSettle();

          createCompleter.complete(88);
          await tester.pumpAndSettle();

          expect(
            companyNotifier.loadedPreferredCompanyIds,
            isEmpty,
            reason:
                'Must not reconcile against a different session or authGeneration',
          );

          // Guardas liberadas: el selector vuelve a responder.
          await tester.tap(find.text('EcoNorte S.A.'));
          await tester.pumpAndSettle();
          expect(companyNotifier.selectedCompanyCalls, [20]);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'DT-M09-01 I: sequential operation recovery after idle route removal preserves guard isolation for subsequent operation',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final companyRepo = _FakeCompanyRepo(dummyClient());
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(ref);
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showCompanySelectorSheet(context),
                        child: const Text('Abrir selector'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();

        // Operación 1: abrir CreateCompanyDialog y removerla externamente en reposo.
        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        final firstRoute =
            ModalRoute.of(tester.element(find.byType(CreateCompanyDialog)))!;
        navigatorKey.currentState!.removeRoute(firstRoute);
        await tester.pumpAndSettle();

        // Operación 2: abrir AcceptInvitationDialog inmediatamente.
        await tester.tap(find.text('Ingresar invitación'));
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsOneWidget);

        // El selector debe permanecer bloqueado mientras la operación 2 está abierta.
        await navigatorKey.currentState!.maybePop();
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsNothing);
        expect(find.text('Seleccionar empresa'), findsOneWidget);

        // Tras cerrar la operación 2 en reposo, el selector recupera interacción.
        await tester.tap(find.text('EcoNorte S.A.'));
        await tester.pumpAndSettle();
        expect(companyNotifier.selectedCompanyCalls, [20]);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.10.3A.1 AUD-M10-01 CompanyScreen normal flow & error recovery', () {
    testWidgets(
      'AUD-M10-01 Escenario A: normal createCompany from CompanyScreen locks during pending reload, completes once, and allows opening AcceptInvitationDialog afterwards',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final createCompleter = Completer<int>();
        final loadCompleter = Completer<void>();
        final companyRepo = _FakeCompanyRepo(dummyClient())
          ..createCompleter = createCompleter;
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(
                  ref,
                  loadMembershipsCompleter: loadCompleter,
                );
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const CompanyScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Abrir CreateCompanyDialog desde CompanyScreen.
        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsOneWidget);

        // 2-3. Introducir datos válidos e iniciar createCompany.
        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Normal A',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(companyRepo.createCalls, 1);

        // 4-5. Completar escritura mientras loadMemberships permanece pendiente.
        createCompleter.complete(101);
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsNothing);
        expect(companyNotifier.loadedPreferredCompanyIds, [101]);

        // 6. Durante recarga pendiente, no puede abrirse un segundo formulario.
        await tester.tap(find.text('Ingresar invitación'));
        await tester.pumpAndSettle();
        expect(
          find.byType(AcceptInvitationDialog),
          findsNothing,
          reason:
              'CompanyScreen must stay locked while normal post-create loadMemberships is pending',
        );

        // 7-8. Completar recarga y verificar creación única y recarga única.
        loadCompleter.complete();
        await tester.pumpAndSettle();
        expect(companyRepo.createCalls, 1);
        expect(companyNotifier.loadedPreferredCompanyIds, [101]);

        // 9-10. Ahora debe poder abrirse AcceptInvitationDialog normalmente.
        await tester.tap(find.text('Ingresar invitación'));
        await tester.pumpAndSettle();
        expect(
          find.byType(AcceptInvitationDialog),
          findsOneWidget,
          reason:
              'CompanyScreen must release its dialog guard after normal createCompany + reload completes',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AUD-M10-01 Escenario B: normal acceptInvitation from CompanyScreen locks during pending reload, completes once, and allows opening CreateCompanyDialog afterwards',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final inviteCompleter = Completer<int>();
        final loadCompleter = Completer<void>();
        final companyRepo = _FakeCompanyRepo(dummyClient())
          ..inviteCompleter = inviteCompleter;
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(
                  ref,
                  loadMembershipsCompleter: loadCompleter,
                );
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const CompanyScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Ingresar invitación'));
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsOneWidget);

        await tester.enterText(
          find.descendant(
            of: find.byType(AcceptInvitationDialog),
            matching: find.byType(EditableText),
          ),
          'INV-NORMAL-B',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(AcceptInvitationDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(companyRepo.inviteCalls, 1);

        inviteCompleter.complete(202);
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsNothing);
        expect(companyNotifier.loadedPreferredCompanyIds, [202]);

        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCompanyDialog), findsNothing);

        loadCompleter.complete();
        await tester.pumpAndSettle();
        expect(companyRepo.inviteCalls, 1);
        expect(companyNotifier.loadedPreferredCompanyIds, [202]);

        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        expect(
          find.byType(CreateCompanyDialog),
          findsOneWidget,
          reason:
              'CompanyScreen must release its dialog guard after normal acceptInvitation + reload completes',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AUD-M10-01 Escenario C: CompanyScreen releases guard on ApiException after external route removal without reloading memberships',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final createCompleter = Completer<int>();
        final companyRepo = _FakeCompanyRepo(dummyClient())
          ..createCompleter = createCompleter;
        final navigatorKey = GlobalKey<NavigatorState>();
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(ref);
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: buildAsgTheme(),
              home: const CompanyScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Error Screen',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        final dialogRoute =
            ModalRoute.of(tester.element(find.byType(CreateCompanyDialog)))!;
        navigatorKey.currentState!.removeRoute(dialogRoute);
        await tester.pumpAndSettle();

        // Mientras la escritura está pendiente, no puede abrir otro formulario.
        await tester.tap(find.text('Ingresar invitación'));
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsNothing);

        // Falla la escritura con ApiException: no recarga membresías y libera la guarda.
        createCompleter.completeError(
          ApiException(statusCode: 500, message: 'Error de servidor'),
        );
        await tester.pumpAndSettle();

        expect(companyNotifier.loadedPreferredCompanyIds, isEmpty);
        await tester.tap(find.text('Ingresar invitación'));
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AUD-M10-01 normal reload failure: CompanyScreen releases guard without repeating write when loadMemberships fails after normal createCompany',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final createCompleter = Completer<int>();
        final companyRepo = _FakeCompanyRepo(dummyClient())
          ..createCompleter = createCompleter;
        late _TestCompanyNotifier companyNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) => _TestAuthNotifier(ref)),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(
                  ref,
                  loadMembershipsErrorMessage: 'Fallo de recarga normal',
                );
                return companyNotifier;
              }),
              companyRepositoryProvider.overrideWithValue(companyRepo),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const CompanyScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Crear empresa'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byType(EditableText),
          ),
          'Empresa Recarga Normal Fallida',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(CreateCompanyDialog),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        createCompleter.complete(303);
        await tester.pumpAndSettle();

        expect(companyRepo.createCalls, 1);
        expect(companyNotifier.loadedPreferredCompanyIds, [303]);

        // Tras fallar la recarga normal, la guarda se libera sin bloqueo permanente.
        await tester.tap(find.text('Ingresar invitación'));
        await tester.pumpAndSettle();
        expect(find.byType(AcceptInvitationDialog), findsOneWidget);
        expect(companyRepo.createCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _LifecycleProbeDialog extends StatefulWidget {
  const _LifecycleProbeDialog({super.key});

  @override
  State<_LifecycleProbeDialog> createState() => _LifecycleProbeDialogState();
}

class _LifecycleProbeDialogState extends State<_LifecycleProbeDialog>
    with AsgModalRouteLifecycleMixin<_LifecycleProbeDialog, int> {
  @override
  Widget build(BuildContext context) {
    return AppFormDialog(
      title: 'Sonda ciclo de vida',
      busy: shouldBlockModalDismissal,
      content: const Text('Contenido de sonda'),
      actions: const [],
    );
  }
}
