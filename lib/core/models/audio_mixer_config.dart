/// Pista de audio de fondo guardada permanentemente (MP3 / M4A / WAV / AAC / OGG)
class AudioTrackItem {
  final String id;
  final String name;
  final String filePath;

  const AudioTrackItem({
    required this.id,
    required this.name,
    required this.filePath,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'filePath': filePath,
      };

  factory AudioTrackItem.fromJson(Map<String, dynamic> json) {
    return AudioTrackItem(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Pista',
      filePath: (json['filePath'] as String?) ?? '',
    );
  }
}

/// Estado del Mezclador de Audio interno opcional (cuando NO usas consola externa).
/// Cuando isEnabled == false, la señal de tu Consola USB-C pasa 100% directa sin modificación.
class AudioMixerConfig {
  final bool isEnabled;
  final double micGain; // 0.0 .. 1.8 (1.0 = 100%)
  final bool micMuted;
  final double musicGain; // 0.0 .. 1.0
  final bool musicMuted;
  final bool autoDucking;
  final bool monitorLocally;
  final bool loopEnabled;
  final String? activeTrackId;
  final bool isPlaying;

  const AudioMixerConfig({
    this.isEnabled = false,
    this.micGain = 1.0,
    this.micMuted = false,
    this.musicGain = 0.38,
    this.musicMuted = false,
    this.autoDucking = true,
    this.monitorLocally = false,
    this.loopEnabled = true,
    this.activeTrackId,
    this.isPlaying = false,
  });

  AudioMixerConfig copyWith({
    bool? isEnabled,
    double? micGain,
    bool? micMuted,
    double? musicGain,
    bool? musicMuted,
    bool? autoDucking,
    bool? monitorLocally,
    bool? loopEnabled,
    String? activeTrackId,
    bool clearActiveTrack = false,
    bool? isPlaying,
  }) {
    return AudioMixerConfig(
      isEnabled: isEnabled ?? this.isEnabled,
      micGain: micGain ?? this.micGain,
      micMuted: micMuted ?? this.micMuted,
      musicGain: musicGain ?? this.musicGain,
      musicMuted: musicMuted ?? this.musicMuted,
      autoDucking: autoDucking ?? this.autoDucking,
      monitorLocally: monitorLocally ?? this.monitorLocally,
      loopEnabled: loopEnabled ?? this.loopEnabled,
      activeTrackId:
          clearActiveTrack ? null : (activeTrackId ?? this.activeTrackId),
      isPlaying: isPlaying ?? this.isPlaying,
    );
  }
}
