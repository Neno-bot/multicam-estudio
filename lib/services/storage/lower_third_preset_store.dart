import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/models/overlay_config.dart';

/// Guarda y carga el Banco de Rótulos Favoritos (1 toque) de forma persistente
/// en el almacenamiento privado de la app para no volver a escribirlos en cada en vivo.
class LowerThirdPresetStore {
  static const String _fileName = 'nenocam_rotulo_presets.json';

  static List<LowerThirdPreset> defaultPresets() => const [
        LowerThirdPreset(
          id: 'preset_alabanza',
          title: 'Alabanza y Adoración',
          subtitle: 'En Vivo',
          style: LowerThirdStyle.ministryGold,
        ),
        LowerThirdPreset(
          id: 'preset_predicacion',
          title: 'Predicación',
          subtitle: 'Palabra de Dios • En Vivo',
          style: LowerThirdStyle.classicRed,
        ),
        LowerThirdPreset(
          id: 'preset_bienvenidos',
          title: '¡Bienvenidos!',
          subtitle: 'Gracias por acompañarnos',
          style: LowerThirdStyle.broadcastBlue,
        ),
        LowerThirdPreset(
          id: 'preset_anuncios',
          title: 'Anuncios',
          subtitle: 'Comparte esta transmisión',
          style: LowerThirdStyle.minimalGlass,
        ),
      ];

  Future<File> _getStorageFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  Future<List<LowerThirdPreset>> loadPresets() async {
    try {
      final file = await _getStorageFile();
      if (!await file.exists()) {
        final defaults = defaultPresets();
        await savePresets(defaults);
        return defaults;
      }
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! List) return defaultPresets();
      final parsed = decoded
          .whereType<Map>()
          .map((m) => LowerThirdPreset.fromJson(Map<String, dynamic>.from(m)))
          .where((p) => p.id.isNotEmpty && p.title.trim().isNotEmpty)
          .toList();
      return parsed;
    } catch (_) {
      return defaultPresets();
    }
  }

  Future<void> savePresets(List<LowerThirdPreset> presets) async {
    try {
      final file = await _getStorageFile();
      final payload = jsonEncode(presets.map((p) => p.toJson()).toList());
      await file.writeAsString(payload, flush: true);
    } catch (_) {
      // Silencioso: nunca interrumpe una transmisión en vivo
    }
  }
}
