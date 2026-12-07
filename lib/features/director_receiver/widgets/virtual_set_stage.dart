import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../core/models/virtual_set_config.dart';

/// Escenario Virtual 3D fotorrealista de televisión moderna (60 fps por GPU):
/// - 5 estudios reales en alta definición con encuadre de TV cercano y SIN techo visible
///   (Noticiero, Deportes, Canal Cristiano, En Vivo Músicos, Podcast), sin textos en pantalla.
/// - Ambiente vivo en bucle continuo (14s sin cortes):
///   * Paneo y zoom cinematográfico fluido tipo grúa/steadicam (Quieto / Sutil / Dinámico)
///   * Haces volumétricos de luces robóticas barriendo desde arriba fuera de cuadro
///   * Brillo dinámico fluyendo sobre la pantalla LED y reflejos sincronizados en el piso brillante
///   * Partículas bokeh flotantes reales + control de Brillo y Acercar
/// - Integra tu cámara real (personas) con nitidez 100% intacta dentro de la pantalla LED central o Cuadro Cine.
class VirtualSetStage extends StatefulWidget {
  final VirtualSetConfig config;
  final CustomVirtualSetItem? customSet;
  final VideoPlayerController? customVideoController;
  final Widget? liveFeedChild;
  final bool hasLiveFeed;

