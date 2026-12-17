import 'package:flutter_test/flutter_test.dart';
import 'package:multicam_studio/core/models/audio_mixer_config.dart';
import 'package:multicam_studio/core/models/broadcast_extras_config.dart';
import 'package:multicam_studio/core/models/media_cue_item.dart';
import 'package:multicam_studio/core/models/virtual_set_config.dart';
import 'package:multicam_studio/core/models/media_overlay_config.dart';
import 'package:multicam_studio/core/models/overlay_config.dart';
import 'package:multicam_studio/core/models/overlay_layer_item.dart';
import 'package:multicam_studio/core/models/signaling_message.dart';
import 'package:multicam_studio/core/models/stream_stats.dart';
import 'package:multicam_studio/core/models/video_filter_config.dart';
import 'package:multicam_studio/core/models/video_quality_profile.dart';
import 'package:multicam_studio/services/discovery/local_discovery_service.dart';
import 'package:multicam_studio/services/update/update_check_service.dart';

void main() {
  group('SignalingMessage', () {
    test('serializa y deserializa correctamente mensajes JSON', () {
      const original = SignalingMessage(
        type: 'command',
        cameraId: 'cam-01',
        payload: {'action': 'set_quality', 'quality': '1080p'},
      );

      final decoded = SignalingMessage.fromJsonString(original.toJsonString());
      expect(decoded.type, 'command');
      expect(decoded.cameraId, 'cam-01');
      expect(decoded.payload['action'], 'set_quality');
      expect(decoded.payload['quality'], '1080p');
    });
  });

  group('VideoQualityProfile', () {
    test('resuelve perfiles conocidos y aplica fallback 1080p Full HD', () {
      expect(VideoQualityProfile.fromId('480p'), VideoQualityProfile.sd480p);
      expect(VideoQualityProfile.fromId('720p'), VideoQualityProfile.hd720p);
      expect(VideoQualityProfile.fromId('1080p'), VideoQualityProfile.fhd1080p);
      expect(
        VideoQualityProfile.fromId('unknown'),
        VideoQualityProfile.fhd1080p,
      );
      expect(VideoQualityProfile.fromId(null), VideoQualityProfile.fhd1080p);
    });
  });

  group('StreamStats', () {
    test('calcula salud de señal y formato legible', () {
      const goodStats = StreamStats(
        width: 1280,
        height: 720,
        fps: 30,
        bitrateKbps: 2450,
        rttMs: 14,
      );
      expect(goodStats.health, SignalHealth.good);
      expect(goodStats.bitrateLabel, '2.5 Mbps');
      expect(goodStats.compactSummary, '720p • 30fps • 2.5 Mbps • 14ms');

      const poorStats = StreamStats(
        width: 1280,
        height: 720,
        fps: 10,
        bitrateKbps: 420,
        rttMs: 240,
      );
      expect(poorStats.health, SignalHealth.poor);
      expect(poorStats.bitrateLabel, '420 kbps');
    });
  });

  group('OverlayConfig & LowerThirdPreset', () {
    test('copyWith conserva campos no modificados y soporta estilos', () {
      const base = OverlayConfig(
        isVisible: false,
        title: 'Conferencia',
        subtitle: 'Sala A',
        style: LowerThirdStyle.ministryGold,
        activePresetId: 'p1',
      );
      final live = base.copyWith(isVisible: true);
      expect(live.isVisible, true);
      expect(live.title, 'Conferencia');
      expect(live.subtitle, 'Sala A');
      expect(live.style, LowerThirdStyle.ministryGold);
      expect(live.activePresetId, 'p1');
      expect(live.copyWith(clearActivePresetId: true).activePresetId, isNull);
    });

    test('serializa y deserializa presets de 1 toque', () {
      const preset = LowerThirdPreset(
        id: 'p-alabanza',
        title: 'Alabanza',
        subtitle: 'En Vivo',
        style: LowerThirdStyle.broadcastBlue,
      );
      final restored = LowerThirdPreset.fromJson(preset.toJson());
      expect(restored.id, 'p-alabanza');
      expect(restored.title, 'Alabanza');
      expect(restored.subtitle, 'En Vivo');
      expect(restored.style, LowerThirdStyle.broadcastBlue);
      expect(LowerThirdStyle.fromId('invalido'), LowerThirdStyle.classicRed);
    });
  });

  group('UpdateCheckService', () {
    test('detecta versiones más nuevas correctamente', () {
      expect(
        UpdateCheckService.extractVersion('NenoCam Studio v1.3 (Nueva)'),
        '1.3',
      );
      expect(UpdateCheckService.isVersionNewer('1.3', '1.2.0'), true);
      expect(UpdateCheckService.isVersionNewer('1.2.0', '1.2.0'), false);
      expect(UpdateCheckService.isVersionNewer('1.1.9', '1.2.0'), false);
    });

    test('prioriza NenoCam-Studio-arm64.apk sobre archivos heredados', () {
      final url = UpdateCheckService.selectBestArm64AssetUrl([
        {
          'name': 'MultiCam-Studio-arm64.apk',
          'browser_download_url': 'https://example.com/old-arm64.apk',
        },
        {
          'name': 'NenoCam-Studio-arm64.apk',
          'browser_download_url': 'https://example.com/nenocam-arm64.apk',
        },
      ]);
      expect(url, 'https://example.com/nenocam-arm64.apk');
    });
  });

  group('MediaCueItem', () {
    test('distingue placa pantalla completa vs logo en esquina', () {
      const slide = MediaCueItem(
        id: '1',
        label: 'IMG 1',
        filePath: '/tmp/a.png',
        type: MediaCueType.image,
      );
      expect(slide.isCornerLogo, false);

      final logo = slide.copyWith(
        imagePlacement: ImageOverlayPlacement.topRightLogo,
      );
      expect(logo.isCornerLogo, true);
    });
  });

  group('OverlayLayerItem & WatermarkConfig', () {
    test('detecta formatos con transparencia y conserva propiedades en copyWith', () {
      expect(OverlayMediaFormat.fromPath('/tmp/cintillo.png'),
          OverlayMediaFormat.png);
      expect(OverlayMediaFormat.fromPath('/tmp/animado.GIF'),
          OverlayMediaFormat.gif);
      expect(OverlayMediaFormat.fromPath('/tmp/banner.webp'),
          OverlayMediaFormat.webp);
      expect(OverlayMediaFormat.fromPath('/tmp/alerta.webm'),
          OverlayMediaFormat.webm);
      expect(OverlayMediaFormat.webm.isVideo, true);

      const item = OverlayLayerItem(
        id: 'ov-1',
        name: 'Cintillo Alerta',
        filePath: '/tmp/cintillo.png',
        format: OverlayMediaFormat.png,
      );
      final live = item.copyWith(isActive: true, opacity: 0.85);
      expect(live.isActive, true);
      expect(live.opacity, 0.85);
      expect(live.name, 'Cintillo Alerta');

      const wm = WatermarkConfig(filePath: '/tmp/logo.png', isVisible: true);
      expect(wm.hasImage, true);
      expect(wm.corner, WatermarkCorner.topRight);
      expect(wm.copyWith(clearFile: true).hasImage, false);

      // Serialización permanente de Capas + Marca de Agua
      final restoredItem = OverlayLayerItem.fromJson(live.toJson());
      expect(restoredItem.id, 'ov-1');
      expect(restoredItem.name, 'Cintillo Alerta');
      expect(restoredItem.opacity, 0.85);
      expect(restoredItem.isActive, false);

      final restoredWm = WatermarkConfig.fromJson(wm.toJson());
      expect(restoredWm.filePath, '/tmp/logo.png');
      expect(restoredWm.isVisible, true);
      expect(restoredWm.corner, WatermarkCorner.topRight);

      // Modos de plano multicámara y Stinger
      expect(ProgramLayoutMode.pipCorner.label, 'PiP');
      expect(ProgramLayoutMode.splitDual.label, '2 CAM');
      expect(TransitionMode.stinger.label, 'LOGO');
    });
  });

  group('BroadcastExtras & Permanent Pauta / RTMP Profiles', () {
    test('formatea cuenta regresiva y serializa Ticker + Perfil RTMP + MediaCueItem', () {
      const cd = CountdownConfig(totalSeconds: 300, remainingSeconds: 125);
      expect(cd.clockLabel, '02:05');
      expect(cd.progress, closeTo(125 / 300, 0.001));

      final tk = TickerConfig(
        badgeLabel: 'AVISO',
        speed: TickerSpeed.fast,
        style: LowerThirdStyle.ministryGold,
        messages: const [
          TickerMessageItem(id: 'm1', text: 'Mensaje 1', isEnabled: true),
          TickerMessageItem(id: 'm2', text: 'Oculto', isEnabled: false),
          TickerMessageItem(id: 'm3', text: 'Mensaje 2', isEnabled: true),
        ],
      );
      expect(tk.combinedText, 'Mensaje 1    •    Mensaje 2');
      final restoredTk = TickerConfig.fromJson(tk.toJson());
      expect(restoredTk.badgeLabel, 'AVISO');
      expect(restoredTk.speed, TickerSpeed.fast);
      expect(restoredTk.messages.length, 3);

      const prof = SavedRtmpProfile(
        id: 'yt-1',
        name: 'YouTube Iglesia',
        platform: StreamPlatform.youtube,
        serverUrl: 'rtmp://a.rtmp.youtube.com/live2',
        streamKey: 'abcd-1234',
        bitrateKbps: 4000,
      );
      final restoredProf = SavedRtmpProfile.fromJson(prof.toJson());
      expect(restoredProf.name, 'YouTube Iglesia');
      expect(restoredProf.platform, StreamPlatform.youtube);
      expect(restoredProf.streamKey, 'abcd-1234');
      expect(restoredProf.bitrateKbps, 4000);

      const cue = MediaCueItem(
        id: 'c-1',
        label: 'IMG 1',
        filePath: '/tmp/slide.png',
        type: MediaCueType.image,
        imagePlacement: ImageOverlayPlacement.topLeftLogo,
      );
      final restoredCue = MediaCueItem.fromJson(cue.toJson());
      expect(restoredCue.id, 'c-1');
      expect(restoredCue.imagePlacement, ImageOverlayPlacement.topLeftLogo);
    });
  });

  group('AudioMixer & VirtualSet3D', () {
    test('mantiene bypass por defecto y serializa pistas de audio y escenarios 3D', () {
      const mixer = AudioMixerConfig();
      expect(mixer.isEnabled, false);
      expect(mixer.autoDucking, true);
      expect(mixer.autoAudioSync, true);
      expect(mixer.audioSyncDelayMs, 310);
      expect(mixer.noiseGateEnabled, false);

      const track = AudioTrackItem(
        id: 't1',
        name: 'Adoración Instrumental',
        filePath: '/tmp/pad.mp3',
      );
      final restoredTrack = AudioTrackItem.fromJson(track.toJson());
      expect(restoredTrack.id, 't1');
      expect(restoredTrack.name, 'Adoración Instrumental');

      const vset = VirtualSetConfig();
      expect(vset.isEnabled, false);
      expect(vset.builtInSet, BuiltInVirtualSet.news);
      expect(vset.cameraMode, VirtualSetCameraMode.personAi);
      expect(vset.cameraMode.usesKeyer, true);
      expect(vset.zoomLevel, 1.0);
      expect(vset.personScale, 1.0);
      expect(vset.desk, VirtualStudioDesk.none);
      expect(vset.desk.hasDesk, false);
      expect(vset.lightWrapEnabled, false);
      expect(vset.performanceMode, VirtualSetPerformanceMode.auto);
      expect(vset.hdSharpenEnabled, true);
      expect(VirtualStudioDesk.values.length, 5);
      expect(VideoQualityProfile.fhd1080p.minBitrateKbps, greaterThanOrEqualTo(3000));
      expect(VideoQualityProfile.fhd1080p.maxBitrateKbps, greaterThanOrEqualTo(9000));
      expect(LocalDiscoveryService.isPrivateLanIpv4('192.168.1.45'), true);
      expect(LocalDiscoveryService.isPrivateLanIpv4('10.0.0.12'), true);
      expect(LocalDiscoveryService.isPrivateLanIpv4('172.20.10.3'), true);
      expect(LocalDiscoveryService.isPrivateLanIpv4('100.64.0.1'), false);
      expect(BuiltInVirtualSet.values.length, 5);
      for (final s in BuiltInVirtualSet.values) {
        expect(s.assetPath.startsWith('assets/virtual_sets/set_'), true);
        expect(s.baseScale, greaterThanOrEqualTo(1.45));
      }

      const customSet = CustomVirtualSetItem(
        id: 's1',
        name: 'Estudio Principal',
        filePath: '/tmp/set.mp4',
        isVideo: true,
      );
      final restoredSet = CustomVirtualSetItem.fromJson(customSet.toJson());
      expect(restoredSet.id, 's1');
      expect(restoredSet.isVideo, true);

      const vf = VideoFilterConfig();
      expect(vf.isActive, false);
      expect(vf.buildColorMatrix().length, 20);
      final warm = vf.copyWith(preset: VideoFilterPreset.warmSkin, warmth: 0.12);
      expect(warm.isActive, true);
      expect(warm.buildColorMatrix().length, 20);
      expect(vf.copyWith(warmth: -0.10).isActive, true);
    });
  });
}
