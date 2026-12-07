import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../core/models/virtual_set_config.dart';

/// Escenario Virtual 3D vivo en tiempo real (60 fps por GPU, sin texto ni marcas de IA):
/// - Paneo y zoom cinematográfico sutil continuo en bucle
/// - Paneles LED curvos con ondas de luz abstractas y partículas fluyendo
/// - Luces robóticas en techo y laterales barriendo con haces volumétricos azul, violeta y dorado
/// - Reflejos realistas en el suelo oscuro brillante + neón sutil pulsante + partículas flotantes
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
      duration: const Duration(seconds: 20),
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
            widget.config.particlesEnabled ||
            widget.customSet == null);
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
      case BuiltInVirtualSet.concertLights:
        return const Color(0xFF6366F1);
      case BuiltInVirtualSet.warmWood:
        return const Color(0xFFF59E0B);
      case BuiltInVirtualSet.urbanLoft:
        return const Color(0xFFD97706);
      case BuiltInVirtualSet.modernBlue:
        return const Color(0xFF38BDF8);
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

    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;

          return AnimatedBuilder(
            animation: _anim,
            builder: (context, _) {
              final t = _anim.value * math.pi * 2.0; // 0 .. 2pi bucle perfecto
              final mf = cfg.motion.factor;
              final panX = math.sin(t) * w * 0.014 * mf;
              final panY = math.cos(t * 2.0) * h * 0.007 * mf;
              final zoom = 1.0 + (0.045 + 0.025 * math.sin(t)) * mf;

              // Marco de integración para la cámara real de las personas
              final showFeed = widget.hasLiveFeed &&
                  widget.liveFeedChild != null &&
                  cfg.cameraMode != VirtualSetCameraMode.ambientOnly;
              final isCinema = cfg.cameraMode == VirtualSetCameraMode.cinemaFrame;
              final feedW = isCinema ? w * 0.78 : w * 0.64;
              final feedH = feedW * 9.0 / 16.0;
              final feedTop = isCinema ? (h - feedH) * 0.44 : h * 0.145;
              final rim = _rimGlowColor();

              return Stack(
                fit: StackFit.expand,
                children: [
                  // 1. Fondo 3D arquitectónico con paneo/zoom cinematográfico suave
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
                                  child:
                                      VideoPlayer(widget.customVideoController!),
                                ),
                              )
                            else if (hasCustomImage)
                              Image.file(
                                File(custom.filePath),
                                fit: BoxFit.cover,
                                cacheWidth: 1280,
                                gaplessPlayback: true,
                                errorBuilder: (_, __, ___) =>
                                    const ColoredBox(color: Color(0xFF070A12)),
                              )
                            else
                              CustomPaint(
                                painter: _VirtualStudioBackdropPainter(
                                  setType: cfg.builtInSet,
                                  phase: t,
                                  lightIntensity: cfg.lightIntensity,
                                ),
                              ),

                            // 2. Luces robóticas en techo/laterales + reflejos realistas + partículas
                            if (cfg.spotlightsEnabled || cfg.particlesEnabled)
                              CustomPaint(
                                painter: _StageAtmospherePainter(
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
                    // Sutil reflejo luminoso en el suelo oscuro justo debajo de la pantalla LED
                    if (!isCinema)
                      Positioned(
                        left: (w - feedW) / 2,
                        top: feedTop + feedH + 3,
                        width: feedW,
                        height: (h - (feedTop + feedH)).clamp(12.0, h * 0.22),
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                center: const Alignment(0, -0.8),
                                radius: 1.15,
                                colors: [
                                  rim.withAlpha(55),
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
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(isCinema ? 12 : 6),
                          border: Border.all(
                            color: isCinema
                                ? rim.withAlpha(140)
                                : const Color(0xFF1F2937),
                            width: isCinema ? 1.8 : 2.6,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(200),
                              blurRadius: isCinema ? 24 : 18,
                              spreadRadius: isCinema ? 1 : 2,
                              offset: const Offset(0, 6),
                            ),
                            BoxShadow(
                              color: rim.withAlpha(isCinema ? 65 : 42),
                              blurRadius: 22,
                              spreadRadius: -2,
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: widget.liveFeedChild,
                      ),
                    ),
                  ],

                  // 4. Viñeta óptica sutil de lente de cine (hace que todo se sienta real y cohesionado)
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment.center,
                          radius: 0.92,
                          colors: [
                            Colors.transparent,
                            Colors.black.withAlpha(72),
                          ],
                          stops: const [0.64, 1.0],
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

/// Renderiza 4 escenarios arquitectónicos 3D realistas en perspectiva real (cero texto, cero look plano)
class _VirtualStudioBackdropPainter extends CustomPainter {
  final BuiltInVirtualSet setType;
  final double phase;
  final double lightIntensity;

  const _VirtualStudioBackdropPainter({
    required this.setType,
    required this.phase,
    required this.lightIntensity,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final floorY = h * 0.77;

    // 1. Fondo arquitectónico base
    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: _roomColors(),
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), bgPaint);

    // 2. Paredes laterales en perspectiva y detalles arquitectónicos según el set
    switch (setType) {
      case BuiltInVirtualSet.concertLights:
        _paintConcertSet(canvas, size, floorY);
        break;
      case BuiltInVirtualSet.warmWood:
        _paintWarmWoodSet(canvas, size, floorY);
        break;
      case BuiltInVirtualSet.urbanLoft:
        _paintUrbanLoftSet(canvas, size, floorY);
        break;
      case BuiltInVirtualSet.modernBlue:
        _paintModernBlueSet(canvas, size, floorY);
        break;
    }

    // 3. Suelo oscuro pulido con reflejo especular realista en perspectiva
    _paintGlossyFloor(canvas, size, floorY);

    // 4. Estructura superior de techo / trusses metálicos realistas
    _paintCeilingRig(canvas, size);
  }

  List<Color> _roomColors() {
    switch (setType) {
      case BuiltInVirtualSet.concertLights:
        return const [Color(0xFF050712), Color(0xFF0B1024), Color(0xFF070912)];
      case BuiltInVirtualSet.warmWood:
        return const [Color(0xFF120D09), Color(0xFF1D150E), Color(0xFF0D0906)];
      case BuiltInVirtualSet.urbanLoft:
        return const [Color(0xFF140D0A), Color(0xFF21140E), Color(0xFF0E0907)];
      case BuiltInVirtualSet.modernBlue:
        return const [Color(0xFF040914), Color(0xFF0A172D), Color(0xFF050A14)];
    }
  }

  void _paintConcertSet(Canvas canvas, Size size, double floorY) {
    final w = size.width;
    final h = size.height;

    // 3 inmensos paneles LED curvos (izquierdo, central, derecho) con ondas de luz azul/violeta/dorado
    final leftPanel = Path()
      ..moveTo(w * 0.04, h * 0.14)
      ..lineTo(w * 0.25, h * 0.17)
      ..lineTo(w * 0.25, floorY - h * 0.03)
      ..lineTo(w * 0.04, floorY + h * 0.02)
      ..close();
    final centerPanel = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.27, h * 0.16, w * 0.46, floorY - h * 0.19),
      const Radius.circular(4),
    );
    final rightPanel = Path()
      ..moveTo(w * 0.75, h * 0.17)
      ..lineTo(w * 0.96, h * 0.14)
      ..lineTo(w * 0.96, floorY + h * 0.02)
      ..lineTo(w * 0.75, floorY - h * 0.03)
      ..close();

    _drawAnimatedLedWall(
      canvas,
      leftPanel.getBounds(),
      clipPath: leftPanel,
      c1: const Color(0xFF1E3A8A),
      c2: const Color(0xFF6D28D9),
      c3: const Color(0xFFF59E0B),
      phaseOffset: 0.0,
    );
    _drawAnimatedLedWall(
      canvas,
      centerPanel.outerRect,
      clipRRect: centerPanel,
      c1: const Color(0xFF1D4ED8),
      c2: const Color(0xFF7C3AED),
      c3: const Color(0xFFFBBF24),
      phaseOffset: 1.4,
    );
    _drawAnimatedLedWall(
      canvas,
      rightPanel.getBounds(),
      clipPath: rightPanel,
      c1: const Color(0xFF5B21B6),
      c2: const Color(0xFFD97706),
      c3: const Color(0xFF38BDF8),
      phaseOffset: 2.8,
    );

    // Columnas laterales con tiras de neón pulsantes sutiles
    final neonPulse = 0.65 + 0.35 * math.sin(phase * 2.0);
    final neonPaint = Paint()
      ..color = Color.lerp(
        const Color(0xFF38BDF8),
        const Color(0xFFA855F7),
        0.5 + 0.5 * math.sin(phase),
      )!
          .withAlpha((155 * neonPulse * lightIntensity).round())
      ..strokeWidth = (w * 0.004).clamp(1.5, 3.0)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

    canvas.drawLine(
      Offset(w * 0.258, h * 0.16),
      Offset(w * 0.258, floorY - h * 0.02),
      neonPaint,
    );
    canvas.drawLine(
      Offset(w * 0.742, h * 0.16),
      Offset(w * 0.742, floorY - h * 0.02),
      neonPaint,
    );
  }

  void _paintWarmWoodSet(Canvas canvas, Size size, double floorY) {
    final w = size.width;
    final h = size.height;

    // Listones arquitectónicos verticales de madera cálida
    final slatPaint = Paint()..color = const Color(0xFF2B1E14);
    final slatHighlight = Paint()..color = const Color(0xFF422E1E).withAlpha(120);
    final slatCount = 34;
    final slatW = w / slatCount;
    for (int i = 0; i < slatCount; i++) {
      final x = i * slatW;
      canvas.drawRect(
        Rect.fromLTWH(x + 1, h * 0.10, slatW * 0.66, floorY - h * 0.10),
        slatPaint,
      );
      canvas.drawRect(
        Rect.fromLTWH(x + 1, h * 0.10, slatW * 0.12, floorY - h * 0.10),
        slatHighlight,
      );
    }

    // Paneles laterales difusores cálidos (ámbar/azul suave estilo estudio moderno)
    final warmGlow = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFDE68A), Color(0xFFD97706), Color(0xFF78350F)],
      ).createShader(Rect.fromLTWH(0, h * 0.15, w, floorY - h * 0.18));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.03, h * 0.16, w * 0.075, floorY - h * 0.21),
        const Radius.circular(4),
      ),
      warmGlow,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.895, h * 0.16, w * 0.075, floorY - h * 0.21),
        const Radius.circular(4),
      ),
      warmGlow,
    );

    // 3 pantallas LED integradas con ondas doradas y azul suave
    final centerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.24, h * 0.16, w * 0.52, floorY - h * 0.21),
      const Radius.circular(5),
    );
    _drawAnimatedLedWall(
      canvas,
      centerRect.outerRect,
      clipRRect: centerRect,
      c1: const Color(0xFF0F2942),
      c2: const Color(0xFFB45309),
      c3: const Color(0xFFFDE68A),
      phaseOffset: 0.7,
    );
    final leftRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.125, h * 0.21, w * 0.095, floorY - h * 0.30),
      const Radius.circular(4),
    );
    _drawAnimatedLedWall(
      canvas,
      leftRect.outerRect,
      clipRRect: leftRect,
      c1: const Color(0xFF1E293B),
      c2: const Color(0xFFD97706),
      c3: const Color(0xFF60A5FA),
      phaseOffset: 2.1,
    );
    final rightRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.78, h * 0.21, w * 0.095, floorY - h * 0.30),
      const Radius.circular(4),
    );
    _drawAnimatedLedWall(
      canvas,
      rightRect.outerRect,
      clipRRect: rightRect,
      c1: const Color(0xFF1E293B),
      c2: const Color(0xFF2563EB),
      c3: const Color(0xFFFBBF24),
      phaseOffset: 3.4,
    );
  }

  void _paintUrbanLoftSet(Canvas canvas, Size size, double floorY) {
    final w = size.width;
    final h = size.height;

    // Textura sutil de ladrillo oscuro arquitectónico
    final brickPaint = Paint()..color = const Color(0xFF2F1A12).withAlpha(155);
    final brickW = w * 0.055;
    final brickH = h * 0.036;
    for (int row = 0; row < 22; row++) {
      final y = h * 0.08 + row * (brickH + 2);
      if (y > floorY) break;
      final offset = (row.isOdd ? brickW * 0.5 : 0.0);
      for (double x = -brickW; x < w + brickW; x += brickW + 2.5) {
        canvas.drawRect(Rect.fromLTWH(x + offset, y, brickW, brickH), brickPaint);
      }
    }

    // Estanterías laterales de madera con luz cálida indirecta
    for (final shelfX in [w * 0.04, w * 0.85]) {
      final shelfRect = Rect.fromLTWH(shelfX, h * 0.17, w * 0.11, floorY - h * 0.21);
      canvas.drawRect(shelfRect, Paint()..color = const Color(0xFF1A100A));
      for (int s = 0; s < 4; s++) {
        final sy = shelfRect.top + (s + 0.85) * (shelfRect.height / 4);
        canvas.drawRect(
          Rect.fromLTWH(shelfRect.left + 3, sy, shelfRect.width - 6, 3),
          Paint()..color = const Color(0xFF4A2E1B),
        );
        canvas.drawRect(
          Rect.fromLTWH(shelfRect.left + 5, sy - 6, shelfRect.width - 10, 5),
          Paint()
            ..color = const Color(0xFFF59E0B).withAlpha(55)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        );
      }
    }

    // Gran ventanal industrial central con vista nocturna sutil de ciudad y bokeh suave
    final winRect = Rect.fromLTWH(w * 0.21, h * 0.14, w * 0.58, floorY - h * 0.20);
    final skyPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF0A1428), Color(0xFF162747), Color(0xFF283A5E)],
      ).createShader(winRect);
    canvas.drawRect(winRect, skyPaint);

    // Siluetas de edificios + luces de ventana suaves con parpadeo sutil
    final bldPaint = Paint()..color = const Color(0xFF0B111E);
    final heights = [0.46, 0.62, 0.38, 0.72, 0.54, 0.66, 0.42, 0.58, 0.48];
    final bw = winRect.width / heights.length;
    for (int i = 0; i < heights.length; i++) {
      final bh = winRect.height * heights[i];
      final bx = winRect.left + i * bw;
      final by = winRect.bottom - bh;
      canvas.drawRect(Rect.fromLTWH(bx + 1, by, bw - 2, bh), bldPaint);

      // Puntos cálidos de ciudad (bokeh)
      for (int wy = 0; wy < 5; wy++) {
        final ly = by + 10 + wy * (bh * 0.16);
        if (ly >= winRect.bottom - 6) break;
        final twinkle = 0.5 + 0.5 * math.sin(phase + i * 1.3 + wy * 0.9);
        canvas.drawCircle(
          Offset(bx + bw * 0.35, ly),
          1.6,
          Paint()
            ..color = const Color(0xFFFDE68A)
                .withAlpha((120 * twinkle * lightIntensity).round()),
        );
        canvas.drawCircle(
          Offset(bx + bw * 0.68, ly + 4),
          1.4,
          Paint()
            ..color = const Color(0xFF93C5FD)
                .withAlpha((95 * (1.0 - twinkle * 0.4) * lightIntensity).round()),
        );
      }
    }

    // Marcos metálicos negros del ventanal industrial
    final framePaint = Paint()
      ..color = const Color(0xFF0D1016)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.007).clamp(2.5, 5.0);
    canvas.drawRect(winRect, framePaint);
    for (int c = 1; c < 4; c++) {
      final x = winRect.left + winRect.width * (c / 4);
      canvas.drawLine(Offset(x, winRect.top), Offset(x, winRect.bottom), framePaint);
    }
    canvas.drawLine(
      Offset(winRect.left, winRect.center.dy),
      Offset(winRect.right, winRect.center.dy),
      framePaint,
    );
  }

  void _paintModernBlueSet(Canvas canvas, Size size, double floorY) {
    final w = size.width;
    final h = size.height;

    // Paneles geométricos arquitectónicos oscuros con tiras LED azul/dorado sutiles
    final accentPulse = 0.72 + 0.28 * math.sin(phase * 2.0);
    final stripPaint = Paint()
      ..color = const Color(0xFF38BDF8)
          .withAlpha((155 * accentPulse * lightIntensity).round())
      ..strokeWidth = (w * 0.0035).clamp(1.4, 2.8)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);

    // Líneas arquitectónicas diagonales elegantes en laterales
    canvas.drawLine(Offset(w * 0.03, h * 0.12), Offset(w * 0.20, h * 0.24), stripPaint);
    canvas.drawLine(Offset(w * 0.03, floorY), Offset(w * 0.20, floorY - h * 0.14), stripPaint);
    canvas.drawLine(Offset(w * 0.97, h * 0.12), Offset(w * 0.80, h * 0.24), stripPaint);
    canvas.drawLine(Offset(w * 0.97, floorY), Offset(w * 0.80, floorY - h * 0.14), stripPaint);

    // Muro LED panorámico central con ondas azules, cian y destellos dorados
    final mainWall = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.18, h * 0.14, w * 0.64, floorY - h * 0.18),
      const Radius.circular(6),
    );
    _drawAnimatedLedWall(
      canvas,
      mainWall.outerRect,
      clipRRect: mainWall,
      c1: const Color(0xFF0A244D),
      c2: const Color(0xFF0284C7),
      c3: const Color(0xFFF59E0B),
      phaseOffset: 0.4,
    );
  }

  void _drawAnimatedLedWall(
    Canvas canvas,
    Rect bounds, {
    Path? clipPath,
    RRect? clipRRect,
    required Color c1,
    required Color c2,
    required Color c3,
    required double phaseOffset,
  }) {
    canvas.save();
    if (clipPath != null) {
      canvas.clipPath(clipPath);
    } else if (clipRRect != null) {
      canvas.clipRRect(clipRRect);
    } else {
      canvas.clipRect(bounds);
    }

    // Fondo degradado del panel LED
    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          c1.withAlpha(235),
          const Color(0xFF060A16),
          c2.withAlpha(185),
        ],
      ).createShader(bounds);
    canvas.drawRect(bounds, basePaint);

    // Ondas de luz fluidas abstractas en bucle continuo (3 capas sedosas)
    for (int layer = 0; layer < 3; layer++) {
      final path = Path();
      final amp = bounds.height * (0.14 + layer * 0.045);
      final baseY = bounds.top + bounds.height * (0.34 + layer * 0.16);
      final freq = 2.0 + layer * 0.7;
      final dir = layer.isEven ? 1.0 : -1.0;

      path.moveTo(bounds.left, baseY);
      const steps = 28;
      for (int i = 0; i <= steps; i++) {
        final t = i / steps;
        final x = bounds.left + t * bounds.width;
        final y = baseY +
            math.sin(t * math.pi * freq + phase * dir + phaseOffset + layer) *
                amp;
        path.lineTo(x, y);
      }

      final waveColor = layer == 0
          ? c3
          : layer == 1
              ? c2
              : c1;
      final wavePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (bounds.height * (0.045 - layer * 0.008)).clamp(2.0, 9.0)
        ..strokeCap = StrokeCap.round
        ..color = waveColor.withAlpha((150 * lightIntensity).round())
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
      canvas.drawPath(path, wavePaint);

      // Filamento central brillante de la onda
      final corePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Colors.white.withAlpha((115 * lightIntensity).round());
      canvas.drawPath(path, corePaint);
    }

    // Borde sutil metálico del panel LED
    final bezelPaint = Paint()
      ..color = Colors.white.withAlpha(32)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    if (clipPath != null) {
      canvas.drawPath(clipPath, bezelPaint);
    } else if (clipRRect != null) {
      canvas.drawRRect(clipRRect, bezelPaint);
    }

    canvas.restore();
  }

  void _paintGlossyFloor(Canvas canvas, Size size, double floorY) {
    final w = size.width;
    final h = size.height;
    final floorRect = Rect.fromLTWH(0, floorY, w, h - floorY);

    // Suelo oscuro pulido base
    final floorPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF0E1320), Color(0xFF06080E), Color(0xFF030408)],
      ).createShader(floorRect);
    canvas.drawRect(floorRect, floorPaint);

    // Reflejos especulares realistas de los paneles LED y focos sobre el suelo brillante
    final reflectA = setType == BuiltInVirtualSet.warmWood ||
            setType == BuiltInVirtualSet.urbanLoft
        ? const Color(0xFFF59E0B)
        : const Color(0xFF3B82F6);
    final reflectB = setType == BuiltInVirtualSet.concertLights
        ? const Color(0xFFA855F7)
        : const Color(0xFFFBBF24);

    final shift = math.sin(phase) * w * 0.06;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.34 + shift, floorY + (h - floorY) * 0.42),
        width: w * 0.42,
        height: (h - floorY) * 0.72,
      ),
      Paint()
        ..color = reflectA.withAlpha((48 * lightIntensity).round())
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.66 - shift, floorY + (h - floorY) * 0.46),
        width: w * 0.42,
        height: (h - floorY) * 0.72,
      ),
      Paint()
        ..color = reflectB.withAlpha((44 * lightIntensity).round())
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26),
    );

    // Línea de horizonte del escenario con reflejo sutil
    canvas.drawLine(
      Offset(0, floorY),
      Offset(w, floorY),
      Paint()
        ..color = Colors.white.withAlpha(45)
        ..strokeWidth = 1.1,
    );
  }

  void _paintCeilingRig(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Barra truss oscura en el techo
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h * 0.085),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black.withAlpha(235), Colors.transparent],
        ).createShader(Rect.fromLTWH(0, 0, w, h * 0.085)),
    );
    final trussPaint = Paint()
      ..color = const Color(0xFF1F2937).withAlpha(180)
      ..strokeWidth = 2.0;
    canvas.drawLine(Offset(0, h * 0.055), Offset(w, h * 0.055), trussPaint);
  }

  @override
  bool shouldRepaint(covariant _VirtualStudioBackdropPainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.setType != setType ||
      oldDelegate.lightIntensity != lightIntensity;
}

