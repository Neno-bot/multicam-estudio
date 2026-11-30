import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/models/overlay_config.dart';
import '../director_controller.dart';

/// Panel lateral dedicado para RÓTULOS (Lower Thirds) en 1 toque + Banco de Favoritos.
/// Vive 100% FUERA del cuadro rojo EN VIVO — puedes crear, editar, elegir estilo o lanzar
/// favoritos en pleno directo sin que jamás se vea nada en tu transmisión ni grabación.
class LowerThirdPanel extends StatefulWidget {
  const LowerThirdPanel({super.key});

  @override
  State<LowerThirdPanel> createState() => _LowerThirdPanelState();
}

class _LowerThirdPanelState extends State<LowerThirdPanel> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _subtitleCtrl;
  LowerThirdStyle _selectedStyle = LowerThirdStyle.classicRed;
  String? _editingPresetId;

  @override
  void initState() {
    super.initState();
    final initial = context.read<DirectorController>().overlayConfig;
    _titleCtrl = TextEditingController(text: initial.title);
    _subtitleCtrl = TextEditingController(text: initial.subtitle);
    _selectedStyle = initial.style;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _subtitleCtrl.dispose();
    super.dispose();
  }

  Color _accentForStyle(LowerThirdStyle style) {
    switch (style) {
      case LowerThirdStyle.classicRed:
        return const Color(0xFFEF4444);
      case LowerThirdStyle.broadcastBlue:
        return const Color(0xFF3B82F6);
      case LowerThirdStyle.ministryGold:
        return const Color(0xFFF59E0B);
      case LowerThirdStyle.minimalGlass:
        return Colors.white;
    }
  }

  void _applyText(DirectorController ctrl, {bool? forceVisible}) {
    FocusScope.of(context).unfocus();
    ctrl.updateOverlay(
      OverlayConfig(
        isVisible: forceVisible ?? ctrl.overlayConfig.isVisible,
        title: _titleCtrl.text.trim(),
        subtitle: _subtitleCtrl.text.trim(),
        style: _selectedStyle,
        activePresetId: _editingPresetId,
      ),
    );
  }

  Future<void> _saveToBank(DirectorController ctrl) async {
    FocusScope.of(context).unfocus();
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) return;

    final saved = await ctrl.saveLowerThirdPreset(
      title: title,
      subtitle: _subtitleCtrl.text.trim(),
      style: _selectedStyle,
      existingId: _editingPresetId,
    );
    if (!mounted || saved == null) return;
    setState(() {
      _editingPresetId = null;
    });
  }

  void _loadPresetIntoEditor(LowerThirdPreset preset) {
    setState(() {
      _editingPresetId = preset.id;
      _titleCtrl.text = preset.title;
      _subtitleCtrl.text = preset.subtitle;
      _selectedStyle = preset.style;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<DirectorController>();
    final isVisible = ctrl.overlayConfig.isVisible;
    final presets = ctrl.lowerThirdPresets;
    final activePresetId = ctrl.overlayConfig.activePresetId;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF111621),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isVisible
              ? _accentForStyle(ctrl.overlayConfig.style).withAlpha(150)
              : Colors.white12,
        ),
      ),
      padding: const EdgeInsets.all(7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Cabecera: RÓTULO EN VIVO + Interruptor general ON/OFF
          Row(
            children: [
              Icon(
                Icons.subtitles_rounded,
                size: 14,
                color: _accentForStyle(ctrl.overlayConfig.style),
              ),
              const SizedBox(width: 5),
              const Expanded(
                child: Text(
                  'RÓTULOS (1 TOQUE)',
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
                    value: isVisible,
                    activeColor: Colors.white,
                    activeTrackColor: const Color(0xFFEF4444),
                    onChanged: (v) {
                      FocusScope.of(context).unfocus();
                      ctrl.updateOverlay(
                        ctrl.overlayConfig.copyWith(isVisible: v),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),

          // Contenido deslizable: Banco rápido de 1 toque arriba + Editor abajo
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // === 1. BANCO DE RÓTULOS FAVORITOS (1 TOQUE SIN TECLADO) ===
                  if (presets.isNotEmpty) ...[
                    Text(
                      'BANCO RÁPIDO (${presets.length}) — TOCA PARA LANZAR',
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                        color: Colors.grey.shade400,
                      ),
                    ),
                    const SizedBox(height: 4),
                    ...presets.map((preset) {
                      final isLivePreset =
                          isVisible && activePresetId == preset.id;
                      final accent = _accentForStyle(preset.style);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Material(
                          color: isLivePreset
                              ? accent.withAlpha(42)
                              : const Color(0xFF171E2C),
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            onTap: () =>
                                ctrl.triggerLowerThirdPreset(preset.id),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isLivePreset
                                      ? accent
                                      : Colors.white10,
                                  width: isLivePreset ? 1.5 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 3.5,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: accent,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          preset.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                            height: 1.15,
                                          ),
                                        ),
                                        if (preset.subtitle.isNotEmpty)
                                          Text(
                                            preset.subtitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 8.8,
                                              color: Colors.grey.shade400,
                                              height: 1.15,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (isLivePreset)
                                    Container(
                                      margin: const EdgeInsets.only(right: 4),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEF4444),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'LIVE',
                                        style: TextStyle(
                                          fontSize: 7.5,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  InkWell(
                                    onTap: () => _loadPresetIntoEditor(preset),
                                    borderRadius: BorderRadius.circular(4),
                                    child: Padding(
                                      padding: const EdgeInsets.all(3),
                                      child: Icon(
                                        Icons.edit_rounded,
                                        size: 12.5,
                                        color: _editingPresetId == preset.id
                                            ? const Color(0xFF60A5FA)
                                            : Colors.white54,
                                      ),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () {
                                      if (_editingPresetId == preset.id) {
                                        setState(() => _editingPresetId = null);
                                      }
                                      ctrl.removeLowerThirdPreset(preset.id);
                                    },
                                    borderRadius: BorderRadius.circular(4),
                                    child: const Padding(
                                      padding: EdgeInsets.all(3),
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
                        ),
                      );
                    }),
                    const Divider(height: 12, color: Colors.white12),
                  ],

                  // === 2. CREAR / EDITAR RÓTULO + ELEGIR ESTILO ===
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _editingPresetId != null
                              ? 'EDITANDO FAVORITO'
                              : 'NUEVO / PERSONALIZADO',
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                            color: _editingPresetId != null
                                ? const Color(0xFF60A5FA)
                                : Colors.grey.shade400,
                          ),
                        ),
                      ),
                      if (_editingPresetId != null)
                        GestureDetector(
                          onTap: () => setState(() => _editingPresetId = null),
                          child: const Text(
                            'Cancelar',
                            style: TextStyle(
                              fontSize: 9,
                              color: Colors.white54,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),

                  // Selector de 4 estilos visuales
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: LowerThirdStyle.values.map((style) {
                      final selected = _selectedStyle == style;
                      final accent = _accentForStyle(style);
                      return GestureDetector(
                        onTap: () {
                          setState(() => _selectedStyle = style);
                          if (isVisible) {
                            ctrl.updateOverlay(
                              ctrl.overlayConfig.copyWith(style: style),
                            );
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3.5,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? accent.withAlpha(48)
                                : const Color(0xFF171E2C),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: selected ? accent : Colors.white12,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: accent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                style.label,
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: selected
                                      ? Colors.white
                                      : Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 6),

                  TextField(
                    controller: _titleCtrl,
                    maxLength: 48,
                    textInputAction: TextInputAction.next,
                    style: const TextStyle(fontSize: 11.5),
                    decoration: const InputDecoration(
                      labelText: 'Título principal',
                      labelStyle: TextStyle(fontSize: 10.5),
                      hintText: 'Ej: Ministerio Visión del Reino',
                      hintStyle: TextStyle(fontSize: 10.5),
                      border: OutlineInputBorder(),
                      isDense: true,
                      counterText: '',
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _subtitleCtrl,
                    maxLength: 60,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _applyText(ctrl, forceVisible: true),
                    style: const TextStyle(fontSize: 11.5),
                    decoration: const InputDecoration(
                      labelText: 'Subtítulo (opcional)',
                      labelStyle: TextStyle(fontSize: 10.5),
                      hintText: 'Ej: Alabanza • En Vivo',
                      hintStyle: TextStyle(fontSize: 10.5),
                      border: OutlineInputBorder(),
                      isDense: true,
                      counterText: '',
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                    ),
                  ),
                  const SizedBox(height: 7),

                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: isVisible
                                ? const Color(0xFF3B82F6)
                                : const Color(0xFFEF4444),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 7,
                            ),
                            minimumSize: const Size(0, 32),
                          ),
                          onPressed: () =>
                              _applyText(ctrl, forceVisible: true),
                          icon: Icon(
                            isVisible
                                ? Icons.check_rounded
                                : Icons.visibility_rounded,
                            size: 14,
                          ),
                          label: Text(
                            isVisible ? 'ACTUALIZAR' : 'MOSTRAR',
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF22C55E).withAlpha(48),
                          foregroundColor: const Color(0xFF4ADE80),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 7,
                          ),
                          minimumSize: const Size(0, 32),
                        ),
                        onPressed: () => _saveToBank(ctrl),
                        icon: const Icon(Icons.bookmark_add_rounded, size: 13.5),
                        label: Text(
                          _editingPresetId != null ? 'GUARDAR' : '+ BANCO',
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (isVisible) ...[
                    const SizedBox(height: 5),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: const BorderSide(color: Colors.white24),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        minimumSize: const Size(0, 28),
                      ),
                      onPressed: () => _applyText(ctrl, forceVisible: false),
                      icon: const Icon(Icons.visibility_off_rounded, size: 13),
                      label: const Text(
                        'QUITAR RÓTULO DE PANTALLA',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
