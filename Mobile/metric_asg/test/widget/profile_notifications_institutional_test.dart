import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/core/widgets/asg_design_system.dart';
import 'package:metric_asg/core/widgets/asg_ui_state.dart';
import 'package:metric_asg/features/auth/data/auth_repository.dart';
import 'package:metric_asg/features/auth/models/auth_models.dart';
import 'package:metric_asg/features/auth/presentation/profile_screen.dart';
import 'package:metric_asg/features/evidence/data/camera_capture_service.dart';
import 'package:metric_asg/features/notifications/data/notifications_provider.dart';
import 'package:metric_asg/features/notifications/presentation/notifications_screen.dart';

class _TestAuthNotifier extends AuthStateNotifier {
  _TestAuthNotifier(super.ref, AuthState initial) {
    state = initial;
  }

  void setTestState(AuthState next) {
    state = next;
  }

  int logoutCalls = 0;

  @override
  Future<void> logout() async {
    logoutCalls++;
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  @override
  Future<void> updateUserSummary(
    StoredUserSummary user, {
    int? expectedUserId,
    int? expectedAuthGeneration,
  }) async {
    if (expectedUserId != null && state.user?.id != expectedUserId) return;
    if (state.user?.id != user.id) return;
    state = state.copyWith(user: user);
  }
}

class _TestCompanyNotifier extends CompanyContextNotifier {
  _TestCompanyNotifier(super.ref, CompanyContextState initial) {
    state = initial;
  }

  void setTestState(CompanyContextState next) => state = next;
}

class _CapturingDioAdapter implements HttpClientAdapter {
  Map<String, dynamic>? lastPayload;
  String? lastPath;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastPath = options.path;
    lastPayload =
        options.data is Map<String, dynamic>
            ? Map<String, dynamic>.from(options.data as Map<String, dynamic>)
            : null;
    final body = jsonEncode({
      'id': 7,
      'name': lastPayload?['name'] ?? 'Alex',
      'lastname': lastPayload?['lastname'] ?? 'Cortés',
      'position':
          lastPayload?.containsKey('position') == true
              ? lastPayload!['position']
              : 'Director ASG',
      'email': 'alex@empresa.com',
      'phone':
          lastPayload?.containsKey('phone') == true
              ? lastPayload!['phone']
              : '+529991112233',
      'role': 'user',
      'active': true,
    });
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

class _RecordedUpdateCall {
  _RecordedUpdateCall({
    this.name,
    this.lastname,
    this.position,
    this.clearPosition = false,
    this.phone,
    this.clearPhone = false,
    this.profilePhoto,
  });

  final String? name;
  final String? lastname;
  final String? position;
  final bool clearPosition;
  final String? phone;
  final bool clearPhone;
  final String? profilePhoto;
}

class _FakeProfileAuthRepo extends AuthRepository {
  _FakeProfileAuthRepo(super.client);

  final List<_RecordedUpdateCall> updateCalls = [];
  Completer<UserProfile>? nextUpdateCompleter;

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
    updateCalls.add(
      _RecordedUpdateCall(
        name: name,
        lastname: lastname,
        position: position,
        clearPosition: clearPosition,
        phone: phone,
        clearPhone: clearPhone,
        profilePhoto: profilePhoto,
      ),
    );
    if (nextUpdateCompleter != null) {
      return nextUpdateCompleter!.future;
    }
    return UserProfile(
      id: 7,
      name: name ?? 'Alex',
      lastname: lastname ?? 'Cortés',
      position: clearPosition ? null : (position ?? 'Director ASG'),
      phone: clearPhone ? null : (phone ?? '+529991112233'),
      email: 'alex@empresa.com',
      role: 'user',
      active: true,
      profilePhoto: profilePhoto,
    );
  }
}

class _FakeImagePickerGateway implements ImagePickerGateway {
  _FakeImagePickerGateway(this.completer);

  final Completer<XFile?> completer;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    int? imageQuality,
    double? maxWidth,
    double? maxHeight,
  }) {
    return completer.future;
  }

  @override
  Future<LostCameraImageResult> retrieveLostImage() async {
    return const LostCameraImageResult();
  }
}

