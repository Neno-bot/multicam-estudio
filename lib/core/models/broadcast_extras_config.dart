import 'media_overlay_config.dart';
import 'overlay_config.dart';

/// Configuración de la Cuenta Regresiva animada de inicio ("INICIAMOS EN 05:00")
class CountdownConfig {
  final bool isVisible;
  final bool isRunning;
  final String headline;
  final int totalSeconds;
  final int remainingSeconds;
  final bool autoSwitchToCamera;
  final LowerThirdStyle style;

  const CountdownConfig({
    this.isVisible = false,
    this.isRunning = false,
    this.headline = 'INICIAMOS EN',
    this.totalSeconds = 300,
    this.remainingSeconds = 300,
    this.autoSwitchToCamera = true,
    this.style = LowerThirdStyle.classicRed,
  });

  String get clockLabel {
    final safe = remainingSeconds < 0 ? 0 : remainingSeconds;
    final mins = (safe ~/ 60).toString().padLeft(2, '0');
    final secs = (safe % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  double get progress {
    if (totalSeconds <= 0) return 0.0;
    return (remainingSeconds / totalSeconds).clamp(0.0, 1.0);
  }

  CountdownConfig copyWith({
    bool? isVisible,
    bool? isRunning,
    String? headline,
    int? totalSeconds,
    int? remainingSeconds,
    bool? autoSwitchToCamera,
    LowerThirdStyle? style,
  }) {
    return CountdownConfig(
      isVisible: isVisible ?? this.isVisible,
      isRunning: isRunning ?? this.isRunning,
      headline: headline ?? this.headline,
      totalSeconds: totalSeconds ?? this.totalSeconds,
      remainingSeconds: remainingSeconds ?? this.remainingSeconds,
      autoSwitchToCamera: autoSwitchToCamera ?? this.autoSwitchToCamera,
      style: style ?? this.style,
    );
  }
}

enum TickerSpeed {
  slow('Lento', 38.0),
  normal('Normal', 62.0),
  fast('Rápido', 94.0);

  final String label;
  final double pixelsPerSecond;

  const TickerSpeed(this.label, this.pixelsPerSecond);

  static TickerSpeed fromName(String? raw) {
    for (final s in TickerSpeed.values) {
      if (s.name == raw) return s;
    }
    return TickerSpeed.normal;
  }
}

class TickerMessageItem {
  final String id;
  final String text;
  final bool isEnabled;

  const TickerMessageItem({
    required this.id,
    required this.text,
    this.isEnabled = true,
  });

  TickerMessageItem copyWith({
    String? text,
    bool? isEnabled,
  }) {
    return TickerMessageItem(
      id: id,
      text: text ?? this.text,
      isEnabled: isEnabled ?? this.isEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'isEnabled': isEnabled,
      };

  factory TickerMessageItem.fromJson(Map<String, dynamic> json) {
    return TickerMessageItem(
      id: (json['id'] as String?) ?? '',
      text: (json['text'] as String?) ?? '',
      isEnabled: json['isEnabled'] != false,
    );
  }
}

/// Configuración del Cintillo Deslizante Inferior (Ticker estilo TV / Anuncios)
class TickerConfig {
  final bool isVisible;
  final String badgeLabel;
  final TickerSpeed speed;
  final LowerThirdStyle style;
  final List<TickerMessageItem> messages;

  const TickerConfig({
    this.isVisible = false,
    this.badgeLabel = 'EN VIVO',
    this.speed = TickerSpeed.normal,
    this.style = LowerThirdStyle.classicRed,
    this.messages = const [],
  });

  static List<TickerMessageItem> defaultMessages() => const [
        TickerMessageItem(
          id: 'tk_1',
          text: '¡Bienvenidos a nuestra transmisión en vivo! Comparte este enlace con tu familia y amigos.',
          isEnabled: true,
        ),
        TickerMessageItem(
          id: 'tk_2',
          text: 'Déjanos tu saludo o petición de oración en los comentarios.',
          isEnabled: true,
        ),
      ];

  String get combinedText {
    final enabled = messages
        .where((m) => m.isEnabled && m.text.trim().isNotEmpty)
        .map((m) => m.text.trim())
        .toList();
    return enabled.join('    •    ');
  }

  bool get hasActiveText => combinedText.isNotEmpty;

  TickerConfig copyWith({
    bool? isVisible,
    String? badgeLabel,
    TickerSpeed? speed,
    LowerThirdStyle? style,
    List<TickerMessageItem>? messages,
  }) {
    return TickerConfig(
      isVisible: isVisible ?? this.isVisible,
      badgeLabel: badgeLabel ?? this.badgeLabel,
      speed: speed ?? this.speed,
      style: style ?? this.style,
      messages: messages ?? this.messages,
    );
  }

  Map<String, dynamic> toJson() => {
        'badgeLabel': badgeLabel,
        'speed': speed.name,
        'style': style.id,
        'messages': messages.map((m) => m.toJson()).toList(),
      };

  factory TickerConfig.fromJson(Map<String, dynamic> json) {
    final rawMsgs = json['messages'];
    final parsedMsgs = <TickerMessageItem>[];
    if (rawMsgs is List) {
      for (final item in rawMsgs) {
        if (item is Map) {
          final m = TickerMessageItem.fromJson(Map<String, dynamic>.from(item));
          if (m.id.isNotEmpty && m.text.trim().isNotEmpty) {
            parsedMsgs.add(m);
          }
        }
      }
    }
    return TickerConfig(
      isVisible: false,
      badgeLabel: ((json['badgeLabel'] as String?)?.trim().isNotEmpty == true)
          ? (json['badgeLabel'] as String).trim()
          : 'EN VIVO',
      speed: TickerSpeed.fromName(json['speed'] as String?),
      style: LowerThirdStyle.fromId(json['style'] as String?),
      messages: parsedMsgs.isNotEmpty ? parsedMsgs : defaultMessages(),
    );
  }
}

/// Perfil RTMP guardado permanentemente (ej: "YouTube Iglesia", "Facebook Domingo")
class SavedRtmpProfile {
  final String id;
  final String name;
  final StreamPlatform platform;
  final String serverUrl;
  final String streamKey;
  final int bitrateKbps;

  const SavedRtmpProfile({
    required this.id,
    required this.name,
    required this.platform,
    required this.serverUrl,
    required this.streamKey,
    this.bitrateKbps = 2500,
  });

  SavedRtmpProfile copyWith({
    String? name,
    StreamPlatform? platform,
    String? serverUrl,
    String? streamKey,
    int? bitrateKbps,
  }) {
    return SavedRtmpProfile(
      id: id,
      name: name ?? this.name,
      platform: platform ?? this.platform,
      serverUrl: serverUrl ?? this.serverUrl,
      streamKey: streamKey ?? this.streamKey,
      bitrateKbps: bitrateKbps ?? this.bitrateKbps,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'platform': platform.name,
        'serverUrl': serverUrl,
        'streamKey': streamKey,
        'bitrateKbps': bitrateKbps,
      };

  factory SavedRtmpProfile.fromJson(Map<String, dynamic> json) {
    final rawPlat = json['platform'] as String?;
    StreamPlatform platform = StreamPlatform.facebook;
    for (final p in StreamPlatform.values) {
      if (p.name == rawPlat) {
        platform = p;
        break;
      }
    }
    return SavedRtmpProfile(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Canal',
      platform: platform,
      serverUrl: (json['serverUrl'] as String?) ?? '',
      streamKey: (json['streamKey'] as String?) ?? '',
      bitrateKbps: (json['bitrateKbps'] is num)
          ? (json['bitrateKbps'] as num).toInt().clamp(1000, 6000)
          : 2500,
    );
  }
}
