enum TransitionMode {
  cut('CUT'),
  fade('FADE'),
  stinger('LOGO');

  final String label;
  const TransitionMode(this.label);
}

/// Modo de plano multicámara del Monitor EN VIVO (PGM):
/// - single: cámara, imagen o video a cuadro completo
/// - pipCorner: diapositiva/video/cámara principal en grande + cámara en esquina (PiP)
/// - splitDual: 2 cámaras lado a lado (o diapositiva/video + cámara lado a lado)
enum ProgramLayoutMode {
  single('NORMAL'),
  pipCorner('PiP'),
  splitDual('2 CAM');

  final String label;
  const ProgramLayoutMode(this.label);
}

enum PipCorner {
  bottomRight('Inf. Der.'),
  bottomLeft('Inf. Izq.'),
  topRight('Sup. Der.'),
  topLeft('Sup. Izq.');

  final String label;
  const PipCorner(this.label);
}

enum LowerThirdStyle {
  classicRed('classic_red', 'Clásico'),
  broadcastBlue('broadcast_blue', 'Azul TV'),
  ministryGold('ministry_gold', 'Dorado'),
  minimalGlass('minimal_glass', 'Minimal');

  final String id;
  final String label;

  const LowerThirdStyle(this.id, this.label);

  static LowerThirdStyle fromId(String? raw) {
    for (final style in LowerThirdStyle.values) {
      if (style.id == raw) return style;
    }
    return LowerThirdStyle.classicRed;
  }
}

class LowerThirdPreset {
  final String id;
  final String title;
  final String subtitle;
  final LowerThirdStyle style;

  const LowerThirdPreset({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.style = LowerThirdStyle.classicRed,
  });

  LowerThirdPreset copyWith({
    String? id,
    String? title,
    String? subtitle,
    LowerThirdStyle? style,
  }) {
    return LowerThirdPreset(
      id: id ?? this.id,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      style: style ?? this.style,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'style': style.id,
      };

  factory LowerThirdPreset.fromJson(Map<String, dynamic> json) {
    return LowerThirdPreset(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      subtitle: (json['subtitle'] as String?) ?? '',
      style: LowerThirdStyle.fromId(json['style'] as String?),
    );
  }
}

class OverlayConfig {
  final bool isVisible;
  final String title;
  final String subtitle;
  final LowerThirdStyle style;
  final String? activePresetId;

  const OverlayConfig({
    this.isVisible = false,
    this.title = 'EN DIRECTO',
    this.subtitle = 'NenoCam Studio',
    this.style = LowerThirdStyle.classicRed,
    this.activePresetId,
  });

  OverlayConfig copyWith({
    bool? isVisible,
    String? title,
    String? subtitle,
    LowerThirdStyle? style,
    String? activePresetId,
    bool clearActivePresetId = false,
  }) {
    return OverlayConfig(
      isVisible: isVisible ?? this.isVisible,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      style: style ?? this.style,
      activePresetId: clearActivePresetId
          ? null
          : (activePresetId ?? this.activePresetId),
    );
  }
}
