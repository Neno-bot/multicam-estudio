import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/models/broadcast_extras_config.dart';
import '../../../core/models/overlay_config.dart';
import '../director_controller.dart';

/// Panel lateral dedicado para Gráficos TV de alto impacto:
/// 1) Cuenta Regresiva animada de inicio ("INICIAMOS EN 05:00")
/// 2) Cintillo Deslizante Inferior (Ticker de anuncios / horarios / versículos)
/// Vive 100% FUERA del cuadro rojo EN VIVO (nunca se ve tu edición en la transmisión ni grabación).
class BroadcastExtrasPanel extends StatefulWidget {
  const BroadcastExtrasPanel({super.key});

  @override
  State<BroadcastExtrasPanel> createState() => _BroadcastExtrasPanelState();
}

class _BroadcastExtrasPanelState extends State<BroadcastExtrasPanel> {
  late final TextEditingController _headlineCtrl;
  final TextEditingController _tickerInputCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final initial = context.read<DirectorController>().countdownConfig;
    _headlineCtrl = TextEditingController(text: initial.headline);
  }

  @override
  void dispose() {
    _headlineCtrl.dispose();
    _tickerInputCtrl.dispose();
    super.dispose();
  }

  Color _accentFor(LowerThirdStyle style) {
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

  Future<void> _addTickerMsg(DirectorController ctrl) async {
    final txt = _tickerInputCtrl.text.trim();
    if (txt.isEmpty) return;
    FocusScope.of(context).unfocus();
    _tickerInputCtrl.clear();
    await ctrl.addTickerMessage(txt);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<DirectorController>();
    final cd = ctrl.countdownConfig;
    final tk = ctrl.tickerConfig;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF111621),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white12),
      ),
      padding: const EdgeInsets.all(7),
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ============================================================
            // 1. CUENTA REGRESIVA DE INICIO ("INICIAMOS EN 05:00")
            // ============================================================
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: const Color(0xFF161D2C),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: cd.isVisible
                      ? _accentFor(cd.style).withAlpha(170)
                      : Colors.white10,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.timer_rounded,
                        size: 14,
                        color: _accentFor(cd.style),
                      ),
                      const SizedBox(width: 5),
                      const Expanded(
                        child: Text(
                          'CUENTA REGRESIVA',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      Text(
                        cd.clockLabel,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: cd.isRunning
                              ? const Color(0xFF4ADE80)
                              : Colors.white,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 4),
                      SizedBox(
                        height: 22,
                        child: Transform.scale(
                          scale: 0.72,
                          child: Switch(
                            value: cd.isVisible,
                            activeColor: Colors.white,
                            activeTrackColor: const Color(0xFFEF4444),
                            onChanged: ctrl.setCountdownVisible,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),

                  // Presets rápidos de tiempo (1m, 3m, 5m, 10m, 15m, -1m, +1m)
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final mins in const [1, 3, 5, 10, 15])
                        _MiniPillBtn(
                          label: '${mins}m',
                          selected: cd.totalSeconds == mins * 60,
                          accent: const Color(0xFF3B82F6),
                          onTap: () =>
                              ctrl.setCountdownDurationSeconds(mins * 60),
                        ),
                      _MiniPillBtn(
                        label: '-1m',
                        selected: false,
                        accent: Colors.white70,
                        onTap: () => ctrl.adjustCountdownMinutes(-1),
                      ),
                      _MiniPillBtn(
                        label: '+1m',
                        selected: false,
                        accent: Colors.white70,
                        onTap: () => ctrl.adjustCountdownMinutes(1),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Título del contador + puntos de color
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _headlineCtrl,
                          maxLength: 26,
                          style: const TextStyle(fontSize: 11),
                          onSubmitted: (v) {
                            FocusScope.of(context).unfocus();
                            ctrl.setCountdownHeadline(v);
                          },
                          onChanged: ctrl.setCountdownHeadline,
                          decoration: const InputDecoration(
                            labelText: 'Texto superior',
                            labelStyle: TextStyle(fontSize: 10),
                            hintText: 'INICIAMOS EN',
                            border: OutlineInputBorder(),
                            isDense: true,
                            counterText: '',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 7,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: LowerThirdStyle.values.map((st) {
                          final active = cd.style == st;
                          return GestureDetector(
                            onTap: () => ctrl.setCountdownStyle(st),
                            child: Container(
                              width: 15,
                              height: 15,
                              margin: const EdgeInsets.only(left: 3),
                              decoration: BoxDecoration(
                                color: _accentFor(st),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: active
                                      ? Colors.white
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Botones INICIAR/PAUSAR y REINICIAR
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: cd.isRunning
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF22C55E),
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            minimumSize: const Size(0, 30),
                          ),
                          onPressed: ctrl.startOrPauseCountdown,
                          icon: Icon(
                            cd.isRunning
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 15,
                          ),
                          label: Text(
                            cd.isRunning ? 'PAUSAR' : 'INICIAR',
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white70,
                          side: const BorderSide(color: Colors.white24),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          minimumSize: const Size(0, 30),
                        ),
                        onPressed: ctrl.resetCountdown,
                        icon: const Icon(Icons.replay_rounded, size: 13.5),
                        label: const Text(
                          'RESET',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  InkWell(
                    onTap: () =>
                        ctrl.setCountdownAutoSwitch(!cd.autoSwitchToCamera),
                    borderRadius: BorderRadius.circular(5),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Icon(
                            cd.autoSwitchToCamera
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: 14,
                            color: cd.autoSwitchToCamera
                                ? const Color(0xFF4ADE80)
                                : Colors.white54,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              'Al llegar a 00:00 volver solo a cámara',
                              style: TextStyle(
                                fontSize: 9,
                                color: Colors.grey.shade300,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 7),

            // ============================================================
            // 2. CINTILLO DESLIZANTE INFERIOR (TICKER DE ANUNCIOS TV)
            // ============================================================
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: const Color(0xFF161D2C),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: tk.isVisible
                      ? _accentFor(tk.style).withAlpha(170)
                      : Colors.white10,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.view_stream_rounded,
                        size: 14,
                        color: _accentFor(tk.style),
                      ),
                      const SizedBox(width: 5),
                      const Expanded(
                        child: Text(
                          'CINTILLO DESLIZANTE',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 22,
                        child: Transform.scale(
                          scale: 0.72,
                          child: Switch(
                            value: tk.isVisible,
                            activeColor: Colors.white,
                            activeTrackColor: const Color(0xFF22C55E),
                            onChanged: ctrl.setTickerVisible,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),

                  // Etiqueta izquierda + velocidad + estilo
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final tag in const ['EN VIVO', 'AVISO', 'VERSÍCULO', 'REDES'])
                        _MiniPillBtn(
                          label: tag,
                          selected: tk.badgeLabel == tag,
                          accent: _accentFor(tk.style),
                          onTap: () => ctrl.setTickerBadge(tag),
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      for (final sp in TickerSpeed.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: _MiniPillBtn(
                            label: sp.label,
                            selected: tk.speed == sp,
                            accent: const Color(0xFF06B6D4),
                            onTap: () => ctrl.setTickerSpeed(sp),
                          ),
                        ),
                      const Spacer(),
                      ...LowerThirdStyle.values.map((st) {
                        final active = tk.style == st;
                        return GestureDetector(
                          onTap: () => ctrl.setTickerStyle(st),
                          child: Container(
                            width: 14,
                            height: 14,
                            margin: const EdgeInsets.only(left: 3),
                            decoration: BoxDecoration(
                              color: _accentFor(st),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: active
                                    ? Colors.white
                                    : Colors.transparent,
                                width: 2,
                              ),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Lista guardada de anuncios (1 toque ON/OFF)
                  ...tk.messages.map((msg) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: msg.isEnabled
                            ? Colors.white.withAlpha(14)
                            : Colors.black26,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: msg.isEnabled
                              ? _accentFor(tk.style).withAlpha(110)
                              : Colors.white10,
                        ),
                      ),
                      child: Row(
                        children: [
                          GestureDetector(
                            onTap: () =>
                                ctrl.toggleTickerMessage(msg.id, !msg.isEnabled),
                            child: Icon(
                              msg.isEnabled
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              size: 14,
                              color: msg.isEnabled
                                  ? const Color(0xFF4ADE80)
                                  : Colors.white38,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              msg.text,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.5,
                                color: msg.isEnabled
                                    ? Colors.white
                                    : Colors.white38,
                                height: 1.2,
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: () => ctrl.removeTickerMessage(msg.id),
                            child: const Padding(
                              padding: EdgeInsets.all(2),
                              child: Icon(
                                Icons.close_rounded,
                                size: 12.5,
                                color: Colors.white38,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),

                  // Agregar nuevo mensaje al cintillo (se guarda permanentemente)
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _tickerInputCtrl,
                          maxLength: 140,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _addTickerMsg(ctrl),
                          style: const TextStyle(fontSize: 10.5),
                          decoration: const InputDecoration(
                            hintText: 'Nuevo anuncio, horario o versículo...',
                            hintStyle: TextStyle(fontSize: 10),
                            border: OutlineInputBorder(),
                            isDense: true,
                            counterText: '',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 7,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF3B82F6),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 7,
                          ),
                          minimumSize: const Size(0, 30),
                        ),
                        onPressed: () => _addTickerMsg(ctrl),
                        child: const Text(
                          '+',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniPillBtn extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _MiniPillBtn({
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
          border: Border.all(
            color: selected ? accent : Colors.white12,
          ),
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
