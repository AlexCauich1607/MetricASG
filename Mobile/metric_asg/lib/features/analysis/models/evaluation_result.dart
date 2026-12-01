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
      score: (json['score'] as num?)?.toDouble(),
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
      displayOrder: (json['display_order'] as num?)?.toInt() ?? 0,
      score: (json['score'] as num?)?.toDouble(),
      indicatorCount: (json['indicator_count'] as num?)?.toInt() ?? 0,
      answeredCount: (json['answered_count'] as num?)?.toInt() ?? 0,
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
  final double score;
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
      score: (json['score'] as num?)?.toDouble() ?? 0,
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
  final double globalScore;
  final String globalMaturityLevel;
  final String? globalMaturityColor;
  final List<ResultAmbit> ambits;

  factory EvaluationResult.fromJson(Map<String, dynamic> json) {
    return EvaluationResult(
      evaluationId: (json['evaluation_id'] as num).toInt(),
      methodologyId: (json['methodology_id'] as num?)?.toInt(),
      methodologyVersion: json['methodology_version'] as String?,
      date: DateTime.parse(json['date'] as String),
      globalScore: (json['global_score'] as num?)?.toDouble() ?? 0,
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
