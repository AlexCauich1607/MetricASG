class EvaluationIndicatorAnswer {
  const EvaluationIndicatorAnswer({
    required this.id,
    required this.maturityLevelId,
    required this.text,
    this.maturityName,
    this.value,
  });

  final int id;
  final int maturityLevelId;
  final String? maturityName;
  final int? value;
  final String text;

  factory EvaluationIndicatorAnswer.fromJson(Map<String, dynamic> json) {
    return EvaluationIndicatorAnswer(
      id: (json['id'] as num).toInt(),
      maturityLevelId: (json['maturity_level_id'] as num).toInt(),
      maturityName: json['maturity_name'] as String?,
      value: (json['value'] as num?)?.toInt(),
      text: (json['text'] as String?) ?? '',
    );
  }
}

class EvaluationIndicator {
  const EvaluationIndicator({
    required this.id,
    required this.question,
    required this.answers,
    this.title,
    this.componentId,
  });

  final int id;
  final String? title;
  final String question;
  final int? componentId;
  final List<EvaluationIndicatorAnswer> answers;

  factory EvaluationIndicator.fromJson(Map<String, dynamic> json) {
    return EvaluationIndicator(
      id: (json['id'] as num).toInt(),
      title: json['title'] as String?,
      question: (json['question'] as String?) ?? '',
      componentId: (json['component_id'] as num?)?.toInt(),
      answers:
          (json['answers'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(EvaluationIndicatorAnswer.fromJson)
              .toList(),
    );
  }
}

class EvaluationComponent {
  const EvaluationComponent({
    required this.id,
    required this.ambitId,
    required this.name,
    required this.displayOrder,
    this.description,
  });

  final int id;
  final int ambitId;
  final String name;
  final String? description;
  final int displayOrder;

  factory EvaluationComponent.fromJson(Map<String, dynamic> json) {
    return EvaluationComponent(
      id: (json['id'] as num).toInt(),
      ambitId: (json['ambit_id'] as num).toInt(),
      name: (json['name'] as String?) ?? '',
      description: json['description'] as String?,
      displayOrder: (json['display_order'] as num?)?.toInt() ?? 0,
    );
  }
}

class EvaluationAmbit {
  const EvaluationAmbit({
    required this.id,
    required this.name,
    required this.letter,
    required this.color,
    required this.indicators,
    this.components = const [],
  });

  final int id;
  final String name;
  final String letter;
  final String color;
  final List<EvaluationComponent> components;
  final List<EvaluationIndicator> indicators;

  factory EvaluationAmbit.fromJson(Map<String, dynamic> json) {
    return EvaluationAmbit(
      id: (json['id'] as num).toInt(),
      name: (json['name'] as String?) ?? '',
      letter: (json['letter'] as String?) ?? '',
      color: (json['color'] as String?) ?? '#00245D',
      components:
          (json['components'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(EvaluationComponent.fromJson)
              .toList(),
      indicators:
          (json['indicators'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(EvaluationIndicator.fromJson)
              .toList(),
    );
  }
}

class EvaluationStructure {
  const EvaluationStructure({
    required this.ambits,
    this.methodologyId,
    this.methodologyVersion,
  });

  final int? methodologyId;
  final String? methodologyVersion;
  final List<EvaluationAmbit> ambits;

  int get totalIndicators =>
      ambits.fold<int>(0, (sum, ambit) => sum + ambit.indicators.length);

  factory EvaluationStructure.fromJson(Map<String, dynamic> json) {
    return EvaluationStructure(
      methodologyId: (json['methodology_id'] as num?)?.toInt(),
      methodologyVersion: json['methodology_version'] as String?,
      ambits:
          (json['ambits'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(EvaluationAmbit.fromJson)
              .toList(),
    );
  }
}

class EvaluationDraftResponseItem {
  const EvaluationDraftResponseItem({
    required this.indicatorId,
    required this.indicatorAnswerId,
  });

  final int indicatorId;
  final int indicatorAnswerId;

  factory EvaluationDraftResponseItem.fromJson(Map<String, dynamic> json) {
    return EvaluationDraftResponseItem(
      indicatorId: (json['indicator_id'] as num).toInt(),
      indicatorAnswerId: (json['indicator_answer_id'] as num).toInt(),
    );
  }
}

class EvaluationDraft {
  const EvaluationDraft({
    required this.evaluationId,
    required this.status,
    required this.responses,
  });

  final int evaluationId;
  final String status;
  final List<EvaluationDraftResponseItem> responses;

  factory EvaluationDraft.fromJson(Map<String, dynamic> json) {
    return EvaluationDraft(
      evaluationId: (json['evaluation_id'] as num).toInt(),
      status: (json['status'] as String?) ?? 'DRAFT',
      responses:
          (json['responses'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(EvaluationDraftResponseItem.fromJson)
              .toList(),
    );
  }
}

class EvaluationDraftSaveResult {
  const EvaluationDraftSaveResult({
    required this.evaluationId,
    required this.status,
  });

  final int evaluationId;
  final String status;

  factory EvaluationDraftSaveResult.fromJson(Map<String, dynamic> json) {
    return EvaluationDraftSaveResult(
      evaluationId: (json['evaluation_id'] as num).toInt(),
      status: (json['status'] as String?) ?? 'DRAFT',
    );
  }
}

class EvaluationSubmitResult {
  const EvaluationSubmitResult({
    required this.evaluationId,
    required this.globalScore,
    required this.globalMaturityLevelId,
    required this.status,
  });

  final int evaluationId;
  final double globalScore;
  final int globalMaturityLevelId;
  final String status;

  factory EvaluationSubmitResult.fromJson(Map<String, dynamic> json) {
    return EvaluationSubmitResult(
      evaluationId: (json['evaluation_id'] as num).toInt(),
      globalScore: (json['global_score'] as num).toDouble(),
      globalMaturityLevelId: (json['global_maturity_level_id'] as num).toInt(),
      status: (json['status'] as String?) ?? 'COMPLETED',
    );
  }
}
