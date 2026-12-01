import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/asg_tokens.dart';
import '../../features/notifications/data/notifications_provider.dart';
import '../session/company_context.dart';
import 'company_selector_sheet.dart';

class AsgAppBar extends ConsumerWidget implements PreferredSizeWidget {
  const AsgAppBar({super.key, this.title});

  final String? title;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final companyState = ref.watch(companyContextProvider);
    final unreadCount =
        ref.watch(unreadNotificationsCountProvider).valueOrNull ?? 0;
    final membership = companyState.selectedMembership;

    return AppBar(
      titleSpacing: AsgSpacing.md,
      title: Row(
        children: [
          Image.asset(
            'assets/images/logo_nav.png',
            height: 26,
            semanticLabel: 'MetricASG',
            errorBuilder:
                (_, __, ___) => const Icon(
                  Icons.eco_rounded,
                  color: AsgColors.brandPrimary,
                ),
          ),
          const SizedBox(width: AsgSpacing.sm),
          Expanded(
            child: Semantics(
              button: true,
              label:
                  membership != null
                      ? 'Empresa activa ${membership.companyName}, rol ${membership.role.label}. Toca para cambiar.'
                      : 'Seleccionar empresa',
              child: InkWell(
                borderRadius: BorderRadius.circular(AsgRadii.pill),
                onTap:
                    companyState.lockedByEvaluation
                        ? null
                        : () => showCompanySelectorSheet(context),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AsgSpacing.md,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AsgColors.surfaceBlue,
                    borderRadius: BorderRadius.circular(AsgRadii.pill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.apartment_rounded,
                        size: 16,
                        color: AsgColors.brandPrimary,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          membership?.companyName ??
                              (companyState.loading
                                  ? 'Cargando...'
                                  : 'Sin empresa'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AsgColors.brandPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: AsgColors.brandPrimary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Notificaciones',
          onPressed: () => context.push('/notifications'),
          icon: Badge(
            isLabelVisible: unreadCount > 0,
            label: Text(unreadCount > 99 ? '99+' : '$unreadCount'),
            child: const Icon(Icons.notifications_outlined),
          ),
        ),
        IconButton(
          tooltip: 'Mi perfil',
          onPressed: () => context.push('/profile'),
          icon: const Icon(Icons.person_outline_rounded),
        ),
      ],
    );
  }
}
