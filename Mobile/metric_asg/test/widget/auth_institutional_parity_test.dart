import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:metric_asg/app/config/env.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/core/widgets/asg_design_system.dart';
import 'package:metric_asg/features/auth/data/auth_repository.dart';
import 'package:metric_asg/features/auth/models/auth_models.dart';
import 'package:metric_asg/features/auth/presentation/login_screen.dart';
import 'package:metric_asg/features/auth/presentation/register_screen.dart';

class _RecordingAuthRepository extends AuthRepository {
  _RecordingAuthRepository({this.loginCompleter})
    : super(
        ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: InMemorySessionStore(),
        ),
      );

  final Completer<LoginResult>? loginCompleter;
  int loginCalls = 0;
  int registerCalls = 0;

  @override
  Future<LoginResult> login({required String email, required String password}) {
    loginCalls++;
    return loginCompleter?.future ??
        Future.value(
          const LoginResult(
            accessToken: 'tok',
            refreshToken: 'ref',
            userId: 1,
            name: 'Alex',
            email: 'alex@empresa.com',
            role: 'user',
          ),
        );
  }

  @override
  Future<UserProfile> register({
    required String name,
    required String lastname,
    required String position,
    required String email,
    required String phone,
    required String password,
  }) {
    registerCalls++;
    return Future.value(
      const UserProfile(
        id: 1,
        email: 'alex@empresa.com',
        role: 'user',
        active: true,
      ),
    );
  }
}

