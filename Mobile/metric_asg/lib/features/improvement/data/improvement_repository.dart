import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_client.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../../analysis/data/analysis_repository.dart';
import '../../analysis/models/analysis_models.dart';
import '../models/improvement_models.dart';

class ImprovementPlanBundle {
  const ImprovementPlanBundle({
    required this.evaluationId,
    required this.actions,
    required this.progress,
  });

  final int evaluationId;
  final List<ImprovementAction> actions;
  final ImprovementProgress progress;
}

final improvementRepositoryProvider = Provider<ImprovementRepository>((ref) {
  return ImprovementRepository(ref.watch(apiClientProvider));
});

final completedEvaluationsForPlanProvider =
    FutureProvider.autoDispose<List<HistoryEvaluationItem>>((ref) async {
      final companyState = ref.watch(companyContextProvider);
      final companyId = companyState.selectedCompanyId;
      final revision = companyState.contextRevision;
      if (companyId == null) return const [];

      final apiClient = ref.watch(apiClientProvider);
      final cancelToken = apiClient.createCancelToken();
      ref.onDispose(() {
        cancelToken.cancel('Plan evaluations disposed');
        apiClient.releaseCancelToken(cancelToken);
      });

      final list = await ref
          .read(analysisRepositoryProvider)
          .getHistory(companyId, cancelToken: cancelToken);
      if (ref.read(companyContextProvider).contextRevision != revision) {
        return const [];
      }
      return list.reversed.toList();
    });

final improvementPlanBundleProvider = FutureProvider.autoDispose
    .family<ImprovementPlanBundle?, int>((ref, evaluationId) async {
      final companyState = ref.watch(companyContextProvider);
      final revision = companyState.contextRevision;
      if (companyState.selectedCompanyId == null) return null;

      final apiClient = ref.watch(apiClientProvider);
      final cancelToken = apiClient.createCancelToken();
      ref.onDispose(() {
        cancelToken.cancel('Improvement plan disposed');
        apiClient.releaseCancelToken(cancelToken);
      });

      final repo = ref.read(improvementRepositoryProvider);
      final results = await Future.wait([
        repo.listActions(evaluationId, cancelToken: cancelToken),
        repo.getProgress(evaluationId, cancelToken: cancelToken),
      ]);

      if (ref.read(companyContextProvider).contextRevision != revision) {
        return null;
      }

      return ImprovementPlanBundle(
        evaluationId: evaluationId,
        actions: results[0] as List<ImprovementAction>,
        progress: results[1] as ImprovementProgress,
      );
    });

final aiRecommendationsProvider = FutureProvider.autoDispose
    .family<List<AiRecommendationItem>, int>((ref, evaluationId) async {
      final companyState = ref.watch(companyContextProvider);
      final revision = companyState.contextRevision;
      if (companyState.selectedCompanyId == null) return const [];

      final apiClient = ref.watch(apiClientProvider);
      final cancelToken = apiClient.createCancelToken();
      ref.onDispose(() {
        cancelToken.cancel('AI recommendations disposed');
        apiClient.releaseCancelToken(cancelToken);
      });

      final items = await ref
          .read(improvementRepositoryProvider)
          .listAiRecommendations(evaluationId, cancelToken: cancelToken);
      if (ref.read(companyContextProvider).contextRevision != revision) {
        return const [];
      }
      return items;
    });

class ImprovementRepository {
  ImprovementRepository(this._client);

  final ApiClient _client;

  Future<List<ImprovementAction>> listActions(
    int evaluationId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<List<dynamic>>(
      '/api/evaluations/$evaluationId/improvement-actions',
      cancelToken: cancelToken,
    );
    return (response.data ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ImprovementAction.fromJson)
        .toList();
  }

