import 'package:flutter/material.dart';

import '../../../core/models/broadcast_extras_config.dart';
import '../../../core/models/overlay_config.dart';

/// Cintillo deslizante moderno estilo canal de TV / streaming de última generación:
/// - Barra flotante estilizada con bordes redondeados, degradado vidrio oscuro y brillo sutil superior
/// - Etiqueta izquierda con degradado vivo + punto pulsante animado
/// - Desvanecimiento suave (ShaderMask) en los extremos para que el texto entre y salga con elegancia
/// - RepaintBoundary + AnimationController propio por GPU (0 impacto en FPS o audio)
class BroadcastTickerBar extends StatefulWidget {
  final TickerConfig config;
  final double canvasWidth;

  const BroadcastTickerBar({
    super.key,
    required this.config,
    required this.canvasWidth,
  });

  /// Altura total reservada en la parte inferior (barra flotante + margen respirable)
  static double barHeightFor(double canvasWidth) =>
      (canvasWidth * 0.062).clamp(22.0, 38.0);

  @override
  State<BroadcastTickerBar> createState() => _BroadcastTickerBarState();
}

class _BroadcastTickerBarState extends State<BroadcastTickerBar>
    with TickerProviderStateMixin {
  late final AnimationController _scrollCtrl;
  late final AnimationController _pulseCtrl;
  double _textWidth = 300;
  String _lastMeasuredText = '';
  double _lastMeasuredFontSize = 0;

  @override
  void initState() {
    super.initState();
    _scrollCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant BroadcastTickerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.combinedText != widget.config.combinedText ||
        oldWidget.config.speed != widget.config.speed ||
        oldWidget.config.isVisible != widget.config.isVisible ||
        (oldWidget.canvasWidth - widget.canvasWidth).abs() > 8) {
      _syncAnimation();
    }
  }

  String _styledText() {
    final enabled = widget.config.messages
        .where((m) => m.isEnabled && m.text.trim().isNotEmpty)
        .map((m) => m.text.trim())
        .toList();
    return enabled.join('     ✦     ');
  }

  void _syncAnimation() {
    if (!widget.config.isVisible || !widget.config.hasActiveText) {
      _scrollCtrl.stop();
      return;
    }

    final fontSize = (widget.canvasWidth * 0.022).clamp(8.5, 13.5);
    final text = _styledText();
    if (text != _lastMeasuredText ||
        (fontSize - _lastMeasuredFontSize).abs() > 0.2) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.25,
          ),
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout();
      _textWidth = painter.width.clamp(80.0, 12000.0);
      _lastMeasuredText = text;
      _lastMeasuredFontSize = fontSize;
    }

    final travelPx = _textWidth + widget.canvasWidth;
    final pps = (widget.config.speed.pixelsPerSecond *
            (widget.canvasWidth / 520.0).clamp(0.65, 1.8))
        .clamp(28.0, 220.0);
    final durationMs = ((travelPx / pps) * 1000).round().clamp(3500, 180000);
    _scrollCtrl.duration = Duration(milliseconds: durationMs);
    if (!_scrollCtrl.isAnimating) {
      _scrollCtrl.repeat();
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  List<Color> _badgeGradient(LowerThirdStyle style) {
    switch (style) {
      case LowerThirdStyle.classicRed:
        return const [Color(0xFFDC2626), Color(0xFFF43F5E)];
      case LowerThirdStyle.broadcastBlue:
        return const [Color(0xFF2563EB), Color(0xFF06B6D4)];
      case LowerThirdStyle.ministryGold:
        return const [Color(0xFFD97706), Color(0xFFF59E0B)];
      case LowerThirdStyle.minimalGlass:
        return const [Color(0xFFF8FAFC), Color(0xFFE2E8F0)];
    }
  }

  Color _accentColor(LowerThirdStyle style) {
    switch (style) {
      case LowerThirdStyle.classicRed:
        return const Color(0xFFF43F5E);
      case LowerThirdStyle.broadcastBlue:
        return const Color(0xFF38BDF8);
      case LowerThirdStyle.ministryGold:
        return const Color(0xFFFBBF24);
      case LowerThirdStyle.minimalGlass:
        return Colors.white;
    }
  }

  Color _badgeFg(LowerThirdStyle style) =>
      style == LowerThirdStyle.minimalGlass ? const Color(0xFF0F172A) : Colors.white;

  List<Color> _stripGradient(LowerThirdStyle style) {
    switch (style) {
      case LowerThirdStyle.classicRed:
        return [
          const Color(0xFF0B0F1A).withAlpha(232),
          const Color(0xFF171324).withAlpha(224),
        ];
      case LowerThirdStyle.broadcastBlue:
        return [
          const Color(0xFF071326).withAlpha(235),
          const Color(0xFF0E2344).withAlpha(225),
        ];
      case LowerThirdStyle.ministryGold:
        return [
          const Color(0xFF141008).withAlpha(235),
          const Color(0xFF241B0D).withAlpha(226),
        ];
      case LowerThirdStyle.minimalGlass:
        return [
          const Color(0xFF0A0F1A).withAlpha(195),
          const Color(0xFF141C2B).withAlpha(185),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final cw = widget.canvasWidth;
    final barH = (cw * 0.046).clamp(17.0, 27.0);
    final marginH = (cw * 0.022).clamp(6.0, 14.0);
    final marginB = (cw * 0.014).clamp(4.0, 9.0);
    final fontSize = (cw * 0.022).clamp(8.5, 13.5);
    final badgeFontSize = (cw * 0.0175).clamp(7.0, 10.5);
    final radius = (barH * 0.38).clamp(6.0, 11.0);
    final style = widget.config.style;
    final accent = _accentColor(style);
    final text = _styledText();

    return RepaintBoundary(
      child: IgnorePointer(
        child: Padding(
          padding: EdgeInsets.fromLTRB(marginH, 0, marginH, marginB),
          child: Container(
            height: barH,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: _stripGradient(style),
              ),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: Colors.white.withAlpha(34),
                width: 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withAlpha(150),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
                BoxShadow(
                  color: accent.withAlpha(35),
                  blurRadius: 10,
                  spreadRadius: -2,
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              children: [
                // Etiqueta izquierda moderna con degradado + punto pulsante
                Container(
                  height: double.infinity,
                  padding: EdgeInsets.symmetric(
                    horizontal: (cw * 0.018).clamp(6.0, 12.0),
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: _badgeGradient(style),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withAlpha(90),
                        blurRadius: 8,
                        offset: const Offset(2, 0),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FadeTransition(
                        opacity: Tween<double>(begin: 0.35, end: 1.0)
                            .animate(_pulseCtrl),
                        child: Container(
                          width: (barH * 0.24).clamp(4.0, 6.5),
                          height: (barH * 0.24).clamp(4.0, 6.5),
                          decoration: BoxDecoration(
                            color: _badgeFg(style),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        widget.config.badgeLabel,
                        style: TextStyle(
                          fontSize: badgeFontSize,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.9,
                          color: _badgeFg(style),
                        ),
                      ),
                    ],
                  ),
                ),

                // Línea de luz sutil vertical
                Container(
                  width: 1.5,
                  height: double.infinity,
                  color: accent.withAlpha(140),
                ),

                // Texto deslizante con desvanecimiento suave (fade mask) en bordes izquierdo y derecho
                Expanded(
                  child: ShaderMask(
                    shaderCallback: (bounds) => const LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        Colors.transparent,
                        Colors.white,
                        Colors.white,
                        Colors.transparent,
                      ],
                      stops: [0.0, 0.05, 0.94, 1.0],
                    ).createShader(bounds),
                    blendMode: BlendMode.dstIn,
                    child: ClipRect(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final viewportW = constraints.maxWidth;
                          return AnimatedBuilder(
                            animation: _scrollCtrl,
                            builder: (_, child) {
                              final dx = viewportW -
                                  (_scrollCtrl.value * (viewportW + _textWidth));
                              return Transform.translate(
                                offset: Offset(dx, 0),
                                child: child,
                              );
                            },
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                physics: const NeverScrollableScrollPhysics(),
                                child: Text(
                                  text,
                                  maxLines: 1,
                                  softWrap: false,
                                  style: TextStyle(
                                    fontSize: fontSize,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.25,
                                    color: style == LowerThirdStyle.ministryGold
                                        ? const Color(0xFFFEF3C7)
                                        : Colors.white.withAlpha(242),
                                    height: 1.1,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
