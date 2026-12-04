import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/asg_tokens.dart';
import '../../../../core/session/company_context.dart';
import '../../../../core/widgets/asg_design_system.dart';
import '../../../company/models/company_models.dart';

/// Tarjeta contextual independiente de planificación del próximo autodiagnóstico.
///
/// Preserva estrictamente las reglas y etiquetas de [EvaluationAvailability] y
/// los permisos por rol empresarial.
class DashboardScheduleCard extends StatelessWidget {
  const DashboardScheduleCard({
    super.key,
    required this.companyDetail,
    required this.role,
    required this.availability,
    required this.onStartEvaluation,
  });

  final CompanyDetail? companyDetail;
  final CompanyRole role;
  final EvaluationAvailability availability;
  final VoidCallback onStartEvaluation;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final nextEvaluation = companyDetail?.nextEvaluation;
    final String dateDisplay;
    if (companyDetail == null) {
      dateDisplay = 'Fecha no disponible';
    } else if (nextEvaluation != null) {
      dateDisplay = DateFormat('dd/MM/yyyy').format(nextEvaluation);
    } else {
      dateDisplay = 'No programado';
    }

    final bool isAvailable = availability.canStart;
    final String statusLabel;
    if (isAvailable) {
      statusLabel = 'Disponible';
    } else if (role == CompanyRole.auditor) {
      statusLabel = 'Solo lectura';
    } else {
      statusLabel = 'No disponible';
    }

    final String helperMessage;
    if (availability.unavailableReason != null &&
        availability.unavailableReason!.trim().isNotEmpty) {
      helperMessage = availability.unavailableReason!;
    } else if (role == CompanyRole.collaborator) {
      helperMessage =
          'Puedes preparar tu borrador, pero no enviar la evaluación.';
    } else {
      helperMessage = 'Puedes iniciar el autodiagnóstico de tu empresa.';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final showCalendarIcon =
                constraints.maxWidth >= 230 && textScale <= 1.65;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AsgIconTile(
                      icon: Icons.event_available_outlined,
                      color: AsgColors.brandPrimary,
                      backgroundColor: AsgColors.surfaceBlue,
                      containerSize: 44,
                      iconSize: 22,
                    ),
                    SizedBox(width: AsgSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Próximo autodiagnóstico',
                            softWrap: true,
                            style: TextStyle(
                              color: AsgColors.brandPrimary,
                              fontSize: AsgTypography.sectionSize,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Planificación del ciclo de evaluación',
                            softWrap: true,
                            style: AsgTypography.bodySecondary,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AsgSpacing.lg),
                Container(
                  padding: const EdgeInsets.all(AsgSpacing.lg),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        AsgColors.surfaceTintBlue,
                        AsgColors.surfaceBlue,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(AsgRadii.card),
                    border: Border.all(color: AsgColors.borderBlueSubtle),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'Fecha programada',
                              style: TextStyle(
                                color: AsgColors.textMuted,
                                fontSize: AsgTypography.metadataSize,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              dateDisplay,
                              softWrap: true,
                              style: const TextStyle(
                                color: AsgColors.brandPrimary,
                                fontSize: AsgTypography.titleCompactSize,
                                fontWeight: FontWeight.w700,
                                height: 1.2,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (showCalendarIcon) ...[
                        const SizedBox(width: AsgSpacing.md),
                        ExcludeSemantics(
                          child: Icon(
                            Icons.calendar_month_outlined,
                            size: 36,
                            color: AsgColors.brandPrimary.withValues(
                              alpha: 0.45,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AsgSpacing.md),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _ScheduleStatusPill(
                    label: statusLabel,
                    available: isAvailable,
                  ),
                ),
                const SizedBox(height: AsgSpacing.sm),
                Text(
                  helperMessage,
                  softWrap: true,
                  style: AsgTypography.bodySecondary,
                ),
                const SizedBox(height: AsgSpacing.lg),
                const Divider(height: 1),
                const SizedBox(height: AsgSpacing.md),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    disabledBackgroundColor: AsgColors.trackBackground,
                    disabledForegroundColor: AsgColors.textMuted,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AsgSpacing.lg,
                      vertical: AsgSpacing.md,
                    ),
                  ),
                  onPressed: isAvailable ? onStartEvaluation : null,
                  icon: Icon(
                    isAvailable
                        ? Icons.fact_check_outlined
                        : Icons.lock_outline_rounded,
                    size: 18,
                  ),
                  label: Text(
                    availability.actionLabel,
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ScheduleStatusPill extends StatelessWidget {
  const _ScheduleStatusPill({required this.label, required this.available});

  final String label;
  final bool available;

  @override
  Widget build(BuildContext context) {
    final background =
        available ? AsgColors.eyebrowSurface : AsgColors.warningSurface;
    final border =
        available ? AsgColors.eyebrowBorder : AsgColors.warningBorder;
    final foreground = available ? AsgColors.actionSuccess : AsgColors.warning;
    final icon =
        available ? Icons.check_circle_rounded : Icons.info_outline_rounded;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AsgRadii.pill),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(child: Icon(icon, size: 14, color: foreground)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              softWrap: true,
              style: TextStyle(
                color: foreground,
                fontSize: AsgTypography.metadataSize,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
