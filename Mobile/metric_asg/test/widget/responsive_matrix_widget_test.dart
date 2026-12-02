import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/features/analysis/data/analysis_repository.dart';
import 'package:metric_asg/features/analysis/models/evaluation_result.dart';
import 'package:metric_asg/features/analysis/presentation/analysis_screen.dart';
import 'package:metric_asg/features/auth/data/auth_repository.dart';
import 'package:metric_asg/features/auth/models/auth_models.dart';
import 'package:metric_asg/features/auth/presentation/login_screen.dart';
import 'package:metric_asg/features/auth/presentation/profile_screen.dart';
import 'package:metric_asg/features/company/data/company_repository.dart';
import 'package:metric_asg/features/company/models/company_models.dart';
import 'package:metric_asg/features/company/presentation/company_screen.dart';
import 'package:metric_asg/features/dashboard/data/dashboard_repository.dart';
import 'package:metric_asg/features/dashboard/presentation/dashboard_screen.dart';
import 'package:metric_asg/features/notifications/data/notifications_provider.dart';
import 'package:metric_asg/features/notifications/presentation/notifications_screen.dart';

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

  const widths = [320.0, 360.0, 390.0, 430.0, 600.0, 753.0, 1205.0];

  final membership = UserCompanyMembership(
    membershipId: 1,
    companyId: 10,
    companyName: 'Plenumsoft Organización de Sostenibilidad',
    role: CompanyRole.companyAdmin,
    joinedAt: DateTime(2026, 1, 1),
  );

  const userSummary = StoredUserSummary(
    id: 1,
    name: 'Alex',
    email: 'alex@empresa.com',
    role: 'user',
  );

  for (final width in widths) {
    testWidgets(
      'Dashboard, Company, Analysis, Profile, and Notifications render cleanly at ${width.toInt()} dp with 1.3x text scale',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final result = EvaluationResult.fromJson(fixtureLatestResultsJson);

        Widget wrapWithScope(Widget child) {
          return ProviderScope(
            key: ValueKey('resp_${child.runtimeType}_$width'),
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: userSummary,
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
              dashboardProvider.overrideWith(
                (ref) async => DashboardData(
                  companyId: 10,
                  companyName: membership.companyName,
                  role: CompanyRole.companyAdmin,
                  companyDetail: const CompanyDetail(
                    id: 10,
                    name: 'Plenumsoft',
                    active: true,
                    biannualEvaluation: false,
                  ),
                  latestResult: result,
                  availability: const EvaluationAvailability(
                    canStart: true,
                    actionLabel: 'Realizar autodiagnóstico',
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
              latestAnalysisResultProvider.overrideWith((ref) async => result),
              historicalDashboardProvider.overrideWith((ref) async => const []),
              evaluationEvidencesReadOnlyProvider(
                42,
              ).overrideWith((ref) async => const []),
              userProfileProvider.overrideWith(
                (ref) async => const UserProfile(
                  id: 1,
                  name: 'Alex',
                  lastname: 'Cauich',
                  position: 'Responsable ASG',
                  email: 'alex@empresa.com',
                  role: 'user',
                  active: true,
                ),
              ),
              unreadNotificationsCountProvider.overrideWith((ref) async => 2),
              notificationCenterProvider.overrideWith((ref) async => const []),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
                child: child,
              ),
            ),
          );
        }

        for (final screen in const [
          DashboardScreen(),
          CompanyScreen(),
          AnalysisScreen(),
          ProfileScreen(),
          NotificationsScreen(),
        ]) {
          await tester.pumpWidget(wrapWithScope(screen));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  }

  testWidgets('LoginScreen handles open software keyboard insets at 320 dp', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
        ],
        child: MaterialApp(
          theme: buildAsgTheme(),
          home: const MediaQuery(
            data: MediaQueryData(
              viewInsets: EdgeInsets.only(bottom: 260),
              textScaler: TextScaler.linear(1.2),
            ),
            child: LoginScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