  const VirtualSetStage({
    super.key,
    required this.config,
    this.customSet,
    this.customVideoController,
    this.liveFeedChild,
    this.hasLiveFeed = false,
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

    // Encuadre cercano tipo plano medio-abierto de TV que recorta completamente el techo superior
    final baseScale = isBuiltIn ? cfg.builtInSet.baseScale : 1.0;
    final yAlign = isBuiltIn ? cfg.builtInSet.yAlign : 0.0;

    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;

          return AnimatedBuilder(
            animation: _anim,
            builder: (context, _) {
              final t = _anim.value * math.pi * 2.0; // Bucle perfecto 0 .. 2pi
              final mf = cfg.motion.factor;

              // Paneo y zoom cinematográfico claramente perceptible y sedoso (sin mostrar bordes negros ni techo)
              final panX = math.sin(t) * w * 0.050 * mf;
              final panY = -(0.0055 + 0.0055 * math.cos(t * 2.0)) * h * mf;
              final customOverscan = isBuiltIn ? 1.0 : (1.0 + 0.12 * mf);
              final motionZoom = 1.0 + (0.042 + 0.032 * math.sin(t)) * mf;
              final totalScale =
                  baseScale * customOverscan * cfg.zoomLevel * motionZoom;

              // Marco de integración nítido para la cámara real de las personas
              final showFeed = widget.hasLiveFeed &&
                  widget.liveFeedChild != null &&
                  cfg.cameraMode != VirtualSetCameraMode.ambientOnly;
              final isCinema =
                  cfg.cameraMode == VirtualSetCameraMode.cinemaFrame;
              final feedW = isCinema ? w * 0.80 : w * 0.65;
              final feedH = feedW * 9.0 / 16.0;
              final feedTop = isCinema
                  ? (h - feedH) * 0.46
                  : h * (isBuiltIn ? cfg.builtInSet.ledTopFraction : 0.12);
              final rim = _rimGlowColor();

              return Stack(
                fit: StackFit.expand,
                children: [
                  // 1. Estudio de TV fotorrealista con encuadre cercano SIN techo + paneo/zoom en bucle
                  ClipRect(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Transform.translate(
                          offset: Offset(panX, panY),
                          child: Transform.scale(
                            scale: totalScale,
                            alignment: Alignment(0.0, yAlign),
                            child: hasCustomVideo
                                ? FittedBox(
                                    fit: BoxFit.cover,
                                    child: SizedBox(
                                      width: (widget.customVideoController!
                                                  .value.aspectRatio >
                                              0
                                          ? widget.customVideoController!.value
                                              .aspectRatio
                                          : 16 / 9) *
                                          100,
                                      height: 100,
                                      child: VideoPlayer(
                                        widget.customVideoController!,
                                      ),
                                    ),
                                  )
                                : hasCustomImage
                                    ? Image.file(
                                        File(custom.filePath),
                                        fit: BoxFit.cover,
                                        cacheWidth: 1600,
                                        filterQuality: FilterQuality.high,
                                        gaplessPlayback: true,
                                        errorBuilder: (_, __, ___) =>
                                            const ColoredBox(
                                          color: Color(0xFF070A12),
                                        ),
                                      )
                                    : Image.asset(
                                        cfg.builtInSet.assetPath,
                                        fit: BoxFit.cover,
                                        filterQuality: FilterQuality.high,
                                        gaplessPlayback: true,
                                        errorBuilder: (_, __, ___) =>
                                            const ColoredBox(
                                          color: Color(0xFF070A12),
                                        ),
                                      ),
                          ),
                        ),

                        // 2. Ambiente vivo en bucle (luces robóticas, ondas LED suaves, reflejo en piso, partículas)
                        if (cfg.spotlightsEnabled || cfg.particlesEnabled)
                          IgnorePointer(
                            child: CustomPaint(
                              painter: _LiveStudioAtmospherePainter(
                                setType: cfg.builtInSet,
                                phase: t,
                                drawSpotlights: cfg.spotlightsEnabled,
                                drawParticles: cfg.particlesEnabled,
                                intensity: cfg.lightIntensity,
                                motionFactor: mf,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                  // 3. Integración natural y nítida de la cámara real de las personas
                  if (showFeed) ...[
                    // Reflejo óptico vivo proyectado en el piso brillante justo debajo de la pantalla LED
                    if (!isCinema && !isPodcast)
                      Positioned(
                        left: (w - feedW) / 2,
                        top: feedTop + feedH + 2,
                        width: feedW,
                        height: (h - (feedTop + feedH)).clamp(16.0, h * 0.28),
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                center: Alignment(
                                  math.sin(t) * 0.25,
                                  -0.85,
                                ),
                                radius: 1.15,
                                colors: [
                                  rim.withAlpha(
                                    (58 * cfg.lightIntensity).round(),
                                  ),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                    Positioned(
                      left: (w - feedW) / 2,
                      top: feedTop.clamp(
                        4.0,
                        (h - feedH - 4.0).clamp(4.0, h),
                      ),
                      width: feedW,
                      height: feedH.clamp(40.0, h - 8.0),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(isCinema ? 10 : 4),
                          border: Border.all(
                            color: isCinema
                                ? Colors.white.withAlpha(65)
                                : const Color(0xFF1F2937),
                            width: isCinema ? 1.4 : 2.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(215),
                              blurRadius: isCinema ? 28 : 20,
                              spreadRadius: isCinema ? 1 : 2,
                              offset: const Offset(0, 7),
                            ),
                            BoxShadow(
                              color: rim.withAlpha(isCinema ? 54 : 36),
                              blurRadius: 20,
                              spreadRadius: -3,
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: widget.liveFeedChild,
                      ),
                    ),
                  ],

                  // 4. Viñeta óptica cinematográfica muy sutil
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment.center,
                          radius: 0.96,
                          colors: [
                            Colors.transparent,
                            Colors.black.withAlpha(42),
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
        },
      ),
    );
  }
}

/// Capa de ambiente vivo en bucle compatible 100% con todas las GPUs Android (Impeller & Skia):
/// Usa BlendMode.srcOver con gradientes volumétricos reales para garantizar visibilidad clara y realismo óptico.
class _LiveStudioAtmospherePainter extends CustomPainter {
  final BuiltInVirtualSet setType;
  final double phase;
  final bool drawSpotlights;
  final bool drawParticles;
  final double intensity;
  final double motionFactor;

  const _LiveStudioAtmospherePainter({
    required this.setType,
    required this.phase,
    required this.drawSpotlights,
    required this.drawParticles,
    required this.intensity,
    required this.motionFactor,
  });

  List<Color> _beamPalette() {
    switch (setType) {
      case BuiltInVirtualSet.news:
        return const [
          Color(0xFF38BDF8), // Cian broadcast
          Color(0xFFE0F2FE), // Blanco frío estudio
          Color(0xFF2563EB), // Azul zafiro
          Color(0xFF7DD3FC), // Azul cielo
        ];
      case BuiltInVirtualSet.sports:
        return const [
          Color(0xFF38BDF8), // Azul eléctrico
          Color(0xFFEF4444), // Rojo deportivo
          Color(0xFF2563EB), // Azul arena
          Color(0xFFF8FAFC), // Reflector blanco estadio
        ];
      case BuiltInVirtualSet.christian:
        return const [
          Color(0xFFFDE68A), // Dorado champagne
          Color(0xFFF59E0B), // Ámbar cálido
          Color(0xFF60A5FA), // Azul sereno
          Color(0xFFFEF3C7), // Luz cálida estudio
        ];
      case BuiltInVirtualSet.liveMusic:
        return const [
          Color(0xFF3B82F6), // Azul zafiro
          Color(0xFFA855F7), // Violeta vivo
          Color(0xFFF59E0B), // Dorado cálido
          Color(0xFF38BDF8), // Azul cielo
          Color(0xFFC084FC), // Lavanda escenario
        ];
      case BuiltInVirtualSet.podcast:
        return const [
          Color(0xFFFDE68A), // Tungsteno 2700K
          Color(0xFFF59E0B), // Ámbar cálido
          Color(0xFF93C5FD), // Bokeh ciudad nocturna
        ];
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final palette = _beamPalette();

    if (drawSpotlights) {
      if (setType == BuiltInVirtualSet.podcast) {
        _paintPodcastLivingLights(canvas, w, h, palette);
      } else {
        _paintBroadcastStageLights(canvas, w, h, palette);
      }
    }

    if (drawParticles) {
      _paintFloatingBokehParticles(canvas, w, h, palette);
    }
  }

  /// Iluminación viva realista para estudio Podcast (respiración cálida + bokeh nocturno de ciudad)
  void _paintPodcastLivingLights(
    Canvas canvas,
    double w,
    double h,
    List<Color> palette,
  ) {
    final breath = 0.65 + 0.35 * math.sin(phase);
    final sweepX = math.sin(phase * 0.5) * 0.25;

    // Luz cálida suave superior de cine respirando naturalmente
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h * 0.72),
      Paint()
        ..shader = RadialGradient(
          center: Alignment(sweepX, -0.85),
          radius: 1.05,
          colors: [
            const Color(0xFFFDE68A)
                .withAlpha((72 * breath * intensity).round().clamp(0, 140)),
            const Color(0xFFF59E0B)
                .withAlpha((24 * breath * intensity).round().clamp(0, 80)),
            Colors.transparent,
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(Rect.fromLTWH(0, 0, w, h * 0.72)),
    );

    // Destellos suaves de luces de ciudad nocturna parpadeando detrás del ventanal central
    for (int i = 0; i < 16; i++) {
      final seed = i * 2.317;
      final bx = w * (0.24 + ((seed * 1.73) % 0.52));
      final by = h * (0.10 + ((seed * 0.91) % 0.34));
      final twinkle = 0.25 + 0.75 * (0.5 + 0.5 * math.sin(phase * 2.0 + i * 1.4));
      final color = i % 3 == 0 ? palette[2] : palette[0];
      final r = (2.2 + (i % 3) * 1.6) * (w / 640.0).clamp(0.8, 1.5);

      canvas.drawCircle(
        Offset(bx, by),
        r * 2.4,
        Paint()
          ..color = color.withAlpha((55 * twinkle * intensity).round())
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawCircle(
        Offset(bx, by),
        r * 0.75,
        Paint()
          ..color = Colors.white.withAlpha((110 * twinkle * intensity).round()),
      );
    }

    // Pulso cálido sutil en las estanterías laterales iluminadas
    final shelfPulse = 0.7 + 0.3 * math.sin(phase + 1.1);
    for (final sideX in [w * 0.08, w * 0.92]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(sideX, h * 0.38),
          width: w * 0.22,
          height: h * 0.58,
        ),
        Paint()
          ..color = const Color(0xFFF59E0B)
              .withAlpha((34 * shelfPulse * intensity).round())
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24),
      );
    }
  }

  /// Haces robóticos volumétricos barriendo el estudio + ondas suaves en la pantalla LED + reflejo en piso
  void _paintBroadcastStageLights(
    Canvas canvas,
    double w,
    double h,
    List<Color> palette,
  ) {
    final isConcert = setType == BuiltInVirtualSet.liveMusic;
    final isSports = setType == BuiltInVirtualSet.sports;

    // 1. Barrido luminoso sedoso sobre la pantalla LED central (da sensación de video wall vivo)
    final ledSweepX = w * (0.5 + 0.34 * math.sin(phase));
    final ledColorA = palette[0];
    final ledColorB = palette[1];
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(ledSweepX, h * 0.28),
        width: w * 0.44,
        height: h * 0.28,
      ),
      Paint()
        ..color = ledColorA.withAlpha((46 * intensity).round())
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w - ledSweepX, h * 0.34),
        width: w * 0.38,
        height: h * 0.24,
      ),
      Paint()
        ..color = ledColorB.withAlpha((38 * intensity).round())
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26),
    );

    // 2. Haces volumétricos de luces robóticas entrando desde focos fuera de cámara (arriba del borde)
    final origins = isConcert
        ? const [0.12, 0.30, 0.50, 0.70, 0.88]
        : const [0.16, 0.38, 0.62, 0.84];
    final beamPeakAlpha = isConcert
        ? 118.0
        : isSports
            ? 92.0
            : 78.0;

    for (int i = 0; i < origins.length; i++) {
      final ox = w * origins[i];
      final oy = -h * 0.05;
      final dir = i.isEven ? 1.0 : -1.0;
      final sweepAmp = isConcert ? 0.44 : 0.30;
      final sweep = math.sin(phase * dir + i * 1.15) * sweepAmp;
      final targetX = ox + math.sin(sweep) * w * 0.48;
      final targetY = h * 0.92;
      final topHalfW = w * 0.016;
      final outerHalfW = w * (isConcert ? 0.095 : 0.115);
      final innerHalfW = outerHalfW * 0.36;
      final color = palette[i % palette.length];
      final pulse = 0.78 + 0.22 * math.sin(phase * 2.0 + i * 0.9);

      // Cono atmosférico exterior difuminado
      final outerPath = Path()
        ..moveTo(ox - topHalfW, oy)
        ..lineTo(ox + topHalfW, oy)
        ..lineTo(targetX + outerHalfW, targetY)
        ..lineTo(targetX - outerHalfW, targetY)
        ..close();

      canvas.drawPath(
        outerPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withAlpha((beamPeakAlpha * pulse * intensity).round()),
              color.withAlpha((beamPeakAlpha * 0.45 * pulse * intensity).round()),
              Colors.transparent,
            ],
            stops: const [0.0, 0.56, 1.0],
          ).createShader(Rect.fromLTWH(0, 0, w, targetY))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );

      // Núcleo luminoso central del haz robótico (hace el rayo claramente visible y nítido)
      final corePath = Path()
        ..moveTo(ox - topHalfW * 0.45, oy)
        ..lineTo(ox + topHalfW * 0.45, oy)
        ..lineTo(targetX + innerHalfW, targetY * 0.84)
        ..lineTo(targetX - innerHalfW, targetY * 0.84)
        ..close();

      canvas.drawPath(
        corePath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white
                  .withAlpha((beamPeakAlpha * 0.55 * pulse * intensity).round()),
              color.withAlpha((beamPeakAlpha * 0.28 * pulse * intensity).round()),
              Colors.transparent,
            ],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(Rect.fromLTWH(0, 0, w, targetY * 0.84))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );

      // 3. Reflejo sincronizado en el piso oscuro brillante justo donde barre cada haz
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(targetX, h * 0.84),
          width: outerHalfW * 2.2,
          height: h * 0.13,
        ),
        Paint()
          ..color = color.withAlpha((64 * pulse * intensity).round())
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
      );
    }

    // 4. Pulso sutil de borde neón en la línea del piso del escenario
    final edgePulse = 0.55 + 0.45 * math.sin(phase * 2.0);
    canvas.drawLine(
      Offset(w * 0.06, h * 0.965),
      Offset(w * 0.94, h * 0.965),
      Paint()
        ..color = palette[0].withAlpha((72 * edgePulse * intensity).round())
        ..strokeWidth = 2.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
  }

  /// Partículas bokeh flotantes visibles en bucle continuo
  void _paintFloatingBokehParticles(
    Canvas canvas,
    double w,
    double h,
    List<Color> palette,
  ) {
    final count = setType == BuiltInVirtualSet.liveMusic ? 38 : 26;
    final progress = phase / (math.pi * 2.0); // 0.0 .. 1.0 bucle perfecto

    for (int i = 0; i < count; i++) {
      final seed = i * 1.6180339;
      final driftX = math.sin(phase + i * 0.85) * 0.028;
      final xFrac = (((seed * 3.91) % 1.0) + driftX + 1.0) % 1.0;
      final speedCycles = (i % 3 == 0) ? 2.0 : 1.0;
      final yFrac = 1.0 - (((seed * 2.17) + progress * speedCycles) % 1.0);
      final scale = (w / 640.0).clamp(0.8, 1.6);
      final radius = (1.3 + (i % 4) * 0.85) * scale;
      final twinkle = 0.45 + 0.55 * math.sin(phase * 2.0 + i * 1.3);
      final pColor = palette[i % palette.length];
      final haloAlpha = ((88 + (i % 3) * 28) * twinkle * intensity)
          .round()
          .clamp(18, 180);
      final coreAlpha = ((145 + (i % 3) * 30) * twinkle * intensity)
          .round()
          .clamp(35, 230);

      final pos = Offset(xFrac * w, yFrac * h * 0.90);

      // Halo suave bokeh
      canvas.drawCircle(
        pos,
        radius * 2.3,
        Paint()
          ..color = pColor.withAlpha(haloAlpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5),
      );
      // Núcleo luminoso limpio
      canvas.drawCircle(
        pos,
        radius * 0.72,
        Paint()..color = Colors.white.withAlpha(coreAlpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LiveStudioAtmospherePainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.setType != setType ||
      oldDelegate.drawSpotlights != drawSpotlights ||
      oldDelegate.drawParticles != drawParticles ||
      oldDelegate.intensity != intensity ||
      oldDelegate.motionFactor != motionFactor;
}
