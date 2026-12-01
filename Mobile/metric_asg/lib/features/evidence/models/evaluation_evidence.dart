enum EvidenceType {
  comment('COMMENT', 'Comentario'),
  url('URL', 'Enlace HTTPS'),
  file('FILE', 'Archivo');

  const EvidenceType(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static EvidenceType fromApi(String raw) {
    return EvidenceType.values.firstWhere(
      (value) => value.apiValue == raw,
      orElse: () => EvidenceType.comment,
    );
  }
}

class EvaluationEvidence {
  const EvaluationEvidence({
    required this.id,
    required this.evaluationId,
    required this.indicatorId,
    required this.type,
    required this.createdAt,
    required this.updatedAt,
    this.content,
    this.originalFilename,
    this.mimeType,
    this.fileSize,
  });

  final int id;
  final int evaluationId;
  final int indicatorId;
  final EvidenceType type;
  final String? content;
  final String? originalFilename;
  final String? mimeType;
  final int? fileSize;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get displayTitle {
    switch (type) {
      case EvidenceType.comment:
        return content ?? 'Comentario';
      case EvidenceType.url:
        return content ?? 'Enlace';
      case EvidenceType.file:
        return originalFilename ?? 'Archivo adjunto';
    }
  }

  factory EvaluationEvidence.fromJson(Map<String, dynamic> json) {
    return EvaluationEvidence(
      id: (json['id'] as num).toInt(),
      evaluationId: (json['evaluation_id'] as num).toInt(),
      indicatorId: (json['indicator_id'] as num).toInt(),
      type: EvidenceType.fromApi((json['type'] as String?) ?? 'COMMENT'),
      content: json['content'] as String?,
      originalFilename: json['original_filename'] as String?,
      mimeType: json['mime_type'] as String?,
      fileSize: (json['file_size'] as num?)?.toInt(),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }
}

/// Validación local espejada de `EvidenceStorageService` y `EvidenceCreateRequest`.
class EvidenceValidator {
  const EvidenceValidator._();

  static const int maxEvidencesPerIndicator = 5;
  static const int maxCommentLength = 2000;
  static const int maxUrlLength = 2048;
  static const int maxFileSizeBytes = 10 * 1024 * 1024;

  static const Set<String> allowedExtensions = {
    '.pdf',
    '.png',
    '.jpg',
    '.jpeg',
  };

  static const Map<String, String> extensionToMime = {
    '.pdf': 'application/pdf',
    '.png': 'image/png',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
  };

  static String? validateComment(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'El comentario es obligatorio.';
    }
    if (trimmed.length > maxCommentLength) {
      return 'El comentario no puede superar $maxCommentLength caracteres.';
    }
    return null;
  }

  static String? validateHttpsUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'El enlace HTTPS es obligatorio.';
    }
    if (trimmed.length > maxUrlLength) {
      return 'El enlace no puede superar $maxUrlLength caracteres.';
    }
    if (RegExp(r'\s').hasMatch(trimmed)) {
      return 'El enlace no puede contener espacios.';
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return 'Introduce un enlace HTTPS válido.';
    }
    return null;
  }

  static String? validateFileMetadata({
    required String filename,
    required int sizeBytes,
  }) {
    final lower = filename.toLowerCase();
    final dotIndex = lower.lastIndexOf('.');
    final ext = dotIndex >= 0 ? lower.substring(dotIndex) : '';
    if (!allowedExtensions.contains(ext)) {
      return 'Solo se permiten archivos PDF, PNG, JPG o JPEG.';
    }
    if (sizeBytes <= 0 || sizeBytes > maxFileSizeBytes) {
      return 'El archivo debe pesar entre 1 byte y 10 MB.';
    }
    return null;
  }

  static String? resolveMimeForFilename(String filename) {
    final lower = filename.toLowerCase();
    final dotIndex = lower.lastIndexOf('.');
    final ext = dotIndex >= 0 ? lower.substring(dotIndex) : '';
    return extensionToMime[ext];
  }
}
