import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/models/audio_mixer_config.dart';

class SavedAudioMixerBank {
  final List<AudioTrackItem> tracks;
  final double micGain;
  final double musicGain;
  final bool autoDucking;
  final bool loopEnabled;
  final bool autoAudioSync;
  final int audioSyncDelayMs;
  final bool noiseGateEnabled;
  final double noiseGateThreshold;

  const SavedAudioMixerBank({
    this.tracks = const [],
    this.micGain = 1.0,
    this.musicGain = 0.38,
    this.autoDucking = true,
    this.loopEnabled = true,
    this.autoAudioSync = true,
    this.audioSyncDelayMs = 310,
    this.noiseGateEnabled = false,
    this.noiseGateThreshold = 0.032,
  });
}

/// Guarda permanentemente las pistas de audio de fondo (MP3/WAV/M4A/AAC) y niveles del Mixer.
class AudioMixerStore {
  static const String _indexFile = 'nenocam_audio_mixer.json';
  static const String _tracksFolder = 'nenocam_audio_tracks';

  Future<Directory> _getTracksDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir =
        Directory('${docs.path}${Platform.pathSeparator}$_tracksFolder');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _getIndexFile() async {
    final docs = await getApplicationDocumentsDirectory();
    return File('${docs.path}${Platform.pathSeparator}$_indexFile');
  }

  Future<String> persistTrackFile(String sourcePath, String uniqueId) async {
    try {
      final src = File(sourcePath);
      if (!await src.exists()) return sourcePath;
      final dir = await _getTracksDir();
      if (sourcePath.startsWith(dir.path)) return sourcePath;

      final dotIdx = sourcePath.lastIndexOf('.');
      final rawExt =
          dotIdx != -1 ? sourcePath.substring(dotIdx).toLowerCase() : '.mp3';
      final safeExt =
          rawExt.length <= 6 && rawExt.startsWith('.') ? rawExt : '.mp3';
      final dest =
          File('${dir.path}${Platform.pathSeparator}$uniqueId$safeExt');
      await src.copy(dest.path);
      return dest.path;
    } catch (_) {
      return sourcePath;
    }
  }

  Future<void> deletePersistedTrack(String? filePath) async {
    if (filePath == null || filePath.isEmpty) return;
    try {
      final dir = await _getTracksDir();
      if (!filePath.startsWith(dir.path)) return;
      final f = File(filePath);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  Future<SavedAudioMixerBank> load() async {
    try {
      final file = await _getIndexFile();
      if (!await file.exists()) return const SavedAudioMixerBank();
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const SavedAudioMixerBank();

      final tracks = <AudioTrackItem>[];
      final rawTracks = decoded['tracks'];
      if (rawTracks is List) {
        for (final entry in rawTracks) {
          if (entry is! Map) continue;
          final t = AudioTrackItem.fromJson(Map<String, dynamic>.from(entry));
          if (t.id.isNotEmpty &&
              t.filePath.isNotEmpty &&
              await File(t.filePath).exists()) {
            tracks.add(t);
          }
        }
      }
      return SavedAudioMixerBank(
        tracks: tracks,
        micGain: (decoded['micGain'] is num)
            ? (decoded['micGain'] as num).toDouble().clamp(0.0, 1.8)
            : 1.0,
        musicGain: (decoded['musicGain'] is num)
            ? (decoded['musicGain'] as num).toDouble().clamp(0.0, 1.0)
            : 0.38,
        autoDucking: decoded['autoDucking'] != false,
        loopEnabled: decoded['loopEnabled'] != false,
        autoAudioSync: decoded['autoAudioSync'] != false,
        audioSyncDelayMs: (decoded['audioSyncDelayMs'] is num)
            ? (decoded['audioSyncDelayMs'] as num).toInt().clamp(0, 900)
            : 310,
        noiseGateEnabled: decoded['noiseGateEnabled'] == true,
        noiseGateThreshold: (decoded['noiseGateThreshold'] is num)
            ? (decoded['noiseGateThreshold'] as num).toDouble().clamp(0.01, 0.12)
            : 0.032,
      );
    } catch (_) {
      return const SavedAudioMixerBank();
    }
  }

  Future<void> save({
    required List<AudioTrackItem> tracks,
    required AudioMixerConfig config,
  }) async {
    try {
      final file = await _getIndexFile();
      final payload = jsonEncode({
        'tracks': tracks.map((t) => t.toJson()).toList(),
        'micGain': config.micGain,
        'musicGain': config.musicGain,
        'autoDucking': config.autoDucking,
        'loopEnabled': config.loopEnabled,
        'autoAudioSync': config.autoAudioSync,
        'audioSyncDelayMs': config.audioSyncDelayMs,
        'noiseGateEnabled': config.noiseGateEnabled,
        'noiseGateThreshold': config.noiseGateThreshold,
      });
      await file.writeAsString(payload, flush: true);
    } catch (_) {}
  }
}
