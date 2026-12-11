import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../core/models/virtual_set_config.dart';

/// Escenario Virtual 3D fotorrealista de televisión moderna (ultra fluido, CERO bloqueo WebRTC):
/// - La capa animada del estudio vive aislada en su propio RepaintBoundary SIN MaskFilter.blur
///   pesado y SIN reconstruir nunca la cámara / persona (RTCVideoView / Texture) en cada cuadro.
/// - Soporta colocar a la PERSONA directamente dentro del Estudio TV 3D (IA sin tela verde o
///   Chroma Verde/Azul) además de Pantalla LED y Solo Escenario.
class VirtualSetStage extends StatefulWidget {
  final VirtualSetConfig config;
  final CustomVirtualSetItem? customSet;
  final VideoPlayerController? customVideoController;
  final Widget? liveFeedChild;
  final bool hasLiveFeed;
  final bool isCameraFeed;
  final int? keyedTextureId;
  final double keyedAspectRatio;

  const VirtualSetStage({
    super.key,
    required this.config,
    this.customSet,
    this.customVideoController,
    this.liveFeedChild,
    this.hasLiveFeed = false,
    this.isCameraFeed = false,
    this.keyedTextureId,
    this.keyedAspectRatio = 16 / 9,
  });

  @override
  State<VirtualSetStage> createState() => _VirtualSetStageState();
}

