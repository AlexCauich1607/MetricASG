import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/session/auth_state.dart';
import '../models/evaluation_models.dart';

abstract class EvaluationGateway {
  Future<EvaluationStructure> getStructure({CancelToken? cancelToken});
  Future<EvaluationDraft?> getDraft(int companyId, {CancelToken? cancelToken});
  Future<EvaluationDraftSaveResult> saveDraft({
    required int companyId,
    required Map<int, int> responses,
  });
  Future<EvaluationSubmitResult> submitEvaluation({
    required int companyId,
    required Map<int, int> responses,
  });
}

final evaluationRepositoryProvider = Provider<EvaluationGateway>((ref) {
  return EvaluationRepository(ref.watch(apiClientProvider));
});

class EvaluationRepository implements EvaluationGateway {
  EvaluationRepository(this._client);

  final ApiClient _client;

  @override
  Future<EvaluationStructure> getStructure({CancelToken? cancelToken}) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/evaluations/structure/all',
      cancelToken: cancelToken,
    );
    return EvaluationStructure.fromJson(
      response.data ?? const <String, dynamic>{},
    );
  }

  @override
  Future<EvaluationDraft?> getDraft(
    int companyId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<dynamic>(
      '/api/evaluations/draft',
      queryParameters: {'company_id': companyId},
      cancelToken: cancelToken,
    );
    final data = response.data;
    if (data == null) {
      return null;
    }
    if (data is Map<String, dynamic>) {
      return EvaluationDraft.fromJson(data);
    }
    return null;
  }

  List<Map<String, int>> _serializeResponses(Map<int, int> responses) {
    final entries =
        responses.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    return entries
        .map(
          (entry) => {
            'indicator_id': entry.key,
            'indicator_answer_id': entry.value,
          },
        )
        .toList();
  }

  @override
  Future<EvaluationDraftSaveResult> saveDraft({
    required int companyId,
    required Map<int, int> responses,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/api/evaluations/draft',
      data: {
        'company_id': companyId,
        'responses': _serializeResponses(responses),
      },
    );
    return EvaluationDraftSaveResult.fromJson(
      response.data ?? const <String, dynamic>{},
    );
  }

  @override
  Future<EvaluationSubmitResult> submitEvaluation({
    required int companyId,
    required Map<int, int> responses,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/api/evaluations/submit',
      data: {
        'company_id': companyId,
        'responses': _serializeResponses(responses),
      },
    );
    return EvaluationSubmitResult.fromJson(
      response.data ?? const <String, dynamic>{},
    );
  }
}
