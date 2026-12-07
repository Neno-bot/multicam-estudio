import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/models/virtual_set_config.dart';

/// Guarda permanentemente escenarios virtuales personalizados (imágenes o videos MP4 en bucle)
/// subidos por el usuario para usarlos en el módulo SET 3D.
class VirtualSetStore {
  static const String _indexFile = 'nenocam_virtual_sets.json';
  static const String _folder = 'nenocam_virtual_sets';
  static const int _maxVideoCopyBytes = 80 * 1024 * 1024;

  Future<Directory> _getDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}${Platform.pathSeparator}$_folder');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _getIndexFile() async {
    final docs = await getApplicationDocumentsDirectory();
    return File('${docs.path}${Platform.pathSeparator}$_indexFile');
  }

  Future<String> persistFile(
    String sourcePath,
    String uniqueId, {
    required bool isVideo,
  }) async {
    try {
      final src = File(sourcePath);
      if (!await src.exists()) return sourcePath;
      final dir = await _getDir();
      if (sourcePath.startsWith(dir.path)) return sourcePath;
      if (isVideo && await src.length() > _maxVideoCopyBytes) {
        return sourcePath;
      }

      final dotIdx = sourcePath.lastIndexOf('.');
      final fallback = isVideo ? '.mp4' : '.png';
      final rawExt =
          dotIdx != -1 ? sourcePath.substring(dotIdx).toLowerCase() : fallback;
      final safeExt =
          rawExt.length <= 6 && rawExt.startsWith('.') ? rawExt : fallback;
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
      final dir = await _getDir();
      if (!filePath.startsWith(dir.path)) return;
      final f = File(filePath);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  Future<List<CustomVirtualSetItem>> loadSets() async {
    try {
      final file = await _getIndexFile();
      if (!await file.exists()) return const [];
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];

      final result = <CustomVirtualSetItem>[];
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final item =
            CustomVirtualSetItem.fromJson(Map<String, dynamic>.from(entry));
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

  Future<void> saveSets(List<CustomVirtualSetItem> sets) async {
    try {
      final file = await _getIndexFile();
      final payload = jsonEncode(sets.map((s) => s.toJson()).toList());
      await file.writeAsString(payload, flush: true);
    } catch (_) {}
  }
}
