import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../../evidence/data/evidence_repository.dart';
import '../../evidence/models/evaluation_evidence.dart';
import '../models/analysis_models.dart';
import '../models/evaluation_result.dart';

final analysisRepositoryProvider = Provider<AnalysisRepository>((ref) {
  return AnalysisRepository(
    ref.watch(apiClientProvider),
    ref.watch(evidenceRepositoryProvider),
  );
});

final latestAnalysisResultProvider =
    FutureProvider.autoDispose<EvaluationResult?>((ref) async {
      final companyState = ref.watch(companyContextProvider);
      final companyId = companyState.selectedCompanyId;
      final revision = companyState.contextRevision;
      if (companyId == null) return null;

      final apiClient = ref.watch(apiClientProvider);
      final cancelToken = apiClient.createCancelToken();
      ref.onDispose(() {
        cancelToken.cancel('Analysis disposed');
        apiClient.releaseCancelToken(cancelToken);
      });

      final result = await ref
          .read(analysisRepositoryProvider)
          .getLatestResults(companyId, cancelToken: cancelToken);
      if (ref.read(companyContextProvider).contextRevision != revision) {
        return null;
      }
      return result;
    });

final evaluationEvidencesReadOnlyProvider = FutureProvider.autoDispose
    .family<List<EvaluationEvidence>, int>((ref, evaluationId) async {
      final apiClient = ref.watch(apiClientProvider);
      final cancelToken = apiClient.createCancelToken();
      ref.onDispose(() {
        cancelToken.cancel('Evidences disposed');
        apiClient.releaseCancelToken(cancelToken);
      });
      return ref
          .read(evidenceRepositoryProvider)
          .listEvidences(evaluationId, cancelToken: cancelToken);
    });

final historicalDashboardProvider =
    FutureProvider.autoDispose<List<HistoryEvaluationItem>>((ref) async {
      final companyState = ref.watch(companyContextProvider);
      final companyId = companyState.selectedCompanyId;
      final revision = companyState.contextRevision;
      if (companyId == null) return const [];

      final apiClient = ref.watch(apiClientProvider);
      final cancelToken = apiClient.createCancelToken();
      ref.onDispose(() {
        cancelToken.cancel('History disposed');
        apiClient.releaseCancelToken(cancelToken);
      });

      final items = await ref
          .read(analysisRepositoryProvider)
          .getHistoricalDashboard(companyId, cancelToken: cancelToken);
      if (ref.read(companyContextProvider).contextRevision != revision) {
        return const [];
      }
      return items;
    });

final benchmarkProvider = FutureProvider.autoDispose
    .family<BenchmarkResult?, int>((ref, methodologyId) async {
      final companyState = ref.watch(companyContextProvider);
      final companyId = companyState.selectedCompanyId;
      final revision = companyState.contextRevision;
      if (companyId == null) return null;

      final apiClient = ref.watch(apiClientProvider);
      final cancelToken = apiClient.createCancelToken();
      ref.onDispose(() {
        cancelToken.cancel('Benchmark disposed');
        apiClient.releaseCancelToken(cancelToken);
      });

      final result = await ref
          .read(analysisRepositoryProvider)
          .getBenchmark(
            companyId: companyId,
            methodologyId: methodologyId,
            cancelToken: cancelToken,
          );
      if (ref.read(companyContextProvider).contextRevision != revision) {
        return null;
      }
      return result;
    });

final evaluationResultByIdProvider = FutureProvider.autoDispose
    .family<EvaluationResult?, int>((ref, evaluationId) async {
      final companyState = ref.watch(companyContextProvider);
      final companyId = companyState.selectedCompanyId;
      final revision = companyState.contextRevision;
      if (companyId == null) return null;

      final apiClient = ref.watch(apiClientProvider);
      final cancelToken = apiClient.createCancelToken();
      ref.onDispose(() {
        cancelToken.cancel('Evaluation result disposed');
        apiClient.releaseCancelToken(cancelToken);
      });

      final result = await ref
          .read(analysisRepositoryProvider)
          .getEvaluationResults(
            evaluationId: evaluationId,
            companyId: companyId,
            cancelToken: cancelToken,
          );
      if (ref.read(companyContextProvider).contextRevision != revision) {
        return null;
      }
      return result;
    });

