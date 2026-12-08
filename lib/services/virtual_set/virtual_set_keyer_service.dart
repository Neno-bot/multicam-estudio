import 'package:flutter/services.dart';

class VirtualSetKeyerStartResult {
  final int textureId;
  final int width;
  final int height;
  final bool ready;

  const VirtualSetKeyerStartResult({
    required this.textureId,
    required this.width,
    required this.height,
    required this.ready,
  });

  double get aspectRatio =>
      height > 0 ? (width / height).clamp(0.4, 3.0) : (16.0 / 9.0);
}

/// Puente nativo hacia VirtualSetKeyer.kt (ML Kit Selfie Segmentation + Chroma Verde/Azul)
/// para recortar a la persona en tiempo real y colocarla directamente frente al Estudio TV 3D.
class VirtualSetKeyerService {
  static const MethodChannel _channel =
      MethodChannel('com.nenocam.studio/virtual_set_keyer');

  Future<VirtualSetKeyerStartResult?> startKeyer({
    required String trackId,
    required String mode,
    double sensitivity = 0.45,
    double smoothness = 0.18,
  }) async {
    try {
      final raw = await _channel.invokeMethod<dynamic>('startKeyer', {
        'trackId': trackId,
        'mode': mode,
        'sensitivity': sensitivity,
        'smoothness': smoothness,
      });
      if (raw is! Map) return null;
      final map = Map<String, dynamic>.from(raw);
      final texId = (map['textureId'] as num?)?.toInt();
      if (texId == null || texId < 0) return null;
      return VirtualSetKeyerStartResult(
        textureId: texId,
        width: (map['width'] as num?)?.toInt() ?? 960,
        height: (map['height'] as num?)?.toInt() ?? 540,
        ready: map['ready'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> updateConfig({
    String? mode,
    double? sensitivity,
    double? smoothness,
  }) async {
    try {
      await _channel.invokeMethod<dynamic>('updateConfig', {
        if (mode != null) 'mode': mode,
        if (sensitivity != null) 'sensitivity': sensitivity,
        if (smoothness != null) 'smoothness': smoothness,
      });
    } catch (_) {}
  }

  Future<void> stopKeyer() async {
    try {
      await _channel.invokeMethod<dynamic>('stopKeyer');
    } catch (_) {}
  }
}
