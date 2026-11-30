import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/models/overlay_config.dart';
import '../director_controller.dart';

/// Panel lateral dedicado para editar y lanzar el RÓTULO (Lower Third)
/// FUERA del cuadro rojo EN VIVO — nunca tapa la transmisión y siempre se ve lo que escribes.
class LowerThirdPanel extends StatefulWidget {
  const LowerThirdPanel({super.key});

  @override
  State<LowerThirdPanel> createState() => _LowerThirdPanelState();
}

class _LowerThirdPanelState extends State<LowerThirdPanel> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _subtitleCtrl;

  @override
  void initState() {
    super.initState();
    final initial = context.read<DirectorController>().overlayConfig;
    _titleCtrl = TextEditingController(text: initial.title);
    _subtitleCtrl = TextEditingController(text: initial.subtitle);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _subtitleCtrl.dispose();
    super.dispose();
  }

  void _applyText(DirectorController ctrl, {bool? forceVisible}) {
    FocusScope.of(context).unfocus();
    ctrl.updateOverlay(
      OverlayConfig(
        isVisible: forceVisible ?? ctrl.overlayConfig.isVisible,
        title: _titleCtrl.text.trim(),
        subtitle: _subtitleCtrl.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<DirectorController>();
    final isVisible = ctrl.overlayConfig.isVisible;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF111621),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isVisible ? const Color(0xFFEF4444).withAlpha(140) : Colors.white12,
        ),
      ),
      padding: const EdgeInsets.all(8),
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.subtitles_rounded,
                  size: 14,
                  color: Color(0xFFEF4444),
                ),
                const SizedBox(width: 5),
                const Expanded(
                  child: Text(
                    'RÓTULO EN VIVO',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                SizedBox(
                  height: 26,
                  child: Transform.scale(
                    scale: 0.76,
                    child: Switch(
                      value: isVisible,
                      activeColor: Colors.white,
                      activeTrackColor: const Color(0xFFEF4444),
                      onChanged: (v) => _applyText(ctrl, forceVisible: v),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _titleCtrl,
              maxLength: 48,
              textInputAction: TextInputAction.next,
              style: const TextStyle(fontSize: 12),
              decoration: const InputDecoration(
                labelText: 'Título principal',
                labelStyle: TextStyle(fontSize: 11),
                hintText: 'Ej: Ministerio Visión del Reino',
                hintStyle: TextStyle(fontSize: 11),
                border: OutlineInputBorder(),
                isDense: true,
                counterText: '',
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 9,
                ),
              ),
            ),
            const SizedBox(height: 7),
            TextField(
              controller: _subtitleCtrl,
              maxLength: 60,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _applyText(ctrl, forceVisible: true),
              style: const TextStyle(fontSize: 12),
              decoration: const InputDecoration(
                labelText: 'Subtítulo (opcional)',
                labelStyle: TextStyle(fontSize: 11),
                hintText: 'Ej: Alabanza • En Vivo',
                hintStyle: TextStyle(fontSize: 11),
                border: OutlineInputBorder(),
                isDense: true,
                counterText: '',
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 9,
                ),
              ),
            ),
            const SizedBox(height: 8),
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
                        horizontal: 8,
                        vertical: 8,
                      ),
                      minimumSize: const Size(0, 34),
                    ),
                    onPressed: () => _applyText(ctrl, forceVisible: true),
                    icon: Icon(
                      isVisible ? Icons.check_rounded : Icons.visibility_rounded,
                      size: 15,
                    ),
                    label: Text(
                      isVisible ? 'ACTUALIZAR' : 'MOSTRAR',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                if (isVisible) ...[
                  const SizedBox(width: 6),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: const BorderSide(color: Colors.white24),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      minimumSize: const Size(0, 34),
                    ),
                    onPressed: () => _applyText(ctrl, forceVisible: false),
                    child: const Text(
                      'QUITAR',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Escribe tranquilo aquí sin que salga en tu transmisión; al tocar MOSTRAR aparecerá compacto en la esquina inferior.',
              style: TextStyle(
                fontSize: 9,
                color: Colors.grey.shade400,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
