import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/models/broadcast_extras_config.dart';

/// Guarda permanentemente los perfiles/claves RTMP de YouTube Live y Facebook Live
/// en el almacenamiento privado de la app para salir al aire en 1 toque.
class RtmpProfileStore {
  static const String _fileName = 'nenocam_rtmp_profiles.json';

  Future<File> _getStorageFile() async {
    final docs = await getApplicationDocumentsDirectory();
    return File('${docs.path}${Platform.pathSeparator}$_fileName');
  }

  Future<List<SavedRtmpProfile>> loadProfiles() async {
    try {
      final file = await _getStorageFile();
      if (!await file.exists()) return const [];
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => SavedRtmpProfile.fromJson(Map<String, dynamic>.from(m)))
          .where((p) => p.id.isNotEmpty && p.name.trim().isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveProfiles(List<SavedRtmpProfile> profiles) async {
    try {
      final file = await _getStorageFile();
      final payload = jsonEncode(profiles.map((p) => p.toJson()).toList());
      await file.writeAsString(payload, flush: true);
    } catch (_) {}
  }
}
