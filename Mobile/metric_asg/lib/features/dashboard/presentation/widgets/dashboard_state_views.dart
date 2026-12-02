import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/asg_tokens.dart';
import '../../../../core/session/company_context.dart';
import '../../../../core/widgets/asg_design_system.dart';
import '../../../company/models/company_models.dart';

/// Estado institucional cuando el usuario aún no tiene membresías empresariales.
///
/// Reutiliza los textos verificados en Angular y conserva los flujos existentes
/// de creación de empresa y aceptación de invitación.
class DashboardNoCompaniesView extends StatelessWidget {
  const DashboardNoCompaniesView({
    super.key,
    required this.onCreateCompany,
    required this.onAcceptInvitation,
    this.disabled = false,
  });

  final VoidCallback onCreateCompany;
  final VoidCallback onAcceptInvitation;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final createCard = _OnboardingActionCard(
      icon: Icons.add_business_outlined,
      iconColor: AsgColors.brandPrimary,
      iconBackground: AsgColors.surfaceBlue,
      title: 'Crear una empresa',
      description:
          'Registra tu organización y comienza a gestionar sus evaluaciones ASG.',
      benefits: const [
        'Configura tu organización',
        'Gestiona sus integrantes',
        'Realiza evaluaciones ASG',
      ],
      action: FilledButton(
        onPressed: disabled ? null : onCreateCompany,
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(
            horizontal: AsgSpacing.lg,
            vertical: AsgSpacing.md,
          ),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: Text('Crear empresa')),
            SizedBox(width: AsgSpacing.sm),
            Icon(Icons.arrow_forward_rounded, size: 18),
          ],
        ),
      ),
    );

    final invitationCard = _OnboardingActionCard(
      icon: Icons.mark_email_read_outlined,
      iconColor: AsgColors.actionSuccess,
      iconBackground: AsgColors.eyebrowSurface,
      title: 'Aceptar una invitación',
      description:
          'Incorpórate a una organización existente mediante tu token de acceso.',
      helperNote: 'Utiliza el token que recibiste de tu organización.',
      action: FilledButton.icon(
        onPressed: disabled ? null : onAcceptInvitation,
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(
            horizontal: AsgSpacing.lg,
            vertical: AsgSpacing.md,
          ),
        ),
        icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
        label: const Text('Aceptar invitación', textAlign: TextAlign.center),
      ),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final twoColumns = constraints.maxWidth >= 620 && textScale <= 1.5;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AsgIconTile(
                      icon: Icons.apartment_rounded,
                      color: AsgColors.actionSuccess,
                      backgroundColor: AsgColors.eyebrowSurface,
                      containerSize: 44,
                      iconSize: 22,
                    ),
                    SizedBox(width: AsgSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Configura tu primera empresa',
                            softWrap: true,
                            style: TextStyle(
                              color: AsgColors.brandPrimary,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Selecciona cómo deseas comenzar a utilizar MetricASG.',
                            softWrap: true,
                            style: AsgTypography.bodySecondary,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AsgSpacing.lg),
                if (twoColumns)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: createCard),
                        const SizedBox(width: AsgSpacing.lg),
                        Expanded(child: invitationCard),
                      ],
                    ),
                  )
                else ...[
                  createCard,
                  const SizedBox(height: AsgSpacing.lg),
                  invitationCard,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _OnboardingActionCard extends StatelessWidget {
  const _OnboardingActionCard({
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    required this.title,
    required this.description,
    required this.action,
    this.benefits = const [],
    this.helperNote,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBackground;
  final String title;
  final String description;
  final List<String> benefits;
  final String? helperNote;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AsgSpacing.lg),
      decoration: BoxDecoration(
        color: AsgColors.surfaceTintBlue,
        borderRadius: BorderRadius.circular(AsgRadii.card),
        border: Border.all(color: AsgColors.borderBlueSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              AsgIconTile(
                icon: icon,
                color: iconColor,
                backgroundColor: iconBackground,
                surfaceColor: AsgColors.surfaceTintBlue,
                containerSize: 44,
                iconSize: 22,
              ),
              const SizedBox(height: AsgSpacing.md),
              Text(
                title,
                softWrap: true,
                style: const TextStyle(
                  color: AsgColors.brandPrimary,
                  fontSize: AsgTypography.sectionSize,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: AsgSpacing.sm),
              Text(
                description,
                softWrap: true,
                style: AsgTypography.bodySecondary,
              ),
              if (benefits.isNotEmpty) ...[
                const SizedBox(height: AsgSpacing.md),
                for (final benefit in benefits)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AsgSpacing.sm),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.check_circle_rounded,
                            size: 16,
                            color: AsgColors.actionSuccess,
                          ),
                        ),
                        const SizedBox(width: AsgSpacing.sm),
                        Expanded(
                          child: Text(
                            benefit,
                            softWrap: true,
                            style: const TextStyle(
                              color: AsgColors.textPrimary,
                              fontSize: AsgTypography.bodySecondarySize,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              if (helperNote != null) ...[
                const SizedBox(height: AsgSpacing.md),
                Text(
                  helperNote!,
                  softWrap: true,
                  style: AsgTypography.bodySecondary,
                ),
              ],
            ],
          ),
          const SizedBox(height: AsgSpacing.lg),
          action,
        ],
      ),
    );
  }
}

