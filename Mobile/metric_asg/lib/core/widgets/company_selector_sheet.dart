import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/asg_tokens.dart';
import '../../features/company/presentation/company_screen.dart';
import '../session/company_context.dart';

Future<void> showCompanySelectorSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: AsgColors.surfaceDefault,
    builder: (context) => const _CompanySelectorSheet(),
  );
}

class _CompanySelectorSheet extends ConsumerWidget {
  const _CompanySelectorSheet();

  Future<void> _openCreateCompany(BuildContext context, WidgetRef ref) async {
    final createdCompanyId = await showDialog<int>(
      context: context,
      builder: (_) => const CreateCompanyDialog(),
    );
    if (createdCompanyId != null) {
      await ref
          .read(companyContextProvider.notifier)
          .loadMemberships(preferredCompanyId: createdCompanyId);
      if (context.mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  Future<void> _openAcceptInvitation(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final joinedCompanyId = await showDialog<int>(
      context: context,
      builder: (_) => const AcceptInvitationDialog(),
    );
    if (joinedCompanyId != null) {
      await ref
          .read(companyContextProvider.notifier)
          .loadMemberships(preferredCompanyId: joinedCompanyId);
      if (context.mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final companyState = ref.watch(companyContextProvider);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AsgSpacing.lg,
          0,
          AsgSpacing.lg,
          AsgSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Seleccionar empresa',
              style: TextStyle(
                color: AsgColors.brandPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AsgSpacing.sm),
            if (companyState.lockedByEvaluation)
              Container(
                padding: const EdgeInsets.all(AsgSpacing.md),
                decoration: BoxDecoration(
                  color: AsgColors.warningSurface,
                  borderRadius: BorderRadius.circular(AsgRadii.sm),
                ),
                child: const Text(
                  'Finaliza o sal de la evaluación activa antes de cambiar de empresa.',
                  style: TextStyle(
                    color: AsgColors.warning,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            else ...[
              if (companyState.memberships.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AsgSpacing.md),
                  child: Text(
                    'Todavía no perteneces a ninguna empresa activa.',
                    style: TextStyle(color: AsgColors.textMuted),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: companyState.memberships.length,
                    separatorBuilder:
                        (_, __) => const SizedBox(height: AsgSpacing.sm),
                    itemBuilder: (context, index) {
                      final item = companyState.memberships[index];
                      final selected =
                          item.companyId == companyState.selectedCompanyId;

                      return Material(
                        color:
                            selected
                                ? AsgColors.surfaceBlue
                                : AsgColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(AsgRadii.card),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(AsgRadii.card),
                          onTap: () async {
                            await ref
                                .read(companyContextProvider.notifier)
                                .selectCompany(item.companyId);
                            if (context.mounted) {
                              Navigator.of(context).pop();
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(AsgSpacing.md),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.business_rounded,
                                  color:
                                      selected
                                          ? AsgColors.brandPrimary
                                          : AsgColors.textMuted,
                                ),
                                const SizedBox(width: AsgSpacing.md),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.companyName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AsgColors.textPrimary,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 15,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        item.role.label,
                                        style: const TextStyle(
                                          color: AsgColors.textMuted,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (selected)
                                  const Icon(
                                    Icons.check_circle_rounded,
                                    color: AsgColors.brandPrimary,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: AsgSpacing.md),
              const Divider(height: 1),
              const SizedBox(height: AsgSpacing.md),
              Wrap(
                spacing: AsgSpacing.sm,
                runSpacing: AsgSpacing.sm,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _openCreateCompany(context, ref),
                    icon: const Icon(Icons.add_business_outlined, size: 18),
                    label: const Text('Crear empresa'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _openAcceptInvitation(context, ref),
                    icon: const Icon(Icons.mark_email_read_outlined, size: 18),
                    label: const Text('Ingresar invitación'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
