/// Escenarios virtuales 3D arquitectónicos incluidos (sin texto en pantalla, realistas y animados por GPU)
enum BuiltInVirtualSet {
  concertLights('Escenario Luces'),
  warmWood('Madera Cálida'),
  urbanLoft('Loft Nocturno'),
  modernBlue('Estudio Azul');

  final String label;
  const BuiltInVirtualSet(this.label);

  static BuiltInVirtualSet fromName(String? raw) {
    for (final s in BuiltInVirtualSet.values) {
      if (s.name == raw) return s;
    }
    return BuiltInVirtualSet.concertLights;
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
  subtle('Sutil', 0.55),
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

  const VirtualSetConfig({
    this.isEnabled = false,
    this.builtInSet = BuiltInVirtualSet.concertLights,
    this.customSetId,
    this.cameraMode = VirtualSetCameraMode.ledCenterScreen,
    this.motion = VirtualSetMotion.subtle,
    this.spotlightsEnabled = true,
    this.particlesEnabled = true,
    this.lightIntensity = 0.72,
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
    );
  }
}
