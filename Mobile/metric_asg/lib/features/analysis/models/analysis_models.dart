import 'evaluation_result.dart';

class HistoryAmbitScore {
  const HistoryAmbitScore({
    required this.ambitId,
    required this.score,
    this.ambitName,
    this.delta,
  });

  final int ambitId;
  final String? ambitName;
  final double? score;
  final double? delta;

  factory HistoryAmbitScore.fromJson(Map<String, dynamic> json) {
    return HistoryAmbitScore(
      ambitId: (json['ambit_id'] as num).toInt(),
      ambitName: json['ambit_name'] as String?,
      score: parseNullableAsgScore(json['score']),
      delta: parseNullableFiniteDouble(json['delta']),
    );
  }
}

class HistoryEvaluationItem {
  const HistoryEvaluationItem({
    required this.evaluationId,
    required this.date,
    required this.globalScore,
    required this.ambits,
    this.methodologyId,
    this.methodologyVersion,
    this.globalDelta,
  });

  final int evaluationId;
  final DateTime date;
  final int? methodologyId;
  final String? methodologyVersion;
  final double? globalScore;
  final double? globalDelta;
  final List<HistoryAmbitScore> ambits;

  factory HistoryEvaluationItem.fromJson(Map<String, dynamic> json) {
    return HistoryEvaluationItem(
      evaluationId: (json['evaluation_id'] as num).toInt(),
      date: DateTime.parse(json['date'] as String),
      methodologyId: (json['methodology_id'] as num?)?.toInt(),
      methodologyVersion: json['methodology_version'] as String?,
      globalScore: parseNullableAsgScore(json['global_score']),
      globalDelta: parseNullableFiniteDouble(json['global_delta']),
      ambits:
          (json['ambits'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(HistoryAmbitScore.fromJson)
              .toList(),
    );
  }
}

class BenchmarkAmbitItem {
  const BenchmarkAmbitItem({
    required this.ambitId,
    required this.name,
    required this.letter,
    required this.average,
  });

  final int ambitId;
  final String name;
  final String letter;
  final double? average;

  factory BenchmarkAmbitItem.fromJson(Map<String, dynamic> json) {
    return BenchmarkAmbitItem(
      ambitId: (json['ambit_id'] as num).toInt(),
      name: (json['name'] as String?) ?? '',
      letter: (json['letter'] as String?) ?? '',
      average: parseNullableAsgScore(json['average']),
    );
  }
}

class BenchmarkResult {
  const BenchmarkResult({
    required this.available,
    required this.methodologyId,
    required this.ambits,
    this.globalAverage,
  });

  final bool available;
  final int methodologyId;
  final double? globalAverage;
  final List<BenchmarkAmbitItem> ambits;

  factory BenchmarkResult.fromJson(Map<String, dynamic> json) {
    return BenchmarkResult(
      available: (json['available'] as bool?) ?? false,
      methodologyId: (json['methodology_id'] as num).toInt(),
      globalAverage: parseNullableAsgScore(json['global_average']),
      ambits:
          (json['ambits'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(BenchmarkAmbitItem.fromJson)
              .toList(),
    );
  }
}

class AiExplanationResult {
  const AiExplanationResult({
    required this.evaluationId,
    required this.explanation,
    required this.generatedByAi,
  });

  final int evaluationId;
  final String explanation;
  final bool generatedByAi;

  factory AiExplanationResult.fromJson(Map<String, dynamic> json) {
    return AiExplanationResult(
      evaluationId: (json['evaluation_id'] as num?)?.toInt() ?? 0,
      explanation: (json['explanation'] as String?) ?? '',
      generatedByAi: (json['generated_by_ai'] as bool?) ?? false,
    );
  }
}

class ComparisonAmbitItem {
  const ComparisonAmbitItem({
    required this.ambitId,
    required this.ambitName,
    required this.score,
  });

  final int ambitId;
  final String ambitName;
  final double? score;

  factory ComparisonAmbitItem.fromJson(Map<String, dynamic> json) {
    return ComparisonAmbitItem(
      ambitId: (json['ambit_id'] as num).toInt(),
      ambitName: (json['ambit_name'] as String?) ?? '',
      score: parseNullableAsgScore(json['score']),
    );
  }
}

class ComparisonEvaluationSummary {
  const ComparisonEvaluationSummary({
    required this.evaluationId,
    required this.date,
    required this.methodologyId,
    required this.methodologyVersion,
    required this.globalScore,
    required this.ambits,
  });

  final int evaluationId;
  final DateTime date;
  final int methodologyId;
  final String methodologyVersion;
  final double? globalScore;
  final List<ComparisonAmbitItem> ambits;

  factory ComparisonEvaluationSummary.fromJson(Map<String, dynamic> json) {
    return ComparisonEvaluationSummary(
      evaluationId: (json['evaluation_id'] as num).toInt(),
      date: DateTime.parse(json['date'] as String),
      methodologyId: (json['methodology_id'] as num?)?.toInt() ?? 0,
      methodologyVersion: (json['methodology_version'] as String?) ?? '',
      globalScore: parseNullableAsgScore(json['global_score']),
      ambits:
          (json['ambits'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(ComparisonAmbitItem.fromJson)
              .toList(),
    );
  }
}

class ComparisonAmbitDelta {
  const ComparisonAmbitDelta({
    required this.ambitId,
    required this.ambitName,
    required this.delta,
  });

  final int ambitId;
  final String ambitName;
  final double? delta;

  factory ComparisonAmbitDelta.fromJson(Map<String, dynamic> json) {
    return ComparisonAmbitDelta(
      ambitId: (json['ambit_id'] as num).toInt(),
      ambitName: (json['ambit_name'] as String?) ?? '',
      delta: parseNullableFiniteDouble(json['delta']),
    );
  }
}

class ComparisonDifferences {
  const ComparisonDifferences({
    required this.globalScoreDelta,
    required this.ambits,
  });

  final double? globalScoreDelta;
  final List<ComparisonAmbitDelta> ambits;

  factory ComparisonDifferences.fromJson(Map<String, dynamic> json) {
    return ComparisonDifferences(
      globalScoreDelta: parseNullableFiniteDouble(json['global_score']),
      ambits:
          (json['ambits'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(ComparisonAmbitDelta.fromJson)
              .toList(),
    );
  }
}

class EvaluationComparisonResult {
  const EvaluationComparisonResult({
    required this.comparable,
    this.warning,
    required this.evaluations,
    this.differences,
  });

  final bool comparable;
  final String? warning;
  final List<ComparisonEvaluationSummary> evaluations;
  final ComparisonDifferences? differences;

  factory EvaluationComparisonResult.fromJson(Map<String, dynamic> json) {
    final diffs = json['differences'] as Map<String, dynamic>?;
    return EvaluationComparisonResult(
      comparable: (json['comparable'] as bool?) ?? false,
      warning: json['warning'] as String?,
      evaluations:
          (json['evaluations'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(ComparisonEvaluationSummary.fromJson)
              .toList(),
      differences: diffs == null ? null : ComparisonDifferences.fromJson(diffs),
    );
  }
}
