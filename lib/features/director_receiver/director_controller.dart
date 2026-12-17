import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/constants/network_constants.dart';
import '../../core/models/audio_mixer_config.dart';
import '../../core/models/broadcast_extras_config.dart';
import '../../core/models/camera_node.dart';
import '../../core/models/media_cue_item.dart';
import '../../core/models/media_overlay_config.dart';
import '../../core/models/overlay_config.dart';
import '../../core/models/overlay_layer_item.dart';
import '../../core/models/signaling_message.dart';
import '../../core/models/video_filter_config.dart';
import '../../core/models/video_quality_profile.dart';
import '../../core/models/virtual_set_config.dart';
import '../../services/discovery/local_discovery_service.dart';
import '../../services/recording/gallery_recorder_service.dart';
import '../../services/recording/program_recorder_service.dart';
import '../../services/signaling/director_signaling_server.dart';
import '../../services/storage/audio_mixer_store.dart';
import '../../services/storage/broadcast_extras_store.dart';
import '../../services/storage/lower_third_preset_store.dart';
import '../../services/storage/media_pauta_store.dart';
import '../../services/storage/overlay_layers_store.dart';
import '../../services/storage/rtmp_profile_store.dart';
import '../../services/storage/virtual_set_store.dart';
import '../../services/streaming/rtmp_stream_service.dart';
import '../../services/virtual_set/virtual_set_keyer_service.dart';
import '../../services/webrtc/director_webrtc_service.dart';

enum DirectorSideTab { pauta, overlays, rotulo, tv, mixer, virtualSet, filters }

class DirectorController extends ChangeNotifier {
  final LocalDiscoveryService _discovery = LocalDiscoveryService();
  final DirectorSignalingServer _signaling = DirectorSignalingServer();
  final DirectorWebRTCService _webrtc = DirectorWebRTCService();
  final ProgramRecorderService _recorder = ProgramRecorderService();
  final GalleryRecorderService _galleryRecorder = GalleryRecorderService();
  final RtmpStreamService _rtmpService = RtmpStreamService();
  final LowerThirdPresetStore _presetStore = LowerThirdPresetStore();
  final OverlayLayersStore _overlayStore = OverlayLayersStore();
  final MediaPautaStore _pautaStore = MediaPautaStore();
  final BroadcastExtrasStore _extrasStore = BroadcastExtrasStore();
  final RtmpProfileStore _rtmpProfileStore = RtmpProfileStore();
  final AudioMixerStore _audioMixerStore = AudioMixerStore();
  final VirtualSetStore _virtualSetStore = VirtualSetStore();
  final VirtualSetKeyerService _virtualSetKeyer = VirtualSetKeyerService();
  final ImagePicker _imagePicker = ImagePicker();
  final Uuid _uuid = const Uuid();

  /// Renderer exclusivo del Monitor Principal EN VIVO (PGM)
  final RTCVideoRenderer programRenderer = RTCVideoRenderer();

  /// Renderer secundario para planos PiP y Pantalla Dividida (2 Cámaras a la vez)
  final RTCVideoRenderer secondaryRenderer = RTCVideoRenderer();

  /// Renderer exclusivo del Monitor PREVIO (PVW) en Modo Estudio
  final RTCVideoRenderer previewRenderer = RTCVideoRenderer();

  /// 4 slots fijos para la cuadrícula inferior (índices 0..3)
  final List<CameraNode?> slots = List<CameraNode?>.filled(
    NetworkConstants.maxConnectedCameras,
    null,
  );

  String? _activeLiveCameraId;
  String? _secondaryCameraId;
  String? _previewCameraId;
  String _localIp = '...';
  bool _isRunning = false;
  bool _isDisposed = false;

  // Audio: SOLO TABLET / CONSOLA USB-C por defecto (teléfonos emisores silenciados)
  AudioMixMode _audioMixMode = AudioMixMode.tabletOnly;
  String _directorAudioInputLabel = 'SOLO TABLET';
  bool _hasExternalAudioConsole = false;
  TransitionMode _transitionMode = TransitionMode.fade;
  bool _isFadingTransition = false;
  bool _isStingerTransition = false;
  ProgramLayoutMode _programLayout = ProgramLayoutMode.single;
  PipCorner _pipCorner = PipCorner.bottomRight;
  OverlayConfig _overlayConfig = const OverlayConfig();
  List<LowerThirdPreset> _lowerThirdPresets =
      LowerThirdPresetStore.defaultPresets();

  // v2.2: Cuenta regresiva de inicio + Cintillo deslizante (Ticker) + Perfiles RTMP guardados
  CountdownConfig _countdownConfig = const CountdownConfig();
  Timer? _countdownTimer;
  TickerConfig _tickerConfig =
      TickerConfig(messages: TickerConfig.defaultMessages());
  List<SavedRtmpProfile> _savedRtmpProfiles = const [];

  // v2.3: Mezclador de Audio interno opcional (sin tocar Consola USB-C) + Escenario Virtual 3D
  AudioMixerConfig _audioMixerConfig = const AudioMixerConfig();
  List<AudioTrackItem> _audioTracks = const [];
  VirtualSetConfig _virtualSetConfig = const VirtualSetConfig();
  List<CustomVirtualSetItem> _customVirtualSets = const [];
  VideoPlayerController? _virtualSetVideoController;
  String? _loadedVirtualSetVideoPath;
  int? _virtualSetKeyedTextureId;
  double _virtualSetKeyedAspectRatio = 16.0 / 9.0;
  String? _activeKeyedTrackId;
  Timer? _keyerRetryTimer;
  int _keyerRetryAttempts = 0;
  VideoFilterConfig _videoFilterConfig = const VideoFilterConfig();

  // v1.3-v1.4: Bandeja de Pauta Switcher (Múltiples imágenes + videos a la palma de la mano)
  final List<MediaCueItem> _mediaCues = [];
  String? _activeProgramCueId; // Placa pantalla completa o Video activo
  String? _activeLogoCueId; // Logo en esquina activo sobre cámaras
  bool _showPautaPanel = true;
  DirectorSideTab _sideTab = DirectorSideTab.pauta;
  int _imgCounter = 0;
  int _vidCounter = 0;

  // v1.5: Sistema independiente de Capas / Overlays (Downstream Keyer)
  // Totalmente separado de Pauta Media (+IMG/+VID), Cámaras (CAM 1-4) y Audio en vivo
  final List<OverlayLayerItem> _overlayLayers = [];
  final Map<String, VideoPlayerController> _overlayVideoControllers = {};
  WatermarkConfig _watermarkConfig = const WatermarkConfig();
  int _overlayCounter = 0;

  // Imágenes y Videos en la transmisión
  ImageOverlayConfig _imageOverlay = const ImageOverlayConfig();
  VideoPlayerController? _localVideoController;
  String? _loadedVideoPath;
  bool _isPlayingLocalVideo = false;
  bool _isLocalVideoLooping = true;
  bool _isLocalVideoMuted = false;

  // Modo Estudio, Telemetría, Encuadre completo y Modo Pantalla Limpia
  bool _studioMode = false;
  bool _showTelemetry = true;
  bool _fillProgramFrame = true;
  bool _cleanBroadcastMode = false;
  Timer? _telemetryTimer;

  // Streaming RTMP / RTMPS (YouTube Live & Facebook Live)
  StreamSubscription<RtmpStreamEvent>? _rtmpSub;
  RtmpStreamStatus _rtmpStatus = RtmpStreamStatus.idle;
  String? _rtmpStatusMessage;
  String? _rtmpBitrateKbps;

  // Grabación local MP4 (Galería Movies/NenoCam Studio)
  StreamSubscription<GalleryRecordEvent>? _galleryRecordSub;
  bool _isGalleryRecording = false;
  String? _lastSavedRecordingMessage;
  Timer? _recordingTimer;
  Duration _recordingDuration = Duration.zero;
  String? _lastError;

  String? get activeLiveCameraId => _activeLiveCameraId;
  String? get secondaryCameraId => _secondaryCameraId;
  String? get previewCameraId => _previewCameraId;
  String get localIp => _localIp;
  bool get isRunning => _isRunning;
  AudioMixMode get audioMixMode => _audioMixMode;
  TransitionMode get transitionMode => _transitionMode;
  bool get isFadingTransition => _isFadingTransition;
  bool get isStingerTransition => _isStingerTransition;
  ProgramLayoutMode get programLayout => _programLayout;
  PipCorner get pipCorner => _pipCorner;
  CameraNode? get secondaryCamera => _findNodeById(_secondaryCameraId);
  OverlayConfig get overlayConfig => _overlayConfig;
  List<LowerThirdPreset> get lowerThirdPresets =>
      List.unmodifiable(_lowerThirdPresets);
  CountdownConfig get countdownConfig => _countdownConfig;
  TickerConfig get tickerConfig => _tickerConfig;
  List<SavedRtmpProfile> get savedRtmpProfiles =>
      List.unmodifiable(_savedRtmpProfiles);
  AudioMixerConfig get audioMixerConfig => _audioMixerConfig;
  List<AudioTrackItem> get audioTracks => List.unmodifiable(_audioTracks);
  VirtualSetConfig get virtualSetConfig => _virtualSetConfig;
  List<CustomVirtualSetItem> get customVirtualSets =>
      List.unmodifiable(_customVirtualSets);
  CustomVirtualSetItem? get activeCustomVirtualSet {
    final id = _virtualSetConfig.customSetId;
    if (id == null) return null;
    for (final s in _customVirtualSets) {
      if (s.id == id) return s;
    }
    return null;
  }
  VideoPlayerController? get virtualSetVideoController =>
      _virtualSetVideoController;
  int? get virtualSetKeyedTextureId => _virtualSetKeyedTextureId;
  double get virtualSetKeyedAspectRatio => _virtualSetKeyedAspectRatio;
  VideoFilterConfig get videoFilterConfig => _videoFilterConfig;
  int get activeTvExtrasCount =>
      (_countdownConfig.isVisible ? 1 : 0) +
      (_tickerConfig.isVisible && _tickerConfig.hasActiveText ? 1 : 0);
  Stream<AudioMeterReading> get audioMeterStream =>
      _rtmpService.audioMeterStream;
  List<MediaCueItem> get mediaCues => List.unmodifiable(_mediaCues);
  List<MediaCueItem> get imageCues => _mediaCues
      .where((c) => c.type == MediaCueType.image)
      .toList(growable: false);
  List<MediaCueItem> get videoCues => _mediaCues
      .where((c) => c.type == MediaCueType.video)
      .toList(growable: false);
  bool get showPautaPanel => _showPautaPanel;
  DirectorSideTab get sideTab => _sideTab;
  List<OverlayLayerItem> get overlayLayers => List.unmodifiable(_overlayLayers);
  WatermarkConfig get watermarkConfig => _watermarkConfig;
  int get activeOverlayCount =>
      _overlayLayers.where((o) => o.isActive).length +
      (_watermarkConfig.isVisible && _watermarkConfig.hasImage ? 1 : 0);
  VideoPlayerController? overlayVideoControllerFor(String overlayId) =>
      _overlayVideoControllers[overlayId];
  ImageOverlayConfig get imageOverlay => _imageOverlay;
  VideoPlayerController? get localVideoController => _localVideoController;
  bool get hasLocalVideo =>
      _localVideoController != null &&
      _localVideoController!.value.isInitialized;
  bool get isPlayingLocalVideo => _isPlayingLocalVideo && hasLocalVideo;
  bool get isVideoControllerPlaying =>
      _localVideoController?.value.isPlaying == true;
  bool get isLocalVideoLooping => _isLocalVideoLooping;
  bool get isLocalVideoMuted => _isLocalVideoMuted;
  bool get studioMode => _studioMode;
  bool get showTelemetry => _showTelemetry;
  bool get fillProgramFrame => _fillProgramFrame;
  bool get cleanBroadcastMode => _cleanBroadcastMode;
  RtmpStreamStatus get rtmpStatus => _rtmpStatus;
  bool get isRtmpLive =>
      _rtmpStatus == RtmpStreamStatus.live ||
      _rtmpStatus == RtmpStreamStatus.connecting;
  String? get rtmpStatusMessage => _rtmpStatusMessage;
  String? get rtmpBitrateKbps => _rtmpBitrateKbps;
  bool get isRecording => _isGalleryRecording || _recorder.isRecording;
  Duration get recordingDuration => _recordingDuration;
  String? get lastSavedRecordingMessage => _lastSavedRecordingMessage;
  String? get lastError => _lastError;

