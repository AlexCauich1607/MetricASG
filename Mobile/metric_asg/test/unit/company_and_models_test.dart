import 'package:flutter_test/flutter_test.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/features/analysis/models/evaluation_result.dart';
import 'package:metric_asg/features/company/models/company_models.dart';
import 'package:metric_asg/features/evidence/models/evaluation_evidence.dart';
import 'package:metric_asg/features/improvement/models/improvement_models.dart';

import '../fixtures/api_fixtures.dart';

void main() {
  group('EvaluationAvailability business rules', () {
    final activeCompany = CompanyDetail(
      id: 1,
      name: 'Plenumsoft',
      active: true,
      biannualEvaluation: false,
    );

    test('disables start for AUDITOR role', () {
      final avail = EvaluationAvailability.evaluate(
        company: activeCompany,
        role: CompanyRole.auditor,
        now: DateTime(2026, 12, 1),
      );
      expect(avail.canStart, isFalse);
      expect(avail.actionLabel, 'Acceso de solo lectura');
    });

    test('enables draft mode for COLLABORATOR role', () {
      final avail = EvaluationAvailability.evaluate(
        company: activeCompany,
        role: CompanyRole.collaborator,
        now: DateTime(2026, 12, 1),
      );
      expect(avail.canStart, isTrue);
      expect(avail.actionLabel, 'Trabajar en borrador');
    });

    test('respects biannual next_evaluation date threshold', () {
      final lockedCompany = CompanyDetail(
        id: 1,
        name: 'Plenumsoft',
        active: true,
        biannualEvaluation: true,
        nextEvaluation: DateTime(2027, 5, 2),
      );
      final locked = EvaluationAvailability.evaluate(
        company: lockedCompany,
        role: CompanyRole.asgManager,
        now: DateTime(2026, 12, 1),
      );
      expect(locked.canStart, isFalse);

      final eligible = EvaluationAvailability.evaluate(
        company: lockedCompany,
        role: CompanyRole.asgManager,
        now: DateTime(2027, 5, 2),
      );
      expect(eligible.canStart, isTrue);
      expect(eligible.actionLabel, 'Realizar autodiagnóstico');
    });
  });

  group('EvidenceValidator contract rules', () {
    test('enforces HTTPS URLs, comment length, and file extensions/size', () {
      expect(
        EvidenceValidator.validateHttpsUrl('http://insecure.com'),
        isNotNull,
      );
      expect(
        EvidenceValidator.validateHttpsUrl('https://docs.empresa.com/ev.pdf'),
        isNull,
      );
      expect(EvidenceValidator.validateComment('   '), isNotNull);
      expect(EvidenceValidator.validateComment('a' * 2001), isNotNull);
      expect(
        EvidenceValidator.validateFileMetadata(
          filename: 'script.exe',
          sizeBytes: 1024,
        ),
        isNotNull,
      );
      expect(
        EvidenceValidator.validateFileMetadata(
          filename: 'reporte.pdf',
          sizeBytes: 10 * 1024 * 1024 + 1,
        ),
        isNotNull,
      );
      expect(
        EvidenceValidator.validateFileMetadata(
          filename: 'evidencia.PNG',
          sizeBytes: 512000,
        ),
        isNull,
      );
    });
  });

  group('Backend fixture parsing', () {
    test('parses EvaluationResult and Improvement models cleanly', () {
      final result = EvaluationResult.fromJson(fixtureLatestResultsJson);
      expect(result.evaluationId, 42);
      expect(result.globalScore, 8.9);
      expect(result.ambits.length, 3);
      expect(result.ambits.first.feedback, isNotEmpty);

      final action = ImprovementAction.fromJson(fixtureImprovementActionJson);
      expect(action.priority, ImprovementPriority.high);
      expect(action.status, ImprovementStatus.inProgress);

      final progress = ImprovementProgress.fromJson(
        fixtureImprovementProgressJson,
      );
      expect(progress.progressPercentage, 25.0);
    });
  });
}
