import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../director_controller.dart';

/// Mezclador de Audio interno opcional (100% fuera del cuadro EN VIVO).
/// - Apagado (por defecto): BYPASS total — tu Consola USB-C funciona 100% intacta.
/// - Encendido: Mezcla tu receptor de micrófono inalámbrico (tipo influencer) con pistas
///   de música de fondo (MP3/WAV/M4A) directo hacia YouTube/Facebook Live y Grabación MP4.
class AudioMixerPanel extends StatelessWidget {
  const AudioMixerPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<DirectorController>();
    final cfg = ctrl.audioMixerConfig;
    final tracks = ctrl.audioTracks;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF111621),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: cfg.isEnabled
              ? const Color(0xFF22C55E).withAlpha(150)
              : Colors.white12,
        ),
      ),
      padding: const EdgeInsets.all(7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Cabecera + interruptor general del Mixer interno
          Row(
            children: [
              Icon(
                Icons.tune_rounded,
                size: 14,
                color: cfg.isEnabled
                    ? const Color(0xFF22C55E)
                    : Colors.grey.shade400,
              ),
              const SizedBox(width: 5),
              const Expanded(
                child: Text(
                  'MIXER DE AUDIO',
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
                    activeTrackColor: const Color(0xFF22C55E),
                    onChanged: ctrl.setAudioMixerEnabled,
                  ),
                ),
              ),
            ],
          ),

          // Banner de estado claro (Consola USB-C protegida vs Mixer activo)
          Container(
            margin: const EdgeInsets.only(top: 3, bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            decoration: BoxDecoration(
              color: cfg.isEnabled
                  ? const Color(0xFF22C55E).withAlpha(28)
                  : Colors.white.withAlpha(10),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: cfg.isEnabled
                    ? const Color(0xFF22C55E).withAlpha(110)
                    : Colors.white12,
              ),
            ),
            child: Text(
              cfg.isEnabled
                  ? 'ACTIVO: Mezcla Mic Inalámbrico + Música en tu En Vivo / MP4.'
                  : 'APAGADO (Bypass): Tu Consola USB-C pasa directa sin tocar nada.',
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w600,
                color: cfg.isEnabled
                    ? const Color(0xFF86EFAC)
                    : Colors.grey.shade400,
              ),
            ),
          ),

          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // === SINCRONÍA DE VOZ (LIP-SYNC) Y PUERTA DE RUIDO (funciona con Consola y con Mic) ===
                  Container(
                    padding: const EdgeInsets.fromLTRB(7, 6, 7, 4),
                    margin: const EdgeInsets.only(bottom: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF161D2C),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: const Color(0xFF38BDF8).withAlpha(90),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.sync_rounded,
                              size: 13,
                              color: Color(0xFF38BDF8),
                            ),
                            const SizedBox(width: 4),
                            const Expanded(
                              child: Text(
                                'SINCRONÍA VOZ (LABIOS)',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 8.8,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                            Text(
                              '${ctrl.effectiveAudioSyncDelayMs} ms',
                              style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF38BDF8),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            _MixerToggleChip(
                              label: 'Auto Sync',
                              icon: Icons.auto_awesome_rounded,
                              selected: cfg.autoAudioSync,
                              accent: const Color(0xFF38BDF8),
                              onTap: () =>
                                  ctrl.setAutoAudioSync(!cfg.autoAudioSync),
                            ),
                            _MixerToggleChip(
                              label: 'Puerta Ruido',
                              icon: Icons.graphic_eq_rounded,
                              selected: cfg.noiseGateEnabled,
                              accent: const Color(0xFF22C55E),
                              onTap: () => ctrl
                                  .setNoiseGateEnabled(!cfg.noiseGateEnabled),
                            ),
                            _MixerToggleChip(
                              label: '-20ms',
                              icon: Icons.remove_rounded,
                              selected: false,
                              accent: const Color(0xFF38BDF8),
                              onTap: () => ctrl.setAudioSyncDelayMs(
                                ctrl.effectiveAudioSyncDelayMs - 20,
                              ),
                            ),
                            _MixerToggleChip(
                              label: '+20ms',
                              icon: Icons.add_rounded,
                              selected: false,
                              accent: const Color(0xFF38BDF8),
                              onTap: () => ctrl.setAudioSyncDelayMs(
                                ctrl.effectiveAudioSyncDelayMs + 20,
                              ),
                            ),
                          ],
                        ),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2.3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5.5,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 9,
                            ),
                            activeTrackColor: const Color(0xFF38BDF8),
                            inactiveTrackColor: Colors.white12,
                            thumbColor: const Color(0xFF38BDF8),
                          ),
                          child: Slider(
                            value: ctrl.effectiveAudioSyncDelayMs
                                .toDouble()
                                .clamp(0.0, 900.0),
                            min: 0,
                            max: 900,
                            divisions: 90,
                            onChanged: (v) =>
                                ctrl.setAudioSyncDelayMs(v.round()),
                          ),
                        ),
                        if (cfg.noiseGateEnabled)
                          Row(
                            children: [
                              const Text(
                                'Filtro Ruido',
                                style: TextStyle(
                                  fontSize: 8.2,
                                  color: Colors.white70,
                                ),
                              ),
                              Expanded(
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 2.2,
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 5,
                                    ),
                                    overlayShape:
                                        const RoundSliderOverlayShape(
                                      overlayRadius: 9,
                                    ),
                                    activeTrackColor: const Color(0xFF22C55E),
                                    inactiveTrackColor: Colors.white12,
                                    thumbColor: const Color(0xFF4ADE80),
                                  ),
                                  child: Slider(
                                    value: cfg.noiseGateThreshold,
                                    min: 0.01,
                                    max: 0.12,
                                    onChanged: ctrl.setNoiseGateThreshold,
                                  ),
                                ),
                              ),
                              Text(
                                '${(cfg.noiseGateThreshold * 1000).round()}',
                                style: const TextStyle(
                                  fontSize: 8.2,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),

                  // === CANAL 1: MICRÓFONO / RECEPTOR INALÁMBRICO ===
                  _ChannelSliderCard(
                    title: 'MIC / RECEPTOR',
                    icon: Icons.mic_rounded,
                    accent: const Color(0xFF38BDF8),
                    value: cfg.micGain,
                    min: 0.0,
                    max: 1.8,
                    percentLabel: '${(cfg.micGain * 100).round()}%',
                    muted: cfg.micMuted,
                    onToggleMute: () => ctrl.setMixerMicMuted(!cfg.micMuted),
                    onChanged: ctrl.setMixerMicGain,
                  ),
                  const SizedBox(height: 5),

                  // === CANAL 2: MÚSICA / AUDIO DE FONDO ===
                  _ChannelSliderCard(
                    title: 'MÚSICA DE FONDO',
                    icon: Icons.music_note_rounded,
                    accent: const Color(0xFFA855F7),
                    value: cfg.musicGain,
                    min: 0.0,
                    max: 1.0,
                    percentLabel: '${(cfg.musicGain * 100).round()}%',
                    muted: cfg.musicMuted,
                    onToggleMute: () => ctrl.setMixerMusicMuted(!cfg.musicMuted),
                    onChanged: ctrl.setMixerMusicGain,
                  ),
                  const SizedBox(height: 6),

                  // Opciones rápidas: Auto-Ducking, Bucle, Oír en Tablet
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      _MixerToggleChip(
                        label: 'Auto-Ducking',
                        icon: Icons.record_voice_over_rounded,
                        selected: cfg.autoDucking,
                        accent: const Color(0xFFF59E0B),
                        onTap: () => ctrl.setMixerAutoDucking(!cfg.autoDucking),
                      ),
                      _MixerToggleChip(
                        label: 'Bucle',
                        icon: Icons.repeat_rounded,
                        selected: cfg.loopEnabled,
                        accent: const Color(0xFF22C55E),
                        onTap: () => ctrl.setMixerLoopEnabled(!cfg.loopEnabled),
                      ),
                      _MixerToggleChip(
                        label: 'Oír aquí',
                        icon: Icons.headphones_rounded,
                        selected: cfg.monitorLocally,
                        accent: const Color(0xFF38BDF8),
                        onTap: () =>
                            ctrl.setMixerMonitorLocally(!cfg.monitorLocally),
                      ),
                    ],
                  ),
                  const Divider(height: 14, color: Colors.white12),

                  // === BANCO DE PISTAS DE AUDIO GUARDADAS ===
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'AUDIOS DE FONDO (${tracks.length})',
                          style: TextStyle(
                            fontSize: 8.8,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                            color: Colors.grey.shade400,
                          ),
                        ),
                      ),
                      Material(
                        color: const Color(0xFFA855F7).withAlpha(46),
                        borderRadius: BorderRadius.circular(6),
                        child: InkWell(
                          onTap: ctrl.addBackgroundAudioTracks,
                          borderRadius: BorderRadius.circular(6),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 4,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.library_music_rounded,
                                  size: 12,
                                  color: Color(0xFFD8B4FE),
                                ),
                                SizedBox(width: 3),
                                Text(
                                  '+ AUDIO',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFFD8B4FE),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),

                  if (tracks.isEmpty)
                    InkWell(
                      onTap: ctrl.addBackgroundAudioTracks,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF171E2C),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.white10),
                        ),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.audio_file_rounded,
                              size: 20,
                              color: Color(0xFFC084FC),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Sube música o pistas de fondo\n(MP3 / M4A / WAV / AAC)\nQuedan guardadas para 1 toque',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 9.2,
                                color: Colors.grey.shade400,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    ...tracks.map((track) {
                      final playing =
                          cfg.isPlaying && cfg.activeTrackId == track.id;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        decoration: BoxDecoration(
                          color: playing
                              ? const Color(0xFFA855F7).withAlpha(38)
                              : const Color(0xFF171E2C),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: playing
                                ? const Color(0xFFA855F7)
                                : Colors.white10,
                          ),
                        ),
                        child: InkWell(
                          onTap: () => ctrl.toggleAudioTrackPlayback(track.id),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 6,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  playing
                                      ? Icons.stop_circle_rounded
                                      : Icons.play_circle_fill_rounded,
                                  size: 18,
                                  color: playing
                                      ? const Color(0xFFEF4444)
                                      : const Color(0xFFC084FC),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    track.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (playing)
                                  Container(
                                    margin: const EdgeInsets.only(right: 4),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF22C55E),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                    child: const Text(
                                      'ON',
                                      style: TextStyle(
                                        fontSize: 7.5,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.black,
                                      ),
                                    ),
                                  ),
                                GestureDetector(
                                  onTap: () => ctrl.removeAudioTrack(track.id),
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

class _ChannelSliderCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color accent;
  final double value;
  final double min;
  final double max;
  final String percentLabel;
  final bool muted;
  final VoidCallback onToggleMute;
  final ValueChanged<double> onChanged;

  const _ChannelSliderCard({
    required this.title,
    required this.icon,
    required this.accent,
    required this.value,
    required this.min,
    required this.max,
    required this.percentLabel,
    required this.muted,
    required this.onToggleMute,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 5, 7, 3),
      decoration: BoxDecoration(
        color: const Color(0xFF161D2C),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: muted ? Colors.redAccent.withAlpha(110) : Colors.white10,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: muted ? Colors.redAccent : accent),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              Text(
                muted ? 'MUTE' : percentLabel,
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  color: muted ? Colors.redAccent : accent,
                ),
              ),
              const SizedBox(width: 5),
              GestureDetector(
                onTap: onToggleMute,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: muted
                        ? Colors.redAccent.withAlpha(55)
                        : Colors.white10,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Icon(
                    muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                    size: 12,
                    color: muted ? Colors.redAccent : Colors.white70,
                  ),
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
              activeTrackColor: muted ? Colors.redAccent : accent,
              inactiveTrackColor: Colors.white12,
              thumbColor: muted ? Colors.redAccent : accent,
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _MixerToggleChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _MixerToggleChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
        decoration: BoxDecoration(
          color: selected ? accent.withAlpha(46) : Colors.white.withAlpha(10),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: selected ? accent : Colors.white12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 11, color: selected ? accent : Colors.white54),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w800,
                color: selected ? Colors.white : Colors.white60,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
