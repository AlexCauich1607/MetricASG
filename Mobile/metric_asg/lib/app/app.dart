import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/session/auth_state.dart';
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

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);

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
