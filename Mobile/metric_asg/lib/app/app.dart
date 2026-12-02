import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/session/auth_state.dart';
import '../core/session/company_context.dart';
import '../features/evidence/data/camera_recovery_coordinator.dart';
import 'router/app_router.dart';
import 'theme/asg_theme.dart';

class MetricAsgApp extends ConsumerStatefulWidget {
  const MetricAsgApp({super.key});

  @override
  ConsumerState<MetricAsgApp> createState() => _MetricAsgAppState();
}

class _MetricAsgAppState extends ConsumerState<MetricAsgApp> {
  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(authStateProvider.notifier).restoreSession(),
    );
  }

  Future<void> _checkPendingCameraResume() async {
    final shouldResume =
        await ref
            .read(cameraRecoveryCoordinatorProvider)
            .prepareColdStartEvaluationResume();
    if (!shouldResume || !mounted) return;
    final router = ref.read(appRouterProvider);
    final currentPath = router.routeInformationProvider.value.uri.path;
    if (currentPath != '/evaluation') {
      router.push('/evaluation');
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);

    ref.listen<AuthState>(authStateProvider, (previous, next) {
      if (next.isAuthenticated && !ref.read(companyContextProvider).loading) {
        Future.microtask(_checkPendingCameraResume);
      }
    });

    ref.listen<CompanyContextState>(companyContextProvider, (previous, next) {
      if (!next.loading && ref.read(authStateProvider).isAuthenticated) {
        Future.microtask(_checkPendingCameraResume);
      }
    });

    return MaterialApp.router(
      title: 'MetricASG',
      debugShowCheckedModeBanner: false,
      theme: buildAsgTheme(),
      routerConfig: router,
      locale: const Locale('es', 'MX'),
      supportedLocales: const [
        Locale('es', 'MX'),
        Locale('es', 'ES'),
        Locale('es'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
