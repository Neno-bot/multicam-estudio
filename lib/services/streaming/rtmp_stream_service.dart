import 'dart:async';

import 'package:flutter/services.dart';

class RtmpStreamEvent {
  final String event; // connecting | connected | error | disconnected | bitrate
  final String message;

  const RtmpStreamEvent({required this.event, required this.message});
}

class AudioMeterReading {
  final double level;
  final double peak;
  final bool clipping;
  final bool liveActive;

  const AudioMeterReading({
    this.level = 0.0,
    this.peak = 0.0,
    this.clipping = false,
    this.liveActive = false,
  });
}

/// Puente nativo hacia Android RtmpStreamService (RootEncoder + PixelCopy)
/// para transmitir hacia YouTube Live (RTMP) y Facebook Live (RTMPS)
/// y leer el Vúmetro de audio en tiempo real.
class RtmpStreamService {
  static const MethodChannel _methodChannel =
      MethodChannel('com.nenocam.studio/rtmp');
  static const EventChannel _eventChannel =
      EventChannel('com.nenocam.studio/rtmp_events');
  static const EventChannel _audioMeterChannel =
      EventChannel('com.nenocam.studio/audio_meter');

  Stream<RtmpStreamEvent>? _events;
  Stream<AudioMeterReading>? _audioMeter;

  Stream<RtmpStreamEvent> get events {
    _events ??= _eventChannel.receiveBroadcastStream().map((dynamic raw) {
      final map = Map<String, dynamic>.from(raw as Map);
      return RtmpStreamEvent(
        event: (map['event'] as String?) ?? 'unknown',
        message: (map['message'] as String?) ?? '',
      );
    });
    return _events!;
  }

  Stream<AudioMeterReading> get audioMeterStream {
    _audioMeter ??=
        _audioMeterChannel.receiveBroadcastStream().map((dynamic raw) {
      if (raw is Map) {
        final level = (raw['level'] is num)
            ? (raw['level'] as num).toDouble().clamp(0.0, 1.0)
            : 0.0;
        final peak = (raw['peak'] is num)
            ? (raw['peak'] as num).toDouble().clamp(0.0, 1.0)
            : 0.0;
        return AudioMeterReading(
          level: level,
          peak: peak,
          clipping: raw['clipping'] == true,
          liveActive: raw['liveActive'] == true,
        );
      }
      return const AudioMeterReading();
    }).handleError((_) {});
    return _audioMeter!;
  }

  /// Configura el Mezclador de Audio interno opcional (cuando enabled=false hace bypass 100% para Consola USB-C)
  Future<void> setAudioMixerConfig({
    bool? enabled,
    double? micGain,
    bool? micMuted,
    double? musicGain,
    bool? musicMuted,
    bool? autoDucking,
    bool? monitorLocally,
    bool? loopEnabled,
    int? audioSyncDelayMs,
    bool? noiseGateEnabled,
    double? noiseGateThreshold,
  }) async {
    try {
      await _methodChannel.invokeMethod<dynamic>('setAudioMixerConfig', {
        if (enabled != null) 'enabled': enabled,
        if (micGain != null) 'micGain': micGain,
        if (micMuted != null) 'micMuted': micMuted,
        if (musicGain != null) 'musicGain': musicGain,
        if (musicMuted != null) 'musicMuted': musicMuted,
        if (autoDucking != null) 'autoDucking': autoDucking,
        if (monitorLocally != null) 'monitorLocally': monitorLocally,
        if (loopEnabled != null) 'loopEnabled': loopEnabled,
        if (audioSyncDelayMs != null) 'audioSyncDelayMs': audioSyncDelayMs,
        if (noiseGateEnabled != null) 'noiseGateEnabled': noiseGateEnabled,
        if (noiseGateThreshold != null) 'noiseGateThreshold': noiseGateThreshold,
      });
    } catch (_) {}
  }

  Future<void> playAudioTrack(String path) async {
    try {
      await _methodChannel.invokeMethod<dynamic>('playAudioTrack', {
        'path': path,
      });
    } catch (_) {}
  }

  Future<void> stopAudioTrack() async {
    try {
      await _methodChannel.invokeMethod<dynamic>('stopAudioTrack');
    } catch (_) {}
  }

  /// Congela el último cuadro limpio mientras se abre el teclado, un diálogo o la Galería en vivo
  Future<void> setFreezeFrame(bool frozen) async {
    try {
      await _methodChannel.invokeMethod<bool>('setFreezeFrame', {
        'frozen': frozen,
      });
    } catch (_) {}
  }

  /// Fuerza AudioManager a MODE_NORMAL (evita que WebRTC bloquee la consola USB-C)
  /// y devuelve la descripción del dispositivo de entrada detectado en el Director.
  Future<Map<String, dynamic>> refreshDirectorAudioRouting() async {
    try {
      final raw = await _methodChannel.invokeMethod<dynamic>('refreshAudioRouting');
      if (raw is Map) {
        return Map<String, dynamic>.from(raw);
      }
    } catch (_) {}
    return const {'isExternal': false, 'label': 'SOLO TABLET'};
  }

  Future<void> updateCaptureRect({
    required int left,
    required int top,
    required int right,
    required int bottom,
  }) async {
    try {
      await _methodChannel.invokeMethod<bool>('updateCaptureRect', {
        'left': left,
        'top': top,
        'right': right,
        'bottom': bottom,
      });
    } catch (_) {}
  }

  Future<void> startStream({
    required String rtmpUrl,
    int bitrateKbps = 2500,
    bool audioEnabled = true,
  }) async {
    await _methodChannel.invokeMethod<bool>('startStream', {
      'url': rtmpUrl,
      'bitrateKbps': bitrateKbps,
      'audioEnabled': audioEnabled,
    });
  }

  Future<void> stopStream() async {
    await _methodChannel.invokeMethod<bool>('stopStream');
  }

  Future<bool> isStreaming() async {
    final result = await _methodChannel.invokeMethod<bool>('isStreaming');
    return result == true;
  }
}
