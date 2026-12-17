/// 5 Estudios de TV fotorrealistas integrados (cero texto en vivo, encuadre cercano sin techo)
enum BuiltInVirtualSet {
  news(
    'Noticiero',
    'assets/virtual_sets/set_noticiero.jpg',
    baseScale: 1.54,
    yAlign: 0.88,
    ledTopFraction: 0.09,
    lightWrapRgb: 0x38BDF8,
  ),
  sports(
    'Deportes',
    'assets/virtual_sets/set_deportes.jpg',
    baseScale: 1.56,
    yAlign: 0.92,
    ledTopFraction: 0.09,
    lightWrapRgb: 0x2563EB,
  ),
  christian(
    'Canal Cristiano',
    'assets/virtual_sets/set_cristiano.jpg',
    baseScale: 1.50,
    yAlign: 0.88,
    ledTopFraction: 0.11,
    lightWrapRgb: 0xF59E0B,
  ),
  liveMusic(
    'En Vivo Músicos',
    'assets/virtual_sets/set_musicos.jpg',
    baseScale: 1.62,
    yAlign: 0.94,
    ledTopFraction: 0.13,
    lightWrapRgb: 0x8B5CF6,
  ),
  podcast(
    'Podcast',
    'assets/virtual_sets/set_podcast.jpg',
    baseScale: 1.46,
    yAlign: 0.80,
    ledTopFraction: 0.08,
    lightWrapRgb: 0xF59E0B,
  );

  final String label;
  final String assetPath;
  final double baseScale;
  final double yAlign;
  final double ledTopFraction;
  final int lightWrapRgb;

  const BuiltInVirtualSet(
    this.label,
    this.assetPath, {
    required this.baseScale,
    required this.yAlign,
    required this.ledTopFraction,
    required this.lightWrapRgb,
  });

  static BuiltInVirtualSet fromName(String? raw) {
    for (final s in BuiltInVirtualSet.values) {
      if (s.name == raw) return s;
    }
    return BuiltInVirtualSet.news;
  }
}

/// Escritorios / Mesas de TV fotorrealistas en primer plano (100% QUITABLES — por defecto 'Sin Mesa')
enum VirtualStudioDesk {
  none('Sin Mesa', null),
  newsGlass('Noticiero', 'assets/virtual_desks/desk_noticiero.png'),
  sportsLed('Deportes', 'assets/virtual_desks/desk_deportes.png'),
  podcastWood('Podcast', 'assets/virtual_desks/desk_podcast.png'),
  christianPodium('Púlpito', 'assets/virtual_desks/desk_cristiano.png');

  final String label;
  final String? assetPath;
  const VirtualStudioDesk(this.label, this.assetPath);

  bool get hasDesk => assetPath != null;

  static VirtualStudioDesk fromName(String? raw) {
    for (final d in VirtualStudioDesk.values) {
      if (d.name == raw) return d;
    }
    return VirtualStudioDesk.none;
  }
}

/// Cómo se integra la cámara real de las personas con el Escenario 3D
enum VirtualSetCameraMode {
  personAi('Persona en Set', nativeKeyerMode: 'ai_person'),
  chromaGreen('Chroma Verde', nativeKeyerMode: 'chroma_green'),
  chromaBlue('Chroma Azul', nativeKeyerMode: 'chroma_blue'),
  ledCenterScreen('Pantalla LED'),
  ambientOnly('Solo Escenario');

  final String label;
  final String? nativeKeyerMode;
  const VirtualSetCameraMode(this.label, {this.nativeKeyerMode});

  bool get usesKeyer => nativeKeyerMode != null;

  static VirtualSetCameraMode fromName(String? raw) {
    for (final m in VirtualSetCameraMode.values) {
      if (m.name == raw) return m;
    }
    return VirtualSetCameraMode.personAi;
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

/// Modo de fluidez IA para adaptar el recorte a cualquier tablet (Tab A9 vs Tab S10 FE)
enum VirtualSetPerformanceMode {
  auto('Auto', 'auto'),
  fast('Fluido 30fps', 'fast'),
  hq('Ultra HD', 'hq');

  final String label;
  final String nativeId;
  const VirtualSetPerformanceMode(this.label, this.nativeId);

  static VirtualSetPerformanceMode fromName(String? raw) {
    for (final p in VirtualSetPerformanceMode.values) {
      if (p.name == raw || p.nativeId == raw) return p;
    }
    return VirtualSetPerformanceMode.auto;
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
  final double zoomLevel; // 1.0 .. 1.45
  final double keyerSensitivity; // 0.15 .. 0.90
  final double keyerSmoothness; // 0.05 .. 0.40
  final double personScale; // 0.65 .. 1.30
  final VirtualStudioDesk desk; // Quitable en 1 toque (por defecto none)
  final double deskScale; // 0.70 .. 1.30
  final bool lightWrapEnabled; // Luz de borde ambiental del estudio sobre hombros/cabello
  final VirtualSetPerformanceMode performanceMode; // Auto / Fluido 30fps (Tab A9) / Ultra HD
  final bool hdSharpenEnabled; // Nitidez HD broadcast con coring anti-ruido sobre la persona

  const VirtualSetConfig({
    this.isEnabled = false,
    this.builtInSet = BuiltInVirtualSet.news,
    this.customSetId,
    this.cameraMode = VirtualSetCameraMode.personAi,
    this.motion = VirtualSetMotion.subtle,
    this.spotlightsEnabled = true,
    this.particlesEnabled = true,
    this.lightIntensity = 0.78,
    this.zoomLevel = 1.0,
    this.keyerSensitivity = 0.45,
    this.keyerSmoothness = 0.18,
    this.personScale = 1.0,
    this.desk = VirtualStudioDesk.none,
    this.deskScale = 1.0,
    this.lightWrapEnabled = false,
    this.performanceMode = VirtualSetPerformanceMode.auto,
    this.hdSharpenEnabled = true,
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
    double? keyerSensitivity,
    double? keyerSmoothness,
    double? personScale,
    VirtualStudioDesk? desk,
    double? deskScale,
    bool? lightWrapEnabled,
    VirtualSetPerformanceMode? performanceMode,
    bool? hdSharpenEnabled,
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
      keyerSensitivity: keyerSensitivity ?? this.keyerSensitivity,
      keyerSmoothness: keyerSmoothness ?? this.keyerSmoothness,
      personScale: personScale ?? this.personScale,
      desk: desk ?? this.desk,
      deskScale: deskScale ?? this.deskScale,
      lightWrapEnabled: lightWrapEnabled ?? this.lightWrapEnabled,
      performanceMode: performanceMode ?? this.performanceMode,
      hdSharpenEnabled: hdSharpenEnabled ?? this.hdSharpenEnabled,
    );
  }
}
