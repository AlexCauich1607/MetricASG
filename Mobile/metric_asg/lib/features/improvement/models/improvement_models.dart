import '../../../app/theme/asg_tokens.dart';
import 'package:flutter/material.dart';

enum ImprovementPriority {
  low('LOW', 'Baja'),
  medium('MEDIUM', 'Media'),
  high('HIGH', 'Alta');

  const ImprovementPriority(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static ImprovementPriority fromApi(String raw) {
    return ImprovementPriority.values.firstWhere(
      (value) => value.apiValue == raw,
      orElse: () => ImprovementPriority.medium,
    );
  }
}

enum ImprovementStatus {
  pending('PENDING', 'Pendiente'),
  inProgress('IN_PROGRESS', 'En progreso'),
  completed('COMPLETED', 'Completada'),
  cancelled('CANCELLED', 'Cancelada');

  const ImprovementStatus(this.apiValue, this.label);
  final String apiValue;
  final String label;

  Color get foregroundColor => switch (this) {
    ImprovementStatus.pending => AsgColors.warning,
    ImprovementStatus.inProgress => AsgColors.brandPrimary,
    ImprovementStatus.completed => AsgColors.success,
    ImprovementStatus.cancelled => AsgColors.textMuted,
  };

  Color get backgroundColor => switch (this) {
    ImprovementStatus.pending => AsgColors.warningSurface,
    ImprovementStatus.inProgress => AsgColors.surfaceBlue,
    ImprovementStatus.completed => AsgColors.successSurface,
    ImprovementStatus.cancelled => AsgColors.trackBackground,
  };

  static ImprovementStatus fromApi(String raw) {
    return ImprovementStatus.values.firstWhere(
      (value) => value.apiValue == raw,
      orElse: () => ImprovementStatus.pending,
    );
  }
}

class ImprovementAction {
  const ImprovementAction({
    required this.id,
    required this.evaluationId,
    required this.title,
    required this.gapDescription,
    required this.description,
    required this.priority,
    required this.responsible,
    required this.targetDate,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.indicatorId,
    this.aiRecommendationId,
  });

  final int id;
  final int evaluationId;
  final int? indicatorId;
  final int? aiRecommendationId;
  final String title;
  final String gapDescription;
  final String description;
  final ImprovementPriority priority;
  final String responsible;
  final DateTime targetDate;
  final ImprovementStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory ImprovementAction.fromJson(Map<String, dynamic> json) {
    return ImprovementAction(
      id: (json['id'] as num).toInt(),
      evaluationId: (json['evaluation_id'] as num).toInt(),
      indicatorId: (json['indicator_id'] as num?)?.toInt(),
      aiRecommendationId: (json['ai_recommendation_id'] as num?)?.toInt(),
      title: (json['title'] as String?) ?? '',
      gapDescription: (json['gap_description'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      priority: ImprovementPriority.fromApi(
        (json['priority'] as String?) ?? 'MEDIUM',
      ),
      responsible: (json['responsible'] as String?) ?? '',
      targetDate: DateTime.parse(json['target_date'] as String),
      status: ImprovementStatus.fromApi(
        (json['status'] as String?) ?? 'PENDING',
      ),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }
}

class ImprovementProgress {
  const ImprovementProgress({
    required this.evaluationId,
    required this.total,
    required this.pending,
    required this.inProgress,
    required this.completed,
    required this.cancelled,
    required this.progressPercentage,
  });

  final int evaluationId;
  final int total;
  final int pending;
  final int inProgress;
  final int completed;
  final int cancelled;
  final double progressPercentage;

  factory ImprovementProgress.fromJson(Map<String, dynamic> json) {
    return ImprovementProgress(
      evaluationId: (json['evaluation_id'] as num).toInt(),
      total: (json['total'] as num?)?.toInt() ?? 0,
      pending: (json['pending'] as num?)?.toInt() ?? 0,
      inProgress: (json['in_progress'] as num?)?.toInt() ?? 0,
      completed: (json['completed'] as num?)?.toInt() ?? 0,
      cancelled: (json['cancelled'] as num?)?.toInt() ?? 0,
      progressPercentage:
          (json['progress_percentage'] as num?)?.toDouble() ?? 0,
    );
  }
}

enum AiRecommendationStatus {
  pending('PENDING', 'Pendiente'),
  accepted('ACCEPTED', 'Aceptada'),
  rejected('REJECTED', 'Rechazada');

  const AiRecommendationStatus(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static AiRecommendationStatus fromApi(String raw) {
    return AiRecommendationStatus.values.firstWhere(
      (v) => v.apiValue == raw,
      orElse: () => AiRecommendationStatus.pending,
    );
  }
}

class AiRecommendationItem {
  const AiRecommendationItem({
    required this.id,
    required this.gapDescription,
    required this.title,
    required this.description,
    required this.priority,
    required this.status,
    this.indicatorId,
    this.justification,
    this.reviewedBy,
    this.reviewedAt,
    this.improvementActionId,
  });

  final int id;
  final int? indicatorId;
  final String gapDescription;
  final String title;
  final String description;
  final String? justification;
  final ImprovementPriority priority;
  final AiRecommendationStatus status;
  final int? reviewedBy;
  final DateTime? reviewedAt;
  final int? improvementActionId;

  factory AiRecommendationItem.fromJson(Map<String, dynamic> json) {
    return AiRecommendationItem(
      id: (json['id'] as num).toInt(),
      indicatorId: (json['indicator_id'] as num?)?.toInt(),
      gapDescription: (json['gap_description'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      justification: json['justification'] as String?,
      priority: ImprovementPriority.fromApi(
        (json['priority'] as String?) ?? 'MEDIUM',
      ),
      status: AiRecommendationStatus.fromApi(
        (json['status'] as String?) ?? 'PENDING',
      ),
      reviewedBy: (json['reviewed_by'] as num?)?.toInt(),
      reviewedAt:
          json['reviewed_at'] != null
              ? DateTime.tryParse(json['reviewed_at'] as String)
              : null,
      improvementActionId: (json['improvement_action_id'] as num?)?.toInt(),
    );
  }
}
