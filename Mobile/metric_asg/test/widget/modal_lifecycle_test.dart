import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/network/api_exception.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/features/auth/data/auth_repository.dart';
import 'package:metric_asg/features/auth/models/auth_models.dart';
import 'package:metric_asg/features/auth/presentation/profile_screen.dart';
import 'package:metric_asg/features/company/data/company_repository.dart';
import 'package:metric_asg/features/company/models/company_models.dart';
import 'package:metric_asg/features/company/presentation/company_screen.dart';
import 'package:metric_asg/features/improvement/data/improvement_repository.dart';
import 'package:metric_asg/features/improvement/models/improvement_models.dart';
import 'package:metric_asg/features/improvement/presentation/improvement_screen.dart';

class _TestAuthNotifier extends AuthStateNotifier {
  _TestAuthNotifier(super.ref) {
    state = const AuthState(
      status: AuthStatus.authenticated,
      user: StoredUserSummary(
        id: 7,
        name: 'Alex',
        email: 'alex@empresa.com',
        role: 'USER',
      ),
    );
  }
}

class _TestCompanyNotifier extends CompanyContextNotifier {
  _TestCompanyNotifier(super.ref)
    : super(
        initialState: CompanyContextState(
          selectedCompanyId: 10,
          memberships: [
            UserCompanyMembership(
              membershipId: 1,
              companyId: 10,
              companyName: 'Plenumsoft',
              role: CompanyRole.companyAdmin,
              joinedAt: DateTime.utc(2026, 1, 1),
            ),
          ],
        ),
      );

  @override
  Future<void> loadMemberships({int? preferredCompanyId}) async {}
}

class _FakeAuthRepo extends AuthRepository {
  _FakeAuthRepo(super.client, {this.failNextUpdate = false});

  bool failNextUpdate;
  int updateCalls = 0;

  @override
  Future<UserProfile> updateProfile({
    String? name,
    String? lastname,
    String? position,
    String? phone,
    String? profilePhoto,
  }) async {
    updateCalls++;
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
}

class _FakeCompanyRepo extends CompanyRepository {
  _FakeCompanyRepo(super.client);

  @override
  Future<List<CompanyCatalogOption>> listSectors() async => const [
    CompanyCatalogOption(id: 1, name: 'Tecnología'),
  ];

  @override
  Future<List<CompanyCatalogOption>> listSizes() async => const [
    CompanyCatalogOption(id: 1, name: 'Mediana'),
  ];

  @override
  Future<int> createCompany({
    required String name,
    int? sectorId,
    int? sizeId,
  }) async => 88;
}

class _FakeImprovementRepo extends ImprovementRepository {
  _FakeImprovementRepo(super.client);

  int patchCalls = 0;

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
  }) async {
    patchCalls++;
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

      await tester.tap(find.text('Editar perfil'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Nombre *'),
        'Alejandro',
      );

      // Error recuperable mantiene el modal abierto sin perder cambios.
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Teléfono inválido'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);

      // Segundo guardado cierra el modal y espera animación de salida completa.
      await tester.tap(find.text('Guardar'));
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
        find.widgetWithText(TextField, 'Nombre de la empresa *'),
        'Empresa Nueva',
      );
      await tester.tap(find.text('Crear'));
      await tester.pumpAndSettle();
      expect(find.text('Crear empresa'), findsNothing);

      await tester.tap(find.text('Abrir editar acción'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Título *'),
        'Acción actualizada',
      );
      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();
      expect(improvementRepo.patchCalls, 1);
      expect(find.text('Editar acción de mejora'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
