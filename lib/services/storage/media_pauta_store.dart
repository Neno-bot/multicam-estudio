import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/models/media_cue_item.dart';

/// Guarda permanentemente la PAUTA MEDIA (IMÁGENES y VIDEOS) del usuario.
/// Copia imágenes y videos ligeros (<= 80 MB) a la carpeta privada interna de la app
/// para que Android jamás los borre de caché y queden listos al reabrir NenoCam Studio.
class MediaPautaStore {
  static const String _indexFileName = 'nenocam_pauta_bank.json';
  static const String _assetsFolder = 'nenocam_pauta';
  static const int _maxVideoCopyBytes = 80 * 1024 * 1024; // 80 MB

  Future<Directory> _getAssetsDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}${Platform.pathSeparator}$_assetsFolder');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _getIndexFile() async {
    final docs = await getApplicationDocumentsDirectory();
    return File('${docs.path}${Platform.pathSeparator}$_indexFileName');
  }

  Future<String> persistCueFile(
    String sourcePath,
    String uniqueId, {
    required bool isVideo,
  }) async {
    try {
      final src = File(sourcePath);
      if (!await src.exists()) return sourcePath;

      final dir = await _getAssetsDir();
      if (sourcePath.startsWith(dir.path)) {
        return sourcePath;
      }

      if (isVideo) {
        final size = await src.length();
        if (size > _maxVideoCopyBytes) {
          // Para videos muy grandes (>80 MB) conservamos la ruta original para no duplicar almacenamiento
          return sourcePath;
        }
      }

      final dotIdx = sourcePath.lastIndexOf('.');
      final fallbackExt = isVideo ? '.mp4' : '.png';
      final rawExt =
          dotIdx != -1 ? sourcePath.substring(dotIdx).toLowerCase() : fallbackExt;
      final safeExt =
          rawExt.length <= 6 && rawExt.startsWith('.') ? rawExt : fallbackExt;
      final dest =
          File('${dir.path}${Platform.pathSeparator}$uniqueId$safeExt');
      await src.copy(dest.path);
      return dest.path;
    } catch (_) {
      return sourcePath;
    }
  }

  Future<void> deletePersistedFile(String? filePath) async {
    if (filePath == null || filePath.isEmpty) return;
    try {
      final dir = await _getAssetsDir();
      if (!filePath.startsWith(dir.path)) return;
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  Future<List<MediaCueItem>> loadCues() async {
    try {
      final file = await _getIndexFile();
      if (!await file.exists()) return const [];
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];

      final result = <MediaCueItem>[];
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final item = MediaCueItem.fromJson(Map<String, dynamic>.from(entry));
        if (item.id.isNotEmpty &&
            item.filePath.isNotEmpty &&
            await File(item.filePath).exists()) {
          result.add(item);
        }
      }
      return result;
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveCues(List<MediaCueItem> cues) async {
    try {
      final file = await _getIndexFile();
      final payload = jsonEncode(cues.map((c) => c.toJson()).toList());
      await file.writeAsString(payload, flush: true);
    } catch (_) {
      // Silencioso: nunca interrumpe una transmisión en vivo
    }
  }
}