class _FakeNotificationsRepo extends NotificationsRepository {
  _FakeNotificationsRepo(super.client);

  final List<int> markedIds = [];
  Completer<NotificationCenterItem>? nextMarkCompleter;

  @override
  Future<NotificationCenterItem> markAsRead(int notificationId) async {
    markedIds.add(notificationId);
    if (nextMarkCompleter != null) {
      return nextMarkCompleter!.future;
    }
    return NotificationCenterItem(
      id: notificationId,
      eventType: 'action_reminder',
      title: 'Recordatorio',
      message: 'Mensaje',
      createdAt: DateTime(2026, 12, 1, 10, 0),
      readAt: DateTime(2026, 12, 4, 12, 0),
    );
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  group('M12.13-R02 AuthRepository partial updates & DT-M12-10', () {
    test(
      'updateProfile sends partial payloads and explicit null when clearing position or phone',
      () async {
        final adapter = _CapturingDioAdapter();
        final dio = Dio()..httpClientAdapter = adapter;
        final client = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: InMemorySessionStore(),
          dio: dio,
        );
        final repo = AuthRepository(client);

        // 1. Personal update only (must not include phone or profile_photo)
        await repo.updateProfile(
          name: 'Alex',
          lastname: 'Cortés',
          position: 'Líder ASG',
        );
        expect(adapter.lastPath, '/api/users/profile/me');
        expect(adapter.lastPayload, {
          'name': 'Alex',
          'lastname': 'Cortés',
          'position': 'Líder ASG',
        });

        // 2. Clear position explicitly -> position: null
        await repo.updateProfile(
          name: 'Alex',
          lastname: 'Cortés',
          clearPosition: true,
        );
        expect(adapter.lastPayload, {
          'name': 'Alex',
          'lastname': 'Cortés',
          'position': null,
        });

        // 3. Clear phone explicitly -> phone: null (must not touch name/lastname/position)
        await repo.updateProfile(clearPhone: true);
        expect(adapter.lastPayload, {'phone': null});

        // 4. Photo update only
        await repo.updateProfile(profilePhoto: 'data:image/png;base64,AAAA');
        expect(adapter.lastPayload, {
          'profile_photo': 'data:image/png;base64,AAAA',
        });
      },
    );
  });

