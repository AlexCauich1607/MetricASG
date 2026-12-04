import 'package:flutter/material.dart';

import '../../app/theme/asg_tokens.dart';

enum AsgUiStateType { loading, error, empty, warning, info }

class AsgUiState extends StatelessWidget {
  const AsgUiState({
    super.key,
    required this.type,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.icon,
  });

  final AsgUiStateType type;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (Color accent, Color bg, IconData defaultIcon) = switch (type) {
      AsgUiStateType.loading => (
        AsgColors.brandPrimary,
        AsgColors.surfaceDefault,
        Icons.hourglass_top_rounded,
      ),
      AsgUiStateType.error => (
        AsgColors.error,
        AsgColors.errorSurface,
        Icons.error_outline_rounded,
      ),
      AsgUiStateType.empty => (
        AsgColors.brandPrimary,
        AsgColors.surfaceDefault,
        Icons.inbox_outlined,
      ),
      AsgUiStateType.warning => (
        AsgColors.warning,
        AsgColors.warningSurface,
        Icons.warning_amber_rounded,
      ),
      AsgUiStateType.info => (
        AsgColors.brandPrimary,
        AsgColors.surfaceBlue,
        Icons.info_outline_rounded,
      ),
    };

    return Card(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AsgRadii.card),
        side: BorderSide(
          color:
              type == AsgUiStateType.error
                  ? AsgColors.error.withValues(alpha: 0.35)
                  : AsgColors.borderSubtle,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (type == AsgUiStateType.loading)
              const SizedBox(
                width: 32,
                height: 32,
                child: CircularProgressIndicator(strokeWidth: 3),
              )
            else
              Icon(icon ?? defaultIcon, size: 36, color: accent),
            const SizedBox(height: AsgSpacing.md),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color:
                    type == AsgUiStateType.error
                        ? AsgColors.error
                        : AsgColors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (message != null && message!.isNotEmpty) ...[
              const SizedBox(height: AsgSpacing.sm),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AsgColors.textMuted,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: AsgSpacing.lg),
              FilledButton.icon(
                onPressed: onAction,
                icon: Icon(
                  type == AsgUiStateType.error
                      ? Icons.refresh_rounded
                      : Icons.arrow_forward_rounded,
                  size: 18,
                ),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
