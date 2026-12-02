import 'package:flutter/material.dart';

import '../../../core/models/broadcast_extras_config.dart';
import '../../../core/models/overlay_config.dart';

/// Cintillo deslizante profesional estilo TV (Ticker) en el borde inferior del cuadro 16:9.
/// Usa RepaintBoundary + AnimationController propio para deslizar suavemente por GPU sin
/// reconstruir el monitor de video ni afectar FPS o audio.
class BroadcastTickerBar extends StatefulWidget {
  final TickerConfig config;
  final double canvasWidth;

  const BroadcastTickerBar({
    super.key,
    required this.config,
    required this.canvasWidth,
  });

  static double barHeightFor(double canvasWidth) =>
      (canvasWidth * 0.048).clamp(16.0, 28.0);

  @override
  State<BroadcastTickerBar> createState() => _BroadcastTickerBarState();
}

class _BroadcastTickerBarState extends State<BroadcastTickerBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _textWidth = 300;
  String _lastMeasuredText = '';
  double _lastMeasuredFontSize = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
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

  void _syncAnimation() {
    if (!widget.config.isVisible || !widget.config.hasActiveText) {
      _controller.stop();
      return;
    }

    final fontSize = (widget.canvasWidth * 0.023).clamp(8.0, 14.0);
    final text = widget.config.combinedText;
    if (text != _lastMeasuredText ||
        (fontSize - _lastMeasuredFontSize).abs() > 0.2) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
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
    _controller.duration = Duration(milliseconds: durationMs);
    if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Color _badgeBg(LowerThirdStyle style) {
    switch (style) {
      case LowerThirdStyle.classicRed:
        return const Color(0xFFEF4444);
      case LowerThirdStyle.broadcastBlue:
        return const Color(0xFF2563EB);
      case LowerThirdStyle.ministryGold:
        return const Color(0xFFD97706);
      case LowerThirdStyle.minimalGlass:
        return Colors.white;
    }
  }

  Color _badgeFg(LowerThirdStyle style) =>
      style == LowerThirdStyle.minimalGlass ? Colors.black : Colors.white;

  Color _stripBg(LowerThirdStyle style) {
    switch (style) {
      case LowerThirdStyle.classicRed:
        return const Color(0xFF0B1120).withAlpha(225);
      case LowerThirdStyle.broadcastBlue:
        return const Color(0xFF0B1936).withAlpha(232);
      case LowerThirdStyle.ministryGold:
        return const Color(0xFF17120A).withAlpha(232);
      case LowerThirdStyle.minimalGlass:
        return const Color(0xFF090D16).withAlpha(190);
    }
  }

  @override
  Widget build(BuildContext context) {
    final barH = BroadcastTickerBar.barHeightFor(widget.canvasWidth);
    final fontSize = (widget.canvasWidth * 0.023).clamp(8.0, 14.0);
    final badgeFontSize = (widget.canvasWidth * 0.019).clamp(7.0, 11.5);
    final text = widget.config.combinedText;
    final style = widget.config.style;

    return RepaintBoundary(
      child: IgnorePointer(
        child: Container(
          height: barH,
          decoration: BoxDecoration(
            color: _stripBg(style),
            border: Border(
              top: BorderSide(
                color: _badgeBg(style).withAlpha(170),
                width: 1.2,
              ),
            ),
          ),
          child: Row(
            children: [
              Container(
                height: double.infinity,
                padding: EdgeInsets.symmetric(
                  horizontal: (widget.canvasWidth * 0.018).clamp(5.0, 12.0),
                ),
                color: _badgeBg(style),
                alignment: Alignment.center,
                child: Text(
                  widget.config.badgeLabel,
                  style: TextStyle(
                    fontSize: badgeFontSize,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.6,
                    color: _badgeFg(style),
                  ),
                ),
              ),
              Expanded(
                child: ClipRect(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final viewportW = constraints.maxWidth;
                      return AnimatedBuilder(
                        animation: _controller,
                        builder: (_, child) {
                          final dx = viewportW -
                              (_controller.value * (viewportW + _textWidth));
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
                                color: style == LowerThirdStyle.ministryGold
                                    ? const Color(0xFFFEF3C7)
                                    : Colors.white,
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
            ],
          ),
        ),
      ),
    );
  }
}
