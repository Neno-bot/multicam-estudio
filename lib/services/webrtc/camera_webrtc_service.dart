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
    'iceServers': [], // Red Wi-Fi local directa (host candidates = mínima latencia)
    'sdpSemantics': 'unified-plan',
  };

  Map<String, dynamic> _buildVideoConstraints(VideoQualityProfile profile) {
    return <String, dynamic>{
      'facingMode': _isFrontCamera ? 'user' : 'environment',
      'width': {'ideal': profile.width, 'min': (profile.width * 0.65).round()},
      'height': {'ideal': profile.height, 'min': (profile.height * 0.65).round()},
      'frameRate': {'ideal': profile.frameRate, 'min': 24},
    };
  }

  /// Inicializa cámara en Full HD 1080p por defecto y micrófono silenciado
  Future<MediaStream> initLocalMedia({
    VideoQualityProfile profile = VideoQualityProfile.fhd1080p,
  }) async {
    _qualityProfile = profile;
    try {
      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': _buildVideoConstraints(profile),
      });
    } catch (_) {
      // Fallback seguro si el sensor del dispositivo no acepta min constraints estrictos
      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': {
          'facingMode': _isFrontCamera ? 'user' : 'environment',
          'width': {'ideal': profile.width},
          'height': {'ideal': profile.height},
          'frameRate': {'ideal': profile.frameRate},
        },
      });
    }
    for (final track in _localStream!.getAudioTracks()) {
      track.enabled = !_isMuted;
    }
    return _localStream!;
  }

  /// Crea PeerConnection y genera la Oferta SDP optimizada para Full HD nítido en Wi-Fi local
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
        // Reafirmar bitrate alto y resolución nativa 1.0x apenas conecta ICE (evita caídas a 180p)
        _applyVideoEncodingParams(_qualityProfile);
        Future<void>.delayed(const Duration(milliseconds: 1200), () {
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

    final rawOffer = await _peerConnection!.createOffer({
      'offerToReceiveAudio': false,
      'offerToReceiveVideo': false,
    });
    final boostedSdp = _boostSdpVideoBitrate(
      rawOffer.sdp ?? '',
      _qualityProfile.maxBitrateKbps,
    );
    final offer = RTCSessionDescription(boostedSdp, rawOffer.type);
    await _peerConnection!.setLocalDescription(offer);
    return offer;
  }

  Future<void> setRemoteAnswer(String sdp, String type) async {
    if (_peerConnection == null) return;
    final boostedAnswer = _boostSdpVideoBitrate(
      sdp,
      _qualityProfile.maxBitrateKbps,
    );
    await _peerConnection!.setRemoteDescription(
      RTCSessionDescription(boostedAnswer, type),
    );
    _remoteDescriptionSet = true;

    for (final candidate in _pendingCandidates) {
      await _peerConnection!.addCandidate(candidate);
    }
    _pendingCandidates.clear();

    // Aplicar parámetros de bitrate y resolución completa después de la negociación SDP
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

    MediaStream newStream;
    try {
      newStream = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': _buildVideoConstraints(profile),
      });
    } catch (_) {
      newStream = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {
          'facingMode': _isFrontCamera ? 'user' : 'environment',
          'width': {'ideal': profile.width},
          'height': {'ideal': profile.height},
          'frameRate': {'ideal': profile.frameRate},
        },
      });
    }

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

  /// Fuerza bitrate mínimo/máximo alto y evita que WebRTC degrade la cámara a 180p borroso
  Future<void> _applyVideoEncodingParams(VideoQualityProfile profile) async {
    if (_peerConnection == null) return;
    try {
      final senders = await _peerConnection!.getSenders();
      final minKbps = (profile.maxBitrateKbps * 0.45).round();
      for (final sender in senders) {
        if (sender.track?.kind == 'video') {
          final params = sender.parameters;
          if (params.encodings != null && params.encodings!.isNotEmpty) {
            final enc = params.encodings!.first;
            enc.maxBitrate = profile.maxBitrateKbps * 1000;
            enc.minBitrate = minKbps * 1000;
            enc.maxFramerate = profile.frameRate;
            enc.scaleResolutionDownBy = 1.0;
            await sender.setParameters(params);
          }
        }
      }
    } catch (_) {}
  }

  /// Inyecta b=AS y x-google-start/min/max-bitrate en SDP para arrancar nítido desde el primer segundo
  static String _boostSdpVideoBitrate(String sdp, int maxKbps) {
    if (sdp.isEmpty) return sdp;
    final startKbps = (maxKbps * 0.65).round().clamp(1500, maxKbps);
    final minKbps = (maxKbps * 0.35).round().clamp(800, startKbps);
    final lines = sdp.split('\r\n');
    final out = <String>[];
    bool inVideo = false;
    bool addedBandwidth = false;

    for (final line in lines) {
      if (line.startsWith('m=video')) {
        inVideo = true;
        addedBandwidth = false;
        out.add(line);
        continue;
      }
      if (line.startsWith('m=') && !line.startsWith('m=video')) {
        inVideo = false;
      }

      if (inVideo && line.startsWith('b=AS:')) {
        out.add('b=AS:$maxKbps');
        addedBandwidth = true;
        continue;
      }

      if (inVideo && line.startsWith('c=IN ') && !addedBandwidth) {
        out.add(line);
        out.add('b=AS:$maxKbps');
        addedBandwidth = true;
        continue;
      }

      if (inVideo &&
          line.startsWith('a=fmtp:') &&
          !line.contains('apt=') &&
          !line.contains('x-google-start-bitrate')) {
        out.add(
          '$line;x-google-min-bitrate=$minKbps;x-google-start-bitrate=$startKbps;x-google-max-bitrate=$maxKbps',
        );
        continue;
      }

      out.add(line);
    }

    return out.join('\r\n');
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