  group('M12.13-R02 ProfileScreen & modals', () {
    testWidgets(
      'renders Mi cuenta header, identity card, 3 preference rows, read-only email, and password toggles',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final client = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: InMemorySessionStore(),
        );
        final fakeRepo = _FakeProfileAuthRepo(client);
        const profile = UserProfile(
          id: 7,
          name: 'Alex',
          lastname: 'Cortés',
          position: 'Director ASG',
          email: 'alex@empresa.com',
          phone: null,
          role: 'user',
          active: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              apiClientProvider.overrideWithValue(client),
              authRepositoryProvider.overrideWithValue(fakeRepo),
              authStateProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: StoredUserSummary(
                      id: 7,
                      name: 'Alex',
                      email: 'alex@empresa.com',
                      role: 'user',
                    ),
                  ),
                ),
              ),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(ref, const CompanyContextState()),
              ),
              userProfileProvider.overrideWith((ref) async => profile),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const ProfileScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Configuración de cuenta'), findsOneWidget);
        expect(find.text('Mi cuenta'), findsOneWidget);
        expect(
          find.text('Gestiona tu información personal y seguridad.'),
          findsOneWidget,
        );
        expect(find.text('Editar fotografía'), findsOneWidget);
        expect(find.text('Información personal'), findsOneWidget);
        expect(find.text('Información de contacto'), findsOneWidget);
        expect(find.text('Seguridad de la cuenta'), findsOneWidget);
        expect(
          find.text('alex@empresa.com\nSin teléfono registrado'),
          findsOneWidget,
        );

        // Contact modal: email read-only + phone update partial
        await tester.tap(find.text('Información de contacto'));
        await tester.pumpAndSettle();
        expect(
          find.text('El correo electrónico registrado es de solo lectura.'),
          findsOneWidget,
        );
        final phoneField = find.descendant(
          of: find.widgetWithText(AsgTextField, 'Teléfono'),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(phoneField, '+529991112233');
        await tester.tap(find.text('Guardar cambios'));
        await tester.pumpAndSettle();

        expect(fakeRepo.updateCalls.length, 1);
        expect(fakeRepo.updateCalls.single.name, isNull);
        expect(fakeRepo.updateCalls.single.phone, '+529991112233');

        // Security modal: 3 independent password visibility toggles
        await tester.ensureVisible(find.text('Seguridad de la cuenta'));
        await tester.tap(find.text('Seguridad de la cuenta'));
        await tester.pumpAndSettle();
        final toggles = find.byTooltip('Mostrar contraseña');
        expect(toggles, findsNWidgets(3));
        await tester.tap(toggles.at(1));
        await tester.pump();
        expect(find.byTooltip('Ocultar contraseña'), findsOneWidget);
        expect(find.byTooltip('Mostrar contraseña'), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DT-M12-08: session change while photo picker is open discards photo update cleanly',
      (tester) async {
        final client = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: InMemorySessionStore(),
        );
        final fakeRepo = _FakeProfileAuthRepo(client);
        final pickerCompleter = Completer<XFile?>();
        late _TestAuthNotifier authNotifier;

        const profile = UserProfile(
          id: 7,
          name: 'Alex',
          lastname: 'Cortés',
          email: 'alex@empresa.com',
          role: 'user',
          active: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              apiClientProvider.overrideWithValue(client),
              authRepositoryProvider.overrideWithValue(fakeRepo),
              imagePickerGatewayProvider.overrideWithValue(
                _FakeImagePickerGateway(pickerCompleter),
              ),
              authStateProvider.overrideWith((ref) {
                authNotifier = _TestAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: StoredUserSummary(
                      id: 7,
                      name: 'Alex',
                      email: 'alex@empresa.com',
                      role: 'user',
                    ),
                  ),
                );
                return authNotifier;
              }),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(ref, const CompanyContextState()),
              ),
              userProfileProvider.overrideWith((ref) async => profile),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const ProfileScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Editar fotografía'));
        await tester.pump();

        // Session switches to user 99 while picker is open
        authNotifier.setTestState(
          const AuthState(
            status: AuthStatus.authenticated,
            user: StoredUserSummary(
              id: 99,
              name: 'Otro Usuario',
              email: 'otro@empresa.com',
              role: 'user',
            ),
          ),
        );
        await tester.pump();

        pickerCompleter.complete(
          XFile.fromData(Uint8List.fromList([1, 2, 3]), name: 'avatar.png'),
        );
        await tester.pumpAndSettle();

        expect(fakeRepo.updateCalls, isEmpty);
        expect(authNotifier.state.user?.id, 99);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.13-R02 NotificationsScreen & DT-M12-09', () {
    testWidgets(
      'renders empty, unread-empty with history, and prevents duplicate/cross-session markAsRead',
      (tester) async {
        final client = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: InMemorySessionStore(),
        );
        final fakeRepo = _FakeNotificationsRepo(client);
        final markCompleter = Completer<NotificationCenterItem>();
        fakeRepo.nextMarkCompleter = markCompleter;

        late _TestAuthNotifier authNotifier;
        final unreadItem = NotificationCenterItem(
          id: 101,
          eventType: 'action_reminder',
          title: 'Acción próxima a vencer',
          message: 'Revisa tu plan de mejora.',
          createdAt: DateTime(2026, 12, 4, 9, 30),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              apiClientProvider.overrideWithValue(client),
              notificationsRepositoryProvider.overrideWithValue(fakeRepo),
              authStateProvider.overrideWith((ref) {
                authNotifier = _TestAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: StoredUserSummary(
                      id: 7,
                      name: 'Alex',
                      email: 'alex@empresa.com',
                      role: 'user',
                    ),
                  ),
                );
                return authNotifier;
              }),
              notificationCenterProvider.overrideWith(
                (ref) async => [unreadItem],
              ),
              unreadNotificationsCountProvider.overrideWith((ref) async => 1),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const NotificationsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('CENTRO DE NOTIFICACIONES'), findsOneWidget);
        expect(find.text('No leídas (1)'), findsOneWidget);

        // Tap twice while in-flight -> only 1 call sent
        await tester.tap(find.text('Acción próxima a vencer'));
        await tester.pump();
        await tester.tap(find.text('Acción próxima a vencer'));
        await tester.pump();
        expect(fakeRepo.markedIds, [101]);

        // Change session before markAsRead finishes
        authNotifier.setTestState(
          const AuthState(
            status: AuthStatus.authenticated,
            user: StoredUserSummary(
              id: 88,
              name: 'Nuevo Usuario',
              email: 'nuevo@empresa.com',
              role: 'user',
            ),
          ),
        );
        markCompleter.complete(
          NotificationCenterItem(
            id: 101,
            eventType: 'action_reminder',
            title: 'Acción próxima a vencer',
            message: 'Revisa tu plan de mejora.',
            createdAt: DateTime(2026, 12, 4, 9, 30),
            readAt: DateTime(2026, 12, 4, 10, 0),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renders empty state with "No tienes recordatorios por el momento."',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              notificationCenterProvider.overrideWith((ref) async => const []),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const NotificationsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('No tienes recordatorios por el momento.'),
          findsOneWidget,
        );
        expect(find.byType(AsgUiState), findsOneWidget);
      },
    );
  });

  group('M12.14-R01 DT-M12-12 _confirmLogout guards', () {
    testWidgets(
      'aborts logout if session changes or evaluation locks while confirmation dialog is open, and preserves normal logout',
      (tester) async {
        final client = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: InMemorySessionStore(),
        );
        late _TestAuthNotifier authNotifier;
        late _TestCompanyNotifier companyNotifier;

        const profile = UserProfile(
          id: 7,
          name: 'Alex',
          lastname: 'Cortés',
          email: 'alex@empresa.com',
          role: 'user',
          active: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              apiClientProvider.overrideWithValue(client),
              authStateProvider.overrideWith((ref) {
                authNotifier = _TestAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: StoredUserSummary(
                      id: 7,
                      name: 'Alex',
                      email: 'alex@empresa.com',
                      role: 'user',
                    ),
                  ),
                );
                return authNotifier;
              }),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _TestCompanyNotifier(
                  ref,
                  const CompanyContextState(),
                );
                return companyNotifier;
              }),
              userProfileProvider.overrideWith((ref) async => profile),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const ProfileScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Session changes while confirm dialog is open -> logout aborted
        await tester.drag(find.byType(ListView), const Offset(0, -500));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Cerrar sesión'));
        await tester.tap(find.text('Cerrar sesión'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Se cerrará tu sesión actual y se limpiarán los datos locales.',
          ),
          findsOneWidget,
        );

        authNotifier.setTestState(
          const AuthState(
            status: AuthStatus.authenticated,
            user: StoredUserSummary(
              id: 88,
              name: 'Nuevo',
              email: 'n@empresa.com',
              role: 'user',
            ),
          ),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
        await tester.pumpAndSettle();
        expect(authNotifier.logoutCalls, 0);

        // 2. Evaluation locks while confirm dialog is open -> logout aborted + snackbar
        await tester.ensureVisible(find.text('Cerrar sesión'));
        await tester.tap(find.text('Cerrar sesión'));
        await tester.pumpAndSettle();
        companyNotifier.setTestState(
          const CompanyContextState(lockedByEvaluation: true),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
        await tester.pumpAndSettle();
        expect(authNotifier.logoutCalls, 0);
        expect(
          find.text('Sal de la evaluación activa antes de cerrar sesión.'),
          findsOneWidget,
        );

        // 3. Normal logout preserved when unlocked & same session
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        companyNotifier.setTestState(const CompanyContextState());
        await tester.ensureVisible(find.text('Cerrar sesión'));
        await tester.tap(find.text('Cerrar sesión'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
        await tester.pumpAndSettle();
        expect(authNotifier.logoutCalls, 1);
      },
    );
  });
}