  int get connectedCount => slots.where((s) => s != null).length;

  CameraNode? get activeLiveCamera => _findNodeById(_activeLiveCameraId);
  CameraNode? get previewCamera => _findNodeById(_previewCameraId);

  bool get canTake =>
      _studioMode &&
      previewCamera != null &&
      previewCamera!.stream != null &&
      previewCamera!.id != _activeLiveCameraId;

  bool isCueActive(String cueId) =>
      cueId == _activeProgramCueId || cueId == _activeLogoCueId;

  bool get hasExternalAudioConsole => _hasExternalAudioConsole;

  String get audioModeLabel {
    switch (_audioMixMode) {
      case AudioMixMode.tabletOnly:
        return _hasExternalAudioConsole
            ? _directorAudioInputLabel
            : 'SOLO TABLET';
      case AudioMixMode.afv:
        return 'AFV';
      case AudioMixMode.mix:
        return 'MIX';
    }
  }

  /// Indica si el audio remoto de un teléfono está activo en la Tablet
  bool isCameraAudioActive(CameraNode node) {
    if (_audioMixMode == AudioMixMode.tabletOnly) return false;
    if (node.isAudioMuted) return false;
    if (_audioMixMode == AudioMixMode.afv) return node.id == _activeLiveCameraId;
    return true;
  }

  Future<void> initialize() async {
    await WakelockPlus.enable();
    await programRenderer.initialize();
    await secondaryRenderer.initialize();
    await previewRenderer.initialize();

    _signaling.onMessage = _handleSignalingMessage;
    _signaling.onCameraDisconnected = _removeCamera;

    await _signaling.start(port: NetworkConstants.signalingPort);
    _localIp = await _discovery.startAdvertisingDirector(
      signalingPort: NetworkConstants.signalingPort,
      onLocalIpChanged: (newIp) {
        if (_isDisposed) return;
        _localIp = newIp;
        _safeNotify();
      },
    );

    _listenRtmpEvents();
    _listenGalleryRecordEvents();
    await _loadLowerThirdPresets();
    await _loadSavedOverlays();
    await _loadSavedPauta();
    await _loadSavedBroadcastExtras();
    await _loadSavedRtmpProfiles();
    await _loadSavedAudioMixer();
    await _loadSavedVirtualSets();
    await refreshDirectorAudioRouting();
    _startTelemetryPolling();
    _isRunning = true;
    _safeNotify();
  }

  Future<void> _loadSavedPauta() async {
    final loaded = await _pautaStore.loadCues();
    if (_isDisposed) return;
    _mediaCues
      ..clear()
      ..addAll(loaded);
    _imgCounter =
        _mediaCues.where((c) => c.type == MediaCueType.image).length;
    _vidCounter =
        _mediaCues.where((c) => c.type == MediaCueType.video).length;
    _safeNotify();
  }

  Future<void> _persistPauta() async {
    await _pautaStore.saveCues(_mediaCues);
  }

  Future<void> _loadSavedBroadcastExtras() async {
    final saved = await _extrasStore.load();
    if (_isDisposed) return;
    _tickerConfig = saved.ticker;
    _countdownConfig = CountdownConfig(
      isVisible: false,
      isRunning: false,
      headline: saved.countdownHeadline,
      totalSeconds: saved.countdownTotalSeconds,
      remainingSeconds: saved.countdownTotalSeconds,
      autoSwitchToCamera: saved.countdownAutoSwitch,
      style: saved.countdownStyle,
    );
    _safeNotify();
  }

  Future<void> _persistBroadcastExtras() async {
    await _extrasStore.save(
      ticker: _tickerConfig,
      countdown: _countdownConfig,
    );
  }

  Future<void> _loadSavedRtmpProfiles() async {
    final loaded = await _rtmpProfileStore.loadProfiles();
    if (_isDisposed) return;
    _savedRtmpProfiles = loaded;
    _safeNotify();
  }

  Future<void> saveRtmpProfile(SavedRtmpProfile profile) async {
    final updated = List<SavedRtmpProfile>.from(_savedRtmpProfiles);
    final idx = updated.indexWhere((p) => p.id == profile.id);
    if (idx != -1) {
      updated[idx] = profile;
    } else {
      updated.insert(0, profile);
    }
    _savedRtmpProfiles = updated;
    _safeNotify();
    await _rtmpProfileStore.saveProfiles(_savedRtmpProfiles);
  }

  Future<void> deleteRtmpProfile(String profileId) async {
    _savedRtmpProfiles =
        _savedRtmpProfiles.where((p) => p.id != profileId).toList();
    _safeNotify();
    await _rtmpProfileStore.saveProfiles(_savedRtmpProfiles);
  }

  Future<void> _loadLowerThirdPresets() async {
    final loaded = await _presetStore.loadPresets();
    if (_isDisposed) return;
    _lowerThirdPresets = loaded;
    _safeNotify();
  }

  Future<void> _loadSavedOverlays() async {
    final bank = await _overlayStore.load();
    if (_isDisposed) return;
    _overlayLayers
      ..clear()
      ..addAll(bank.layers);
    _overlayCounter = _overlayLayers.length;
    _watermarkConfig = bank.watermark;
    _safeNotify();
  }

  Future<void> _persistOverlaysBank() async {
    await _overlayStore.save(
      layers: _overlayLayers,
      watermark: _watermarkConfig,
    );
  }

  /// Fuerza AudioManager a MODE_NORMAL (evita que WebRTC silencie la consola USB-C en Tab S10 FE)
  /// y actualiza el estado del micrófono / consola externa del Director.
  Future<void> refreshDirectorAudioRouting() async {
    final info = await _rtmpService.refreshDirectorAudioRouting();
    if (_isDisposed) return;
    _hasExternalAudioConsole = info['isExternal'] == true;
    final label = (info['label'] as String?)?.trim();
    if (label != null && label.isNotEmpty) {
      _directorAudioInputLabel = label;
    }
    _safeNotify();
  }

  void _listenRtmpEvents() {
    _rtmpSub?.cancel();
    _rtmpSub = _rtmpService.events.listen((evt) {
      if (_isDisposed) return;
      switch (evt.event) {
        case 'connecting':
          _rtmpStatus = RtmpStreamStatus.connecting;
          _rtmpStatusMessage = evt.message;
          break;
        case 'connected':
          _rtmpStatus = RtmpStreamStatus.live;
          _rtmpStatusMessage = 'EN VIVO (YouTube / Facebook)';
          break;
        case 'bitrate':
          _rtmpBitrateKbps = evt.message;
          break;
        case 'disconnected':
          _rtmpStatus = RtmpStreamStatus.idle;
          _rtmpStatusMessage = null;
          _rtmpBitrateKbps = null;
          break;
        case 'error':
          _rtmpStatus = RtmpStreamStatus.error;
          _rtmpStatusMessage = evt.message;
          _lastError = evt.message;
          break;
      }
      _safeNotify();
    });
  }

