import 'package:flutter/material.dart';

import '../../app/theme/asg_tokens.dart';

/// Contenedor estándar institucional para diálogos modales seguros frente a
/// animaciones de cierre y teclados móviles.
class AppFormDialog extends StatelessWidget {
  const AppFormDialog({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconColor = AsgColors.brandPrimary,
    required this.content,
    required this.actions,
    this.errorMessage,
    this.maxWidth = 520,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color iconColor;
  final Widget content;
  final List<Widget> actions;
  final String? errorMessage;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AsgSpacing.lg,
        vertical: AsgSpacing.lg,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AsgRadii.dialog),
      ),
      backgroundColor: AsgColors.surfaceDefault,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(
          padding: const EdgeInsets.all(AsgSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (icon != null) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: iconColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(AsgRadii.card),
                      ),
                      child: Icon(icon, color: iconColor, size: 22),
                    ),
                    const SizedBox(width: AsgSpacing.md),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            color: AsgColors.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            subtitle!,
                            style: const TextStyle(
                              color: AsgColors.textMuted,
                              fontSize: 13,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AsgSpacing.md),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      content,
                      if (errorMessage != null && errorMessage!.isNotEmpty) ...[
                        const SizedBox(height: AsgSpacing.md),
                        Container(
                          padding: const EdgeInsets.all(AsgSpacing.sm),
                          decoration: BoxDecoration(
                            color: AsgColors.errorSurface,
                            borderRadius: BorderRadius.circular(AsgRadii.sm),
                            border: Border.all(
                              color: AsgColors.error.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: AsgColors.error,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  errorMessage!,
                                  style: const TextStyle(
                                    color: AsgColors.error,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AsgSpacing.lg),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: AsgSpacing.sm,
                runSpacing: AsgSpacing.sm,
                children: actions,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Diálogo estándar de confirmación institucional (cierre de sesión, envío,
/// eliminación).
Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirmar',
  String cancelLabel = 'Cancelar',
  IconData? icon,
  Color iconColor = AsgColors.brandPrimary,
  bool destructive = false,
}) async {
  final effectiveColor = destructive ? AsgColors.error : iconColor;
  final result = await showDialog<bool>(
    context: context,
    builder:
        (dialogContext) => AppFormDialog(
          title: title,
          icon: icon,
          iconColor: effectiveColor,
          content: Text(
            message,
            style: const TextStyle(
              color: AsgColors.textPrimary,
              fontSize: 14,
              height: 1.45,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(cancelLabel),
            ),
            FilledButton(
              style:
                  destructive
                      ? FilledButton.styleFrom(
                        backgroundColor: AsgColors.error,
                        foregroundColor: AsgColors.textInverse,
                      )
                      : null,
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(confirmLabel),
            ),
          ],
        ),
  );
  return result == true;
}
