import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Limpia archivos temporales sensibles (evidencias descargadas y reportes PDF) al cerrar sesión.
Future<void> clearSensitiveTempFiles() async {
  try {
    final tempDir = await getTemporaryDirectory();
    for (final folder in const ['asg_evidences', 'asg_reports']) {
      final target = Directory('${tempDir.path}/$folder');
      if (await target.exists()) {
        await target.delete(recursive: true);
      }
    }
  } catch (_) {
    // En pruebas unitarias sin canal de plataforma `path_provider` no está disponible.
  }
}