  void _listenGalleryRecordEvents() {
    _galleryRecordSub?.cancel();
    _galleryRecordSub = _galleryRecorder.events.listen((evt) {
      if (_isDisposed) return;
      switch (evt.event) {
        case 'started':
          _isGalleryRecording = true;
          _recordingDuration = Duration.zero;
          _recordingTimer?.cancel();
          _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
            if (_isDisposed) return;
            _recordingDuration += const Duration(seconds: 1);
            _safeNotify();
          });
          break;
        case 'saved':
          _isGalleryRecording = false;
          _recordingTimer?.cancel();
          _recordingTimer = null;
          _recordingDuration = Duration.zero;
          _cleanBroadcastMode = false;
          _lastSavedRecordingMessage = 'Video guardado en ${evt.message}';
          break;
        case 'error':
          _isGalleryRecording = false;
          _recordingTimer?.cancel();
          _recordingTimer = null;
          _recordingDuration = Duration.zero;
          _cleanBroadcastMode = false;
          _lastError = evt.message;
          break;
      }
      _safeNotify();
    });
  }

  String? consumeLastSavedRecordingMessage() {
    final msg = _lastSavedRecordingMessage;
    _lastSavedRecordingMessage = null;
    return msg;
  }

  String? consumeLastError() {
    final err = _lastError;
    _lastError = null;
    return err;
  }

  void _startTelemetryPolling() {
    _telemetryTimer?.cancel();
    _telemetryTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (_isDisposed || !_showTelemetry || _cleanBroadcastMode) return;
      bool updated = false;
      for (final slot in slots) {
        if (slot == null || slot.stream == null) continue;
        final stats = await _webrtc.getCameraStats(slot.id);
        if (_isDisposed) return;
        if (stats != null) {
          slot.stats = stats;
          updated = true;
        }
      }
      if (updated) _safeNotify();
    });
  }

  // ---- HELPER TRANSICIÓN CUT / FADE / STINGER LOGO (CÁMARAS, IMÁGENES Y VIDEOS) ----

  Future<void> _runWithTransition(Future<void> Function() applyChange) async {
    if (_transitionMode == TransitionMode.stinger) {
      _isStingerTransition = true;
      _safeNotify();
      await Future.delayed(const Duration(milliseconds: 220));
      if (_isDisposed) return;

      await applyChange();
      if (_isDisposed) return;
      _safeNotify();

      await Future.delayed(const Duration(milliseconds: 95));
      if (_isDisposed) return;
      _isStingerTransition = false;
      _safeNotify();
      return;
    }

    if (_transitionMode == TransitionMode.fade) {
      _isFadingTransition = true;
      _safeNotify();
      await Future.delayed(const Duration(milliseconds: 150));
      if (_isDisposed) return;
    }

    await applyChange();
    if (_isDisposed) return;

    if (_isFadingTransition) {
      _safeNotify();
      await Future.delayed(const Duration(milliseconds: 45));
      if (_isDisposed) return;
      _isFadingTransition = false;
    }
    _safeNotify();
  }

  // ---- v1.3: PAUTA MEDIA SWITCHER (MÚLTIPLES IMÁGENES Y VIDEOS EN 1 TOQUE) ----

  void togglePautaPanel() {
    _showPautaPanel = !_showPautaPanel;
    _safeNotify();
  }

  void setSideTab(DirectorSideTab tab) {
    _sideTab = tab;
    _showPautaPanel = true;
    _safeNotify();
  }

  void openOverlaysTab() {
    if (_showPautaPanel && _sideTab == DirectorSideTab.overlays) {
      _showPautaPanel = false;
    } else {
      _sideTab = DirectorSideTab.overlays;
      _showPautaPanel = true;
    }
    _safeNotify();
  }

  void openRotuloTab() {
    if (_showPautaPanel && _sideTab == DirectorSideTab.rotulo) {
      _showPautaPanel = false;
    } else {
      _sideTab = DirectorSideTab.rotulo;
      _showPautaPanel = true;
    }
    _safeNotify();
  }

  void openTvExtrasTab() {
    if (_showPautaPanel && _sideTab == DirectorSideTab.tv) {
      _showPautaPanel = false;
    } else {
      _sideTab = DirectorSideTab.tv;
      _showPautaPanel = true;
    }
    _safeNotify();
  }

  void openMixerTab() {
    if (_showPautaPanel && _sideTab == DirectorSideTab.mixer) {
      _showPautaPanel = false;
    } else {
      _sideTab = DirectorSideTab.mixer;
      _showPautaPanel = true;
    }
    _safeNotify();
  }

  void openVirtualSetTab() {
    if (_showPautaPanel && _sideTab == DirectorSideTab.virtualSet) {
      _showPautaPanel = false;
    } else {
      _sideTab = DirectorSideTab.virtualSet;
      _showPautaPanel = true;
    }
    _safeNotify();
  }

  // ---- v2.3: MEZCLADOR DE AUDIO INTERNO OPCIONAL (MICRO INALÁMBRICO + MÚSICA DE FONDO) ----
  // Cuando está apagado, el audio de tu Consola USB-C pasa 100% directo sin tocar nada.

  Future<void> _loadSavedAudioMixer() async {
    final bank = await _audioMixerStore.load();
    if (_isDisposed) return;
    _audioTracks = bank.tracks;
    _audioMixerConfig = _audioMixerConfig.copyWith(
      isEnabled: false, // Siempre inicia en bypass para respetar la Consola USB-C
      micGain: bank.micGain,
      musicGain: bank.musicGain,
      autoDucking: bank.autoDucking,
      loopEnabled: bank.loopEnabled,
      autoAudioSync: bank.autoAudioSync,
      audioSyncDelayMs: bank.audioSyncDelayMs,
      noiseGateEnabled: bank.noiseGateEnabled,
      noiseGateThreshold: bank.noiseGateThreshold,
    );
    _syncNativeAudioMixer();
    _safeNotify();
  }

  int get effectiveAudioSyncDelayMs {
    if (!_audioMixerConfig.autoAudioSync) {
      return _audioMixerConfig.audioSyncDelayMs;
    }
    // Compensación real del pipeline WebRTC 1080p Wi-Fi + PixelCopy (310ms normal, 350ms con SET 3D)
    final rttMs = activeLiveCamera?.stats?.rttMs ?? 0.0;
    final wifiBonus = rttMs > 20.0 ? ((rttMs * 0.5).round().clamp(0, 80)) : 0;
    if (_virtualSetConfig.isEnabled &&
        _virtualSetConfig.cameraMode == VirtualSetCameraMode.personAi) {
      return (350 + wifiBonus).clamp(0, 900);
    }
    if (_virtualSetConfig.isEnabled && _virtualSetConfig.cameraMode.usesKeyer) {
      return (330 + wifiBonus).clamp(0, 900);
    }
    return (310 + wifiBonus).clamp(0, 900);
  }

  void _syncNativeAudioMixer() {
    _rtmpService.setAudioMixerConfig(
      enabled: _audioMixerConfig.isEnabled,
      micGain: _audioMixerConfig.micGain,
      micMuted: _audioMixerConfig.micMuted,
      musicGain: _audioMixerConfig.musicGain,
      musicMuted: _audioMixerConfig.musicMuted,
      autoDucking: _audioMixerConfig.autoDucking,
      monitorLocally: _audioMixerConfig.monitorLocally,
      loopEnabled: _audioMixerConfig.loopEnabled,
      audioSyncDelayMs: effectiveAudioSyncDelayMs,
      noiseGateEnabled: _audioMixerConfig.noiseGateEnabled,
      noiseGateThreshold: _audioMixerConfig.noiseGateThreshold,
    );
  }

  Future<void> _persistAudioMixer() async {
    await _audioMixerStore.save(
      tracks: _audioTracks,
      config: _audioMixerConfig,
    );
  }

  Future<void> setAudioMixerEnabled(bool enabled) async {
    if (!enabled) {
      await _rtmpService.stopAudioTrack();
      _audioMixerConfig = _audioMixerConfig.copyWith(
        isEnabled: false,
        isPlaying: false,
      );
    } else {
      _audioMixerConfig = _audioMixerConfig.copyWith(isEnabled: true);
    }
    _syncNativeAudioMixer();
    _safeNotify();
  }

  void setMixerMicGain(double gain) {
    _audioMixerConfig =
        _audioMixerConfig.copyWith(micGain: gain.clamp(0.0, 1.8));
    _syncNativeAudioMixer();
    _safeNotify();
    _persistAudioMixer();
  }

  void setMixerMicMuted(bool muted) {
    _audioMixerConfig = _audioMixerConfig.copyWith(micMuted: muted);
    _syncNativeAudioMixer();
    _safeNotify();
  }

  void setMixerMusicGain(double gain) {
    _audioMixerConfig =
        _audioMixerConfig.copyWith(musicGain: gain.clamp(0.0, 1.0));
    _syncNativeAudioMixer();
    _safeNotify();
    _persistAudioMixer();
  }

  void setMixerMusicMuted(bool muted) {
    _audioMixerConfig = _audioMixerConfig.copyWith(musicMuted: muted);
    _syncNativeAudioMixer();
    _safeNotify();
  }

  void setMixerAutoDucking(bool enabled) {
    _audioMixerConfig = _audioMixerConfig.copyWith(autoDucking: enabled);
    _syncNativeAudioMixer();
    _safeNotify();
    _persistAudioMixer();
  }

  void setMixerMonitorLocally(bool enabled) {
    _audioMixerConfig = _audioMixerConfig.copyWith(monitorLocally: enabled);
    _syncNativeAudioMixer();
    _safeNotify();
  }

  void setMixerLoopEnabled(bool enabled) {
    _audioMixerConfig = _audioMixerConfig.copyWith(loopEnabled: enabled);
    _syncNativeAudioMixer();
    _safeNotify();
    _persistAudioMixer();
  }

  void setAutoAudioSync(bool enabled) {
    _audioMixerConfig = _audioMixerConfig.copyWith(
      autoAudioSync: enabled,
      audioSyncDelayMs: enabled
          ? effectiveAudioSyncDelayMs
          : _audioMixerConfig.audioSyncDelayMs,
    );
    _syncNativeAudioMixer();
    _safeNotify();
    _persistAudioMixer();
  }

  void setAudioSyncDelayMs(int delayMs) {
    _audioMixerConfig = _audioMixerConfig.copyWith(
      autoAudioSync: false,
      audioSyncDelayMs: delayMs.clamp(0, 900),
    );
    _syncNativeAudioMixer();
    _safeNotify();
    _persistAudioMixer();
  }

  void setNoiseGateEnabled(bool enabled) {
    _audioMixerConfig = _audioMixerConfig.copyWith(noiseGateEnabled: enabled);
    _syncNativeAudioMixer();
    _safeNotify();
    _persistAudioMixer();
  }

  void setNoiseGateThreshold(double threshold) {
    _audioMixerConfig = _audioMixerConfig.copyWith(
      noiseGateThreshold: threshold.clamp(0.01, 0.12),
    );
    _syncNativeAudioMixer();
    _safeNotify();
    _persistAudioMixer();
  }

  /// Sube audios de fondo (MP3 / WAV / M4A / AAC / OGG) usando FileType.any para One UI 7
  Future<void> addBackgroundAudioTracks() async {
    setBroadcastFreeze(true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: true,
      );
      if (result == null || result.files.isEmpty || _isDisposed) return;

      final updated = List<AudioTrackItem>.from(_audioTracks);
      int added = 0;
      for (final f in result.files) {
        final path = f.path;
        if (path == null || path.isEmpty) continue;
        final lower = path.toLowerCase();
        if (lower.endsWith('.mp3') ||
            lower.endsWith('.m4a') ||
            lower.endsWith('.wav') ||
            lower.endsWith('.aac') ||
            lower.endsWith('.ogg') ||
            lower.endsWith('.flac')) {
          final id = _uuid.v4();
          final savedPath =
              await _audioMixerStore.persistTrackFile(path, 'aud_$id');
          if (_isDisposed) return;
          final rawName = f.name.trim();
          final dotIdx = rawName.lastIndexOf('.');
          final cleanName =
              dotIdx > 0 ? rawName.substring(0, dotIdx) : rawName;
          updated.add(
            AudioTrackItem(
              id: id,
              name: cleanName.isNotEmpty ? cleanName : 'Audio ${updated.length + 1}',
              filePath: savedPath,
            ),
          );
          added++;
        }
      }
      if (added == 0) {
        _lastError = 'Elige archivos de audio MP3, M4A, WAV o AAC.';
      } else {
        _audioTracks = updated;
        await _persistAudioMixer();
      }
      _sideTab = DirectorSideTab.mixer;
      _showPautaPanel = true;
      _safeNotify();
    } catch (e) {
      _lastError = 'No se pudo cargar el audio: $e';
      _safeNotify();
    } finally {
      setBroadcastFreeze(false);
      refreshDirectorAudioRouting();
    }
  }

  Future<void> toggleAudioTrackPlayback(String trackId) async {
    AudioTrackItem? target;
    for (final t in _audioTracks) {
      if (t.id == trackId) {
        target = t;
        break;
      }
    }
    if (target == null) return;

    if (_audioMixerConfig.isPlaying &&
        _audioMixerConfig.activeTrackId == trackId) {
      await stopBackgroundAudio();
      return;
    }

    _audioMixerConfig = _audioMixerConfig.copyWith(
      isEnabled: true,
      activeTrackId: trackId,
      isPlaying: true,
    );
    _syncNativeAudioMixer();
    await _rtmpService.playAudioTrack(target.filePath);
    _safeNotify();
  }

  Future<void> stopBackgroundAudio() async {
    await _rtmpService.stopAudioTrack();
    _audioMixerConfig = _audioMixerConfig.copyWith(isPlaying: false);
    _safeNotify();
  }

  Future<void> removeAudioTrack(String trackId) async {
    String? removedPath;
    for (final t in _audioTracks) {
      if (t.id == trackId) {
        removedPath = t.filePath;
        break;
      }
    }
    if (_audioMixerConfig.activeTrackId == trackId) {
      await _rtmpService.stopAudioTrack();
      _audioMixerConfig = _audioMixerConfig.copyWith(
        isPlaying: false,
        clearActiveTrack: true,
      );
    }
    _audioTracks = _audioTracks.where((t) => t.id != trackId).toList();
    _safeNotify();
    await _audioMixerStore.deletePersistedTrack(removedPath);
    await _persistAudioMixer();
  }

  // ---- v2.3: ESCENARIO VIRTUAL 3D REALISTA (MÓDULO INDEPENDIENTE SIN AFECTAR GRABACIÓN) ----

  Future<void> _loadSavedVirtualSets() async {
    final loaded = await _virtualSetStore.loadSets();
    if (_isDisposed) return;
    _customVirtualSets = loaded;
    _safeNotify();
  }

  Future<void> setVirtualSetEnabled(bool enabled) async {
    _virtualSetConfig = _virtualSetConfig.copyWith(isEnabled: enabled);
    if (!enabled) {
      await _disposeVirtualSetVideo();
      await _stopVirtualSetKeyer();
      _syncNativeAudioMixer();
    } else {
      await _ensureCustomVirtualSetVideoIfNeeded();
      await _syncVirtualSetKeyer();
    }
    _safeNotify();
  }

  Future<void> selectBuiltInVirtualSet(BuiltInVirtualSet set) async {
    await _disposeVirtualSetVideo();
    _virtualSetConfig = _virtualSetConfig.copyWith(
      isEnabled: true,
      builtInSet: set,
      clearCustomSet: true,
    );
    await _syncVirtualSetKeyer();
    _safeNotify();
  }

  Future<void> selectCustomVirtualSet(String setId) async {
    _virtualSetConfig = _virtualSetConfig.copyWith(
      isEnabled: true,
      customSetId: setId,
    );
    await _ensureCustomVirtualSetVideoIfNeeded();
    await _syncVirtualSetKeyer();
    _safeNotify();
  }

  Future<void> setVirtualSetCameraMode(VirtualSetCameraMode mode) async {
    _virtualSetConfig = _virtualSetConfig.copyWith(cameraMode: mode);
    await _syncVirtualSetKeyer();
    _safeNotify();
  }

  void setVirtualSetMotion(VirtualSetMotion motion) {
    _virtualSetConfig = _virtualSetConfig.copyWith(motion: motion);
    _safeNotify();
  }

  void setVirtualSetSpotlights(bool enabled) {
    _virtualSetConfig = _virtualSetConfig.copyWith(spotlightsEnabled: enabled);
    _safeNotify();
  }

  void setVirtualSetParticles(bool enabled) {
    _virtualSetConfig = _virtualSetConfig.copyWith(particlesEnabled: enabled);
    _safeNotify();
  }

  void setVirtualSetLightIntensity(double intensity) {
    _virtualSetConfig =
        _virtualSetConfig.copyWith(lightIntensity: intensity.clamp(0.2, 1.0));
    _safeNotify();
  }

  void setVirtualSetZoom(double zoom) {
    _virtualSetConfig =
        _virtualSetConfig.copyWith(zoomLevel: zoom.clamp(1.0, 1.45));
    _safeNotify();
  }

  void setVirtualSetKeyerSensitivity(double sensitivity) {
    final clamped = sensitivity.clamp(0.15, 0.90);
    _virtualSetConfig = _virtualSetConfig.copyWith(keyerSensitivity: clamped);
    if (_virtualSetConfig.isEnabled && _virtualSetConfig.cameraMode.usesKeyer) {
      _virtualSetKeyer.updateConfig(
        mode: _virtualSetConfig.cameraMode.nativeKeyerMode,
        sensitivity: clamped,
        smoothness: _virtualSetConfig.keyerSmoothness,
      );
    }
    _safeNotify();
  }

  void setVirtualSetPersonScale(double scale) {
    _virtualSetConfig =
        _virtualSetConfig.copyWith(personScale: scale.clamp(0.65, 1.30));
    _safeNotify();
  }

  void setVirtualSetDesk(VirtualStudioDesk desk) {
    _virtualSetConfig = _virtualSetConfig.copyWith(desk: desk);
    _safeNotify();
  }

  void setVirtualSetDeskScale(double scale) {
    _virtualSetConfig =
        _virtualSetConfig.copyWith(deskScale: scale.clamp(0.70, 1.30));
    _safeNotify();
  }

  void setVirtualSetLightWrap(bool enabled) {
    _virtualSetConfig = _virtualSetConfig.copyWith(lightWrapEnabled: enabled);
    if (_virtualSetConfig.isEnabled && _virtualSetConfig.cameraMode.usesKeyer) {
      _virtualSetKeyer.updateConfig(
        mode: _virtualSetConfig.cameraMode.nativeKeyerMode,
        lightWrap: enabled,
        lightWrapColor: _virtualSetConfig.builtInSet.lightWrapRgb,
      );
    }
    _safeNotify();
  }

  void setVirtualSetPerformanceMode(VirtualSetPerformanceMode perfMode) {
    _virtualSetConfig =
        _virtualSetConfig.copyWith(performanceMode: perfMode);
    if (_virtualSetConfig.isEnabled && _virtualSetConfig.cameraMode.usesKeyer) {
      _virtualSetKeyer.updateConfig(
        mode: _virtualSetConfig.cameraMode.nativeKeyerMode,
        performanceMode: perfMode.nativeId,
      );
    }
    _safeNotify();
  }

  void setVirtualSetHdSharpen(bool enabled) {
    _virtualSetConfig = _virtualSetConfig.copyWith(hdSharpenEnabled: enabled);
    if (_virtualSetConfig.isEnabled && _virtualSetConfig.cameraMode.usesKeyer) {
      _virtualSetKeyer.updateConfig(
        mode: _virtualSetConfig.cameraMode.nativeKeyerMode,
        hdSharpen: enabled,
      );
    }
    _safeNotify();
  }

  // === Filtros de Cámara en tiempo real (GPU) ===
  void selectVideoFilter(VideoFilterPreset preset) {
    _videoFilterConfig = _videoFilterConfig.copyWith(preset: preset);
    _safeNotify();
  }

  void setVideoFilterIntensity(double intensity) {
    _videoFilterConfig =
        _videoFilterConfig.copyWith(intensity: intensity.clamp(0.0, 1.0));
    _safeNotify();
  }

  void setVideoFilterBrightness(double brightness) {
    _videoFilterConfig =
        _videoFilterConfig.copyWith(brightness: brightness.clamp(-0.25, 0.25));
    _safeNotify();
  }

  void setVideoFilterContrast(double contrast) {
    _videoFilterConfig =
        _videoFilterConfig.copyWith(contrast: contrast.clamp(0.75, 1.35));
    _safeNotify();
  }

  void setVideoFilterWarmth(double warmth) {
    _videoFilterConfig =
        _videoFilterConfig.copyWith(warmth: warmth.clamp(-0.20, 0.20));
    _safeNotify();
  }

  void resetVideoFilter() {
    _videoFilterConfig = const VideoFilterConfig();
    _safeNotify();
  }

  Future<void> _stopVirtualSetKeyer() async {
    _keyerRetryTimer?.cancel();
    _keyerRetryTimer = null;
    _keyerRetryAttempts = 0;
    _activeKeyedTrackId = null;
    if (_virtualSetKeyedTextureId != null) {
      _virtualSetKeyedTextureId = null;
    }
    await _virtualSetKeyer.stopKeyer();
  }

  Future<void> _syncVirtualSetKeyer() async {
    if (_isDisposed) return;
    // Sincronizar Auto Lip-Sync de voz con el modo actual del SET 3D
    _syncNativeAudioMixer();

    final mode = _virtualSetConfig.cameraMode;
    final nativeMode = mode.nativeKeyerMode;
    final activeCam = activeLiveCamera;
    final videoTracks = activeCam?.stream?.getVideoTracks() ?? const [];
    final String? trackId =
        videoTracks.isNotEmpty ? videoTracks.first.id : null;

    if (!_virtualSetConfig.isEnabled ||
        nativeMode == null ||
        trackId == null ||
        trackId.isEmpty) {
      await _stopVirtualSetKeyer();
      return;
    }

    if (_activeKeyedTrackId == trackId && _virtualSetKeyedTextureId != null) {
      await _virtualSetKeyer.updateConfig(
        mode: nativeMode,
        sensitivity: _virtualSetConfig.keyerSensitivity,
        smoothness: _virtualSetConfig.keyerSmoothness,
        lightWrap: _virtualSetConfig.lightWrapEnabled,
        lightWrapColor: _virtualSetConfig.builtInSet.lightWrapRgb,
        performanceMode: _virtualSetConfig.performanceMode.nativeId,
        hdSharpen: _virtualSetConfig.hdSharpenEnabled,
      );
      return;
    }

    _keyerRetryTimer?.cancel();
    _keyerRetryTimer = null;

    final res = await _virtualSetKeyer.startKeyer(
      trackId: trackId,
      mode: nativeMode,
      sensitivity: _virtualSetConfig.keyerSensitivity,
      smoothness: _virtualSetConfig.keyerSmoothness,
      lightWrap: _virtualSetConfig.lightWrapEnabled,
      lightWrapColor: _virtualSetConfig.builtInSet.lightWrapRgb,
      performanceMode: _virtualSetConfig.performanceMode.nativeId,
      hdSharpen: _virtualSetConfig.hdSharpenEnabled,
    );
    if (_isDisposed) return;

    if (res != null) {
      _activeKeyedTrackId = trackId;
      _virtualSetKeyedTextureId = res.textureId;
      _virtualSetKeyedAspectRatio = res.aspectRatio;
      _keyerRetryAttempts = 0;
      _safeNotify();
    } else if (_keyerRetryAttempts < 6) {
      _keyerRetryAttempts++;
      _keyerRetryTimer = Timer(const Duration(milliseconds: 350), () {
        if (!_isDisposed) {
          _syncVirtualSetKeyer();
        }
      });
    }
  }

  Future<void> addCustomVirtualSetImage() async {
    setBroadcastFreeze(true);
    try {
      final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
      if (picked == null || _isDisposed) return;
      final id = _uuid.v4();
      final savedPath = await _virtualSetStore.persistFile(
        picked.path,
        'set_$id',
        isVideo: false,
      );
      if (_isDisposed) return;
      final rawName = picked.name.trim();
      final dotIdx = rawName.lastIndexOf('.');
      final cleanName = dotIdx > 0 ? rawName.substring(0, dotIdx) : rawName;
      final item = CustomVirtualSetItem(
        id: id,
        name: cleanName.isNotEmpty ? cleanName : 'Set ${_customVirtualSets.length + 1}',
        filePath: savedPath,
        isVideo: false,
      );
      _customVirtualSets = [item, ..._customVirtualSets];
      await _virtualSetStore.saveSets(_customVirtualSets);
      await selectCustomVirtualSet(item.id);
    } catch (e) {
      _lastError = 'No se pudo cargar el escenario: $e';
      _safeNotify();
    } finally {
      setBroadcastFreeze(false);
      refreshDirectorAudioRouting();
    }
  }

  Future<void> addCustomVirtualSetVideo() async {
    setBroadcastFreeze(true);
    try {
      final picked = await _imagePicker.pickVideo(source: ImageSource.gallery);
      if (picked == null || _isDisposed) return;
      final id = _uuid.v4();
      final savedPath = await _virtualSetStore.persistFile(
        picked.path,
        'setv_$id',
        isVideo: true,
      );
      if (_isDisposed) return;
      final rawName = picked.name.trim();
      final dotIdx = rawName.lastIndexOf('.');
      final cleanName = dotIdx > 0 ? rawName.substring(0, dotIdx) : rawName;
      final item = CustomVirtualSetItem(
        id: id,
        name: cleanName.isNotEmpty ? cleanName : 'Set Video ${_customVirtualSets.length + 1}',
        filePath: savedPath,
        isVideo: true,
      );
      _customVirtualSets = [item, ..._customVirtualSets];
      await _virtualSetStore.saveSets(_customVirtualSets);
      await selectCustomVirtualSet(item.id);
    } catch (e) {
      _lastError = 'No se pudo cargar el video de escenario: $e';
      _safeNotify();
    } finally {
      setBroadcastFreeze(false);
      refreshDirectorAudioRouting();
    }
  }

  Future<void> removeCustomVirtualSet(String setId) async {
    String? removedPath;
    for (final s in _customVirtualSets) {
      if (s.id == setId) {
        removedPath = s.filePath;
        break;
      }
    }
    if (_virtualSetConfig.customSetId == setId) {
      await _disposeVirtualSetVideo();
      _virtualSetConfig = _virtualSetConfig.copyWith(clearCustomSet: true);
    }
    _customVirtualSets =
        _customVirtualSets.where((s) => s.id != setId).toList();
    _safeNotify();
    await _virtualSetStore.deletePersistedFile(removedPath);
    await _virtualSetStore.saveSets(_customVirtualSets);
  }

  Future<void> _ensureCustomVirtualSetVideoIfNeeded() async {
    final custom = activeCustomVirtualSet;
    if (!_virtualSetConfig.isEnabled || custom == null || !custom.isVideo) {
      await _disposeVirtualSetVideo();
      return;
    }
    if (_loadedVirtualSetVideoPath == custom.filePath &&
        _virtualSetVideoController != null) {
      return;
    }
    await _disposeVirtualSetVideo();
    try {
      final vc = VideoPlayerController.file(
        File(custom.filePath),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await vc.initialize();
      if (_isDisposed) {
        await vc.dispose();
        return;
      }
      await vc.setLooping(true);
      await vc.setVolume(0.0); // Nunca interfiere con el audio en vivo
      await vc.play();
      _virtualSetVideoController = vc;
      _loadedVirtualSetVideoPath = custom.filePath;
      _safeNotify();
    } catch (e) {
      _lastError = 'No se pudo reproducir el video de escenario: $e';
      _safeNotify();
    }
  }

  Future<void> _disposeVirtualSetVideo() async {
    _loadedVirtualSetVideoPath = null;
    final old = _virtualSetVideoController;
    _virtualSetVideoController = null;
    await old?.pause();
    await old?.dispose();
  }

  // ---- v2.2: CUENTA REGRESIVA DE INICIO ("INICIAMOS EN 05:00") ----

  void setCountdownDurationSeconds(int seconds) {
    final clamped = seconds.clamp(15, 3600);
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _countdownConfig = _countdownConfig.copyWith(
      isRunning: false,
      totalSeconds: clamped,
      remainingSeconds: clamped,
    );
    _safeNotify();
    _persistBroadcastExtras();
  }

  void adjustCountdownMinutes(int deltaMinutes) {
    final next = (_countdownConfig.remainingSeconds + deltaMinutes * 60)
        .clamp(15, 3600);
    final newTotal =
        next > _countdownConfig.totalSeconds ? next : _countdownConfig.totalSeconds;
    _countdownConfig = _countdownConfig.copyWith(
      totalSeconds: newTotal,
      remainingSeconds: next,
    );
    _safeNotify();
    _persistBroadcastExtras();
  }

  void setCountdownHeadline(String headline) {
    final clean = headline.trim();
    _countdownConfig = _countdownConfig.copyWith(
      headline: clean.isNotEmpty ? clean : 'INICIAMOS EN',
    );
    _safeNotify();
    _persistBroadcastExtras();
  }

  void setCountdownStyle(LowerThirdStyle style) {
    _countdownConfig = _countdownConfig.copyWith(style: style);
    _safeNotify();
    _persistBroadcastExtras();
  }

  void setCountdownAutoSwitch(bool value) {
    _countdownConfig = _countdownConfig.copyWith(autoSwitchToCamera: value);
    _safeNotify();
    _persistBroadcastExtras();
  }

  void setCountdownVisible(bool visible) {
    if (!visible) {
      _countdownTimer?.cancel();
      _countdownTimer = null;
      _countdownConfig = _countdownConfig.copyWith(
        isVisible: false,
        isRunning: false,
      );
    } else {
      final rem = _countdownConfig.remainingSeconds <= 0
          ? _countdownConfig.totalSeconds
          : _countdownConfig.remainingSeconds;
      _countdownConfig = _countdownConfig.copyWith(
        isVisible: true,
        remainingSeconds: rem,
      );
    }
    _safeNotify();
  }

  void startOrPauseCountdown() {
    if (_countdownConfig.isRunning) {
      _countdownTimer?.cancel();
      _countdownTimer = null;
      _countdownConfig = _countdownConfig.copyWith(isRunning: false);
      _safeNotify();
      return;
    }

    final startRem = _countdownConfig.remainingSeconds <= 0
        ? _countdownConfig.totalSeconds
        : _countdownConfig.remainingSeconds;
    _countdownConfig = _countdownConfig.copyWith(
      isVisible: true,
      isRunning: true,
      remainingSeconds: startRem,
    );
    _safeNotify();

    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_isDisposed) {
        _countdownTimer?.cancel();
        return;
      }
      final nextRem = _countdownConfig.remainingSeconds - 1;
      if (nextRem <= 0) {
        _countdownTimer?.cancel();
        _countdownTimer = null;
        _countdownConfig = _countdownConfig.copyWith(
          remainingSeconds: 0,
          isRunning: false,
        );
        _safeNotify();
        _handleCountdownFinished();
      } else {
        _countdownConfig = _countdownConfig.copyWith(remainingSeconds: nextRem);
        _safeNotify();
      }
    });
  }

  Future<void> _handleCountdownFinished() async {
    await Future.delayed(const Duration(milliseconds: 900));
    if (_isDisposed) return;
    _countdownConfig = _countdownConfig.copyWith(
      isVisible: false,
      isRunning: false,
      remainingSeconds: _countdownConfig.totalSeconds,
    );
    _safeNotify();

    // Si el usuario activó el cambio automático y había placa/video de bienvenida, vuelve a la cámara principal
    if (_countdownConfig.autoSwitchToCamera &&
        (_activeProgramCueId != null || _isPlayingLocalVideo) &&
        _activeLiveCameraId != null) {
      await selectLiveCamera(_activeLiveCameraId!);
    }
  }

  void resetCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _countdownConfig = _countdownConfig.copyWith(
      isRunning: false,
      remainingSeconds: _countdownConfig.totalSeconds,
    );
    _safeNotify();
  }

  // ---- v2.2: CINTILLO DESLIZANTE INFERIOR (TICKER DE ANUNCIOS TV) ----

  void setTickerVisible(bool visible) {
    if (visible && !_tickerConfig.hasActiveText) return;
    _tickerConfig = _tickerConfig.copyWith(isVisible: visible);
    _safeNotify();
  }

  void setTickerBadge(String badge) {
    final clean = badge.trim();
    _tickerConfig = _tickerConfig.copyWith(
      badgeLabel: clean.isNotEmpty ? clean.toUpperCase() : 'EN VIVO',
    );
    _safeNotify();
    _persistBroadcastExtras();
  }

  void setTickerSpeed(TickerSpeed speed) {
    _tickerConfig = _tickerConfig.copyWith(speed: speed);
    _safeNotify();
    _persistBroadcastExtras();
  }

  void setTickerStyle(LowerThirdStyle style) {
    _tickerConfig = _tickerConfig.copyWith(style: style);
    _safeNotify();
    _persistBroadcastExtras();
  }

  Future<void> addTickerMessage(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    final updated = List<TickerMessageItem>.from(_tickerConfig.messages)
      ..add(
        TickerMessageItem(
          id: _uuid.v4(),
          text: clean,
          isEnabled: true,
        ),
      );
    _tickerConfig = _tickerConfig.copyWith(messages: updated);
    _safeNotify();
    await _persistBroadcastExtras();
  }

  Future<void> toggleTickerMessage(String msgId, bool enabled) async {
    final updated = _tickerConfig.messages
        .map((m) => m.id == msgId ? m.copyWith(isEnabled: enabled) : m)
        .toList();
    var next = _tickerConfig.copyWith(messages: updated);
    if (!next.hasActiveText && next.isVisible) {
      next = next.copyWith(isVisible: false);
    }
    _tickerConfig = next;
    _safeNotify();
    await _persistBroadcastExtras();
  }

  Future<void> removeTickerMessage(String msgId) async {
    final updated =
        _tickerConfig.messages.where((m) => m.id != msgId).toList();
    var next = _tickerConfig.copyWith(messages: updated);
    if (!next.hasActiveText && next.isVisible) {
      next = next.copyWith(isVisible: false);
    }
    _tickerConfig = next;
    _safeNotify();
    await _persistBroadcastExtras();
  }

  /// Congela el último cuadro limpio en salida RTMP/MP4 mientras se abre teclado, diálogo o Galería
  void setBroadcastFreeze(bool frozen) {
    _rtmpService.setFreezeFrame(frozen);
  }

  // ---- v1.5: CAPAS / OVERLAYS INDEPENDIENTES (DOWNSTREAM KEYER) ----
  // Activar/desactivar/cambiar aquí NUNCA detiene cámaras, pauta ni audio en vivo.

  /// Sube plantillas / cintillos transparentes (PNG / GIF / WebP) usando el selector nativo de galería
  /// (100% compatible con Samsung Galaxy Tab S10 FE / One UI 7 sin bloqueos ni compresión).
  Future<void> addOverlayTemplates() async {
    setBroadcastFreeze(true);
    try {
      final pickedList = await _imagePicker.pickMultiImage();
      if (pickedList.isEmpty || _isDisposed) return;

      for (final file in pickedList) {
        await _appendOverlayFromPath(file.path, file.name);
      }

      _sideTab = DirectorSideTab.overlays;
      _showPautaPanel = true;
      _safeNotify();
      await _persistOverlaysBank();
    } catch (e) {
      _lastError = 'No se pudo cargar la plantilla overlay: $e';
      _safeNotify();
    } finally {
      setBroadcastFreeze(false);
      refreshDirectorAudioRouting();
    }
  }

  /// Selector alternativo desde Mis Archivos / Descargas (PNG / GIF / WebP / WebM)
  /// usando FileType.any (*/*) para evitar bloqueos de filtro MIME en Samsung One UI 7.
  Future<void> addOverlayFiles() async {
    setBroadcastFreeze(true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: true,
      );
      if (result == null || result.files.isEmpty || _isDisposed) return;

      int added = 0;
      for (final file in result.files) {
        final path = file.path;
        if (path == null || path.isEmpty) continue;
        final lower = path.toLowerCase();
        if (lower.endsWith('.png') ||
            lower.endsWith('.gif') ||
            lower.endsWith('.webp') ||
            lower.endsWith('.webm') ||
            lower.endsWith('.jpg') ||
            lower.endsWith('.jpeg')) {
          await _appendOverlayFromPath(path, file.name);
          added++;
        }
      }

      if (added == 0) {
        _lastError = 'Elige archivos PNG, GIF, WebP o WebM.';
      }
      _sideTab = DirectorSideTab.overlays;
      _showPautaPanel = true;
      _safeNotify();
      if (added > 0) {
        await _persistOverlaysBank();
      }
    } catch (e) {
      _lastError = 'No se pudo cargar el archivo overlay: $e';
      _safeNotify();
    } finally {
      setBroadcastFreeze(false);
      refreshDirectorAudioRouting();
    }
  }

  Future<void> _appendOverlayFromPath(String path, String rawNameInput) async {
    _overlayCounter++;
    final id = _uuid.v4();
    final savedPath = await _overlayStore.persistAssetFile(path, 'ov_$id');
    final format = OverlayMediaFormat.fromPath(savedPath);
    final rawName = rawNameInput.trim();
    final dotIdx = rawName.lastIndexOf('.');
    final cleanName = dotIdx > 0 ? rawName.substring(0, dotIdx) : rawName;

    _overlayLayers.add(
      OverlayLayerItem(
        id: id,
        name: cleanName.isNotEmpty ? cleanName : 'Plantilla $_overlayCounter',
        filePath: savedPath,
        format: format,
        isActive: false,
        opacity: 1.0,
        position: OverlayPosition.fullscreen,
      ),
    );
  }

  /// Interruptor individual ON/OFF con transición suave de opacidad (fade).
  /// Totalmente independiente de la cámara activa, pauta media y audio.
  Future<void> toggleOverlayLayer(String overlayId, bool active) async {
    final idx = _overlayLayers.indexWhere((o) => o.id == overlayId);
    if (idx == -1) return;
    final item = _overlayLayers[idx];

    if (item.format.isVideo) {
      if (active) {
        try {
          var vc = _overlayVideoControllers[overlayId];
          if (vc == null) {
            vc = VideoPlayerController.file(
              File(item.filePath),
              videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
            );
            await vc.initialize();
            if (_isDisposed) {
              await vc.dispose();
              return;
            }
            await vc.setLooping(true);
            await vc.setVolume(0.0); // No interrumpe el audio en vivo
            _overlayVideoControllers[overlayId] = vc;
          } else {
            await vc.seekTo(Duration.zero);
          }
          await vc.play();
        } catch (e) {
          _lastError = 'No se pudo reproducir overlay WebM: $e';
          _safeNotify();
          return;
        }
      } else {
        // Libera el decodificador de hardware MediaCodec inmediatamente al apagar el overlay WebM
        final oldVc = _overlayVideoControllers.remove(overlayId);
        await oldVc?.pause();
        await oldVc?.dispose();
      }
    }

    if (_isDisposed) return;
    final currentIdx = _overlayLayers.indexWhere((o) => o.id == overlayId);
    if (currentIdx == -1) return;
    _overlayLayers[currentIdx] =
        _overlayLayers[currentIdx].copyWith(isActive: active);
    _safeNotify();
  }

  void setOverlayOpacity(String overlayId, double opacity) {
    final idx = _overlayLayers.indexWhere((o) => o.id == overlayId);
    if (idx == -1) return;
    _overlayLayers[idx] =
        _overlayLayers[idx].copyWith(opacity: opacity.clamp(0.1, 1.0));
    _safeNotify();
    _persistOverlaysBank();
  }

  void cycleOverlayPosition(String overlayId) {
    final idx = _overlayLayers.indexWhere((o) => o.id == overlayId);
    if (idx == -1) return;
    final nextPos = switch (_overlayLayers[idx].position) {
      OverlayPosition.fullscreen => OverlayPosition.bottom,
      OverlayPosition.bottom => OverlayPosition.top,
      OverlayPosition.top => OverlayPosition.fullscreen,
    };
    _overlayLayers[idx] = _overlayLayers[idx].copyWith(position: nextPos);
    _safeNotify();
    _persistOverlaysBank();
  }

  Future<void> removeOverlayLayer(String overlayId) async {
    final idx = _overlayLayers.indexWhere((o) => o.id == overlayId);
    final removedPath = idx != -1 ? _overlayLayers[idx].filePath : null;
    _overlayLayers.removeWhere((o) => o.id == overlayId);
    final vc = _overlayVideoControllers.remove(overlayId);
    await vc?.dispose();
    _safeNotify();
    await _overlayStore.deletePersistedAsset(removedPath);
    await _persistOverlaysBank();
  }

  // ---- SLOT FIJO: MARCA DE AGUA / LOGO (NIVEL SUPERIOR) ----

  /// Elige el logo PNG de Marca de Agua desde la Galería nativa (conserva transparencia alfa)
  Future<void> pickWatermarkImage() async {
    setBroadcastFreeze(true);
    try {
      final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
      if (picked == null || _isDisposed) return;

      final oldPath = _watermarkConfig.filePath;
      final savedPath =
          await _overlayStore.persistAssetFile(picked.path, 'wm_${_uuid.v4()}');
      if (_isDisposed) return;
      _watermarkConfig = _watermarkConfig.copyWith(
        filePath: savedPath,
        isVisible: true,
      );
      _sideTab = DirectorSideTab.overlays;
      _showPautaPanel = true;
      _safeNotify();
      await _overlayStore.deletePersistedAsset(oldPath);
      await _persistOverlaysBank();
    } catch (e) {
      _lastError = 'No se pudo cargar la marca de agua: $e';
      _safeNotify();
    } finally {
      setBroadcastFreeze(false);
      refreshDirectorAudioRouting();
    }
  }

  /// Respaldo para cargar la Marca de Agua desde Descargas / Mis Archivos (sin bloqueo MIME)
  Future<void> pickWatermarkFromFile() async {
    setBroadcastFreeze(true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: false,
      );
      final path = (result != null && result.files.isNotEmpty)
          ? result.files.first.path
          : null;
      if (path == null || path.isEmpty || _isDisposed) return;

      final oldPath = _watermarkConfig.filePath;
      final savedPath =
          await _overlayStore.persistAssetFile(path, 'wm_${_uuid.v4()}');
      if (_isDisposed) return;
      _watermarkConfig = _watermarkConfig.copyWith(
        filePath: savedPath,
        isVisible: true,
      );
      _sideTab = DirectorSideTab.overlays;
      _showPautaPanel = true;
      _safeNotify();
      await _overlayStore.deletePersistedAsset(oldPath);
      await _persistOverlaysBank();
    } catch (e) {
      _lastError = 'No se pudo cargar la marca de agua: $e';
      _safeNotify();
    } finally {
      setBroadcastFreeze(false);
      refreshDirectorAudioRouting();
    }
  }

  void setWatermarkVisible(bool visible) {
    if (!_watermarkConfig.hasImage) return;
    _watermarkConfig = _watermarkConfig.copyWith(isVisible: visible);
    _safeNotify();
    _persistOverlaysBank();
  }

  void setWatermarkOpacity(double opacity) {
    _watermarkConfig =
        _watermarkConfig.copyWith(opacity: opacity.clamp(0.15, 1.0));
    _safeNotify();
    _persistOverlaysBank();
  }

  void setWatermarkScale(double scale) {
    _watermarkConfig = _watermarkConfig.copyWith(scale: scale.clamp(0.08, 0.35));
    _safeNotify();
    _persistOverlaysBank();
  }

  void cycleWatermarkCorner() {
    final next = switch (_watermarkConfig.corner) {
      WatermarkCorner.topRight => WatermarkCorner.topLeft,
      WatermarkCorner.topLeft => WatermarkCorner.bottomLeft,
      WatermarkCorner.bottomLeft => WatermarkCorner.bottomRight,
      WatermarkCorner.bottomRight => WatermarkCorner.topRight,
    };
    _watermarkConfig = _watermarkConfig.copyWith(corner: next);
    _safeNotify();
    _persistOverlaysBank();
  }

  void clearWatermark() {
    final oldPath = _watermarkConfig.filePath;
    _watermarkConfig = const WatermarkConfig();
    _safeNotify();
    _overlayStore.deletePersistedAsset(oldPath);
    _persistOverlaysBank();
  }

  /// Permite seleccionar varias imágenes a la vez (ej: 4 placas) y dejarlas pautadas
  Future<void> addImagesToPauta() async {
    setBroadcastFreeze(true);
    try {
      final pickedList = await _imagePicker.pickMultiImage();
      if (pickedList.isEmpty || _isDisposed) return;

      for (final file in pickedList) {
        _imgCounter++;
        final id = _uuid.v4();
        final savedPath = await _pautaStore.persistCueFile(
          file.path,
          'img_$id',
          isVideo: false,
        );
        if (_isDisposed) return;
        _mediaCues.add(
          MediaCueItem(
            id: id,
            label: 'IMG $_imgCounter',
            filePath: savedPath,
            type: MediaCueType.image,
            imagePlacement: ImageOverlayPlacement.fullscreenSlide,
          ),
        );
      }
      _showPautaPanel = true;
      _safeNotify();
      await _persistPauta();
    } catch (e) {
      _lastError = 'No se pudieron agregar imágenes: $e';
      _safeNotify();
    } finally {
      setBroadcastFreeze(false);
      refreshDirectorAudioRouting();
    }
  }

  /// Añade un video local MP4 a la pauta (listo para lanzar en 1 toque)
  Future<void> addVideoToPauta() async {
    setBroadcastFreeze(true);
    try {
      final picked = await _imagePicker.pickVideo(source: ImageSource.gallery);
      if (picked == null || _isDisposed) return;

      _vidCounter++;
      final id = _uuid.v4();
      final savedPath = await _pautaStore.persistCueFile(
        picked.path,
        'vid_$id',
        isVideo: true,
      );
      if (_isDisposed) return;
      _mediaCues.add(
        MediaCueItem(
          id: id,
          label: 'VID $_vidCounter',
          filePath: savedPath,
          type: MediaCueType.video,
        ),
      );
      _showPautaPanel = true;
      _safeNotify();
      await _persistPauta();
    } catch (e) {
      _lastError = 'No se pudo agregar el video: $e';
      _safeNotify();
    } finally {
      setBroadcastFreeze(false);
      refreshDirectorAudioRouting();
    }
  }

  /// Lanza al aire o quita un elemento de la Pauta con transición CUT / FADE
  Future<void> triggerMediaCue(String cueId) async {
    final idx = _mediaCues.indexWhere((c) => c.id == cueId);
    if (idx == -1) return;
    final cue = _mediaCues[idx];

    // 1. Si es Logo en esquina: alternar sin interrumpir video ni cámara
    if (cue.isCornerLogo) {
      if (_activeLogoCueId == cue.id) {
        _activeLogoCueId = null;
        if (_activeProgramCueId == null ||
            _findCueById(_activeProgramCueId)?.type != MediaCueType.image) {
          _imageOverlay = const ImageOverlayConfig();
        }
      } else {
        _activeLogoCueId = cue.id;
        _imageOverlay = ImageOverlayConfig(
          filePath: cue.filePath,
          isVisible: true,
          placement: cue.imagePlacement,
          sizeFactor: _imageOverlay.sizeFactor,
        );
      }
      _safeNotify();
      return;
    }

    // 2. Si ya estaba activo en pantalla completa -> apagarlo y volver a cámara con transición
    if (_activeProgramCueId == cue.id) {
      await _runWithTransition(() async {
        _activeProgramCueId = null;
        if (cue.type == MediaCueType.video) {
          await _disposeLocalVideo();
        } else {
          _restoreLogoOrClearImage();
        }
      });
      return;
    }

    // 3. Activar nueva Placa (Imagen pantalla completa) o Video en vivo con transición
    if (cue.type == MediaCueType.image) {
      await _runWithTransition(() async {
        _activeProgramCueId = cue.id;
        if (_localVideoController != null) {
          await _disposeLocalVideo();
        }
        _imageOverlay = ImageOverlayConfig(
          filePath: cue.filePath,
          isVisible: true,
          placement: ImageOverlayPlacement.fullscreenSlide,
          sizeFactor: _imageOverlay.sizeFactor,
        );
      });
    } else {
      await _playVideoFromPathWithTransition(cue.filePath, cueId: cue.id);
    }
  }

  /// Cambia una imagen de la pauta entre PLACA completa -> LOGO Der. -> LOGO Izq.
  void cycleCueImagePlacement(String cueId) {
    final idx = _mediaCues.indexWhere((c) => c.id == cueId);
    if (idx == -1) return;
    final cue = _mediaCues[idx];
    if (cue.type != MediaCueType.image) return;

    final nextPlacement = switch (cue.imagePlacement) {
      ImageOverlayPlacement.fullscreenSlide =>
        ImageOverlayPlacement.topRightLogo,
      ImageOverlayPlacement.topRightLogo => ImageOverlayPlacement.topLeftLogo,
      ImageOverlayPlacement.topLeftLogo =>
        ImageOverlayPlacement.fullscreenSlide,
    };

    final updated = cue.copyWith(imagePlacement: nextPlacement);
    _mediaCues[idx] = updated;

    // Actualizar en vivo si ese cue estaba al aire
    if (_activeProgramCueId == cueId || _activeLogoCueId == cueId) {
      if (updated.isCornerLogo) {
        if (_activeProgramCueId == cueId) _activeProgramCueId = null;
        _activeLogoCueId = cueId;
      } else {
        if (_activeLogoCueId == cueId) _activeLogoCueId = null;
        _activeProgramCueId = cueId;
      }
      _imageOverlay = _imageOverlay.copyWith(
        filePath: updated.filePath,
        isVisible: true,
        placement: updated.imagePlacement,
      );
    }
    _safeNotify();
    _persistPauta();
  }

  Future<void> removeMediaCue(String cueId) async {
    final idx = _mediaCues.indexWhere((c) => c.id == cueId);
    final removedPath = idx != -1 ? _mediaCues[idx].filePath : null;
    _mediaCues.removeWhere((c) => c.id == cueId);
    if (_activeProgramCueId == cueId) {
      _activeProgramCueId = null;
      _isPlayingLocalVideo = false;
      await _localVideoController?.pause();
      _restoreLogoOrClearImage();
    }
    if (_activeLogoCueId == cueId) {
      _activeLogoCueId = null;
      if (_activeProgramCueId == null) {
        _imageOverlay = const ImageOverlayConfig();
      }
    }
    _safeNotify();
    await _pautaStore.deletePersistedFile(removedPath);
    await _persistPauta();
  }

  void _restoreLogoOrClearImage() {
    final logoCue = _findCueById(_activeLogoCueId);
    if (logoCue != null) {
      _imageOverlay = ImageOverlayConfig(
        filePath: logoCue.filePath,
        isVisible: true,
        placement: logoCue.imagePlacement,
        sizeFactor: _imageOverlay.sizeFactor,
      );
    } else {
      _imageOverlay = const ImageOverlayConfig();
    }
  }

  MediaCueItem? _findCueById(String? id) {
    if (id == null) return null;
    for (final c in _mediaCues) {
      if (c.id == id) return c;
    }
    return null;
  }

  Future<void> _playVideoFromPathWithTransition(
    String path, {
    String? cueId,
  }) async {
    try {
      if (_loadedVideoPath != path || _localVideoController == null) {
        await _disposeLocalVideo();
        final controller = VideoPlayerController.file(
          File(path),
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
        await controller.initialize();
        if (_isDisposed) {
          await controller.dispose();
          return;
        }
        await controller.setLooping(_isLocalVideoLooping);
        await controller.setVolume(_isLocalVideoMuted ? 0.0 : 1.0);
        _localVideoController = controller;
        _loadedVideoPath = path;
      } else {
        await _localVideoController!.setLooping(_isLocalVideoLooping);
        await _localVideoController!.seekTo(Duration.zero);
      }

      await _runWithTransition(() async {
        _activeProgramCueId = cueId;
        _restoreLogoOrClearImage();
        _isPlayingLocalVideo = true;
        await _localVideoController!.play();
      });
    } catch (e) {
      _lastError = 'No se pudo reproducir el video: $e';
      _safeNotify();
    }
  }

  void toggleFillProgramFrame() {
    _fillProgramFrame = !_fillProgramFrame;
    _safeNotify();
  }

  void updateProgramCaptureRect(int left, int top, int right, int bottom) {
    _rtmpService.updateCaptureRect(
      left: left,
      top: top,
      right: right,
      bottom: bottom,
    );
  }

  // ---- TRANSMISIÓN RTMP / RTMPS (YOUTUBE LIVE / FACEBOOK LIVE — SOLO CUADRO EN VIVO) ----

  Future<void> startRtmpLive({
    required String rtmpUrl,
    required int bitrateKbps,
    required bool enterCleanMode,
  }) async {
    _lastError = null;
    try {
      _rtmpStatus = RtmpStreamStatus.connecting;
      _rtmpStatusMessage = 'Conectando transmisión limpia (solo cuadro EN VIVO)...';
      if (enterCleanMode) {
        _cleanBroadcastMode = true;
      }
      _safeNotify();
      _syncNativeAudioMixer();

      await _rtmpService.startStream(
        rtmpUrl: rtmpUrl,
        bitrateKbps: bitrateKbps,
        audioEnabled: true, // Usa el micrófono del dispositivo principal
      );
    } catch (e) {
      _rtmpStatus = RtmpStreamStatus.idle;
      _rtmpStatusMessage = null;
      _cleanBroadcastMode = false;
      _lastError = 'No se inició la transmisión: $e';
      _safeNotify();
    }
  }

  Future<void> stopRtmpLive() async {
    try {
      await _rtmpService.stopStream();
    } catch (_) {}
    _rtmpStatus = RtmpStreamStatus.idle;
    _rtmpStatusMessage = null;
    _rtmpBitrateKbps = null;
    _cleanBroadcastMode = false;
    _safeNotify();
  }

  void toggleCleanBroadcastMode() {
    _cleanBroadcastMode = !_cleanBroadcastMode;
    _safeNotify();
  }

  // ---- COMPATIBILIDAD DIÁLOGO MEDIA (IMAGEN ÚNICA / VIDEO ÚNICO) ----

  Future<void> pickOverlayImage() async {
    await addImagesToPauta();
    if (_mediaCues.isNotEmpty) {
      await triggerMediaCue(_mediaCues.last.id);
    }
  }

  void setImageOverlayVisible(bool visible) {
    _imageOverlay = _imageOverlay.copyWith(isVisible: visible);
    if (!visible) {
      _activeLogoCueId = null;
      if (_findCueById(_activeProgramCueId)?.type == MediaCueType.image) {
        _activeProgramCueId = null;
      }
    }
    _safeNotify();
  }

  void setImageOverlayPlacement(ImageOverlayPlacement placement) {
    _imageOverlay = _imageOverlay.copyWith(placement: placement);
    _safeNotify();
  }

  void setImageOverlaySize(double factor) {
    _imageOverlay = _imageOverlay.copyWith(sizeFactor: factor);
    _safeNotify();
  }

  void clearImageOverlay() {
    _activeLogoCueId = null;
    if (_findCueById(_activeProgramCueId)?.type == MediaCueType.image) {
      _activeProgramCueId = null;
    }
    _imageOverlay = const ImageOverlayConfig();
    _safeNotify();
  }

  Future<void> pickAndPlayVideo() async {
    await addVideoToPauta();
    if (_mediaCues.isNotEmpty && _mediaCues.last.type == MediaCueType.video) {
      await triggerMediaCue(_mediaCues.last.id);
    }
  }

  Future<void> toggleLocalVideoPlayPause() async {
    final vc = _localVideoController;
    if (vc == null || !vc.value.isInitialized) return;
    if (vc.value.isPlaying) {
      await vc.pause();
    } else {
      _isPlayingLocalVideo = true;
      await vc.play();
    }
    _safeNotify();
  }

  Future<void> restartLocalVideo() async {
    final vc = _localVideoController;
    if (vc == null || !vc.value.isInitialized) return;
    await vc.seekTo(Duration.zero);
    _isPlayingLocalVideo = true;
    await vc.play();
    _safeNotify();
  }

  Future<void> toggleLocalVideoLoop() async {
    _isLocalVideoLooping = !_isLocalVideoLooping;
    await _localVideoController?.setLooping(_isLocalVideoLooping);
    _safeNotify();
  }

  Future<void> toggleLocalVideoMute() async {
    _isLocalVideoMuted = !_isLocalVideoMuted;
    await _localVideoController?.setVolume(_isLocalVideoMuted ? 0.0 : 1.0);
    _safeNotify();
  }

  Future<void> stopLocalVideoAndReturnToCameras() async {
    await _runWithTransition(() async {
      if (_findCueById(_activeProgramCueId)?.type == MediaCueType.video) {
        _activeProgramCueId = null;
      }
      await _disposeLocalVideo();
    });
  }

  Future<void> _disposeLocalVideo() async {
    _isPlayingLocalVideo = false;
    _loadedVideoPath = null;
    final old = _localVideoController;
    _localVideoController = null;
    await old?.dispose();
  }

  // ---- SEÑALIZACIÓN Y WEBRTC MULTICÁMARA ----

  Future<void> _handleSignalingMessage(SignalingMessage msg) async {
    if (_isDisposed) return;
    switch (msg.type) {
      case 'register':
        await _registerCamera(
          msg.cameraId,
          (msg.payload['name'] as String?) ?? 'Cámara',
          quality: VideoQualityProfile.fromId(msg.payload['quality'] as String?),
          zoom: (msg.payload['zoom'] is num)
              ? (msg.payload['zoom'] as num).toDouble().clamp(1.0, 5.0)
              : 1.0,
        );
        break;

      case 'rename':
        final node = _findNodeById(msg.cameraId);
        final newName = (msg.payload['name'] as String?)?.trim();
        if (node != null && newName != null && newName.isNotEmpty) {
          node.name = newName;
          _safeNotify();
        }
        break;

      case 'device_state':
        final node = _findNodeById(msg.cameraId);
        if (node != null) {
          if (msg.payload.containsKey('isTorchOn')) {
            node.isTorchOn = msg.payload['isTorchOn'] == true;
          }
          if (msg.payload.containsKey('quality')) {
            node.quality =
                VideoQualityProfile.fromId(msg.payload['quality'] as String?);
          }
          if (msg.payload['zoom'] is num) {
            node.zoomLevel =
                (msg.payload['zoom'] as num).toDouble().clamp(1.0, 5.0);
          }
          _safeNotify();
        }
        break;

      case 'offer':
        await _handleOffer(msg);
        break;

      case 'ice_candidate':
        await _webrtc.addIceCandidate(msg.cameraId, msg.payload);
        break;
    }
  }

  Future<void> _registerCamera(
    String cameraId,
    String name, {
    VideoQualityProfile quality = VideoQualityProfile.hd720p,
    double zoom = 1.0,
  }) async {
    if (slots.any((s) => s?.id == cameraId)) return;

    final emptySlotIndex = slots.indexWhere((s) => s == null);
    if (emptySlotIndex == -1) {
      _signaling.sendToCamera(
        cameraId,
        SignalingMessage(
          type: 'error',
          cameraId: cameraId,
          payload: {'message': 'Máximo de 4 cámaras alcanzado'},
        ),
      );
      return;
    }

    final renderer = RTCVideoRenderer();
    await renderer.initialize();
    if (_isDisposed) {
      await renderer.dispose();
      return;
    }

    slots[emptySlotIndex] = CameraNode(
      id: cameraId,
      name: name,
      slotIndex: emptySlotIndex,
      renderer: renderer,
      status: CameraConnectionState.connecting,
      isAudioMuted: true,
      zoomLevel: zoom,
      quality: quality,
    );
    _safeNotify();
  }

  Future<void> _handleOffer(SignalingMessage msg) async {
    final cameraNode = _findNodeById(msg.cameraId);
    if (cameraNode == null) return;

    final answer = await _webrtc.handleCameraOffer(
      cameraId: msg.cameraId,
      sdp: msg.payload['sdp'] as String,
      sdpType: msg.payload['sdpType'] as String,
      onIceCandidate: (candidate) {
        _signaling.sendToCamera(
          msg.cameraId,
          SignalingMessage(
            type: 'ice_candidate',
            cameraId: msg.cameraId,
            payload: {
              'candidate': candidate.candidate,
              'sdpMid': candidate.sdpMid,
              'sdpMLineIndex': candidate.sdpMLineIndex,
            },
          ),
        );
      },
      onRemoteStream: (stream) {
        if (_isDisposed) return;
        cameraNode.stream = stream;
        cameraNode.renderer.srcObject = stream;
        cameraNode.status = CameraConnectionState.connected;

        if (_activeLiveCameraId == null) {
          selectLiveCamera(cameraNode.id);
        } else {
          if (_activeLiveCameraId == cameraNode.id) {
            programRenderer.srcObject = stream;
            _syncVirtualSetKeyer();
          } else {
            if (_secondaryCameraId == null || _secondaryCameraId == cameraNode.id) {
              _secondaryCameraId = cameraNode.id;
              secondaryRenderer.srcObject = stream;
            }
            if (_previewCameraId == null) {
              selectPreviewCamera(cameraNode.id);
            } else if (_previewCameraId == cameraNode.id) {
              previewRenderer.srcObject = stream;
            }
          }
          _syncAudioRouting();
        }
        // Restaurar AudioManager a MODE_NORMAL para que WebRTC no silencie la consola USB-C del Director
        refreshDirectorAudioRouting();
        Future.delayed(
          const Duration(milliseconds: 700),
          refreshDirectorAudioRouting,
        );
        _safeNotify();
      },
      onConnectionState: (state) {
        if (_isDisposed) return;
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
          _removeCamera(msg.cameraId);
        }
      },
    );

    _signaling.sendToCamera(
      msg.cameraId,
      SignalingMessage(
        type: 'answer',
        cameraId: msg.cameraId,
        payload: {'sdp': answer.sdp, 'sdpType': answer.type},
      ),
    );
  }

  Future<void> onSlotTapped(String cameraId) async {
    if (_studioMode) {
      selectPreviewCamera(cameraId);
    } else {
      await selectLiveCamera(cameraId);
    }
  }

  void selectPreviewCamera(String cameraId) {
    final node = _findNodeById(cameraId);
    if (node == null || node.stream == null) return;

    _previewCameraId = node.id;
    previewRenderer.srcObject = node.stream;
    _broadcastCurrentTally();
    _safeNotify();
  }

  Future<void> takePreviewToLive() async {
    final nextLive = previewCamera;
    if (nextLive == null || nextLive.stream == null) return;
    final previousLiveId = _activeLiveCameraId;

    await selectLiveCamera(nextLive.id);

    if (previousLiveId != null && previousLiveId != nextLive.id) {
      final prevNode = _findNodeById(previousLiveId);
      if (prevNode != null && prevNode.stream != null) {
        _previewCameraId = prevNode.id;
        previewRenderer.srcObject = prevNode.stream;
        _broadcastCurrentTally();
        _safeNotify();
      }
    }
  }

  /// Selecciona una cámara al Monitor EN VIVO (quita placas/videos con transición suave)
  Future<void> selectLiveCamera(String cameraId) async {
    final node = _findNodeById(cameraId);
    if (node == null || node.stream == null) return;

    final switchingFromMedia =
        _activeProgramCueId != null || _isPlayingLocalVideo;

    if (!switchingFromMedia &&
        _activeLiveCameraId == node.id &&
        programRenderer.srcObject == node.stream) {
      return;
    }

    await _runWithTransition(() async {
      _activeProgramCueId = null;
      if (_localVideoController != null) {
        // Libera el decodificador de hardware del video local para no saturar WebRTC + RTMP
        await _disposeLocalVideo();
      }
      _restoreLogoOrClearImage();

      final previousLiveId = _activeLiveCameraId;
      _activeLiveCameraId = node.id;
      programRenderer.srcObject = node.stream;

      // Si elegiste como principal la que era CAM B, intercambiamos automáticamente para no repetir cámara en PiP / 2 CAM
      if (_secondaryCameraId == node.id &&
          previousLiveId != null &&
          previousLiveId != node.id) {
        final prevNode = _findNodeById(previousLiveId);
        if (prevNode != null && prevNode.stream != null) {
          _secondaryCameraId = prevNode.id;
          secondaryRenderer.srcObject = prevNode.stream;
        }
      }
      _ensureSecondaryCamera();
      _syncAudioRouting();
      _broadcastCurrentTally();
      await _syncVirtualSetKeyer();

      if (_recorder.isRecording && node.stream != null) {
        try {
          await _recorder.switchRecordedStream(node.stream!);
        } catch (e) {
          _lastError = 'Error al continuar grabación: $e';
        }
      }
    });
  }

  void _broadcastCurrentTally() {
    _signaling.broadcastTally(
      _activeLiveCameraId,
      previewCameraId: _studioMode ? _previewCameraId : null,
    );
  }

  void toggleStudioMode() {
    _studioMode = !_studioMode;
    if (_studioMode && _previewCameraId == null) {
      final candidate = slots.firstWhere(
        (s) => s != null && s.stream != null && s.id != _activeLiveCameraId,
        orElse: () => activeLiveCamera,
      );
      if (candidate != null && candidate.stream != null) {
        _previewCameraId = candidate.id;
        previewRenderer.srcObject = candidate.stream;
      }
    }
    _broadcastCurrentTally();
    _safeNotify();
  }

  void toggleTelemetry() {
    _showTelemetry = !_showTelemetry;
    _safeNotify();
  }

  void _syncAudioRouting() {
    for (final slot in slots) {
      if (slot == null || slot.stream == null) continue;
      final shouldEnableAudio = isCameraAudioActive(slot);
      for (final track in slot.stream!.getAudioTracks()) {
        track.enabled = shouldEnableAudio;
      }
    }
    if (_audioMixMode == AudioMixMode.tabletOnly) {
      refreshDirectorAudioRouting();
    }
  }

  void cycleAudioMixMode() {
    switch (_audioMixMode) {
      case AudioMixMode.tabletOnly:
        _audioMixMode = AudioMixMode.afv;
        break;
      case AudioMixMode.afv:
        _audioMixMode = AudioMixMode.mix;
        break;
      case AudioMixMode.mix:
        _audioMixMode = AudioMixMode.tabletOnly;
        break;
    }
    _syncAudioRouting();
    _safeNotify();
  }

  void toggleCameraMute(String cameraId) {
    final node = _findNodeById(cameraId);
    if (node == null) return;
    node.isAudioMuted = !node.isAudioMuted;
    if (!node.isAudioMuted && _audioMixMode == AudioMixMode.tabletOnly) {
      _audioMixMode = AudioMixMode.mix;
    }
    _syncAudioRouting();
    _safeNotify();
  }

  void toggleTransitionMode() {
    _transitionMode = switch (_transitionMode) {
      TransitionMode.cut => TransitionMode.fade,
      TransitionMode.fade => TransitionMode.stinger,
      TransitionMode.stinger => TransitionMode.cut,
    };
    _safeNotify();
  }

  // ---- PLANOS MULTICÁMARA DE ESTUDIO: NORMAL | PiP | PANTALLA DIVIDIDA (2 CAM) ----

  void cycleProgramLayout() {
    final next = switch (_programLayout) {
      ProgramLayoutMode.single => ProgramLayoutMode.pipCorner,
      ProgramLayoutMode.pipCorner => ProgramLayoutMode.splitDual,
      ProgramLayoutMode.splitDual => ProgramLayoutMode.single,
    };
    setProgramLayout(next);
  }

  void setProgramLayout(ProgramLayoutMode mode) {
    _programLayout = mode;
    if (mode != ProgramLayoutMode.single) {
      _ensureSecondaryCamera();
    }
    _safeNotify();
  }

  void cyclePipCorner() {
    _pipCorner = switch (_pipCorner) {
      PipCorner.bottomRight => PipCorner.bottomLeft,
      PipCorner.bottomLeft => PipCorner.topLeft,
      PipCorner.topLeft => PipCorner.topRight,
      PipCorner.topRight => PipCorner.bottomRight,
    };
    _safeNotify();
  }

  /// Elige qué cámara va como CAM B en PiP o Pantalla Dividida (1 toque, sin cortar el vivo)
  void selectSecondaryCamera(String cameraId) {
    final node = _findNodeById(cameraId);
    if (node == null || node.stream == null) return;
    if (node.id == _activeLiveCameraId) {
      // Si tocas la misma cámara principal como B, busca otra distinta si existe
      final alt = slots.firstWhere(
        (s) => s != null && s.stream != null && s.id != _activeLiveCameraId,
        orElse: () => null,
      );
      if (alt != null) {
        _secondaryCameraId = alt.id;
        secondaryRenderer.srcObject = alt.stream;
      }
    } else {
      _secondaryCameraId = node.id;
      secondaryRenderer.srcObject = node.stream;
    }
    if (_programLayout == ProgramLayoutMode.single) {
      _programLayout = ProgramLayoutMode.splitDual;
    }
    _safeNotify();
  }

  void _ensureSecondaryCamera() {
    final current = _findNodeById(_secondaryCameraId);
    if (current != null &&
        current.stream != null &&
        current.id != _activeLiveCameraId) {
      if (secondaryRenderer.srcObject != current.stream) {
        secondaryRenderer.srcObject = current.stream;
      }
      return;
    }
    final candidate = slots.firstWhere(
      (s) => s != null && s.stream != null && s.id != _activeLiveCameraId,
      orElse: () => null,
    );
    if (candidate != null && candidate.stream != null) {
      _secondaryCameraId = candidate.id;
      secondaryRenderer.srcObject = candidate.stream;
    } else {
      _secondaryCameraId = null;
      secondaryRenderer.srcObject = null;
    }
  }

  void updateOverlay(OverlayConfig config) {
    _overlayConfig = config;
    _safeNotify();
  }

  /// Lanza, cambia o quita un Rótulo guardado en 1 toque sin teclado ni interrupciones
  void triggerLowerThirdPreset(String presetId) {
    final idx = _lowerThirdPresets.indexWhere((p) => p.id == presetId);
    if (idx == -1) return;
    final preset = _lowerThirdPresets[idx];

    if (_overlayConfig.isVisible && _overlayConfig.activePresetId == preset.id) {
      _overlayConfig = _overlayConfig.copyWith(isVisible: false);
    } else {
      _overlayConfig = OverlayConfig(
        isVisible: true,
        title: preset.title,
        subtitle: preset.subtitle,
        style: preset.style,
        activePresetId: preset.id,
      );
    }
    _safeNotify();
  }

  /// Guarda un Rótulo en el Banco Rápido (1 toque) de forma persistente
  Future<LowerThirdPreset?> saveLowerThirdPreset({
    required String title,
    required String subtitle,
    required LowerThirdStyle style,
    String? existingId,
  }) async {
    final cleanTitle = title.trim();
    final cleanSubtitle = subtitle.trim();
    if (cleanTitle.isEmpty) return null;

    final updated = List<LowerThirdPreset>.from(_lowerThirdPresets);
    LowerThirdPreset saved;

    final existingIdx = existingId == null
        ? -1
        : updated.indexWhere((p) => p.id == existingId);
    if (existingIdx != -1) {
      saved = updated[existingIdx].copyWith(
        title: cleanTitle,
        subtitle: cleanSubtitle,
        style: style,
      );
      updated[existingIdx] = saved;
    } else {
      saved = LowerThirdPreset(
        id: _uuid.v4(),
        title: cleanTitle,
        subtitle: cleanSubtitle,
        style: style,
      );
      updated.insert(0, saved);
    }

    _lowerThirdPresets = updated;
    if (_overlayConfig.isVisible && _overlayConfig.activePresetId == saved.id) {
      _overlayConfig = _overlayConfig.copyWith(
        title: saved.title,
        subtitle: saved.subtitle,
        style: saved.style,
      );
    }
    _safeNotify();
    await _presetStore.savePresets(_lowerThirdPresets);
    return saved;
  }

  Future<void> removeLowerThirdPreset(String presetId) async {
    _lowerThirdPresets =
        _lowerThirdPresets.where((p) => p.id != presetId).toList();
    if (_overlayConfig.activePresetId == presetId) {
      _overlayConfig = _overlayConfig.copyWith(
        isVisible: false,
        clearActivePresetId: true,
      );
    }
    _safeNotify();
    await _presetStore.savePresets(_lowerThirdPresets);
  }

  void remoteSwitchCamera(String cameraId) {
    _signaling.sendRemoteCommand(cameraId, 'switch_camera');
  }

  void remoteToggleTorch(String cameraId) {
    _signaling.sendRemoteCommand(cameraId, 'toggle_torch');
  }

  void remoteSetQuality(String cameraId, VideoQualityProfile profile) {
    _signaling.sendRemoteCommand(
      cameraId,
      'set_quality',
      params: {'quality': profile.id},
    );
  }

  /// Controla remotamente el zoom (1.0x a 5.0x) de cualquier cámara conectada
  void remoteSetZoom(String cameraId, double zoom) {
    final clamped = double.parse(zoom.clamp(1.0, 5.0).toStringAsFixed(1));
    final node = _findNodeById(cameraId);
    if (node != null) {
      node.zoomLevel = clamped;
      _safeNotify();
    }
    _signaling.sendRemoteCommand(
      cameraId,
      'set_zoom',
      params: {'zoom': clamped},
    );
  }

  void remoteStepZoom(String cameraId, double delta) {
    final node = _findNodeById(cameraId);
    if (node == null) return;
    remoteSetZoom(cameraId, node.zoomLevel + delta);
  }

  /// Inicia la grabación limpia de SOLO el cuadro EN VIVO directo a la Galería (Movies/NenoCam Studio)
  Future<void> startGalleryRecording({
    int width = 1280,
    int height = 720,
    int bitrateKbps = 4000,
    bool audioEnabled = true,
    bool enterCleanMode = false,
  }) async {
    _lastError = null;
    try {
      if (enterCleanMode) {
        _cleanBroadcastMode = true;
        _safeNotify();
      }
      _syncNativeAudioMixer();
      await _galleryRecorder.startRecording(
        width: width,
        height: height,
        bitrateKbps: bitrateKbps,
        audioEnabled: audioEnabled,
      );
    } catch (e) {
      _isGalleryRecording = false;
      _cleanBroadcastMode = false;
      _lastError = 'No se inició la grabación: $e';
      _safeNotify();
    }
  }

  /// Detiene la grabación activa y publica el MP4 en la Galería del dispositivo
  Future<void> stopGalleryRecording() async {
    if (_isGalleryRecording) {
      try {
        await _galleryRecorder.stopRecording();
      } catch (e) {
        _isGalleryRecording = false;
        _recordingTimer?.cancel();
        _recordingTimer = null;
        _cleanBroadcastMode = false;
        _lastError = 'Error al detener la grabación: $e';
        _safeNotify();
      }
      return;
    }

    if (_recorder.isRecording) {
      await toggleRecording();
    }
  }

  Future<List<String>?> toggleRecording() async {
    _lastError = null;

    if (_recorder.isRecording) {
      _recordingTimer?.cancel();
      _recordingTimer = null;
      _recordingDuration = Duration.zero;
      final files = await _recorder.stopSession();
      _safeNotify();
      return files;
    }

    final liveStream = activeLiveCamera?.stream;
    if (liveStream == null) {
      _lastError = 'Conecta al menos una cámara EN VIVO antes de grabar.';
      _safeNotify();
      return null;
    }

    try {
      await _recorder.startSession(liveStream);
      _recordingDuration = Duration.zero;
      _recordingTimer?.cancel();
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_isDisposed) return;
        _recordingDuration += const Duration(seconds: 1);
        _safeNotify();
      });
      _safeNotify();
    } catch (e) {
      _lastError = 'No se pudo iniciar la grabación: $e';
      _safeNotify();
    }
    return null;
  }

  Future<void> _removeCamera(String cameraId) async {
    final idx = slots.indexWhere((s) => s?.id == cameraId);
    if (idx == -1) return;

    final removed = slots[idx];
    slots[idx] = null;
    await _webrtc.removePeer(cameraId);
    await removed?.dispose();

    if (_previewCameraId == cameraId) {
      _previewCameraId = null;
      previewRenderer.srcObject = null;
    }

    if (_secondaryCameraId == cameraId) {
      _secondaryCameraId = null;
      secondaryRenderer.srcObject = null;
      _ensureSecondaryCamera();
    }

    if (_activeLiveCameraId == cameraId) {
      final fallback = slots.firstWhere(
        (s) => s != null && s.stream != null,
        orElse: () => null,
      );
      if (fallback != null) {
        await selectLiveCamera(fallback.id);
      } else {
        if (_recorder.isRecording) {
          await toggleRecording();
        }
        _activeLiveCameraId = null;
        programRenderer.srcObject = null;
        await _stopVirtualSetKeyer();
        _broadcastCurrentTally();
      }
    } else {
      _broadcastCurrentTally();
    }
    _safeNotify();
  }

  CameraNode? _findNodeById(String? id) {
    if (id == null) return null;
    for (final slot in slots) {
      if (slot?.id == id) return slot;
    }
    return null;
  }

  void _safeNotify() {
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _rtmpSub?.cancel();
    _galleryRecordSub?.cancel();
    if (isRtmpLive) {
      _rtmpService.stopStream();
    }
    if (_isGalleryRecording) {
      _galleryRecorder.stopRecording();
    }
    _disposeLocalVideo();
    _disposeVirtualSetVideo();
    _keyerRetryTimer?.cancel();
    _virtualSetKeyer.stopKeyer();
    _rtmpService.stopAudioTrack();
    for (final vc in _overlayVideoControllers.values) {
      vc.dispose();
    }
    _overlayVideoControllers.clear();
    _telemetryTimer?.cancel();
    _recordingTimer?.cancel();
    _countdownTimer?.cancel();
    _recorder.dispose();
    WakelockPlus.disable();
    _discovery.dispose();
    _signaling.stop();
    _webrtc.dispose();
    for (final slot in slots) {
      slot?.dispose();
    }
    programRenderer.srcObject = null;
    programRenderer.dispose();
    secondaryRenderer.srcObject = null;
    secondaryRenderer.dispose();
    previewRenderer.srcObject = null;
    previewRenderer.dispose();
    super.dispose();
  }
}
