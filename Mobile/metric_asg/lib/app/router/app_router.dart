import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/asg_tokens.dart';
import '../../core/session/auth_state.dart';
import '../../features/analysis/presentation/analysis_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/profile_screen.dart';
import '../../features/auth/presentation/register_screen.dart';
import '../../features/company/presentation/company_screen.dart';
import '../../features/dashboard/presentation/dashboard_screen.dart';
import '../../features/evaluation/presentation/evaluation_screen.dart';
import '../../features/improvement/presentation/improvement_screen.dart';
import '../../features/notifications/presentation/notifications_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final authNotifier = ValueNotifier<AuthState>(ref.read(authStateProvider));
  ref.listen<AuthState>(authStateProvider, (_, next) {
    authNotifier.value = next;
  });
  ref.onDispose(authNotifier.dispose);

  return GoRouter(
    initialLocation: '/home',
    refreshListenable: authNotifier,
    redirect: (context, state) {
      final auth = ref.read(authStateProvider);
      final location = state.matchedLocation;

      if (auth.status == AuthStatus.initializing) {
        return location == '/splash' ? null : '/splash';
      }

      if (!auth.isAuthenticated) {
        return (location == '/login' || location == '/register')
            ? null
            : '/login';
      }

      if (location == '/login' ||
          location == '/register' ||
          location == '/splash') {
        return '/home';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const _SplashScreen(),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return _MainShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/company',
                builder: (context, state) => const CompanyScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/analysis',
                builder: (context, state) => const AnalysisScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/improvement',
                builder: (context, state) {
                  final tabParam = state.uri.queryParameters['tab'];
                  final evalParam = int.tryParse(
                    state.uri.queryParameters['evaluationId'] ?? '',
                  );
                  final initialTab = switch (tabParam) {
                    'plan' => ImprovementInitialTab.plan,
                    'recommendations' => ImprovementInitialTab.recommendations,
                    _ => ImprovementInitialTab.recommendations,
                  };
                  return ImprovementScreen(
                    initialTab: initialTab,
                    initialEvaluationId: evalParam,
                  );
                },
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/evaluation',
        builder: (context, state) => const EvaluationScreen(),
      ),
      GoRoute(
        path: '/profile',
        builder: (context, state) => const ProfileScreen(),
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationsScreen(),
      ),
    ],
  );
});

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

/// Configuración adaptativa calculada para el shell de navegación principal.
class AsgShellNavigationConfig {
  const AsgShellNavigationConfig({
    required this.screenSize,
    required this.useRail,
    required this.extendRail,
    required this.railMinWidth,
    required this.navBarHeight,
  });

  final AsgScreenSize screenSize;
  final bool useRail;
  final bool extendRail;
  final double railMinWidth;
  final double navBarHeight;
}

/// Resuelve el modo de navegación del shell principal usando
/// [AsgBreakpoints.classify] y las restricciones reales de ancho útil,
/// márgenes horizontales y escala tipográfica.
AsgShellNavigationConfig resolveShellNavigationConfig({
  required double viewportWidth,
  required double horizontalInsets,
  required double textScale,
}) {
  final effectiveWidth = math.max(0.0, viewportWidth - horizontalInsets);
  final screenSize = AsgBreakpoints.classify(effectiveWidth);
  final useRail =
      screenSize == AsgScreenSize.expanded || screenSize == AsgScreenSize.large;

  final remainingWithExtendedRail =
      effectiveWidth - AsgBreakpoints.navRailExtendedWidth - 1.0;
  final extendRail =
      screenSize == AsgScreenSize.large &&
      textScale <= 1.35 &&
      remainingWithExtendedRail >= AsgBreakpoints.maxEvaluationWidth &&
      (remainingWithExtendedRail / math.max(1.0, textScale)) >= 720.0;

  final railMinWidth =
      textScale > 1.35 ? 104.0 : AsgBreakpoints.navRailCompactWidth;
  final navBarHeight =
      textScale > 1.25
          ? math.max(AsgBreakpoints.navBarBaseHeight, 54.0 + 14.0 * textScale)
          : AsgBreakpoints.navBarBaseHeight;

  return AsgShellNavigationConfig(
    screenSize: screenSize,
    useRail: useRail,
    extendRail: extendRail,
    railMinWidth: railMinWidth,
    navBarHeight: navBarHeight,
  );
}

