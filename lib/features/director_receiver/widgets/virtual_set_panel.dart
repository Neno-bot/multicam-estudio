import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/models/virtual_set_config.dart';
import '../director_controller.dart';

/// Módulo independiente 'SET 3D' (5 Estudios de TV Fotorrealistas en movimiento).
/// Vive 100% fuera del cuadro rojo EN VIVO y mantiene las cámaras de las personas
/// nítidas y naturales (sin recortes artificiales ni textos en el escenario).
class VirtualSetPanel extends StatelessWidget {
  const VirtualSetPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<DirectorController>();
    final cfg = ctrl.virtualSetConfig;
    final customSets = ctrl.customVirtualSets;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF111621),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: cfg.isEnabled
              ? const Color(0xFF8B5CF6).withAlpha(165)
              : Colors.white12,
        ),
      ),
      padding: const EdgeInsets.all(7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Cabecera + interruptor general ON/OFF
          Row(
            children: [
              Icon(
                Icons.view_in_ar_rounded,
                size: 14,
                color: cfg.isEnabled
                    ? const Color(0xFFA78BFA)
                    : Colors.grey.shade400,
              ),
              const SizedBox(width: 5),
              const Expanded(
                child: Text(
                  'ESTUDIOS TV 3D',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              SizedBox(
                height: 24,
                child: Transform.scale(
                  scale: 0.74,
                  child: Switch(
                    value: cfg.isEnabled,
                    activeColor: Colors.white,
                    activeTrackColor: const Color(0xFF8B5CF6),
                    onChanged: ctrl.setVirtualSetEnabled,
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
                  // === 1. 5 ESTUDIOS DE TELEVISIÓN FOTORREALISTAS (CERO TEXTO EN VIVO) ===
                  Text(
                    'ESTUDIOS REALES DE TV (SIN TEXTO AL AIRE)',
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
                    childAspectRatio: 1.68,
                    children: BuiltInVirtualSet.values.map((set) {
                      final selected = cfg.isEnabled &&
                          cfg.customSetId == null &&
                          cfg.builtInSet == set;
                      return GestureDetector(
                        onTap: () => ctrl.selectBuiltInVirtualSet(set),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0A0F1A),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: selected
                                  ? const Color(0xFF4ADE80)
                                  : Colors.white24,
                              width: selected ? 2 : 1,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Transform.scale(
                                scale: set.baseScale,
                                alignment: Alignment(0.0, set.yAlign),
                                child: Image.asset(
                                  set.assetPath,
                                  fit: BoxFit.cover,
                                  cacheWidth: 360,
                                  filterQuality: FilterQuality.medium,
                                  errorBuilder: (_, __, ___) =>
                                      const ColoredBox(
                                    color: Color(0xFF141B2D),
                                  ),
                                ),
                              ),
                              // Degradado sutil abajo SOLO en la miniatura del operador
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.transparent,
                                      Colors.black.withAlpha(205),
                                    ],
                                    stops: const [0.42, 1.0],
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 5,
                                right: 5,
                                bottom: 4,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        set.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 8.8,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                          shadows: [
                                            Shadow(
                                              color: Colors.black,
                                              blurRadius: 4,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (selected)
                                      const Icon(
                                        Icons.check_circle_rounded,
                                        size: 12,
                                        color: Color(0xFF4ADE80),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                  const SizedBox(height: 7),

                  // === 2. INTEGRACIÓN CON PERSONAS EN CÁMARA ===
                  Text(
                    'PERSONA EN EL ESTUDIO (TIPO TV)',
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: Colors.grey.shade400,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: VirtualSetCameraMode.values.map((mode) {
                      final sel = cfg.cameraMode == mode;
                      return _SetPill(
                        label: mode.label,
                        selected: sel,
                        accent: mode == VirtualSetCameraMode.chromaGreen
                            ? const Color(0xFF22C55E)
                            : mode == VirtualSetCameraMode.chromaBlue
                                ? const Color(0xFF3B82F6)
                                : const Color(0xFF8B5CF6),
                        onTap: () => ctrl.setVirtualSetCameraMode(mode),
                      );
                    }).toList(),
                  ),

                  if (cfg.cameraMode.usesKeyer) ...[
                    const SizedBox(height: 4),
                    Text(
                      cfg.cameraMode == VirtualSetCameraMode.personAi
                          ? 'Video en vivo 30 FPS: gestos reales sin retraso (Auto se adapta a Tab A9 y Tab S10).'
                          : 'Chroma TV: coloca tela ${cfg.cameraMode == VirtualSetCameraMode.chromaGreen ? "verde" : "azul"} detrás para recorte profesional.',
                      style: TextStyle(
                        fontSize: 8.2,
                        color: Colors.grey.shade400,
                        height: 1.25,
                      ),
                    ),
                    if (cfg.cameraMode == VirtualSetCameraMode.personAi) ...[
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: VirtualSetPerformanceMode.values.map((pm) {
                          return _SetPill(
                            label: pm.label,
                            selected: cfg.performanceMode == pm,
                            accent: pm == VirtualSetPerformanceMode.fast
                                ? const Color(0xFF22C55E)
                                : pm == VirtualSetPerformanceMode.hq
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFF38BDF8),
                            onTap: () =>
                                ctrl.setVirtualSetPerformanceMode(pm),
                          );
                        }).toList(),
                      ),
                    ],
                    Row(
                      children: [
                        const Text(
                          'Persona',
                          style: TextStyle(fontSize: 8.5, color: Colors.white70),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2.2,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 5.5,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 9,
                              ),
                              activeTrackColor: const Color(0xFF22C55E),
                              inactiveTrackColor: Colors.white12,
                              thumbColor: const Color(0xFF4ADE80),
                            ),
                            child: Slider(
                              value: cfg.personScale,
                              min: 0.65,
                              max: 1.30,
                              onChanged: ctrl.setVirtualSetPersonScale,
                            ),
                          ),
                        ),
                        Text(
                          '${(cfg.personScale * 100).round()}%',
                          style: const TextStyle(
                            fontSize: 8.5,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        const Text(
                          'Recorte',
                          style: TextStyle(fontSize: 8.5, color: Colors.white70),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2.2,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 5.5,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 9,
                              ),
                              activeTrackColor: const Color(0xFFF59E0B),
                              inactiveTrackColor: Colors.white12,
                              thumbColor: const Color(0xFFFBBF24),
                            ),
                            child: Slider(
                              value: cfg.keyerSensitivity,
                              min: 0.15,
                              max: 0.90,
                              onChanged: ctrl.setVirtualSetKeyerSensitivity,
                            ),
                          ),
                        ),
                        Text(
                          '${(cfg.keyerSensitivity * 100).round()}%',
                          style: const TextStyle(
                            fontSize: 8.5,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 7),

                  // === 2B. ESCRITORIO / MESA TV EN PRIMER PLANO (100% QUITABLE) ===
                  Text(
                    'MESA TV EN PRIMER PLANO (QUITABLE)',
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: Colors.grey.shade400,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: VirtualStudioDesk.values.map((desk) {
                      final sel = cfg.desk == desk;
                      return _SetPill(
                        label: desk.label,
                        selected: sel,
                        accent: desk == VirtualStudioDesk.none
                            ? const Color(0xFF64748B)
                            : const Color(0xFF0EA5E9),
                        onTap: () => ctrl.setVirtualSetDesk(desk),
                      );
                    }).toList(),
                  ),
                  if (cfg.desk.hasDesk)
                    Row(
                      children: [
                        const Text(
                          'Mesa',
                          style: TextStyle(fontSize: 8.5, color: Colors.white70),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2.2,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 5.5,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 9,
                              ),
                              activeTrackColor: const Color(0xFF0EA5E9),
                              inactiveTrackColor: Colors.white12,
                              thumbColor: const Color(0xFF38BDF8),
                            ),
                            child: Slider(
                              value: cfg.deskScale,
                              min: 0.70,
                              max: 1.30,
                              onChanged: ctrl.setVirtualSetDeskScale,
                            ),
                          ),
                        ),
                        Text(
                          '${(cfg.deskScale * 100).round()}%',
                          style: const TextStyle(
                            fontSize: 8.5,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),

                  const SizedBox(height: 7),

                  // === 3. MOVIMIENTO CINEMATOGRÁFICO, LUCES ROBÓTICAS Y PARTÍCULAS ===
                  Text(
                    'AMBIENTE VIVO EN BUCLE',
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: Colors.grey.shade400,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final m in VirtualSetMotion.values)
                        _SetPill(
                          label: m.label,
                          selected: cfg.motion == m,
                          accent: const Color(0xFF06B6D4),
                          onTap: () => ctrl.setVirtualSetMotion(m),
                        ),
                      _SetPill(
                        label: 'Luces',
                        selected: cfg.spotlightsEnabled,
                        accent: const Color(0xFFF59E0B),
                        onTap: () =>
                            ctrl.setVirtualSetSpotlights(!cfg.spotlightsEnabled),
                      ),
                      _SetPill(
                        label: 'Partículas',
                        selected: cfg.particlesEnabled,
                        accent: const Color(0xFF22C55E),
                        onTap: () =>
                            ctrl.setVirtualSetParticles(!cfg.particlesEnabled),
                      ),
                      if (cfg.cameraMode.usesKeyer) ...[
                        _SetPill(
                          label: 'Luz Borde',
                          selected: cfg.lightWrapEnabled,
                          accent: const Color(0xFFEC4899),
                          onTap: () => ctrl
                              .setVirtualSetLightWrap(!cfg.lightWrapEnabled),
                        ),
                        _SetPill(
                          label: 'Nitidez HD',
                          selected: cfg.hdSharpenEnabled,
                          accent: const Color(0xFF22C55E),
                          onTap: () => ctrl
                              .setVirtualSetHdSharpen(!cfg.hdSharpenEnabled),
                        ),
                      ],
                    ],
                  ),
                  Row(
                    children: [
                      const Text(
                        'Acercar',
                        style: TextStyle(fontSize: 8.5, color: Colors.white70),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2.2,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5.5,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 9,
                            ),
                            activeTrackColor: const Color(0xFF06B6D4),
                            inactiveTrackColor: Colors.white12,
                            thumbColor: const Color(0xFF38BDF8),
                          ),
                          child: Slider(
                            value: cfg.zoomLevel,
                            min: 1.0,
                            max: 1.45,
                            onChanged: ctrl.setVirtualSetZoom,
                          ),
                        ),
                      ),
                      Text(
                        '${(cfg.zoomLevel * 100).round()}%',
                        style: const TextStyle(
                          fontSize: 8.5,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const Text(
                        'Brillo',
                        style: TextStyle(fontSize: 8.5, color: Colors.white70),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2.2,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5.5,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 9,
                            ),
                            activeTrackColor: const Color(0xFF8B5CF6),
                            inactiveTrackColor: Colors.white12,
                            thumbColor: const Color(0xFFA78BFA),
                          ),
                          child: Slider(
                            value: cfg.lightIntensity,
                            min: 0.2,
                            max: 1.0,
                            onChanged: ctrl.setVirtualSetLightIntensity,
                          ),
                        ),
                      ),
                      Text(
                        '${(cfg.lightIntensity * 100).round()}%',
                        style: const TextStyle(
                          fontSize: 8.5,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),

                  const Divider(height: 10, color: Colors.white12),

                  // === 4. SUBIR TUS PROPIOS ESCENARIOS (FOTO O VIDEO MP4 EN BUCLE) ===
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'TUS FONDOS (${customSets.length})',
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                            color: Colors.grey.shade400,
                          ),
                        ),
                      ),
                      _SetActionBtn(
                        label: '+ FOTO',
                        color: const Color(0xFF3B82F6),
                        onTap: ctrl.addCustomVirtualSetImage,
                      ),
                      const SizedBox(width: 4),
                      _SetActionBtn(
                        label: '+ VIDEO',
                        color: const Color(0xFFA855F7),
                        onTap: ctrl.addCustomVirtualSetVideo,
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),

                  if (customSets.isNotEmpty)
                    ...customSets.map((item) {
                      final sel = cfg.isEnabled && cfg.customSetId == item.id;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        decoration: BoxDecoration(
                          color: sel
                              ? const Color(0xFF8B5CF6).withAlpha(42)
                              : const Color(0xFF171E2C),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: sel
                                ? const Color(0xFF8B5CF6)
                                : Colors.white10,
                          ),
                        ),
                        child: InkWell(
                          onTap: () => ctrl.selectCustomVirtualSet(item.id),
                          borderRadius: BorderRadius.circular(7),
                          child: Padding(
                            padding: const EdgeInsets.all(5),
                            child: Row(
                              children: [
                                Container(
                                  width: 38,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    color: Colors.black,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: item.isVideo
                                      ? const Icon(
                                          Icons.videocam_rounded,
                                          size: 14,
                                          color: Color(0xFFC084FC),
                                        )
                                      : Image.file(
                                          File(item.filePath),
                                          fit: BoxFit.cover,
                                          cacheWidth: 120,
                                          errorBuilder: (_, __, ___) =>
                                              const Icon(Icons.image, size: 14),
                                        ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () =>
                                      ctrl.removeCustomVirtualSet(item.id),
                                  child: const Padding(
                                    padding: EdgeInsets.all(2),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 13,
                                      color: Colors.white38,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SetPill extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _SetPill({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: selected ? accent.withAlpha(52) : Colors.white.withAlpha(10),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: selected ? accent : Colors.white12),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 8.5,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : Colors.white70,
          ),
        ),
      ),
    );
  }
}

class _SetActionBtn extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _SetActionBtn({
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withAlpha(42),
      borderRadius: BorderRadius.circular(5),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}
