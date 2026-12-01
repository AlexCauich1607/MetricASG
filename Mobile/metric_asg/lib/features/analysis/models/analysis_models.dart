class HistoryAmbitScore {
  const HistoryAmbitScore({
    required this.ambitId,
    required this.score,
    this.ambitName,
    this.delta,
  });

  final int ambitId;
  final String? ambitName;
  final double score;
  final double? delta;

  factory HistoryAmbitScore.fromJson(Map<String, dynamic> json) {
    return HistoryAmbitScore(
      ambitId: (json['ambit_id'] as num).toInt(),
      ambitName: json['ambit_name'] as String?,
      score: (json['score'] as num?)?.toDouble() ?? 0,
      delta: (json['delta'] as num?)?.toDouble(),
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
  final double globalScore;
  final double? globalDelta;
  final List<HistoryAmbitScore> ambits;

  factory HistoryEvaluationItem.fromJson(Map<String, dynamic> json) {
    return HistoryEvaluationItem(
      evaluationId: (json['evaluation_id'] as num).toInt(),
      date: DateTime.parse(json['date'] as String),
      methodologyId: (json['methodology_id'] as num?)?.toInt(),
      methodologyVersion: json['methodology_version'] as String?,
      globalScore: (json['global_score'] as num?)?.toDouble() ?? 0,
      globalDelta: (json['global_delta'] as num?)?.toDouble(),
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
  final double average;

  factory BenchmarkAmbitItem.fromJson(Map<String, dynamic> json) {
    return BenchmarkAmbitItem(
      ambitId: (json['ambit_id'] as num).toInt(),
      name: (json['name'] as String?) ?? '',
      letter: (json['letter'] as String?) ?? '',
      average: (json['average'] as num?)?.toDouble() ?? 0,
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
      globalAverage: (json['global_average'] as num?)?.toDouble(),
      ambits:
          (json['ambits'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(BenchmarkAmbitItem.fromJson)
              .toList(),
    );
  }
}
