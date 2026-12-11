/// Filtros profesionales de color en tiempo real por GPU (0 % CPU extra).
/// Se aplican a las cámaras / estudio en vivo y se reflejan en Live RTMP y Grabación 1080p,
/// sin alterar los colores originales de tu Logo, Rótulos ni Capas.
enum VideoFilterPreset {
  natural(
    'Natural',
    'Sin filtro',
    [0xFF334155, 0xFF1E293B],
    [
      1.0, 0.0, 0.0, 0.0, 0.0,
      0.0, 1.0, 0.0, 0.0, 0.0,
      0.0, 0.0, 1.0, 0.0, 0.0,
      0.0, 0.0, 0.0, 1.0, 0.0,
    ],
  ),
  tvStudio(
    'Estudio TV',
    'Contraste y tono broadcast',
    [0xFF0EA5E9, 0xFF1E3A8A],
    [
      1.08, 0.02, -0.02, 0.0, 4.0,
      0.01, 1.06, -0.01, 0.0, 3.0,
      -0.02, 0.02, 1.08, 0.0, 4.0,
      0.0, 0.0, 0.0, 1.0, 0.0,
    ],
  ),
  hdClarity(
    'Claridad HD',
    'Rostro más nítido y limpio',
    [0xFF22C55E, 0xFF0F766E],
    [
      1.15, -0.02, -0.02, 0.0, -4.0,
      -0.02, 1.14, -0.02, 0.0, -4.0,
      -0.02, -0.02, 1.15, 0.0, -3.0,
      0.0, 0.0, 0.0, 1.0, 0.0,
    ],
  ),
  warmSkin(
    'Piel Pro',
    'Suaviza brillos y tono cálido',
    [0xFFF59E0B, 0xFF92400E],
    [
      1.06, 0.05, -0.01, 0.0, 9.0,
      0.03, 1.02, -0.01, 0.0, 5.0,
      -0.01, 0.01, 0.93, 0.0, 2.0,
      0.0, 0.0, 0.0, 1.0, 0.0,
    ],
  ),
  cinemaCool(
    'Cine Frío',
    'Estilo podcast / cine',
    [0xFF06B6D4, 0xFF0F172A],
    [
      1.02, -0.02, -0.04, 0.0, -4.0,
      -0.02, 1.04, 0.02, 0.0, 2.0,
      -0.04, 0.06, 1.16, 0.0, 10.0,
      0.0, 0.0, 0.0, 1.0, 0.0,
    ],
  ),
  vividHd(
    'Vívido HD',
    'Colores intensos concierto',
    [0xFFEC4899, 0xFF7C3AED],
    [
      1.22, -0.08, -0.04, 0.0, 4.0,
      -0.06, 1.18, -0.04, 0.0, 4.0,
      -0.06, -0.06, 1.22, 0.0, 4.0,
      0.0, 0.0, 0.0, 1.0, 0.0,
    ],
  ),
  lowLight(
    'Noche Clara',
    'Levanta luz en lugares oscuros',
    [0xFF38BDF8, 0xFF312E81],
    [
      1.16, 0.02, 0.0, 0.0, 18.0,
      0.0, 1.16, 0.02, 0.0, 18.0,
      0.0, 0.02, 1.18, 0.0, 20.0,
      0.0, 0.0, 0.0, 1.0, 0.0,
    ],
  ),
  noirBw(
    'Blanco y Negro',
    'Monocromo cinematográfico',
    [0xFF94A3B8, 0xFF0F172A],
    [
      0.34, 0.68, 0.12, 0.0, -14.0,
      0.34, 0.68, 0.12, 0.0, -14.0,
      0.34, 0.68, 0.12, 0.0, -14.0,
      0.0, 0.0, 0.0, 1.0, 0.0,
    ],
  ),
  vintageFilm(
    'Vintage Cine',
    'Película cálida suave',
    [0xFFD97706, 0xFF451A03],
    [
      1.08, 0.14, 0.04, 0.0, 10.0,
      0.06, 0.98, 0.04, 0.0, 6.0,
      0.02, 0.08, 0.80, 0.0, 8.0,
      0.0, 0.0, 0.0, 1.0, 0.0,
    ],
  );

  final String label;
  final String subtitle;
  final List<int> swatchColors;
  final List<double> matrix;

  const VideoFilterPreset(
    this.label,
    this.subtitle,
    this.swatchColors,
    this.matrix,
  );
}

class VideoFilterConfig {
  final VideoFilterPreset preset;
  final double intensity; // 0.0 .. 1.0
  final double brightness; // -0.25 .. +0.25
  final double contrast; // 0.75 .. 1.35
  final double warmth; // -0.20 (frío) .. +0.20 (cálido)

  const VideoFilterConfig({
    this.preset = VideoFilterPreset.natural,
    this.intensity = 0.85,
    this.brightness = 0.0,
    this.contrast = 1.0,
    this.warmth = 0.0,
  });

  bool get isActive =>
      (preset != VideoFilterPreset.natural && intensity > 0.01) ||
      brightness.abs() > 0.01 ||
      (contrast - 1.0).abs() > 0.01 ||
      warmth.abs() > 0.01;

  /// Combina el preset interpolado por `intensity` con `contrast`, `brightness` y `warmth`.
  List<double> buildColorMatrix() {
    final t = preset == VideoFilterPreset.natural
        ? 0.0
        : intensity.clamp(0.0, 1.0);
    const id = <double>[
      1, 0, 0, 0, 0,
      0, 1, 0, 0, 0,
      0, 0, 1, 0, 0,
      0, 0, 0, 1, 0,
    ];

    final base = List<double>.filled(20, 0.0);
    for (int i = 0; i < 20; i++) {
      base[i] = id[i] + (preset.matrix[i] - id[i]) * t;
    }

    final c = contrast.clamp(0.75, 1.35);
    final bOffset = brightness.clamp(-0.25, 0.25) * 255.0;
    final cOffset = (1.0 - c) * 128.0 + bOffset;
    final w = warmth.clamp(-0.20, 0.20);
    final rScale = 1.0 + w * 0.55;
    final gScale = 1.0 + w * 0.12;
    final bScale = 1.0 - w * 0.60;
    final scales = [rScale, gScale, bScale];

    for (int row = 0; row < 3; row++) {
      final r = row * 5;
      final sc = c * scales[row];
      base[r] *= sc;
      base[r + 1] *= sc;
      base[r + 2] *= sc;
      base[r + 4] = base[r + 4] * sc + cOffset;
    }
    return base;
  }

  VideoFilterConfig copyWith({
    VideoFilterPreset? preset,
    double? intensity,
    double? brightness,
    double? contrast,
    double? warmth,
  }) {
    return VideoFilterConfig(
      preset: preset ?? this.preset,
      intensity: intensity ?? this.intensity,
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      warmth: warmth ?? this.warmth,
    );
  }
}