  Future<ImprovementProgress> getProgress(
    int evaluationId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/evaluations/$evaluationId/improvement-actions/progress',
      cancelToken: cancelToken,
    );
    return ImprovementProgress.fromJson(
      response.data ?? const <String, dynamic>{},
    );
  }

  Future<ImprovementAction> updateActionStatus({
    required int evaluationId,
    required int actionId,
    required ImprovementStatus status,
  }) async {
    final response = await _client.patch<Map<String, dynamic>>(
      '/api/evaluations/$evaluationId/improvement-actions/$actionId',
      data: {'status': status.apiValue},
    );
    return ImprovementAction.fromJson(
      response.data ?? const <String, dynamic>{},
    );
  }

  Future<ImprovementAction> createAction({
    required int evaluationId,
    required String title,
    required String gapDescription,
    required String description,
    required ImprovementPriority priority,
    required String responsible,
    required DateTime targetDate,
    int? indicatorId,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/api/evaluations/$evaluationId/improvement-actions',
      data: {
        'title': title.trim(),
        'gap_description': gapDescription.trim(),
        'description': description.trim(),
        'priority': priority.apiValue,
        'responsible': responsible.trim(),
        'target_date': DateFormat('yyyy-MM-dd').format(targetDate),
        if (indicatorId != null) 'indicator_id': indicatorId,
      },
    );
    return ImprovementAction.fromJson(
      response.data ?? const <String, dynamic>{},
    );
  }

  Future<ImprovementAction> updateAction({
    required int evaluationId,
    required int actionId,
    String? title,
    String? gapDescription,
    String? description,
    ImprovementPriority? priority,
    String? responsible,
    DateTime? targetDate,
    ImprovementStatus? status,
    int? indicatorId,
    bool clearIndicator = false,
  }) async {
    final payload = <String, dynamic>{
      if (title != null) 'title': title.trim(),
      if (gapDescription != null) 'gap_description': gapDescription.trim(),
      if (description != null) 'description': description.trim(),
      if (priority != null) 'priority': priority.apiValue,
      if (responsible != null) 'responsible': responsible.trim(),
      if (targetDate != null)
        'target_date': DateFormat('yyyy-MM-dd').format(targetDate),
      if (status != null) 'status': status.apiValue,
      if (clearIndicator)
        'indicator_id': null
      else if (indicatorId != null)
        'indicator_id': indicatorId,
    };
    final response = await _client.patch<Map<String, dynamic>>(
      '/api/evaluations/$evaluationId/improvement-actions/$actionId',
      data: payload,
    );
    return ImprovementAction.fromJson(
      response.data ?? const <String, dynamic>{},
    );
  }

  Future<List<AiRecommendationItem>> listAiRecommendations(
    int evaluationId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/evaluations/$evaluationId/ai-recommendations',
      cancelToken: cancelToken,
    );
    final raw =
        (response.data?['recommendations'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(AiRecommendationItem.fromJson)
        .toList();
  }

  Future<List<AiRecommendationItem>> generateAiRecommendations(
    int evaluationId,
  ) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/api/evaluations/$evaluationId/ai-recommendations',
    );
    final raw =
        (response.data?['recommendations'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(AiRecommendationItem.fromJson)
        .toList();
  }

  Future<void> reviewAiRecommendation({
    required int evaluationId,
    required int recommendationId,
    required String decision,
    String? description,
    ImprovementPriority? priority,
    String? responsible,
    DateTime? targetDate,
  }) async {
    final payload = <String, dynamic>{
      'decision': decision,
      'recommendation_id': recommendationId,
      if (decision == 'ACCEPT') ...{
        if (description != null && description.trim().isNotEmpty)
          'description': description.trim(),
        if (priority != null) 'priority': priority.apiValue,
        if (responsible != null) 'responsible': responsible.trim(),
        if (targetDate != null)
          'target_date': DateFormat('yyyy-MM-dd').format(targetDate),
      },
    };
    await _client.post<Map<String, dynamic>>(
      '/api/evaluations/$evaluationId/ai-recommendations/review',
      data: payload,
    );
  }
}
