import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/models/broadcast_extras_config.dart';
import '../../core/models/overlay_config.dart';

class SavedBroadcastExtras {
  final TickerConfig ticker;
  final String countdownHeadline;
  final int countdownTotalSeconds;
  final LowerThirdStyle countdownStyle;
  final bool countdownAutoSwitch;

  const SavedBroadcastExtras({
    required this.ticker,
    this.countdownHeadline = 'INICIAMOS EN',
    this.countdownTotalSeconds = 300,
    this.countdownStyle = LowerThirdStyle.classicRed,
    this.countdownAutoSwitch = true,
  });
}

/// Guarda permanentemente los mensajes del Cintillo Deslizante (Ticker)
/// y las preferencias de la Cuenta Regresiva.
class BroadcastExtrasStore {
  static const String _fileName = 'nenocam_tv_extras.json';

  Future<File> _getStorageFile() async {
    final docs = await getApplicationDocumentsDirectory();
    return File('${docs.path}${Platform.pathSeparator}$_fileName');
  }

  Future<SavedBroadcastExtras> load() async {
    try {
      final file = await _getStorageFile();
      if (!await file.exists()) {
        return SavedBroadcastExtras(
          ticker: TickerConfig(messages: TickerConfig.defaultMessages()),
        );
      }
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return SavedBroadcastExtras(
          ticker: TickerConfig(messages: TickerConfig.defaultMessages()),
        );
      }
      final tickerMap = decoded['ticker'];
      final ticker = tickerMap is Map
          ? TickerConfig.fromJson(Map<String, dynamic>.from(tickerMap))
          : TickerConfig(messages: TickerConfig.defaultMessages());

      final rawHeadline = (decoded['countdownHeadline'] as String?)?.trim();
      final totalSecs = (decoded['countdownTotalSeconds'] is num)
          ? (decoded['countdownTotalSeconds'] as num).toInt().clamp(15, 3600)
          : 300;
      return SavedBroadcastExtras(
        ticker: ticker,
        countdownHeadline:
            (rawHeadline != null && rawHeadline.isNotEmpty)
                ? rawHeadline
                : 'INICIAMOS EN',
        countdownTotalSeconds: totalSecs,
        countdownStyle:
            LowerThirdStyle.fromId(decoded['countdownStyle'] as String?),
        countdownAutoSwitch: decoded['countdownAutoSwitch'] != false,
      );
    } catch (_) {
      return SavedBroadcastExtras(
        ticker: TickerConfig(messages: TickerConfig.defaultMessages()),
      );
    }
  }

  Future<void> save({
    required TickerConfig ticker,
    required CountdownConfig countdown,
  }) async {
    try {
      final file = await _getStorageFile();
      final payload = jsonEncode({
        'ticker': ticker.toJson(),
        'countdownHeadline': countdown.headline,
        'countdownTotalSeconds': countdown.totalSeconds,
        'countdownStyle': countdown.style.id,
        'countdownAutoSwitch': countdown.autoSwitchToCamera,
      });
      await file.writeAsString(payload, flush: true);
    } catch (_) {}
  }
}
