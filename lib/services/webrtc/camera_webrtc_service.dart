import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../core/models/video_quality_profile.dart';

class CameraWebRTCService {
  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  bool _isFrontCamera = false;
  bool _isMuted = true; // Teléfonos silenciados por defecto (Solo Tablet usa audio)
  bool _isTorchOn = false;
  double _zoomLevel = 1.0;
  bool _remoteDescriptionSet = false;
  VideoQualityProfile _qualityProfile = VideoQualityProfile.fhd1080p;
  final List<RTCIceCandidate> _pendingCandidates = [];

  MediaStream? get localStream => _localStream;
  bool get isFrontCamera => _isFrontCamera;
  bool get isMuted => _isMuted;
  bool get isTorchOn => _isTorchOn;
  double get zoomLevel => _zoomLevel;
  VideoQualityProfile get qualityProfile => _qualityProfile;

  static const Map<String, dynamic> _rtcConfig = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
    ], // Host candidates locales ganan en <5ms; STUN respalda routers con doble NAT/sub-VLAN
    'sdpSemantics': 'unified-plan',
  };

  Map<String, dynamic> _buildMandatoryVideoConstraints(
    VideoQualityProfile profile,
  ) {
    return <String, dynamic>{
      'facingMode': _isFrontCamera ? 'user' : 'environment',
      'mandatory': <String, dynamic>{
        'minWidth': '${profile.width}',
        'minHeight': '${profile.height}',
        'minFrameRate': '${profile.frameRate}',
      },
      'optional': <dynamic>[],
    };
  }

  Map<String, dynamic> _buildFallbackVideoConstraints(
    VideoQualityProfile profile,
  ) {
    return <String, dynamic>{
      'facingMode': _isFrontCamera ? 'user' : 'environment',
      'width': {'ideal': profile.width},
      'height': {'ideal': profile.height},
      'frameRate': {'ideal': profile.frameRate},
    };
  }

  Future<MediaStream> _openCameraStream({
    required VideoQualityProfile profile,
    required bool withAudio,
  }) async {
    // 1. Intentar captura Android estricta (evita que Camera2 caiga a 480p/15fps borroso)
    try {
      return await navigator.mediaDevices.getUserMedia(<String, dynamic>{
        'audio': withAudio,
        'video': _buildMandatoryVideoConstraints(profile),
      });
    } catch (_) {
      // 2. Fallback seguro con constraints 'ideal' para sensores con resoluciones distintas
      return navigator.mediaDevices.getUserMedia(<String, dynamic>{
        'audio': withAudio,
        'video': _buildFallbackVideoConstraints(profile),
      });
    }
  }

  /// Inicializa cámara en Full HD 1080p30 por defecto y micrófono silenciado
  Future<MediaStream> initLocalMedia({
    VideoQualityProfile profile = VideoQualityProfile.fhd1080p,
  }) async {
    _qualityProfile = profile;
    _localStream = await _openCameraStream(profile: profile, withAudio: true);
    for (final track in _localStream!.getAudioTracks()) {
      track.enabled = !_isMuted;
    }
    return _localStream!;
  }

  /// Crea PeerConnection y genera la Oferta SDP estándar (sin mutar SDP para máxima compatibilidad)
  Future<RTCSessionDescription> createOffer({
    required void Function(RTCIceCandidate candidate) onIceCandidate,
    required void Function(RTCPeerConnectionState state) onConnectionState,
  }) async {
    await closePeerConnection();

    _peerConnection = await createPeerConnection(_rtcConfig);
    _peerConnection!.onIceCandidate = onIceCandidate;
    _peerConnection!.onConnectionState = (state) {
      onConnectionState(state);
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        // Aplicar piso y techo de bitrate HD + 30 FPS reales sin degradación una vez conectado ICE
        _applyVideoEncodingParams(_qualityProfile);
        Future<void>.delayed(const Duration(milliseconds: 1200), () {
          _applyVideoEncodingParams(_qualityProfile);
        });
        Future<void>.delayed(const Duration(milliseconds: 3500), () {
          _applyVideoEncodingParams(_qualityProfile);
        });
      }
    };

    if (_localStream != null) {
      for (final track in _localStream!.getTracks()) {
        await _peerConnection!.addTrack(track, _localStream!);
      }
      await _applyVideoEncodingParams(_qualityProfile);
    }

    final offer = await _peerConnection!.createOffer({
      'offerToReceiveAudio': false,
      'offerToReceiveVideo': false,
    });
    await _peerConnection!.setLocalDescription(offer);
    return offer;
  }

  Future<void> setRemoteAnswer(String sdp, String type) async {
    if (_peerConnection == null) return;
    await _peerConnection!.setRemoteDescription(
      RTCSessionDescription(sdp, type),
    );
    _remoteDescriptionSet = true;

    for (final candidate in _pendingCandidates) {
      await _peerConnection!.addCandidate(candidate);
    }
    _pendingCandidates.clear();

    await _applyVideoEncodingParams(_qualityProfile);
  }

  Future<void> addIceCandidate(Map<String, dynamic> data) async {
    final candidate = RTCIceCandidate(
      data['candidate'] as String?,
      data['sdpMid'] as String?,
      data['sdpMLineIndex'] as int?,
    );
    if (!_remoteDescriptionSet || _peerConnection == null) {
      _pendingCandidates.add(candidate);
      return;
    }
    await _peerConnection!.addCandidate(candidate);
  }

  /// Cambia resolución y bitrate en caliente sin cortar la sesión WebRTC
  Future<MediaStream?> changeVideoQuality(VideoQualityProfile profile) async {
    if (profile == _qualityProfile && _localStream != null) {
      await _applyVideoEncodingParams(profile);
      return _localStream;
    }
    _qualityProfile = profile;

    if (_isTorchOn) {
      await setTorch(false);
    }

    final newStream = await _openCameraStream(profile: profile, withAudio: false);

    final newVideoTrack = newStream.getVideoTracks().first;
    final oldVideoTracks = _localStream?.getVideoTracks() ?? [];

    if (_peerConnection != null) {
      final senders = await _peerConnection!.getSenders();
      for (final sender in senders) {
        if (sender.track?.kind == 'video') {
          await sender.replaceTrack(newVideoTrack);
        }
      }
      await _applyVideoEncodingParams(profile);
    }

    if (_localStream != null) {
      for (final oldTrack in oldVideoTracks) {
        await _localStream!.removeTrack(oldTrack);
        oldTrack.stop();
      }
      await _localStream!.addTrack(newVideoTrack);
    } else {
      _localStream = newStream;
    }

    if (_zoomLevel > 1.0) {
      await setZoom(_zoomLevel);
    }

    return _localStream;
  }

  /// Ajusta bitrate mínimo/máximo HD, 30 FPS y cero degradación borrosa vía API oficial RTCRtpSender
  Future<void> _applyVideoEncodingParams(VideoQualityProfile profile) async {
    if (_peerConnection == null) return;
    try {
      final senders = await _peerConnection!.getSenders();
      for (final sender in senders) {
        if (sender.track?.kind == 'video') {
          final params = sender.parameters;
          if (params.encodings != null && params.encodings!.isNotEmpty) {
            final enc = params.encodings!.first;
            enc.minBitrate = profile.minBitrateKbps * 1000;
            enc.maxBitrate = profile.maxBitrateKbps * 1000;
            enc.maxFramerate = profile.frameRate;
            enc.scaleResolutionDownBy = 1.0;
            params.degradationPreference = RTCDegradationPreference.DISABLED;
            try {
              await sender.setParameters(params);
            } catch (_) {
              // Fallback 1: mantener resolución y maxBitrate si el dispositivo no acepta DISABLED/minBitrate
              try {
                final midParams = sender.parameters;
                if (midParams.encodings != null &&
                    midParams.encodings!.isNotEmpty) {
                  midParams.encodings!.first.maxBitrate =
                      profile.maxBitrateKbps * 1000;
                  midParams.encodings!.first.maxFramerate = profile.frameRate;
                  midParams.encodings!.first.scaleResolutionDownBy = 1.0;
                  await sender.setParameters(midParams);
                }
              } catch (_) {
                // Fallback 2 conservador: solo maxBitrate
                final fallbackParams = sender.parameters;
                if (fallbackParams.encodings != null &&
                    fallbackParams.encodings!.isNotEmpty) {
                  fallbackParams.encodings!.first.maxBitrate =
                      profile.maxBitrateKbps * 1000;
                  await sender.setParameters(fallbackParams);
                }
              }
            }
          }
        }
      }
    } catch (_) {}
  }

  /// Cambia entre cámara trasera y frontal sin cortar el stream WebRTC
  Future<void> switchCamera() async {
    final videoTracks = _localStream?.getVideoTracks();
    if (videoTracks != null && videoTracks.isNotEmpty) {
      if (_isTorchOn) {
        await setTorch(false);
      }
      await Helper.switchCamera(videoTracks.first);
      _isFrontCamera = !_isFrontCamera;
      _zoomLevel = 1.0;
      await _applyVideoEncodingParams(_qualityProfile);
    }
  }

  /// Ajusta el zoom nativo de la cámara (1.0x a 5.0x) local o remotamente
  Future<double> setZoom(double level) async {
    final clamped = level.clamp(1.0, 5.0);
    final videoTracks = _localStream?.getVideoTracks();
    if (videoTracks == null || videoTracks.isEmpty) {
      _zoomLevel = 1.0;
      return _zoomLevel;
    }
    try {
      await Helper.setZoom(videoTracks.first, clamped);
      _zoomLevel = clamped;
    } catch (_) {}
    return _zoomLevel;
  }

  /// Enciende o apaga la linterna (disponible en cámara trasera)
  Future<bool> setTorch(bool enabled) async {
    final videoTracks = _localStream?.getVideoTracks();
    if (videoTracks == null || videoTracks.isEmpty || _isFrontCamera) {
      _isTorchOn = false;
      return false;
    }
    try {
      final track = videoTracks.first;
      if (await track.hasTorch()) {
        await track.setTorch(enabled);
        _isTorchOn = enabled;
        return _isTorchOn;
      }
    } catch (_) {}
    _isTorchOn = false;
    return false;
  }

  Future<bool> toggleTorch() => setTorch(!_isTorchOn);

  void toggleMute() {
    _isMuted = !_isMuted;
    final audioTracks = _localStream?.getAudioTracks();
    if (audioTracks != null) {
      for (final track in audioTracks) {
        track.enabled = !_isMuted;
      }
    }
  }

  Future<void> closePeerConnection() async {
    _remoteDescriptionSet = false;
    _pendingCandidates.clear();
    await _peerConnection?.close();
    _peerConnection = null;
  }

  Future<void> dispose() async {
    await closePeerConnection();
    _localStream?.getTracks().forEach((t) => t.stop());
    await _localStream?.dispose();
    _localStream = null;
  }
}