final evaluationComparisonProvider = FutureProvider.autoDispose
    .family<EvaluationComparisonResult?, (int, int)>((ref, ids) async {
      final companyState = ref.watch(companyContextProvider);
      final companyId = companyState.selectedCompanyId;
      final revision = companyState.contextRevision;
      if (companyId == null || ids.$1 == ids.$2) return null;

      final apiClient = ref.watch(apiClientProvider);
      final cancelToken = apiClient.createCancelToken();
      ref.onDispose(() {
        cancelToken.cancel('Comparison disposed');
        apiClient.releaseCancelToken(cancelToken);
      });

      final result = await ref
          .read(analysisRepositoryProvider)
          .compareEvaluations(
            companyId: companyId,
            evaluationId1: ids.$1,
            evaluationId2: ids.$2,
            cancelToken: cancelToken,
          );
      if (ref.read(companyContextProvider).contextRevision != revision) {
        return null;
      }
      return result;
    });

class AnalysisRepository {
  AnalysisRepository(this._client, this._evidenceRepo);

  final ApiClient _client;
  final EvidenceRepository _evidenceRepo;

  Future<EvaluationResult?> getLatestResults(
    int companyId, {
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/api/evaluations/results/me',
        queryParameters: {'company_id': companyId},
        cancelToken: cancelToken,
      );
      if (response.data == null) return null;
      return EvaluationResult.fromJson(response.data!);
    } on ApiException catch (e) {
      if (e.isNotFound && e.detailCode == 'No evaluations found') {
        return null;
      }
      rethrow;
    }
  }

  Future<EvaluationResult?> getEvaluationResults({
    required int evaluationId,
    required int companyId,
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/evaluations/$evaluationId/results',
      queryParameters: {'company_id': companyId},
      cancelToken: cancelToken,
    );
    if (response.data == null) return null;
    return EvaluationResult.fromJson(response.data!);
  }

  Future<EvaluationComparisonResult> compareEvaluations({
    required int companyId,
    required int evaluationId1,
    required int evaluationId2,
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/evaluations/compare',
      queryParameters: {
        'company_id': companyId,
        'evaluation_id_1': evaluationId1,
        'evaluation_id_2': evaluationId2,
      },
      cancelToken: cancelToken,
    );
    return EvaluationComparisonResult.fromJson(
      response.data ?? const <String, dynamic>{},
    );
  }

  Future<AiExplanationResult> generateAiExplanation(int evaluationId) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/api/evaluations/$evaluationId/ai-explanation',
    );
    return AiExplanationResult.fromJson(
      response.data ?? const <String, dynamic>{},
    );
  }

  Future<List<HistoryEvaluationItem>> getHistory(
    int companyId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/evaluations/history/me',
      queryParameters: {'company_id': companyId},
      cancelToken: cancelToken,
    );
    final rawHistory =
        (response.data?['history'] as List<dynamic>?) ?? const [];
    return rawHistory
        .whereType<Map<String, dynamic>>()
        .map(HistoryEvaluationItem.fromJson)
        .toList();
  }

  Future<List<HistoryEvaluationItem>> getHistoricalDashboard(
    int companyId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/evaluations/dashboard/history/me',
      queryParameters: {'company_id': companyId},
      cancelToken: cancelToken,
    );
    final rawHistory =
        (response.data?['history'] as List<dynamic>?) ?? const [];
    return rawHistory
        .whereType<Map<String, dynamic>>()
        .map(HistoryEvaluationItem.fromJson)
        .toList();
  }

  Future<BenchmarkResult> getBenchmark({
    required int companyId,
    required int methodologyId,
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/benchmark',
      queryParameters: {
        'company_id': companyId,
        'methodology_id': methodologyId,
      },
      cancelToken: cancelToken,
    );
    return BenchmarkResult.fromJson(response.data ?? const <String, dynamic>{});
  }

  Future<File> downloadCorporateReportPdf(int evaluationId) async {
    final response = await _client.get<List<int>>(
      '/api/evaluations/$evaluationId/report/pdf',
      responseType: ResponseType.bytes,
    );
    final dir = await getTemporaryDirectory();
    final reportsDir = Directory('${dir.path}/asg_reports');
    if (!await reportsDir.exists()) {
      await reportsDir.create(recursive: true);
    }
    final file = File('${reportsDir.path}/reporte-asg-$evaluationId.pdf');
    await file.writeAsBytes(response.data ?? const <int>[], flush: true);
    return file;
  }

  EvidenceRepository get evidenceRepository => _evidenceRepo;
}
