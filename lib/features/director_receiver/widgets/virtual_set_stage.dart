import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../core/models/virtual_set_config.dart';

/// Escenario Virtual 3D fotorrealista de televisión moderna (60 fps por GPU):
/// - 5 estudios reales en alta definición con encuadre de TV cercano y SIN techo visible
///   (Noticiero, Deportes, Canal Cristiano, En Vivo Músicos, Podcast), sin textos en pantalla.
/// - Paneo y zoom cinematográfico continuo en bucle suave + acercamiento ajustable.
/// - Haces ópticos de luces suaves desde fuera de cámara, reflejos en piso brillante y polvo sutil.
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
      duration: const Duration(seconds: 24),
    );
    _syncRunning();
  }

  @override
  void didUpdateWidget(covariant VirtualSetStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.motion != widget.config.motion ||
        oldWidget.config.spotlightsEnabled != widget.config.spotlightsEnabled ||
        oldWidget.config.particlesEnabled != widget.config.particlesEnabled ||
        oldWidget.config.isEnabled != widget.config.isEnabled) {
      _syncRunning();
    }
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
    } else {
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
              final t = _anim.value * math.pi * 2.0; // Bucle continuo 0 .. 2pi
              final mf = cfg.motion.factor;
              final panX = math.sin(t) * w * 0.015 * mf;
              // Movimiento vertical sutil que nunca vuelve a revelar el techo
              final panY = -(0.004 + 0.004 * math.cos(t * 2.0)) * h * mf;
              final motionZoom = 1.0 + (0.032 + 0.020 * math.sin(t)) * mf;
              final totalScale = baseScale * cfg.zoomLevel * motionZoom;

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
                  // 1. Estudio de TV fotorrealista con encuadre cercano SIN techo + paneo/zoom suave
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

                        // 2. Atmósfera óptica realista (haces suaves entrando desde arriba fuera de cuadro)
                        if (cfg.spotlightsEnabled || cfg.particlesEnabled)
                          CustomPaint(
                            painter: _OpticalStudioAtmospherePainter(
                              setType: cfg.builtInSet,
                              phase: t,
                              drawSpotlights: cfg.spotlightsEnabled,
                              drawParticles: cfg.particlesEnabled,
                              intensity: cfg.lightIntensity,
                            ),
                          ),
                      ],
                    ),
                  ),

                  // 3. Integración natural y nítida de la cámara real de las personas
                  if (showFeed) ...[
                    // Reflejo óptico sutil proyectado en el piso brillante justo debajo de la pantalla LED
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
                                center: const Alignment(0, -0.85),
                                radius: 1.15,
                                colors: [
                                  rim.withAlpha(46),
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
                                ? Colors.white.withAlpha(55)
                                : const Color(0xFF1A2230),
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
                              color: rim.withAlpha(isCinema ? 44 : 28),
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
                            Colors.black.withAlpha(46),
                          ],
                          stops: const [0.72, 1.0],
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

/// Capa óptica cinematográfica sobre fotografía real de estudio:
/// - Haces volumétricos muy suaves entrando desde focos fuera de cámara (arriba del borde)
/// - Brillo de reflejo sutil en el suelo oscuro cuando las luces barren el set
/// - Polvo ambiental bokeh microscópico flotando lentamente
class _OpticalStudioAtmospherePainter extends CustomPainter {
  final BuiltInVirtualSet setType;
  final double phase;
  final bool drawSpotlights;
  final bool drawParticles;
  final double intensity;

  const _OpticalStudioAtmospherePainter({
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
          Color(0xFFBAE6FD),
          Color(0xFF38BDF8),
          Color(0xFFE0F2FE),
          Color(0xFF60A5FA),
        ];
      case BuiltInVirtualSet.sports:
        return const [
          Color(0xFF38BDF8),
          Color(0xFF2563EB),
          Color(0xFFEF4444),
          Color(0xFF93C5FD),
        ];
      case BuiltInVirtualSet.christian:
        return const [
          Color(0xFFFDE68A),
          Color(0xFFF59E0B),
          Color(0xFF93C5FD),
          Color(0xFFFEF3C7),
        ];
      case BuiltInVirtualSet.liveMusic:
        return const [
          Color(0xFF3B82F6),
          Color(0xFF8B5CF6),
          Color(0xFFF59E0B),
          Color(0xFF60A5FA),
        ];
      case BuiltInVirtualSet.podcast:
        return const [
          Color(0xFFFDE68A),
          Color(0xFFD97706),
          Color(0xFF93C5FD),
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
        // En Podcast: solo respiración cálida natural de luz de cine
        final breath = 0.65 + 0.35 * math.sin(phase);
        final warmGlow = Paint()
          ..shader = RadialGradient(
            center: const Alignment(0.0, -0.85),
            radius: 0.95,
            colors: [
              const Color(0xFFFDE68A)
                  .withAlpha((32 * breath * intensity).round()),
              Colors.transparent,
            ],
          ).createShader(Rect.fromLTWH(0, 0, w, h))
          ..blendMode = BlendMode.screen;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), warmGlow);
      } else {
        // Haces ópticos entrando desde luminarias fuera de cuadro (arriba de la cámara)
        final isConcert = setType == BuiltInVirtualSet.liveMusic;
        final origins = isConcert
            ? const [0.16, 0.34, 0.50, 0.66, 0.84]
            : const [0.20, 0.42, 0.58, 0.80];
        final maxAlpha = isConcert ? 48.0 : 32.0;

        for (int i = 0; i < origins.length; i++) {
          final ox = w * origins[i];
          final oy = -h * 0.08;
          final sweep = math.sin(phase + i * 1.35) * (isConcert ? 0.28 : 0.18);
          final targetX = ox + math.sin(sweep) * w * 0.38;
          final targetY = h * 0.90;
          final topSpread = w * 0.022;
          final bottomSpread = w * (isConcert ? 0.10 : 0.115);
          final color = palette[i % palette.length];

          final beamPath = Path()
            ..moveTo(ox - topSpread, oy)
            ..lineTo(ox + topSpread, oy)
            ..lineTo(targetX + bottomSpread, targetY)
            ..lineTo(targetX - bottomSpread, targetY)
            ..close();

          final beamPaint = Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                color.withAlpha((maxAlpha * intensity).round()),
                color.withAlpha((maxAlpha * 0.36 * intensity).round()),
                Colors.transparent,
              ],
              stops: const [0.0, 0.54, 1.0],
            ).createShader(Rect.fromLTWH(0, 0, w, targetY))
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18)
            ..blendMode = BlendMode.screen;
          canvas.drawPath(beamPath, beamPaint);

          // Sutil destello óptico en el piso pulido donde barre el haz
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(targetX, h * 0.84),
              width: bottomSpread * 1.8,
              height: h * 0.10,
            ),
            Paint()
              ..color = color.withAlpha((24 * intensity).round())
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22)
              ..blendMode = BlendMode.screen,
          );
        }
      }
    }

    if (drawParticles) {
      final count = setType == BuiltInVirtualSet.liveMusic ? 22 : 14;
      for (int i = 0; i < count; i++) {
        final seed = i * 1.6180339;
        final xFrac =
            ((seed * 3.91) % 1.0 + math.sin(phase + i * 0.8) * 0.018) % 1.0;
        final yFrac =
            (1.0 - (((seed * 2.17) + (phase / (math.pi * 2.0))) % 1.0));
        final radius = (0.75 + (i % 3) * 0.55) * (w / 640.0).clamp(0.7, 1.35);
        final twinkle = 0.55 + 0.45 * math.sin(phase * 2.0 + i * 1.7);
        final alpha =
            ((34 + (i % 3) * 18) * twinkle * intensity).round().clamp(8, 105);
        final pColor = palette[i % palette.length];

        canvas.drawCircle(
          Offset(xFrac * w, yFrac * h * 0.85),
          radius,
          Paint()
            ..color = Color.lerp(Colors.white, pColor, 0.42)!.withAlpha(alpha)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.8)
            ..blendMode = BlendMode.screen,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _OpticalStudioAtmospherePainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.setType != setType ||
      oldDelegate.drawSpotlights != drawSpotlights ||
      oldDelegate.drawParticles != drawParticles ||
      oldDelegate.intensity != intensity;
}
