import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/models/video_filter_config.dart';
import '../director_controller.dart';

/// Panel de Filtros de Color de Estudio en vivo (100 % GPU, fuera del cuadro rojo EN VIVO).
class VideoFilterPanel extends StatelessWidget {
  const VideoFilterPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<DirectorController>();
    final cfg = ctrl.videoFilterConfig;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF111621),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: cfg.isActive
              ? const Color(0xFFEC4899).withAlpha(165)
              : Colors.white12,
        ),
      ),
      padding: const EdgeInsets.all(7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_fix_high_rounded,
                size: 14,
                color: cfg.isActive
                    ? const Color(0xFFF472B6)
                    : Colors.grey.shade400,
              ),
              const SizedBox(width: 5),
              const Expanded(
                child: Text(
                  'FILTROS DE CÁMARA',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              if (cfg.isActive)
                GestureDetector(
                  onTap: ctrl.resetVideoFilter,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(14),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: const Text(
                      'NORMAL',
                      style: TextStyle(
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),

          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'ESTILOS EN VIVO (LIVE + GRABACIÓN)',
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: Colors.grey.shade400,
                    ),
                  ),
                  const SizedBox(height: 4),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisSpacing: 5,
                    mainAxisSpacing: 5,
                    childAspectRatio: 2.05,
                    children: VideoFilterPreset.values.map((preset) {
                      final selected = cfg.preset == preset;
                      return GestureDetector(
                        onTap: () => ctrl.selectVideoFilter(preset),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(preset.swatchColors[0]),
                                Color(preset.swatchColors[1]),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: selected
                                  ? const Color(0xFF4ADE80)
                                  : Colors.white24,
                              width: selected ? 2 : 1,
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      preset.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 9.2,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                        shadows: [
                                          Shadow(
                                            color: Colors.black54,
                                            blurRadius: 3,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (selected)
                                    const Icon(
                                      Icons.check_circle_rounded,
                                      size: 11,
                                      color: Color(0xFF4ADE80),
                                    ),
                                ],
                              ),
                              Text(
                                preset.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 7.5,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),

                  Text(
                    'AJUSTE FINO EN VIVO',
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: Colors.grey.shade400,
                    ),
                  ),
                  const SizedBox(height: 2),

                  if (cfg.preset != VideoFilterPreset.natural)
                    _FilterSliderRow(
                      label: 'Fuerza',
                      value: cfg.intensity,
                      min: 0.0,
                      max: 1.0,
                      display: '${(cfg.intensity * 100).round()}%',
                      color: const Color(0xFFEC4899),
                      onChanged: ctrl.setVideoFilterIntensity,
                    ),

                  _FilterSliderRow(
                    label: 'Brillo',
                    value: cfg.brightness,
                    min: -0.25,
                    max: 0.25,
                    display:
                        '${cfg.brightness >= 0 ? "+" : ""}${(cfg.brightness * 100).round()}%',
                    color: const Color(0xFFF59E0B),
                    onChanged: ctrl.setVideoFilterBrightness,
                  ),

                  _FilterSliderRow(
                    label: 'Contraste',
                    value: cfg.contrast,
                    min: 0.75,
                    max: 1.35,
                    display: '${(cfg.contrast * 100).round()}%',
                    color: const Color(0xFF38BDF8),
                    onChanged: ctrl.setVideoFilterContrast,
                  ),

                  _FilterSliderRow(
                    label: 'Calidez',
                    value: cfg.warmth,
                    min: -0.20,
                    max: 0.20,
                    display:
                        '${cfg.warmth >= 0 ? "+" : ""}${(cfg.warmth * 100).round()}%',
                    color: const Color(0xFFFB923C),
                    onChanged: ctrl.setVideoFilterWarmth,
                  ),

                  const SizedBox(height: 4),
                  Text(
                    'Solo afecta al video de cámaras y escenario; tus Rótulos, Logo y Capas conservan sus colores originales.',
                    style: TextStyle(
                      fontSize: 8,
                      color: Colors.grey.shade500,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterSliderRow extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final String display;
  final Color color;
  final ValueChanged<double> onChanged;

  const _FilterSliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.display,
    required this.color,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 44,
          child: Text(
            label,
            style: const TextStyle(fontSize: 8.5, color: Colors.white70),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
              activeTrackColor: color,
              inactiveTrackColor: Colors.white12,
              thumbColor: color,
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 34,
          child: Text(
            display,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 8.5, color: Colors.white70),
          ),
        ),
      ],
    );
  }
}