/// Haces de luces robóticas volumétricas (azul, violeta y dorado) barriendo el aire
/// + partículas flotantes suaves de ambiente.
class _StageAtmospherePainter extends CustomPainter {
  final BuiltInVirtualSet setType;
  final double phase;
  final bool drawSpotlights;
  final bool drawParticles;
  final double intensity;

  const _StageAtmospherePainter({
    required this.setType,
    required this.phase,
    required this.drawSpotlights,
    required this.drawParticles,
    required this.intensity,
  });

  List<Color> _beamPalette() {
    switch (setType) {
      case BuiltInVirtualSet.concertLights:
        return const [
          Color(0xFF3B82F6), // Azul real
          Color(0xFF8B5CF6), // Violeta
          Color(0xFFF59E0B), // Dorado
          Color(0xFF60A5FA), // Azul cielo
          Color(0xFFA855F7), // Violeta suave
        ];
      case BuiltInVirtualSet.warmWood:
        return const [
          Color(0xFFF59E0B),
          Color(0xFFFDE68A),
          Color(0xFF60A5FA),
          Color(0xFFD97706),
          Color(0xFFFBBF24),
        ];
      case BuiltInVirtualSet.urbanLoft:
        return const [
          Color(0xFFD97706),
          Color(0xFFFDE68A),
          Color(0xFF60A5FA),
          Color(0xFFF59E0B),
          Color(0xFF93C5FD),
        ];
      case BuiltInVirtualSet.modernBlue:
        return const [
          Color(0xFF38BDF8),
          Color(0xFF2563EB),
          Color(0xFFF59E0B),
          Color(0xFF0EA5E9),
          Color(0xFF60A5FA),
        ];
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final palette = _beamPalette();

    if (drawSpotlights) {
      final origins = [0.14, 0.32, 0.50, 0.68, 0.86];
      for (int i = 0; i < origins.length; i++) {
        final ox = w * origins[i];
        final oy = h * 0.045;
        final sweep = math.sin(phase + i * 1.25) * 0.34;
        final targetX = ox + math.sin(sweep) * w * 0.42;
        final targetY = h * 0.94;
        final spread = w * 0.085;
        final color = palette[i % palette.length];

        final beamPath = Path()
          ..moveTo(ox - 3, oy)
          ..lineTo(ox + 3, oy)
          ..lineTo(targetX + spread, targetY)
          ..lineTo(targetX - spread, targetY)
          ..close();

        final beamPaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withAlpha((78 * intensity).round()),
              color.withAlpha((28 * intensity).round()),
              Colors.transparent,
            ],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(Rect.fromLTWH(0, oy, w, targetY - oy))
          ..blendMode = BlendMode.plus;
        canvas.drawPath(beamPath, beamPaint);

        // Destello realista del lente del foco en el techo
        canvas.drawCircle(
          Offset(ox, oy + 2),
          (w * 0.011).clamp(3.0, 7.5),
          Paint()
            ..color = Colors.white.withAlpha((170 * intensity).round())
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
      }
    }

    if (drawParticles) {
      for (int i = 0; i < 28; i++) {
        final seed = i * 1.6180339;
        final xFrac = ((seed * 3.7) % 1.0 + math.sin(phase + i) * 0.025) % 1.0;
        final yFrac =
            (1.0 - (((seed * 2.3) + (phase / (math.pi * 2.0))) % 1.0));
        final radius = (1.0 + (i % 3) * 0.75) * (w / 640.0).clamp(0.7, 1.6);
        final alpha = ((45 + (i % 4) * 24) * intensity).round().clamp(10, 160);
        final pColor = palette[i % palette.length];

        canvas.drawCircle(
          Offset(xFrac * w, yFrac * h * 0.85),
          radius,
          Paint()
            ..color = Color.lerp(Colors.white, pColor, 0.55)!.withAlpha(alpha)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StageAtmospherePainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.setType != setType ||
      oldDelegate.drawSpotlights != drawSpotlights ||
      oldDelegate.drawParticles != drawParticles ||
      oldDelegate.intensity != intensity;
}
