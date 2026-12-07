import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../core/models/virtual_set_config.dart';

/// Escenario Virtual 3D fotorrealista de televisión moderna (60 fps por GPU):
/// - 5 estudios reales en alta definición (Noticiero, Deportes, Canal Cristiano, En Vivo Músicos, Podcast)
///   completamente vacíos, sin textos ni marcas de IA.
/// - Paneo y zoom cinematográfico continuo en bucle suave (efecto grúa/steadicam).
/// - Haces ópticos de luces robóticas, reflejos en piso brillante y polvo de ambiente sutiles y realistas.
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

  /// Alineación calibrada con la pantalla LED / ventanal real de cada fotografía de estudio.
  double _ledFeedWidthFraction() {
    switch (widget.config.builtInSet) {
      case BuiltInVirtualSet.news:
        return 0.56;
      case BuiltInVirtualSet.sports:
        return 0.56;
      case BuiltInVirtualSet.christian:
        return 0.56;
      case BuiltInVirtualSet.liveMusic:
        return 0.57;
      case BuiltInVirtualSet.podcast:
        return 0.56;
    }
  }

  double _ledFeedTopFraction() {
    switch (widget.config.builtInSet) {
      case BuiltInVirtualSet.news:
        return 0.285;
      case BuiltInVirtualSet.sports:
        return 0.295;
      case BuiltInVirtualSet.christian:
        return 0.30;
      case BuiltInVirtualSet.liveMusic:
        return 0.325;
      case BuiltInVirtualSet.podcast:
        return 0.24;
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
    final isPodcast = custom == null && cfg.builtInSet == BuiltInVirtualSet.podcast;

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
              final panY = math.cos(t * 2.0) * h * 0.007 * mf;
              final zoom = 1.0 + (0.042 + 0.022 * math.sin(t)) * mf;

              // Marco de integración nítido para la cámara real de las personas
              final showFeed = widget.hasLiveFeed &&
                  widget.liveFeedChild != null &&
                  cfg.cameraMode != VirtualSetCameraMode.ambientOnly;
              final isCinema =
                  cfg.cameraMode == VirtualSetCameraMode.cinemaFrame;
              final feedW = isCinema ? w * 0.78 : w * _ledFeedWidthFraction();
              final feedH = feedW * 9.0 / 16.0;
              final feedTop = isCinema
                  ? (h - feedH) * 0.44
                  : h * _ledFeedTopFraction();
              final rim = _rimGlowColor();

              return Stack(
                fit: StackFit.expand,
                children: [
                  // 1. Estudio de TV fotorrealista (o fondo personalizado foto/video) con paneo/zoom suave
                  ClipRect(
                    child: Transform.translate(
                      offset: Offset(panX, panY),
                      child: Transform.scale(
                        scale: zoom,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (hasCustomVideo)
                              FittedBox(
                                fit: BoxFit.cover,
                                child: SizedBox(
                                  width: (widget.customVideoController!.value
                                              .aspectRatio >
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
                            else if (hasCustomImage)
                              Image.file(
                                File(custom.filePath),
                                fit: BoxFit.cover,
                                cacheWidth: 1600,
                                filterQuality: FilterQuality.high,
                                gaplessPlayback: true,
                                errorBuilder: (_, __, ___) =>
                                    const ColoredBox(color: Color(0xFF070A12)),
                              )
                            else
                              Image.asset(
                                cfg.builtInSet.assetPath,
                                fit: BoxFit.cover,
                                filterQuality: FilterQuality.high,
                                gaplessPlayback: true,
                                errorBuilder: (_, __, ___) =>
                                    const ColoredBox(color: Color(0xFF070A12)),
                              ),

                            // 2. Atmósfera óptica realista (haces suaves en movimiento, reflejo en suelo, polvo sutil)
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
                        height: (h - (feedTop + feedH)).clamp(14.0, h * 0.24),
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                center: const Alignment(0, -0.85),
                                radius: 1.15,
                                colors: [
                                  rim.withAlpha(42),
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

                  // 4. Viñeta óptica cinematográfica muy sutil (cohesiona lente y set real)
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment.center,
                          radius: 0.96,
                          colors: [
                            Colors.transparent,
                            Colors.black.withAlpha(52),
                          ],
                          stops: const [0.70, 1.0],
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
/// - Haces volumétricos muy suaves (BlendMode.screen + blur óptico) sin formas duras ni efecto caricatura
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
          Color(0xFFBAE6FD), // Blanco frío broadcast
          Color(0xFF38BDF8), // Cian estudio
          Color(0xFFE0F2FE), // Key light suave
          Color(0xFF60A5FA), // Azul zafiro
        ];
      case BuiltInVirtualSet.sports:
        return const [
          Color(0xFF38BDF8), // Azul eléctrico
          Color(0xFF2563EB), // Azul arena
          Color(0xFFEF4444), // Acento rojo deportivo sutil
          Color(0xFF93C5FD), // Blanco azulado
        ];
      case BuiltInVirtualSet.christian:
        return const [
          Color(0xFFFDE68A), // Dorado cálido suave
          Color(0xFFF59E0B), // Ámbar tungsteno
          Color(0xFF93C5FD), // Azul cielo sereno
          Color(0xFFFEF3C7), // Luz cálida natural
        ];
      case BuiltInVirtualSet.liveMusic:
        return const [
          Color(0xFF3B82F6), // Azul zafiro concierto
          Color(0xFF8B5CF6), // Violeta escenario
          Color(0xFFF59E0B), // Dorado cálido
          Color(0xFF60A5FA), // Azul cielo
        ];
      case BuiltInVirtualSet.podcast:
        return const [
          Color(0xFFFDE68A), // Tungsteno 2700K cálido
          Color(0xFFD97706), // Ámbar suave
          Color(0xFF93C5FD), // Bokeh nocturno de ciudad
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
        // En Podcast NO usamos haces de discoteca: solo respiración cálida realista de luz de cine
        final breath = 0.65 + 0.35 * math.sin(phase);
        final warmGlow = Paint()
          ..shader = RadialGradient(
            center: const Alignment(0.0, -0.78),
            radius: 0.95,
            colors: [
              const Color(0xFFFDE68A)
                  .withAlpha((34 * breath * intensity).round()),
              Colors.transparent,
            ],
          ).createShader(Rect.fromLTWH(0, 0, w, h))
          ..blendMode = BlendMode.screen;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), warmGlow);
      } else {
        // Haces ópticos suaves calibrados a las luminarias reales del techo
        final isConcert = setType == BuiltInVirtualSet.liveMusic;
        final origins = isConcert
            ? const [0.18, 0.34, 0.50, 0.66, 0.82]
            : const [0.22, 0.42, 0.58, 0.78];
        final maxAlpha = isConcert ? 52.0 : 34.0;

        for (int i = 0; i < origins.length; i++) {
          final ox = w * origins[i];
          final oy = h * 0.08;
          final sweep = math.sin(phase + i * 1.35) * (isConcert ? 0.28 : 0.18);
          final targetX = ox + math.sin(sweep) * w * 0.36;
          final targetY = h * 0.86;
          final topSpread = w * 0.012;
          final bottomSpread = w * (isConcert ? 0.095 : 0.11);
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
              stops: const [0.0, 0.52, 1.0],
            ).createShader(Rect.fromLTWH(0, oy, w, targetY - oy))
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18)
            ..blendMode = BlendMode.screen;
          canvas.drawPath(beamPath, beamPaint);

          // Sutil destello óptico en el suelo pulido donde barre el haz
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(targetX, h * 0.84),
              width: bottomSpread * 1.7,
              height: h * 0.09,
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
      // Polvo ambiental microscópico con bokeh real de cámara (muy fino, nunca caricaturesco)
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
          Offset(xFrac * w, yFrac * h * 0.82),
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
