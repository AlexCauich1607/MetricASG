/// Parsea una puntuación oficial ASG en el dominio `[0.0, 10.0]`.
///
/// Conserva exactamente `0.0` cuando es válido y retorna `null` ante ausencia,
/// tipo inesperado, valores no finitos (`NaN`/`Infinity`) o fuera de dominio.
double? parseNullableAsgScore(Object? raw) {
  if (raw is! num) return null;
  final value = raw.toDouble();
  if (!value.isFinite || value < 0.0 || value > 10.0) {
    return null;
  }
  return value;
}

/// Parsea una diferencia o delta numérico finito (positivo, negativo o cero).
double? parseNullableFiniteDouble(Object? raw) {
  if (raw is! num) return null;
  final value = raw.toDouble();
  return value.isFinite ? value : null;
}

/// Parsea un conteo entero no negativo preservando el contrato de conteos.
int parseNonNegativeInt(Object? raw, {int fallback = 0}) {
  if (raw is int) return raw >= 0 ? raw : fallback;
  if (raw is num) {
    final value = raw.toDouble();
    if (value.isFinite && value >= 0) {
      return value.toInt();
    }
  }
  return fallback;
}

class ResultIndicator {
  const ResultIndicator({
    required this.indicatorId,
    this.title,
    this.question,
    this.score,
    this.maturityLevelId,
    this.maturityLevel,
    this.maturityColor,
    this.indicatorAnswerId,
    this.answerText,
  });

  final int indicatorId;
  final String? title;
  final String? question;
  final double? score;
  final int? maturityLevelId;
  final String? maturityLevel;
  final String? maturityColor;
  final int? indicatorAnswerId;
  final String? answerText;

  factory ResultIndicator.fromJson(Map<String, dynamic> json) {
    return ResultIndicator(
      indicatorId: (json['indicator_id'] as num).toInt(),
      title: json['title'] as String?,
      question: json['question'] as String?,
      score: parseNullableAsgScore(json['score']),
      maturityLevelId: (json['maturity_level_id'] as num?)?.toInt(),
      maturityLevel: json['maturity_level'] as String?,
      maturityColor: json['maturity_color'] as String?,
      indicatorAnswerId: (json['indicator_answer_id'] as num?)?.toInt(),
      answerText: json['answer_text'] as String?,
    );
  }
}

class ResultComponent {
  const ResultComponent({
    required this.componentId,
    required this.name,
    required this.displayOrder,
    required this.indicatorCount,
    required this.answeredCount,
    required this.indicators,
    this.description,
    this.score,
  });

  final int componentId;
  final String name;
  final String? description;
  final int displayOrder;
  final double? score;
  final int indicatorCount;
  final int answeredCount;
  final List<ResultIndicator> indicators;

  factory ResultComponent.fromJson(Map<String, dynamic> json) {
    return ResultComponent(
      componentId: (json['component_id'] as num).toInt(),
      name: (json['name'] as String?) ?? '',
      description: json['description'] as String?,
      displayOrder: parseNonNegativeInt(json['display_order']),
      score: parseNullableAsgScore(json['score']),
      indicatorCount: parseNonNegativeInt(json['indicator_count']),
      answeredCount: parseNonNegativeInt(json['answered_count']),
      indicators:
          (json['indicators'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(ResultIndicator.fromJson)
              .toList(),
    );
  }
}

class ResultAmbit {
  const ResultAmbit({
    required this.ambitId,
    required this.ambitName,
    required this.score,
    required this.letter,
    required this.color,
    required this.maturityLevel,
    required this.maturityColor,
    this.feedback,
    this.components = const [],
    this.unassignedIndicators = const [],
  });

  final int ambitId;
  final String ambitName;
  final double? score;
  final String letter;
  final String color;
  final String maturityLevel;
  final String maturityColor;
  final String? feedback;
  final List<ResultComponent> components;
  final List<ResultIndicator> unassignedIndicators;

  factory ResultAmbit.fromJson(Map<String, dynamic> json) {
    return ResultAmbit(
      ambitId: (json['ambit_id'] as num).toInt(),
      ambitName: (json['ambit_name'] as String?) ?? '',
      score: parseNullableAsgScore(json['score']),
      letter: (json['letter'] as String?) ?? '',
      color: (json['color'] as String?) ?? '#00245D',
      maturityLevel: (json['maturity_level'] as String?) ?? '',
      maturityColor: (json['maturity_color'] as String?) ?? '#00245D',
      feedback: json['feedback'] as String?,
      components:
          (json['components'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(ResultComponent.fromJson)
              .toList(),
      unassignedIndicators:
          (json['unassigned_indicators'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(ResultIndicator.fromJson)
              .toList(),
    );
  }
}

class EvaluationResult {
  const EvaluationResult({
    required this.evaluationId,
    required this.date,
    required this.globalScore,
    required this.globalMaturityLevel,
    required this.ambits,
    this.methodologyId,
    this.methodologyVersion,
    this.globalMaturityColor,
  });

  final int evaluationId;
  final int? methodologyId;
  final String? methodologyVersion;
  final DateTime date;
  final double? globalScore;
  final String globalMaturityLevel;
  final String? globalMaturityColor;
  final List<ResultAmbit> ambits;

  factory EvaluationResult.fromJson(Map<String, dynamic> json) {
    return EvaluationResult(
      evaluationId: (json['evaluation_id'] as num).toInt(),
      methodologyId: (json['methodology_id'] as num?)?.toInt(),
      methodologyVersion: json['methodology_version'] as String?,
      date: DateTime.parse(json['date'] as String),
      globalScore: parseNullableAsgScore(json['global_score']),
      globalMaturityLevel: (json['global_maturity_level'] as String?) ?? '',
      globalMaturityColor: json['global_maturity_color'] as String?,
      ambits:
          (json['ambits'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(ResultAmbit.fromJson)
              .toList(),
    );
  }
}
