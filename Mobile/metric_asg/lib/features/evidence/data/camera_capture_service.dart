import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/session/auth_state.dart';

@immutable
class PendingCameraCapture {
  const PendingCameraCapture({
    required this.userId,
    required this.companyId,
    required this.indicatorId,
    required this.ambitIndex,
    required this.questionIndex,
    required this.createdAt,
    this.evaluationId,
  });

  final int userId;
  final int companyId;
  final int? evaluationId;
  final int indicatorId;
  final int ambitIndex;
  final int questionIndex;
  final DateTime createdAt;

  bool isExpired({
    DateTime? now,
    Duration maxAge = const Duration(minutes: 30),
  }) {
    final reference = now ?? DateTime.now().toUtc();
    return reference.difference(createdAt.toUtc()) > maxAge;
  }

  Map<String, dynamic> toJson() {
    return {
      'user_id': userId,
      'company_id': companyId,
      'evaluation_id': evaluationId,
      'indicator_id': indicatorId,
      'ambit_index': ambitIndex,
      'question_index': questionIndex,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }

  static PendingCameraCapture? fromJson(Map<String, dynamic> json) {
    final userId = (json['user_id'] as num?)?.toInt();
    final companyId = (json['company_id'] as num?)?.toInt();
    final indicatorId = (json['indicator_id'] as num?)?.toInt();
    final ambitIndex = (json['ambit_index'] as num?)?.toInt();
    final questionIndex = (json['question_index'] as num?)?.toInt();
    final createdAtRaw = json['created_at'] as String?;
    if (userId == null ||
        companyId == null ||
        indicatorId == null ||
        ambitIndex == null ||
        questionIndex == null ||
        createdAtRaw == null) {
      return null;
    }
    final createdAt = DateTime.tryParse(createdAtRaw);
    if (createdAt == null) return null;

    return PendingCameraCapture(
      userId: userId,
      companyId: companyId,
      evaluationId: (json['evaluation_id'] as num?)?.toInt(),
      indicatorId: indicatorId,
      ambitIndex: ambitIndex,
      questionIndex: questionIndex,
      createdAt: createdAt,
    );
  }
}

class PendingCameraCaptureStore {
  PendingCameraCaptureStore(this._ref);

  static const storageKey = 'metricasg_pending_camera_capture_v1';

  final Ref _ref;

  Future<void> save(PendingCameraCapture capture) async {
    final prefs = _ref.read(sharedPreferencesProvider);
    if (prefs == null) return;
    await prefs.setString(storageKey, jsonEncode(capture.toJson()));
  }

  PendingCameraCapture? readValid({DateTime? now}) {
    final prefs = _ref.read(sharedPreferencesProvider);
    final raw = prefs?.getString(storageKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final capture = PendingCameraCapture.fromJson(decoded);
      if (capture == null || capture.isExpired(now: now)) {
        return null;
      }
      return capture;
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() async {
    final prefs = _ref.read(sharedPreferencesProvider);
    if (prefs == null) return;
    await prefs.remove(storageKey);
  }
}

class LostCameraImageResult {
  const LostCameraImageResult({this.file, this.errorMessage});

  final XFile? file;
  final String? errorMessage;

  bool get isEmpty => file == null && errorMessage == null;
}

abstract class ImagePickerGateway {
  Future<XFile?> pickImage({
    required ImageSource source,
    int? imageQuality,
    double? maxWidth,
    double? maxHeight,
  });

  Future<LostCameraImageResult> retrieveLostImage();
}

class FlutterImagePickerGateway implements ImagePickerGateway {
  FlutterImagePickerGateway({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    int? imageQuality,
    double? maxWidth,
    double? maxHeight,
  }) {
    return _picker.pickImage(
      source: source,
      imageQuality: imageQuality,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
    );
  }

  @override
  Future<LostCameraImageResult> retrieveLostImage() async {
    try {
      final response = await _picker.retrieveLostData();
      if (response.isEmpty) {
        return const LostCameraImageResult();
      }
      if (response.file != null) {
        return LostCameraImageResult(file: response.file);
      }
      return LostCameraImageResult(
        errorMessage:
            response.exception?.message ??
            'No se pudo recuperar la fotografía tomada con la cámara.',
      );
    } catch (_) {
      return const LostCameraImageResult(
        errorMessage: 'Error al consultar la imagen capturada por el sistema.',
      );
    }
  }
}

final pendingCameraCaptureStoreProvider = Provider<PendingCameraCaptureStore>((
  ref,
) {
  return PendingCameraCaptureStore(ref);
});

final imagePickerGatewayProvider = Provider<ImagePickerGateway>((ref) {
  return FlutterImagePickerGateway();
});

/// Versión incremental por indicador para refrescar evidencias tras recuperar
/// una foto capturada por cámara si Android recreó la Activity.
final recoveredEvidenceTickProvider = StateProvider.family<int, int>(
  (ref, indicatorId) => 0,
);
