import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/models/overlay_layer_item.dart';

class SavedOverlayBank {
  final List<OverlayLayerItem> layers;
  final WatermarkConfig watermark;

  const SavedOverlayBank({
    this.layers = const [],
    this.watermark = const WatermarkConfig(),
  });
}

/// Guarda permanentemente las CAPAS / OVERLAYS y la MARCA DE AGUA / LOGO que sube el usuario.
/// Copia cada archivo a una carpeta interna privada para que Android nunca borre temporales
/// al cerrar la app, dejando tus capas listas en 1 toque en cada transmisión.
class OverlayLayersStore {
  static const String _indexFileName = 'nenocam_overlays_bank.json';
  static const String _assetsFolder = 'nenocam_overlays';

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

  /// Copia un archivo elegido desde Galería o Archivos al almacenamiento permanente de la app.
  Future<String> persistAssetFile(String sourcePath, String uniqueId) async {
    try {
      final src = File(sourcePath);
      if (!await src.exists()) return sourcePath;

      final dir = await _getAssetsDir();
      if (sourcePath.startsWith(dir.path)) {
        return sourcePath;
      }

      final dotIdx = sourcePath.lastIndexOf('.');
      final rawExt = dotIdx != -1 ? sourcePath.substring(dotIdx).toLowerCase() : '.png';
      final safeExt = rawExt.length <= 6 && rawExt.startsWith('.') ? rawExt : '.png';
      final dest = File('${dir.path}${Platform.pathSeparator}$uniqueId$safeExt');
      await src.copy(dest.path);
      return dest.path;
    } catch (_) {
      return sourcePath;
    }
  }

  /// Elimina una copia interna si ya no se usa (nunca borra archivos fuera de nuestra carpeta privada).
  Future<void> deletePersistedAsset(String? filePath) async {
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

  Future<SavedOverlayBank> load() async {
    try {
      final file = await _getIndexFile();
      if (!await file.exists()) {
        return const SavedOverlayBank();
      }
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const SavedOverlayBank();

      final loadedLayers = <OverlayLayerItem>[];
      final rawLayers = decoded['layers'];
      if (rawLayers is List) {
        for (final entry in rawLayers) {
          if (entry is! Map) continue;
          final item = OverlayLayerItem.fromJson(Map<String, dynamic>.from(entry));
          if (item.id.isNotEmpty &&
              item.filePath.isNotEmpty &&
              await File(item.filePath).exists()) {
            loadedLayers.add(item);
          }
        }
      }

      WatermarkConfig watermark = const WatermarkConfig();
      final rawWm = decoded['watermark'];
      if (rawWm is Map) {
        final parsed = WatermarkConfig.fromJson(Map<String, dynamic>.from(rawWm));
        if (parsed.hasImage && await File(parsed.filePath!).exists()) {
          watermark = parsed;
        }
      }

      return SavedOverlayBank(layers: loadedLayers, watermark: watermark);
    } catch (_) {
      return const SavedOverlayBank();
    }
  }

  Future<void> save({
    required List<OverlayLayerItem> layers,
    required WatermarkConfig watermark,
  }) async {
    try {
      final file = await _getIndexFile();
      final payload = jsonEncode({
        'layers': layers.map((l) => l.toJson()).toList(),
        'watermark': watermark.toJson(),
      });
      await file.writeAsString(payload, flush: true);
    } catch (_) {
      // Silencioso: jamás interrumpe una transmisión en vivo
    }
  }
}