class _VirtualSetStageState extends State<VirtualSetStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
    _syncRunning();
  }

  @override
  void didUpdateWidget(covariant VirtualSetStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncRunning();
  }

  void _syncRunning() {
    final needsAnim = widget.config.isEnabled &&
        (widget.config.motion != VirtualSetMotion.off ||
            widget.config.spotlightsEnabled ||
            widget.config.particlesEnabled);
    if (needsAnim) {
      if (!_anim.isAnimating) {
        _anim.repeat();
      }
    } else if (_anim.isAnimating) {
      _anim.stop();
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  Color _rimGlowColor() {
    switch (widget.config.builtInSet) {
      case BuiltInVirtualSet.news:
        return const Color(0xFF38BDF8);
      case BuiltInVirtualSet.sports:
        return const Color(0xFF2563EB);
      case BuiltInVirtualSet.christian:
        return const Color(0xFFF59E0B);
      case BuiltInVirtualSet.liveMusic:
        return const Color(0xFF8B5CF6);
      case BuiltInVirtualSet.podcast:
        return const Color(0xFFD97706);
    }
  }

  Widget _buildStaticBackdropMedia({
    required bool hasCustomVideo,
    required bool hasCustomImage,
    required CustomVirtualSetItem? custom,
    required BuiltInVirtualSet builtInSet,
  }) {
    if (hasCustomVideo) {
      final vc = widget.customVideoController!;
      final ar = vc.value.aspectRatio > 0 ? vc.value.aspectRatio : (16 / 9);
      return FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: ar * 100,
          height: 100,
          child: VideoPlayer(vc),
        ),
      );
    }
    if (hasCustomImage && custom != null) {
      return Image.file(
        File(custom.filePath),
        fit: BoxFit.cover,
        cacheWidth: 1600,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF070A12)),
      );
    }
    return Image.asset(
      builtInSet.assetPath,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF070A12)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.config;
    final custom = widget.customSet;
    final hasCustomVideo = custom != null &&
        custom.isVideo &&
        widget.customVideoController != null &&
        widget.customVideoController!.value.isInitialized;
    final hasCustomImage = custom != null && !custom.isVideo;
    final isBuiltIn = !hasCustomVideo && !hasCustomImage;
    final isPodcast = isBuiltIn && cfg.builtInSet == BuiltInVirtualSet.podcast;

    final baseScale = isBuiltIn ? cfg.builtInSet.baseScale : 1.0;
    final yAlign = isBuiltIn ? cfg.builtInSet.yAlign : 0.0;
    final rim = _rimGlowColor();

    final backdropMedia = _buildStaticBackdropMedia(
      hasCustomVideo: hasCustomVideo,
      hasCustomImage: hasCustomImage,
      custom: custom,
      builtInSet: cfg.builtInSet,
    );

    // Determinar capa frontal de persona / cámara (fuera del AnimatedBuilder para CERO lag)
    final bool useKeyedPerson = cfg.cameraMode.usesKeyer &&
        widget.isCameraFeed &&
        widget.keyedTextureId != null;
    final bool showLedFallbackFeed = widget.hasLiveFeed &&
        widget.liveFeedChild != null &&
        !useKeyedPerson &&
        cfg.cameraMode != VirtualSetCameraMode.ambientOnly;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final feedW = w * 0.65;
        final feedH = feedW * 9.0 / 16.0;
        final feedTop =
            h * (isBuiltIn ? cfg.builtInSet.ledTopFraction : 0.12);

        return Stack(
          fit: StackFit.expand,
          children: [
            // === CAPA 1 (AISLADA EN GPU): Fondo 3D vivo en bucle (NUNCA reconstruye la cámara) ===
            RepaintBoundary(
              child: ClipRect(
                child: AnimatedBuilder(
                  animation: _anim,
                  child: backdropMedia,
                  builder: (context, staticBg) {
                    final t = _anim.value * math.pi * 2.0;
                    final mf = cfg.motion.factor;
                    final panX = math.sin(t) * w * 0.050 * mf;
                    final panY = -(0.0055 + 0.0055 * math.cos(t * 2.0)) * h * mf;
                    final customOverscan = isBuiltIn ? 1.0 : (1.0 + 0.12 * mf);
                    final motionZoom = 1.0 + (0.042 + 0.032 * math.sin(t)) * mf;
                    final totalScale =
                        baseScale * customOverscan * cfg.zoomLevel * motionZoom;

                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        Transform.translate(
                          offset: Offset(panX, panY),
                          child: Transform.scale(
                            scale: totalScale,
                            alignment: Alignment(0.0, yAlign),
                            child: staticBg,
                          ),
                        ),
                        if (cfg.spotlightsEnabled || cfg.particlesEnabled)
                          IgnorePointer(
                            child: CustomPaint(
                              painter: _FastGpuStudioAtmospherePainter(
                                setType: cfg.builtInSet,
                                phase: t,
                                drawSpotlights: cfg.spotlightsEnabled,
                                drawParticles: cfg.particlesEnabled,
                                intensity: cfg.lightIntensity,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),

            // === CAPA 2A: PERSONA REAL RECORTADA DIRECTAMENTE FRENTE AL ESTUDIO 3D ===
            if (useKeyedPerson)
              Positioned.fill(
                child: RepaintBoundary(
                  child: ClipRect(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Transform.scale(
                        scale: cfg.personScale,
                        alignment: Alignment.bottomCenter,
                        child: SizedBox.expand(
                          child: FittedBox(
                            fit: BoxFit.cover,
                            alignment: Alignment.bottomCenter,
                            child: SizedBox(
                              width: widget.keyedAspectRatio * 100.0,
                              height: 100.0,
                              child: Texture(
                                textureId: widget.keyedTextureId!,
                                filterQuality: FilterQuality.medium,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // === CAPA 2B: MODO PANTALLA LED (o Video/Imagen de Pauta dentro del Set) ===
            if (showLedFallbackFeed) ...[
              if (!isPodcast)
                Positioned(
                  left: (w - feedW) / 2,
                  top: feedTop + feedH + 2,
                  width: feedW,
                  height: (h - (feedTop + feedH)).clamp(16.0, h * 0.28),
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0, -0.85),
                          radius: 1.15,
                          colors: [
                            rim.withAlpha((54 * cfg.lightIntensity).round()),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: (w - feedW) / 2,
                top: feedTop.clamp(4.0, (h - feedH - 4.0).clamp(4.0, h)),
                width: feedW,
                height: feedH.clamp(40.0, h - 8.0),
                child: RepaintBoundary(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: const Color(0xFF1F2937),
                        width: 2.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withAlpha(200),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: widget.liveFeedChild,
                  ),
                ),
              ),
            ],

            // === CAPA 3 (OPCIONAL Y QUITABLE): Escritorio / Mesa de TV 3D DELANTE de la persona ===
            if (cfg.desk.hasDesk && cfg.desk.assetPath != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: -2,
                child: IgnorePointer(
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      // Sombra suave realista en la base del escritorio para anclarlo al piso del set
                      Container(
                        width: (w * 0.96 * cfg.deskScale).clamp(w * 0.55, w * 1.25),
                        height: h * 0.08,
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: const Alignment(0, 0.7),
                            radius: 1.0,
                            colors: [
                              Colors.black.withAlpha(175),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                      SizedBox(
                        width: (w * 0.88 * cfg.deskScale).clamp(w * 0.50, w * 1.25),
                        child: Image.asset(
                          cfg.desk.assetPath!,
                          fit: BoxFit.contain,
                          alignment: Alignment.bottomCenter,
                          filterQuality: FilterQuality.high,
                          gaplessPlayback: true,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // === CAPA 4: Viñeta óptica cinematográfica ultra ligera ===
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.center,
                    radius: 0.96,
                    colors: [
                      Colors.transparent,
                      Colors.black.withAlpha(38),
                    ],
                    stops: const [0.74, 1.0],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Motor de iluminación viva 100% libre de MaskFilter.blur (solo gradientes nativos de GPU <0.2ms):
/// Mantiene la interfaz y la conexión de cámaras WebRTC instantáneas en cualquier tablet Android.
class _FastGpuStudioAtmospherePainter extends CustomPainter {
  final BuiltInVirtualSet setType;
  final double phase;
  final bool drawSpotlights;
  final bool drawParticles;
  final double intensity;

  const _FastGpuStudioAtmospherePainter({
    required this.setType,
    required this.phase,
    required this.drawSpotlights,
    required this.drawParticles,
    required this.intensity,
  });

  List<Color> _beamPalette() {
    switch (setType) {
      case BuiltInVirtualSet.news:
        return const [
          Color(0xFF38BDF8),
          Color(0xFFE0F2FE),
          Color(0xFF2563EB),
          Color(0xFF7DD3FC),
        ];
      case BuiltInVirtualSet.sports:
        return const [
          Color(0xFF38BDF8),
          Color(0xFFEF4444),
          Color(0xFF2563EB),
          Color(0xFFF8FAFC),
        ];
      case BuiltInVirtualSet.christian:
        return const [
          Color(0xFFFDE68A),
          Color(0xFFF59E0B),
          Color(0xFF60A5FA),
          Color(0xFFFEF3C7),
        ];
      case BuiltInVirtualSet.liveMusic:
        return const [
          Color(0xFF3B82F6),
          Color(0xFFA855F7),
          Color(0xFFF59E0B),
          Color(0xFF38BDF8),
          Color(0xFFC084FC),
        ];
      case BuiltInVirtualSet.podcast:
        return const [
          Color(0xFFFDE68A),
          Color(0xFFF59E0B),
          Color(0xFF93C5FD),
        ];
    }
  }

  void _drawSoftGlowOval(
    Canvas canvas,
    Offset center,
    double rx,
    double ry,
    Color color,
    int peakAlpha,
  ) {
    if (peakAlpha <= 2 || rx <= 1 || ry <= 1) return;
    final rect = Rect.fromCenter(center: center, width: rx * 2, height: ry * 2);
    canvas.drawOval(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withAlpha(peakAlpha),
            color.withAlpha((peakAlpha * 0.35).round()),
            Colors.transparent,
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(rect),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final palette = _beamPalette();

    if (drawSpotlights) {
      if (setType == BuiltInVirtualSet.podcast) {
        _paintPodcastLights(canvas, w, h, palette);
      } else {
        _paintStageBeams(canvas, w, h, palette);
      }
    }

    if (drawParticles) {
      _paintBokehParticles(canvas, w, h, palette);
    }
  }

  void _paintPodcastLights(
    Canvas canvas,
    double w,
    double h,
    List<Color> palette,
  ) {
    final breath = 0.65 + 0.35 * math.sin(phase);
    final sweepX = math.sin(phase * 0.5) * 0.22;

    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h * 0.72),
      Paint()
        ..shader = RadialGradient(
          center: Alignment(sweepX, -0.85),
          radius: 1.05,
          colors: [
            const Color(0xFFFDE68A)
                .withAlpha((68 * breath * intensity).round().clamp(0, 130)),
            const Color(0xFFF59E0B)
                .withAlpha((22 * breath * intensity).round().clamp(0, 70)),
            Colors.transparent,
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(Rect.fromLTWH(0, 0, w, h * 0.72)),
    );

    // Bokeh nocturno detrás del ventanal sin blur CPU
    for (int i = 0; i < 14; i++) {
      final seed = i * 2.317;
      final bx = w * (0.24 + ((seed * 1.73) % 0.52));
      final by = h * (0.10 + ((seed * 0.91) % 0.34));
      final twinkle =
          0.25 + 0.75 * (0.5 + 0.5 * math.sin(phase * 2.0 + i * 1.4));
      final color = i % 3 == 0 ? palette[2] : palette[0];
      final r = (4.0 + (i % 3) * 2.5) * (w / 640.0).clamp(0.8, 1.4);
      _drawSoftGlowOval(
        canvas,
        Offset(bx, by),
        r,
        r,
        color,
        (95 * twinkle * intensity).round().clamp(0, 160),
      );
    }

    final shelfPulse = 0.7 + 0.3 * math.sin(phase + 1.1);
    for (final sideX in [w * 0.08, w * 0.92]) {
      _drawSoftGlowOval(
        canvas,
        Offset(sideX, h * 0.40),
        w * 0.14,
        h * 0.32,
        const Color(0xFFF59E0B),
        (44 * shelfPulse * intensity).round().clamp(0, 90),
      );
    }
  }

  void _paintStageBeams(
    Canvas canvas,
    double w,
    double h,
    List<Color> palette,
  ) {
    final isConcert = setType == BuiltInVirtualSet.liveMusic;
    final isSports = setType == BuiltInVirtualSet.sports;

    // 1. Brillo fluido sobre la pantalla LED central (puro RadialGradient GPU)
    final ledSweepX = w * (0.5 + 0.34 * math.sin(phase));
    _drawSoftGlowOval(
      canvas,
      Offset(ledSweepX, h * 0.28),
      w * 0.26,
      h * 0.18,
      palette[0],
      (56 * intensity).round().clamp(0, 110),
    );
    _drawSoftGlowOval(
      canvas,
      Offset(w - ledSweepX, h * 0.34),
      w * 0.22,
      h * 0.15,
      palette[1],
      (46 * intensity).round().clamp(0, 95),
    );

    // 2. Haces volumétricos de luces robóticas (capas concéntricas sin blur CPU)
    final origins = isConcert
        ? const [0.12, 0.30, 0.50, 0.70, 0.88]
        : const [0.16, 0.38, 0.62, 0.84];
    final beamPeakAlpha = isConcert
        ? 96.0
        : isSports
            ? 78.0
            : 66.0;

    for (int i = 0; i < origins.length; i++) {
      final ox = w * origins[i];
      final oy = -h * 0.05;
      final dir = i.isEven ? 1.0 : -1.0;
      final sweepAmp = isConcert ? 0.42 : 0.28;
      final sweep = math.sin(phase * dir + i * 1.15) * sweepAmp;
      final targetX = ox + math.sin(sweep) * w * 0.46;
      final targetY = h * 0.92;
      final color = palette[i % palette.length];
      final pulse = 0.78 + 0.22 * math.sin(phase * 2.0 + i * 0.9);
      final outerHalfW = w * (isConcert ? 0.10 : 0.115);

      // 3 conos anidados simulan difusión volumétrica suave a 0.05 ms en GPU
      for (int layer = 0; layer < 3; layer++) {
        final widthScale = layer == 0 ? 1.28 : (layer == 1 ? 0.76 : 0.32);
        final alphaScale = layer == 0 ? 0.30 : (layer == 1 ? 0.48 : 0.65);
        final topW = w * 0.016 * widthScale;
        final botW = outerHalfW * widthScale;
        final beamColor = layer == 2
            ? Color.lerp(color, Colors.white, 0.45)!
            : color;

        final path = Path()
          ..moveTo(ox - topW, oy)
          ..lineTo(ox + topW, oy)
          ..lineTo(targetX + botW, targetY)
          ..lineTo(targetX - botW, targetY)
          ..close();

        canvas.drawPath(
          path,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                beamColor.withAlpha(
                  (beamPeakAlpha * alphaScale * pulse * intensity).round(),
                ),
                beamColor.withAlpha(
                  (beamPeakAlpha * alphaScale * 0.42 * pulse * intensity).round(),
                ),
                Colors.transparent,
              ],
              stops: const [0.0, 0.56, 1.0],
            ).createShader(Rect.fromLTWH(0, 0, w, targetY)),
        );
      }

      // 3. Reflejo sincronizado en el piso brillante
      _drawSoftGlowOval(
        canvas,
        Offset(targetX, h * 0.85),
        outerHalfW * 1.35,
        h * 0.085,
        color,
        (72 * pulse * intensity).round().clamp(0, 125),
      );
    }
  }

  void _paintBokehParticles(
    Canvas canvas,
    double w,
    double h,
    List<Color> palette,
  ) {
    final count = setType == BuiltInVirtualSet.liveMusic ? 30 : 20;
    final progress = phase / (math.pi * 2.0);
    final scale = (w / 640.0).clamp(0.8, 1.5);

    for (int i = 0; i < count; i++) {
      final seed = i * 1.6180339;
      final driftX = math.sin(phase + i * 0.85) * 0.026;
      final xFrac = (((seed * 3.91) % 1.0) + driftX + 1.0) % 1.0;
      final speedCycles = (i % 3 == 0) ? 2.0 : 1.0;
      final yFrac = 1.0 - (((seed * 2.17) + progress * speedCycles) % 1.0);
      final r = (1.4 + (i % 4) * 0.75) * scale;
      final twinkle = 0.45 + 0.55 * math.sin(phase * 2.0 + i * 1.3);
      final pColor = palette[i % palette.length];
      final pos = Offset(xFrac * w, yFrac * h * 0.90);

      // Halo suave con círculo semitransparente + centro brillante (CERO MaskFilter.blur)
      canvas.drawCircle(
        pos,
        r * 2.4,
        Paint()
          ..color = pColor
              .withAlpha(((52 + (i % 3) * 18) * twinkle * intensity).round()),
      );
      canvas.drawCircle(
        pos,
        r * 0.75,
        Paint()
          ..color = Colors.white
              .withAlpha(((155 + (i % 3) * 25) * twinkle * intensity).round()),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FastGpuStudioAtmospherePainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.setType != setType ||
      oldDelegate.drawSpotlights != drawSpotlights ||
      oldDelegate.drawParticles != drawParticles ||
      oldDelegate.intensity != intensity;
}
