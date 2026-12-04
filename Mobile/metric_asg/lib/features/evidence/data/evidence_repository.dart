import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/session/auth_state.dart';
import '../models/evaluation_evidence.dart';

final evidenceRepositoryProvider = Provider<EvidenceRepository>((ref) {
  return EvidenceRepository(ref.watch(apiClientProvider));
});

class EvidenceRepository {
  EvidenceRepository(this._client);

  final ApiClient _client;

  Future<List<EvaluationEvidence>> listEvidences(
    int evaluationId, {
    int? indicatorId,
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<List<dynamic>>(
      '/api/evaluations/$evaluationId/evidences',
      queryParameters: {if (indicatorId != null) 'indicator_id': indicatorId},
      cancelToken: cancelToken,
    );
    return (response.data ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(EvaluationEvidence.fromJson)
        .toList();
  }

  Future<EvaluationEvidence> createTextEvidence({
    required int evaluationId,
    required int indicatorId,
    required EvidenceType type,
    required String content,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/api/evaluations/$evaluationId/evidences',
      data: {
        'indicator_id': indicatorId,
        'type': type.apiValue,
        'content': content.trim(),
      },
    );
    return EvaluationEvidence.fromJson(
      response.data ?? const <String, dynamic>{},
    );
  }

  Future<EvaluationEvidence> uploadFileEvidence({
    required int evaluationId,
    required int indicatorId,
    required String filePath,
    required String fileName,
    ProgressCallback? onProgress,
  }) async {
    final mime =
        EvidenceValidator.resolveMimeForFilename(fileName) ??
        'application/octet-stream';
    final formData = FormData.fromMap({
      'indicator_id': indicatorId.toString(),
      'file': await MultipartFile.fromFile(
        filePath,
        filename: fileName,
        contentType: DioMediaType.parse(mime),
      ),
    });

    final response = await _client.post<Map<String, dynamic>>(
      '/api/evaluations/$evaluationId/evidences/upload',
      data: formData,
      onSendProgress: onProgress,
    );
    return EvaluationEvidence.fromJson(
      response.data ?? const <String, dynamic>{},
    );
  }

  Future<File> downloadEvidenceToTemp({
    required int evaluationId,
    required EvaluationEvidence evidence,
  }) async {
    final response = await _client.get<List<int>>(
      '/api/evaluations/$evaluationId/evidences/${evidence.id}/download',
      responseType: ResponseType.bytes,
    );
    final dir = await getTemporaryDirectory();
    final safeName = (evidence.originalFilename ?? 'evidencia_${evidence.id}')
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final cacheDir = Directory('${dir.path}/asg_evidences');
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }
    final file = File('${cacheDir.path}/${evidence.id}_$safeName');
    await file.writeAsBytes(response.data ?? const <int>[], flush: true);
    return file;
  }

  Future<void> deleteEvidence({
    required int evaluationId,
    required int evidenceId,
  }) async {
    await _client.delete<void>(
      '/api/evaluations/$evaluationId/evidences/$evidenceId',
    );
  }
}
