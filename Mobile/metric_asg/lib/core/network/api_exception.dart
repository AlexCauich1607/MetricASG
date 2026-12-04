import 'package:dio/dio.dart';

/// Excepción tipada de red y contrato HTTP sin exponer credenciales ni headers.
class ApiException implements Exception {
  const ApiException({
    required this.message,
    this.statusCode,
    this.detailCode,
    this.isCancelled = false,
    this.isNetworkError = false,
  });

  final String message;
  final int? statusCode;
  final String? detailCode;
  final bool isCancelled;
  final bool isNetworkError;

  bool get isUnauthorized => statusCode == 401;
  bool get isForbidden => statusCode == 403;
  bool get isNotFound => statusCode == 404;
  bool get isConflict => statusCode == 409;
  bool get isUnprocessable => statusCode == 422;

  factory ApiException.fromDio(DioException error) {
    if (error.type == DioExceptionType.cancel) {
      return const ApiException(
        message: 'La operación fue cancelada.',
        isCancelled: true,
      );
    }

    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError) {
      return const ApiException(
        message:
            'No fue posible conectar con el servidor. Verifica tu conexión.',
        isNetworkError: true,
      );
    }

    final response = error.response;
    final statusCode = response?.statusCode;
    final rawDetail = _extractDetail(response?.data);

    return ApiException(
      statusCode: statusCode,
      detailCode: rawDetail,
      message: _mapUserMessage(statusCode, rawDetail),
      isNetworkError: statusCode == null,
    );
  }

  static String? _extractDetail(dynamic data) {
    if (data is Map<String, dynamic>) {
      final detail = data['detail'];
      if (detail is String) {
        return detail;
      }
      if (detail is Map<String, dynamic> && detail['message'] is String) {
        return detail['message'] as String;
      }
    }
    return null;
  }

  static String _mapUserMessage(int? statusCode, String? detail) {
    switch (statusCode) {
      case 401:
        if (detail == 'Incorrect password') {
          return 'Correo o contraseña incorrectos.';
        }
        if (detail == 'The account is not active') {
          return 'Tu cuenta se encuentra inactiva.';
        }
        return 'Tu sesión expiró o no es válida. Inicia sesión nuevamente.';
      case 403:
        return 'No cuentas con permisos para realizar esta acción.';
      case 404:
        if (detail == 'User not found') {
          return 'Correo o contraseña incorrectos.';
        }
        if (detail == 'No evaluations found') {
          return 'Aún no hay evaluaciones completadas.';
        }
        return 'No se encontró el recurso solicitado.';
      case 409:
        if (detail != null && detail.contains('modified concurrently')) {
          return 'El borrador fue modificado concurrentemente. Recarga e inténtalo de nuevo.';
        }
        if (detail != null &&
            detail.contains('eligible for a new evaluation cycle')) {
          return 'La empresa aún no es elegible para un nuevo ciclo de evaluación.';
        }
        if (detail != null && detail.contains('Maximum of 5 evidences')) {
          return 'Se alcanzó el límite máximo de 5 evidencias por indicador.';
        }
        return 'Conflicto con el estado actual del recurso en el servidor.';
      case 413:
        return 'El archivo supera el tamaño máximo permitido (10 MB).';
      case 422:
        return 'Los datos enviados no cumplen con las validaciones del servidor.';
      case 503:
        return 'El servicio solicitado no está disponible temporalmente.';
      default:
        if (statusCode != null && statusCode >= 500) {
          return 'Ocurrió un error interno en el servidor. Inténtalo más tarde.';
        }
        return 'No fue posible completar la solicitud.';
    }
  }

  @override
  String toString() => 'ApiException($statusCode): $message';
}