class _MainShell extends StatefulWidget {
  const _MainShell({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  State<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<_MainShell> {
  // Mantiene la identidad del subárbol de navegación al transicionar entre
  // NavigationBar y NavigationRail evitando reinicializar estado o pantallas.
  final GlobalKey _navigationShellKey = GlobalKey();

  void _onSelect(int index) {
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final horizontalInsets = MediaQuery.paddingOf(context).horizontal;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final bodyContent = KeyedSubtree(
      key: _navigationShellKey,
      child: widget.navigationShell,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth =
            constraints.hasBoundedWidth
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
        final config = resolveShellNavigationConfig(
          viewportWidth: availableWidth,
          horizontalInsets: horizontalInsets,
          textScale: textScale,
        );

        return Scaffold(
          body: Row(
            children: [
              if (config.useRail) ...[
                SafeArea(
                  right: false,
                  bottom: false,
                  child: LayoutBuilder(
                    builder: (context, railConstraints) {
                      return SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: railConstraints.maxHeight,
                          ),
                          child: IntrinsicHeight(
                            child: NavigationRail(
                              selectedIndex:
                                  widget.navigationShell.currentIndex,
                              onDestinationSelected: _onSelect,
                              extended: config.extendRail,
                              minWidth: config.railMinWidth,
                              minExtendedWidth:
                                  AsgBreakpoints.navRailExtendedWidth,
                              labelType:
                                  config.extendRail
                                      ? NavigationRailLabelType.none
                                      : NavigationRailLabelType.all,
                              destinations: const [
                                NavigationRailDestination(
                                  icon: Icon(Icons.home_outlined),
                                  selectedIcon: Icon(Icons.home_rounded),
                                  label: Text('Inicio'),
                                ),
                                NavigationRailDestination(
                                  icon: Icon(Icons.apartment_outlined),
                                  selectedIcon: Icon(Icons.apartment_rounded),
                                  label: Text('Empresa'),
                                ),
                                NavigationRailDestination(
                                  icon: Icon(Icons.analytics_outlined),
                                  selectedIcon: Icon(Icons.analytics_rounded),
                                  label: Text('Análisis'),
                                ),
                                NavigationRailDestination(
                                  icon: Icon(Icons.checklist_rtl_outlined),
                                  selectedIcon: Icon(
                                    Icons.checklist_rtl_rounded,
                                  ),
                                  label: Text('Mejora'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const VerticalDivider(width: 1, thickness: 1),
              ],
              Expanded(child: bodyContent),
            ],
          ),
          bottomNavigationBar:
              config.useRail
                  ? null
                  : NavigationBar(
                    height: config.navBarHeight,
                    selectedIndex: widget.navigationShell.currentIndex,
                    onDestinationSelected: _onSelect,
                    destinations: const [
                      NavigationDestination(
                        icon: Icon(Icons.home_outlined),
                        selectedIcon: Icon(Icons.home_rounded),
                        label: 'Inicio',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.apartment_outlined),
                        selectedIcon: Icon(Icons.apartment_rounded),
                        label: 'Empresa',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.analytics_outlined),
                        selectedIcon: Icon(Icons.analytics_rounded),
                        label: 'Análisis',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.checklist_rtl_outlined),
                        selectedIcon: Icon(Icons.checklist_rtl_rounded),
                        label: 'Mejora',
                      ),
                    ],
                  ),
        );
      },
    );
  }
}
