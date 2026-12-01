import '../../../core/session/company_context.dart';

class CompanyDetail {
  const CompanyDetail({
    required this.id,
    required this.name,
    required this.active,
    required this.biannualEvaluation,
    this.sectorId,
    this.sizeId,
    this.nextEvaluation,
  });

  final int id;
  final String name;
  final int? sectorId;
  final int? sizeId;
  final bool active;
  final bool biannualEvaluation;
  final DateTime? nextEvaluation;

  factory CompanyDetail.fromJson(Map<String, dynamic> json) {
    return CompanyDetail(
      id: (json['id'] as num).toInt(),
      name: (json['name'] as String?) ?? '',
      sectorId: (json['sector_id'] as num?)?.toInt(),
      sizeId: (json['size_id'] as num?)?.toInt(),
      active: (json['active'] as bool?) ?? true,
      biannualEvaluation: (json['biannual_evaluation'] as bool?) ?? false,
      nextEvaluation:
          json['next_evaluation'] != null
              ? DateTime.tryParse(json['next_evaluation'] as String)
              : null,
    );
  }
}

class CompanyCatalogOption {
  const CompanyCatalogOption({required this.id, required this.name});

  final int id;
  final String name;

  factory CompanyCatalogOption.fromJson(Map<String, dynamic> json) {
    return CompanyCatalogOption(
      id: (json['id'] as num).toInt(),
      name: (json['name'] as String?) ?? '',
    );
  }
}

class CompanyMember {
  const CompanyMember({
    required this.membershipId,
    required this.userId,
    required this.email,
    required this.role,
    required this.status,
    required this.joinedAt,
    this.name,
    this.lastname,
    this.position,
  });

  final int membershipId;
  final int userId;
  final String? name;
  final String? lastname;
  final String email;
  final String? position;
  final CompanyRole role;
  final String status;
  final DateTime joinedAt;

  String get displayName {
    final parts =
        [name, lastname]
            .where((p) => p != null && p.trim().isNotEmpty)
            .cast<String>()
            .toList();
    return parts.isEmpty ? email : parts.join(' ');
  }

  factory CompanyMember.fromJson(Map<String, dynamic> json) {
    return CompanyMember(
      membershipId: (json['membership_id'] as num).toInt(),
      userId: (json['user_id'] as num).toInt(),
      name: json['name'] as String?,
      lastname: json['lastname'] as String?,
      email: (json['email'] as String?) ?? '',
      position: json['position'] as String?,
      role: CompanyRole.fromApi((json['role'] as String?) ?? ''),
      status: (json['status'] as String?) ?? 'ACTIVE',
      joinedAt: DateTime.parse(json['joined_at'] as String),
    );
  }
}

/// Regla exacta de disponibilidad de autodiagnóstico alineada al backend y frontend web.
class EvaluationAvailability {
  const EvaluationAvailability({
    required this.canStart,
    required this.actionLabel,
    this.unavailableReason,
  });

  final bool canStart;
  final String actionLabel;
  final String? unavailableReason;

  static EvaluationAvailability evaluate({
    required CompanyDetail? company,
    required CompanyRole? role,
    required DateTime now,
  }) {
    if (company == null || role == null) {
      return const EvaluationAvailability(
        canStart: false,
        actionLabel: 'Autodiagnóstico no disponible',
        unavailableReason: 'Selecciona una empresa disponible.',
      );
    }

    if (!company.active) {
      return const EvaluationAvailability(
        canStart: false,
        actionLabel: 'Autodiagnóstico no disponible',
        unavailableReason: 'Esta empresa no se encuentra activa.',
      );
    }

    if (role == CompanyRole.auditor) {
      return const EvaluationAvailability(
        canStart: false,
        actionLabel: 'Acceso de solo lectura',
        unavailableReason: 'Tu rol no permite iniciar un autodiagnóstico.',
      );
    }

    if (company.biannualEvaluation) {
      final next = company.nextEvaluation;
      if (next == null) {
        return const EvaluationAvailability(
          canStart: false,
          actionLabel: 'Autodiagnóstico no disponible',
          unavailableReason: 'No existe una fecha de evaluación programada.',
        );
      }

      final todayDate = DateTime(now.year, now.month, now.day);
      final nextDate = DateTime(next.year, next.month, next.day);
      if (nextDate.isAfter(todayDate)) {
        return const EvaluationAvailability(
          canStart: false,
          actionLabel: 'Autodiagnóstico no disponible',
          unavailableReason:
              'El siguiente periodo de evaluación aún no está disponible.',
        );
      }
    }

    if (role == CompanyRole.collaborator) {
      return const EvaluationAvailability(
        canStart: true,
        actionLabel: 'Trabajar en borrador',
      );
    }

    return const EvaluationAvailability(
      canStart: true,
      actionLabel: 'Realizar autodiagnóstico',
    );
  }
}