/// Estado institucional cuando la empresa seleccionada aún no cuenta con
/// evaluaciones ASG completadas.
///
/// No presenta puntuaciones ficticias ni ceros inventados y conserva las
/// acciones de autodiagnóstico según [EvaluationAvailability].
class DashboardNoResultsView extends StatelessWidget {
  const DashboardNoResultsView({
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
    final formattedNextDate =
        nextEvaluation != null
            ? DateFormat('dd/MM/yyyy').format(nextEvaluation)
            : null;

    final String actionHint;
    if (availability.unavailableReason != null &&
        availability.unavailableReason!.trim().isNotEmpty) {
      actionHint = availability.unavailableReason!;
    } else if (role == CompanyRole.collaborator) {
      actionHint = 'Puedes preparar tu borrador, pero no enviar la evaluación.';
    } else {
      actionHint = 'Comienza a conocer el desempeño ASG de tu empresa.';
    }

    const benefitItems = [
      (
        icon: Icons.bar_chart_rounded,
        title: 'Indicadores ASG',
        description: 'Conoce el desempeño por ámbito.',
      ),
      (
        icon: Icons.speed_rounded,
        title: 'Nivel de madurez',
        description: 'Identifica el nivel de tu organización.',
      ),
      (
        icon: Icons.trending_up_rounded,
        title: 'Seguimiento',
        description: 'Identifica oportunidades de mejora.',
      ),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final threeColumns =
                constraints.maxWidth >= 580 && textScale <= 1.4;
            final inlineFooter =
                constraints.maxWidth >= 560 && textScale <= 1.4;

            final actionButton = FilledButton.icon(
              style: FilledButton.styleFrom(
                disabledBackgroundColor: AsgColors.trackBackground,
                disabledForegroundColor: AsgColors.textMuted,
                padding: const EdgeInsets.symmetric(
                  horizontal: AsgSpacing.lg,
                  vertical: AsgSpacing.md,
                ),
              ),
              onPressed: availability.canStart ? onStartEvaluation : null,
              icon: Icon(
                availability.canStart
                    ? Icons.fact_check_outlined
                    : Icons.lock_outline_rounded,
                size: 18,
              ),
              label: Text(
                availability.actionLabel,
                textAlign: TextAlign.center,
              ),
            );

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AsgSpacing.md,
                  runSpacing: AsgSpacing.sm,
                  children: [
                    const AsgIconTile(
                      icon: Icons.assessment_outlined,
                      color: AsgColors.brandPrimary,
                      backgroundColor: AsgColors.surfaceBlue,
                      containerSize: 52,
                      iconSize: 26,
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AsgColors.warningSurface,
                        borderRadius: BorderRadius.circular(AsgRadii.pill),
                        border: Border.all(color: AsgColors.warningBorder),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              Icons.schedule_rounded,
                              size: 14,
                              color: AsgColors.warning,
                            ),
                          ),
                          SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Primera evaluación pendiente',
                              softWrap: true,
                              style: TextStyle(
                                color: AsgColors.warning,
                                fontSize: AsgTypography.metadataSize,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AsgSpacing.lg),
                const Text(
                  'Aún no hay resultados empresariales',
                  softWrap: true,
                  style: TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: AsgSpacing.sm),
                const Text(
                  'Esta empresa todavía no cuenta con una evaluación ASG completada. Una vez realizada, podrás conocer su desempeño en sostenibilidad.',
                  softWrap: true,
                  style: AsgTypography.bodySecondary,
                ),
                if (formattedNextDate != null) ...[
                  const SizedBox(height: AsgSpacing.sm),
                  Text(
                    'Fecha programada: $formattedNextDate',
                    softWrap: true,
                    style: const TextStyle(
                      color: AsgColors.brandPrimary,
                      fontSize: AsgTypography.bodySecondarySize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: AsgSpacing.lg),
                if (threeColumns)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < benefitItems.length; i++) ...[
                          if (i > 0) const SizedBox(width: AsgSpacing.md),
                          Expanded(
                            child: _EmptyBenefitTile(
                              icon: benefitItems[i].icon,
                              title: benefitItems[i].title,
                              description: benefitItems[i].description,
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < benefitItems.length; i++) ...[
                        if (i > 0) const SizedBox(height: AsgSpacing.sm),
                        _EmptyBenefitTile(
                          icon: benefitItems[i].icon,
                          title: benefitItems[i].title,
                          description: benefitItems[i].description,
                        ),
                      ],
                    ],
                  ),
                const SizedBox(height: AsgSpacing.lg),
                const Divider(height: 1),
                const SizedBox(height: AsgSpacing.md),
                if (inlineFooter)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          actionHint,
                          softWrap: true,
                          style: AsgTypography.bodySecondary,
                        ),
                      ),
                      const SizedBox(width: AsgSpacing.lg),
                      actionButton,
                    ],
                  )
                else ...[
                  Text(
                    actionHint,
                    softWrap: true,
                    style: AsgTypography.bodySecondary,
                  ),
                  const SizedBox(height: AsgSpacing.md),
                  actionButton,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EmptyBenefitTile extends StatelessWidget {
  const _EmptyBenefitTile({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AsgSpacing.lg),
      decoration: BoxDecoration(
        color: AsgColors.surfaceTintBlue,
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        border: Border.all(color: AsgColors.borderBlueSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Icon(icon, size: 22, color: AsgColors.brandPrimary),
          ),
          const SizedBox(height: AsgSpacing.sm),
          Text(
            title,
            softWrap: true,
            style: const TextStyle(
              color: AsgColors.brandPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(description, softWrap: true, style: AsgTypography.bodySecondary),
        ],
      ),
    );
  }
}

/// Variantes de skeleton acordes a la composición final del Dashboard.
enum DashboardSkeletonVariant { context, results }

/// Skeleton responsive del Dashboard sin demoras artificiales ni animaciones
/// infinitas bloqueantes.
class DashboardSkeleton extends StatelessWidget {
  const DashboardSkeleton({super.key, required this.variant});

  final DashboardSkeletonVariant variant;

  @override
  Widget build(BuildContext context) {
    if (variant == DashboardSkeletonVariant.context) {
      return Semantics(
        label: 'Cargando empresas disponibles',
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            child: Row(
              children: [
                _SkeletonBox(width: 44, height: 44, radius: AsgRadii.sm),
                const SizedBox(width: AsgSpacing.md),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SkeletonBox(width: 110, height: 12),
                      SizedBox(height: AsgSpacing.sm),
                      _SkeletonBox(width: 220, height: 18),
                      SizedBox(height: AsgSpacing.sm),
                      _SkeletonBox(width: 160, height: 12),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Semantics(
      label: 'Cargando resultados de desempeño ASG',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final fourInRow = width >= 920;
          final threeAmbitsRow = width >= 600;
          final sideInsights = width >= 760;

          final heroSkeleton = Container(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            decoration: BoxDecoration(
              gradient: AsgGradients.heroCard,
              borderRadius: BorderRadius.circular(AsgRadii.card),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SkeletonBox(
                  width: 140,
                  height: 14,
                  color: Colors.white.withValues(alpha: 0.2),
                ),
                const SizedBox(height: AsgSpacing.md),
                _SkeletonBox(
                  width: 96,
                  height: 36,
                  color: Colors.white.withValues(alpha: 0.24),
                ),
                const SizedBox(height: AsgSpacing.md),
                _SkeletonBox(
                  width: 120,
                  height: 24,
                  radius: AsgRadii.pill,
                  color: Colors.white.withValues(alpha: 0.2),
                ),
                const SizedBox(height: AsgSpacing.lg),
                _SkeletonBox(
                  width: double.infinity,
                  height: 44,
                  color: Colors.white.withValues(alpha: 0.16),
                ),
              ],
            ),
          );

          Widget ambitSkeleton() => const Card(
            child: Padding(
              padding: EdgeInsets.all(AsgSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _SkeletonBox(width: 40, height: 40, radius: AsgRadii.sm),
                      SizedBox(width: AsgSpacing.md),
                      Expanded(
                        child: _SkeletonBox(width: double.infinity, height: 16),
                      ),
                    ],
                  ),
                  SizedBox(height: AsgSpacing.md),
                  _SkeletonBox(width: 84, height: 28),
                  SizedBox(height: AsgSpacing.md),
                  _SkeletonBox(
                    width: double.infinity,
                    height: 6,
                    radius: AsgRadii.pill,
                  ),
                  SizedBox(height: AsgSpacing.md),
                  _SkeletonBox(width: 112, height: 24, radius: AsgRadii.pill),
                ],
              ),
            ),
          );

          const chartSkeleton = Card(
            child: Padding(
              padding: EdgeInsets.all(AsgSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SkeletonBox(width: 180, height: 18),
                  SizedBox(height: AsgSpacing.sm),
                  _SkeletonBox(width: 240, height: 12),
                  SizedBox(height: AsgSpacing.lg),
                  _SkeletonBox(width: double.infinity, height: 140),
                ],
              ),
            ),
          );

          const scheduleSkeleton = Card(
            child: Padding(
              padding: EdgeInsets.all(AsgSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SkeletonBox(width: 170, height: 18),
                  SizedBox(height: AsgSpacing.md),
                  _SkeletonBox(width: double.infinity, height: 76),
                  SizedBox(height: AsgSpacing.md),
                  _SkeletonBox(width: 100, height: 24, radius: AsgRadii.pill),
                  SizedBox(height: AsgSpacing.md),
                  _SkeletonBox(width: double.infinity, height: 44),
                ],
              ),
            ),
          );

          return ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _SkeletonBox(width: 160, height: 20),
                const SizedBox(height: AsgSpacing.md),
                if (fourInRow)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 165, child: heroSkeleton),
                        const SizedBox(width: AsgSpacing.lg),
                        Expanded(flex: 100, child: ambitSkeleton()),
                        const SizedBox(width: AsgSpacing.lg),
                        Expanded(flex: 100, child: ambitSkeleton()),
                        const SizedBox(width: AsgSpacing.lg),
                        Expanded(flex: 100, child: ambitSkeleton()),
                      ],
                    ),
                  )
                else ...[
                  heroSkeleton,
                  const SizedBox(height: AsgSpacing.md),
                  if (threeAmbitsRow)
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: ambitSkeleton()),
                          const SizedBox(width: AsgSpacing.md),
                          Expanded(child: ambitSkeleton()),
                          const SizedBox(width: AsgSpacing.md),
                          Expanded(child: ambitSkeleton()),
                        ],
                      ),
                    )
                  else ...[
                    ambitSkeleton(),
                    const SizedBox(height: AsgSpacing.md),
                    ambitSkeleton(),
                    const SizedBox(height: AsgSpacing.md),
                    ambitSkeleton(),
                  ],
                ],
                const SizedBox(height: AsgSpacing.lg),
                if (sideInsights)
                  const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 60, child: chartSkeleton),
                      SizedBox(width: AsgSpacing.lg),
                      Expanded(flex: 40, child: scheduleSkeleton),
                    ],
                  )
                else ...[
                  chartSkeleton,
                  const SizedBox(height: AsgSpacing.md),
                  scheduleSkeleton,
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SkeletonBox extends StatelessWidget {
  const _SkeletonBox({
    required this.width,
    required this.height,
    this.radius = AsgRadii.sm,
    this.color = AsgColors.divider,
  });

  final double width;
  final double height;
  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}