void main() {
  Widget wrapWithApp(
    Widget child, {
    AuthRepository? authRepository,
    double textScale = 1.0,
    EdgeInsets viewInsets = EdgeInsets.zero,
  }) {
    return ProviderScope(
      overrides: [
        sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
        if (authRepository != null)
          authRepositoryProvider.overrideWithValue(authRepository),
      ],
      child: MaterialApp(
        theme: buildAsgTheme(),
        home: MediaQuery(
          data: MediaQueryData(
            textScaler: TextScaler.linear(textScale),
            viewInsets: viewInsets,
          ),
          child: child,
        ),
      ),
    );
  }

  group('M12.13-R01 Login & Register institutional parity', () {
    testWidgets(
      'LoginScreen shows two-panel layout with login.jpg on wide viewport and compact card on narrow viewport',
      (tester) async {
        // Wide viewport: 1205x753 @ 1.0x
        await tester.binding.setSurfaceSize(const Size(1205, 753));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(wrapWithApp(const LoginScreen()));
        await tester.pumpAndSettle();

        expect(
          find.text(
            '“Las empresas que lideran con propósito lideran el mercado.”',
          ),
          findsOneWidget,
        );
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Image &&
                w.image is AssetImage &&
                (w.image as AssetImage).assetName == 'assets/images/login.jpg',
          ),
          findsOneWidget,
        );
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Image &&
                w.image is AssetImage &&
                (w.image as AssetImage).assetName ==
                    'assets/images/logo_white.png',
          ),
          findsOneWidget,
        );
        expect(find.text('MetricASG'), findsOneWidget);
        expect(
          find.text('Accede para evaluar y comprender tu nivel de madurez.'),
          findsOneWidget,
        );
        expect(find.text('o'), findsOneWidget);
        expect(find.text('¿No tienes cuenta?'), findsOneWidget);
        expect(find.text('Regístrate'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Compact viewport: 390x844 @ 1.0x (no photo panel)
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpWidget(wrapWithApp(const LoginScreen()));
        await tester.pumpAndSettle();

        expect(
          find.text(
            '“Las empresas que lideran con propósito lideran el mercado.”',
          ),
          findsNothing,
        );
        expect(find.text('MetricASG'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'LoginScreen prevents duplicate submit via button or keyboard while request is in flight',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final completer = Completer<LoginResult>();
        final repo = _RecordingAuthRepository(loginCompleter: completer);

        await tester.pumpWidget(
          wrapWithApp(const LoginScreen(), authRepository: repo),
        );
        await tester.pumpAndSettle();

        final emailInput = find.descendant(
          of: find.widgetWithText(AsgTextField, 'Correo electrónico'),
          matching: find.byType(TextFormField),
        );
        final passwordInput = find.descendant(
          of: find.widgetWithText(AsgTextField, 'Contraseña'),
          matching: find.byType(TextFormField),
        );

        await tester.enterText(emailInput, 'usuario@empresa.com');
        await tester.enterText(passwordInput, 'Password1!');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();

        if (AppEnv.isConfigured) {
          expect(repo.loginCalls, 1);

          // Second keyboard submit while in-flight must be ignored
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
          expect(repo.loginCalls, 1);

          // Complete pending future cleanly
          completer.completeError(Exception('stop'));
          await tester.pumpAndSettle();
        } else {
          expect(
            find.text(AppEnv.configurationError!),
            findsAtLeastNWidgets(1),
          );
          expect(repo.loginCalls, 0);
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'RegisterScreen preserves all 7 fields, validations, independent visibility toggles, and two-column name row on wide viewports',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(753, 1205));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(wrapWithApp(const RegisterScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Únete a MetricASG'), findsOneWidget);
        expect(
          find.text('Completa tu información personal para crear tu cuenta.'),
          findsOneWidget,
        );
        expect(find.text('Nombre *'), findsOneWidget);
        expect(find.text('Apellidos *'), findsOneWidget);
        expect(find.text('Puesto *'), findsOneWidget);
        expect(find.text('Correo electrónico *'), findsOneWidget);
        expect(find.text('Teléfono *'), findsOneWidget);
        expect(find.text('Contraseña *'), findsOneWidget);
        expect(find.text('Confirmar contraseña *'), findsOneWidget);

        // Nombre & Apellidos are side-by-side at 753 dp
        final nameRect = tester.getRect(
          find.widgetWithText(AsgTextField, 'Nombre *'),
        );
        final lastnameRect = tester.getRect(
          find.widgetWithText(AsgTextField, 'Apellidos *'),
        );
        expect((nameRect.top - lastnameRect.top).abs(), lessThan(4));

        // Independent password visibility toggles
        final toggles = find.byTooltip('Mostrar contraseña');
        expect(toggles, findsNWidgets(2));
        await tester.ensureVisible(toggles.first);
        await tester.tap(toggles.first);
        await tester.pump();
        expect(find.byTooltip('Ocultar contraseña'), findsOneWidget);
        expect(find.byTooltip('Mostrar contraseña'), findsOneWidget);

        // Validation rules preserved
        await tester.ensureVisible(
          find.widgetWithText(FilledButton, 'Crear cuenta'),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Crear cuenta'));
        await tester.pump();
        expect(
          find.text('Nombre debe tener al menos 2 caracteres.'),
          findsOneWidget,
        );
        expect(
          find.text('La contraseña debe tener entre 8 y 72 caracteres.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    const viewports = <Size>[
      Size(320, 640),
      Size(390, 844),
      Size(753, 1205),
      Size(1205, 753),
      Size(640, 320),
    ];
    const scales = <double>[1.0, 1.3, 2.0];

    for (final size in viewports) {
      for (final scale in scales) {
        testWidgets(
          'LoginScreen & RegisterScreen render without overflow at ${size.width.toInt()}x${size.height.toInt()} (${scale}x)',
          (tester) async {
            await tester.binding.setSurfaceSize(size);
            addTearDown(() => tester.binding.setSurfaceSize(null));

            await tester.pumpWidget(
              wrapWithApp(const LoginScreen(), textScale: scale),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            await tester.pumpWidget(
              wrapWithApp(const RegisterScreen(), textScale: scale),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets(
      'RegisterScreen handles open software keyboard insets at 320 dp without overflow',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          wrapWithApp(
            const RegisterScreen(),
            textScale: 1.3,
            viewInsets: const EdgeInsets.only(bottom: 260),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
