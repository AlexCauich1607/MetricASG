import 'package:flutter/material.dart';

import '../../app/theme/asg_tokens.dart';
import 'asg_design_system.dart';

/// Tarjeta contextual institucional de empresa activa y periodo evaluado.
///
/// Muestra la organización seleccionada y, cuando existe una evaluación
/// completada, presenta el periodo evaluado en una superficie azul suave
/// institucional. Se adapta de dos regiones horizontales a apilamiento
/// vertical según el ancho efectivo disponible y la escala tipográfica.
class AsgCompanyContextCard extends StatelessWidget {
  const AsgCompanyContextCard({
    super.key,
    required this.companyName,
    this.evaluatedPeriod,
  });

  final String companyName;
  final String? evaluatedPeriod;

  @override
  Widget build(BuildContext context) {
    final cleanPeriod = evaluatedPeriod?.trim();
    final hasPeriod = cleanPeriod != null && cleanPeriod.isNotEmpty;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final identityRegion = Padding(
      padding: const EdgeInsets.all(AsgSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AsgIconTile(
            icon: Icons.apartment_rounded,
            color: AsgColors.brandPrimary,
            backgroundColor: AsgColors.surfaceBlue,
            containerSize: 44,
            iconSize: 22,
          ),
          const SizedBox(width: AsgSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Empresa activa',
                  style: TextStyle(
                    color: AsgColors.textMuted,
                    fontSize: AsgTypography.metadataSize,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  companyName,
                  softWrap: true,
                  style: const TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: AsgTypography.sectionSize,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 6),
                const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.check_circle_rounded,
                        size: 14,
                        color: AsgColors.actionSuccess,
                      ),
                    ),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Contexto empresarial seleccionado',
                        softWrap: true,
                        style: TextStyle(
                          color: AsgColors.actionSuccess,
                          fontSize: AsgTypography.metadataSize,
                          fontWeight: FontWeight.w500,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final periodRegion =
        hasPeriod
            ? Container(
              padding: const EdgeInsets.all(AsgSpacing.lg),
              decoration: BoxDecoration(
                color: AsgColors.surfaceTintBlue,
                borderRadius: BorderRadius.circular(AsgRadii.sm),
                border: Border.all(color: AsgColors.borderBlueSubtle),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AsgIconTile(
                    icon: Icons.date_range_rounded,
                    color: AsgColors.brandPrimary,
                    backgroundColor: AsgColors.surfaceBlue,
                    surfaceColor: AsgColors.surfaceTintBlue,
                    containerSize: 44,
                    iconSize: 22,
                  ),
                  const SizedBox(width: AsgSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Periodo evaluado',
                          style: TextStyle(
                            color: AsgColors.textMuted,
                            fontSize: AsgTypography.metadataSize,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          cleanPeriod,
                          softWrap: true,
                          style: const TextStyle(
                            color: AsgColors.brandPrimary,
                            fontSize: AsgTypography.sectionSize,
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Última evaluación empresarial',
                          softWrap: true,
                          style: AsgTypography.bodySecondary,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
            : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (periodRegion == null) {
              return identityRegion;
            }
            final showSideBySide =
                constraints.maxWidth >= 540 && textScale <= 1.5;
            if (showSideBySide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: identityRegion),
                  const SizedBox(width: AsgSpacing.lg),
                  Expanded(child: periodRegion),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                identityRegion,
                const SizedBox(height: AsgSpacing.md),
                periodRegion,
              ],
            );
          },
        ),
      ),
    );
  }
}
