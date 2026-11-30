import 'package:flutter/material.dart';

import '../../../services/streaming/rtmp_stream_service.dart';

/// Vúmetro profesional compacto (verde → amarillo → rojo) en la barra superior del Director.
/// Vive 100% FUERA del cuadro rojo EN VIVO (nunca sale en transmisión ni grabación) y solo
/// se repinta a sí mismo (RepaintBoundary) para mantener cero carga sobre el video.
class AudioVuMeter extends StatelessWidget {
  final Stream<AudioMeterReading> stream;
  final bool isExternalConsole;
  final VoidCallback? onTap;

  const AudioVuMeter({
    super.key,
    required this.stream,
    required this.isExternalConsole,
    this.onTap,
  });

  static const int _segments = 10;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: StreamBuilder<AudioMeterReading>(
        stream: stream,
        initialData: const AudioMeterReading(),
        builder: (context, snapshot) {
          final reading = snapshot.data ?? const AudioMeterReading();
          final activeSegments = (reading.level * _segments).round().clamp(0, _segments);
          final peakSegment = (reading.peak * _segments).round().clamp(0, _segments);
          final hasSignal = reading.level > 0.03;

          return Material(
            color: reading.clipping
                ? const Color(0xFFEF4444).withAlpha(48)
                : const Color(0xFF141B29),
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: reading.clipping
                        ? const Color(0xFFEF4444)
                        : hasSignal
                            ? const Color(0xFF22C55E).withAlpha(140)
                            : Colors.white12,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isExternalConsole
                          ? Icons.usb_rounded
                          : Icons.graphic_eq_rounded,
                      size: 13,
                      color: reading.clipping
                          ? const Color(0xFFEF4444)
                          : hasSignal
                              ? const Color(0xFF22C55E)
                              : Colors.grey.shade500,
                    ),
                    const SizedBox(width: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: List.generate(_segments, (index) {
                        final lit = index < activeSegments;
                        final isPeakHold = !lit && peakSegment > 0 && index == peakSegment - 1;
                        final Color segColor;
                        if (index >= 8) {
                          segColor = const Color(0xFFEF4444); // Rojo (pico/saturación)
                        } else if (index >= 6) {
                          segColor = const Color(0xFFF59E0B); // Amarillo (alto)
                        } else {
                          segColor = const Color(0xFF22C55E); // Verde (óptimo)
                        }

                        return Container(
                          width: 3.5,
                          height: 11,
                          margin: EdgeInsets.only(right: index == _segments - 1 ? 0 : 1.5),
                          decoration: BoxDecoration(
                            color: lit
                                ? segColor
                                : isPeakHold
                                    ? segColor.withAlpha(185)
                                    : Colors.white12,
                            borderRadius: BorderRadius.circular(1.5),
                          ),
                        );
                      }),
                    ),
                    if (reading.clipping) ...[
                      const SizedBox(width: 4),
                      const Text(
                        'CLIP',
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFFEF4444),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
