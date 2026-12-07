/// 5 Estudios de TV fotorrealistas integrados (cero texto en vivo, encuadre cercano sin techo)
enum BuiltInVirtualSet {
  news(
    'Noticiero',
    'assets/virtual_sets/set_noticiero.jpg',
    baseScale: 1.54,
    yAlign: 0.88,
    ledTopFraction: 0.09,
  ),
  sports(
    'Deportes',
    'assets/virtual_sets/set_deportes.jpg',
    baseScale: 1.56,
    yAlign: 0.92,
    ledTopFraction: 0.09,
  ),
  christian(
    'Canal Cristiano',
    'assets/virtual_sets/set_cristiano.jpg',
    baseScale: 1.50,
    yAlign: 0.88,
    ledTopFraction: 0.11,
  ),
  liveMusic(
    'En Vivo Músicos',
    'assets/virtual_sets/set_musicos.jpg',
    baseScale: 1.62,
    yAlign: 0.94,
    ledTopFraction: 0.13,
  ),
  podcast(
    'Podcast',
    'assets/virtual_sets/set_podcast.jpg',
    baseScale: 1.46,
    yAlign: 0.80,
    ledTopFraction: 0.08,
  );

  final String label;
  final String assetPath;
  final double baseScale;
  final double yAlign;
  final double ledTopFraction;

  const BuiltInVirtualSet(
    this.label,
    this.assetPath, {
    required this.baseScale,
    required this.yAlign,
    required this.ledTopFraction,
  });

  static BuiltInVirtualSet fromName(String? raw) {
    for (final s in BuiltInVirtualSet.values) {
      if (s.name == raw) return s;
    }
    return BuiltInVirtualSet.news;
  }
}

/// Cómo se integra la cámara real de las personas con el Escenario 3D
/// (mantiene a las personas 100% nítidas sin recortes artificiales ni artefactos)
enum VirtualSetCameraMode {
  ledCenterScreen('Pantalla LED'),
  cinemaFrame('Cuadro Cine'),
  ambientOnly('Solo Escenario');

  final String label;
  const VirtualSetCameraMode(this.label);

  static VirtualSetCameraMode fromName(String? raw) {
    for (final m in VirtualSetCameraMode.values) {
      if (m.name == raw) return m;
    }
    return VirtualSetCameraMode.ledCenterScreen;
  }
}

enum VirtualSetMotion {
  off('Quieto', 0.0),
  subtle('Sutil', 0.65),
  dynamicMotion('Dinámico', 1.0);

  final String label;
  final double factor;
  const VirtualSetMotion(this.label, this.factor);

  static VirtualSetMotion fromName(String? raw) {
    for (final m in VirtualSetMotion.values) {
      if (m.name == raw) return m;
    }
    return VirtualSetMotion.subtle;
  }
}

/// Escenario personalizado subido por el usuario (Foto 16:9 o Video MP4 en bucle)
class CustomVirtualSetItem {
  final String id;
  final String name;
  final String filePath;
  final bool isVideo;

  const CustomVirtualSetItem({
    required this.id,
    required this.name,
    required this.filePath,
    this.isVideo = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'filePath': filePath,
        'isVideo': isVideo,
      };

  factory CustomVirtualSetItem.fromJson(Map<String, dynamic> json) {
    return CustomVirtualSetItem(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Escenario',
      filePath: (json['filePath'] as String?) ?? '',
      isVideo: json['isVideo'] == true,
    );
  }
}

class VirtualSetConfig {
  final bool isEnabled;
  final BuiltInVirtualSet builtInSet;
  final String? customSetId;
  final VirtualSetCameraMode cameraMode;
  final VirtualSetMotion motion;
  final bool spotlightsEnabled;
  final bool particlesEnabled;
  final double lightIntensity; // 0.2 .. 1.0
  final double zoomLevel; // 1.0 .. 1.45 (acercamiento extra sobre encuadre sin techo)

  const VirtualSetConfig({
    this.isEnabled = false,
    this.builtInSet = BuiltInVirtualSet.news,
    this.customSetId,
    this.cameraMode = VirtualSetCameraMode.ledCenterScreen,
    this.motion = VirtualSetMotion.subtle,
    this.spotlightsEnabled = true,
    this.particlesEnabled = true,
    this.lightIntensity = 0.78,
    this.zoomLevel = 1.0,
  });

  VirtualSetConfig copyWith({
    bool? isEnabled,
    BuiltInVirtualSet? builtInSet,
    String? customSetId,
    bool clearCustomSet = false,
    VirtualSetCameraMode? cameraMode,
    VirtualSetMotion? motion,
    bool? spotlightsEnabled,
    bool? particlesEnabled,
    double? lightIntensity,
    double? zoomLevel,
  }) {
    return VirtualSetConfig(
      isEnabled: isEnabled ?? this.isEnabled,
      builtInSet: builtInSet ?? this.builtInSet,
      customSetId:
          clearCustomSet ? null : (customSetId ?? this.customSetId),
      cameraMode: cameraMode ?? this.cameraMode,
      motion: motion ?? this.motion,
      spotlightsEnabled: spotlightsEnabled ?? this.spotlightsEnabled,
      particlesEnabled: particlesEnabled ?? this.particlesEnabled,
      lightIntensity: lightIntensity ?? this.lightIntensity,
      zoomLevel: zoomLevel ?? this.zoomLevel,
    );
  }
}
