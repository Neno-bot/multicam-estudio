import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:network_info_plus/network_info_plus.dart';

import '../../core/constants/network_constants.dart';

class DiscoveredDirector {
  final String host;
  final int port;
  final String name;

  const DiscoveredDirector({
    required this.host,
    required this.port,
    required this.name,
  });

  @override
  bool operator ==(Object other) =>
      other is DiscoveredDirector && other.host == host && other.port == port;

  @override
  int get hashCode => Object.hash(host, port);
}

/// Descubrimiento local universal para cualquier router Wi-Fi, Mesh o Hotspot:
/// 1. Selección inteligente de IPv4 Wi-Fi/Hotspot (ignora 4G/5G `rmnet` y VPN `tun`).
/// 2. Anuncio dual mDNS + UDP Broadcast global (`255.255.255.255`) Y dirigido por subred (`x.x.x.255`).
/// 3. Auto-detección de cambio de red Wi-Fi en caliente (actualiza IP y QR del Director sin reiniciar).
/// 4. Escaneo activo paralelo TCP `/24` en el puerto 8765 como respaldo automático si el router bloquea UDP/mDNS.
class LocalDiscoveryService {
  // Lado Director (Anunciante)
  BonsoirBroadcast? _mdnsBroadcast;
  RawDatagramSocket? _udpSenderSocket;
  Timer? _udpBroadcastTimer;
  Timer? _ipRefreshTimer;
  String _currentAdvertisedIp = '127.0.0.1';

  // Lado Cámara (Buscador)
  BonsoirDiscovery? _mdnsDiscovery;
  RawDatagramSocket? _udpListenerSocket;
  StreamSubscription? _mdnsSubscription;
  Timer? _subnetScanTimer;
  bool _isScanningSubnet = false;
  bool _discovering = false;

  final _directorFoundController =
      StreamController<DiscoveredDirector>.broadcast();
  Stream<DiscoveredDirector> get onDirectorFound =>
      _directorFoundController.stream;

  /// Determina si una IPv4 pertenece a una red LAN privada estándar (RFC1918)
  static bool isPrivateLanIpv4(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    if (a == null || b == null) return false;
    if (a == 192 && b == 168) return true;
    if (a == 10) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    return false;
  }

  static bool _isIgnoredInterfaceName(String name) {
    final n = name.toLowerCase();
    return n.startsWith('lo') ||
        n.startsWith('rmnet') ||
        n.startsWith('ccmni') ||
        n.startsWith('pdp') ||
        n.startsWith('seth') ||
        n.startsWith('v4-rmnet') ||
        n.startsWith('tun') ||
        n.startsWith('tap') ||
        n.startsWith('ppp') ||
        n.startsWith('wg') ||
        n.startsWith('tailscale') ||
        n.startsWith('dummy');
  }

  static int _interfacePriority(String name, String ip) {
    final n = name.toLowerCase();
    int score = isPrivateLanIpv4(ip) ? 100 : 10;
    if (n.startsWith('wlan') || n.startsWith('wifi') || n == 'en0') {
      score += 50;
    } else if (n.startsWith('swlan') ||
        n.startsWith('ap') ||
        n.startsWith('softap')) {
      score += 40;
    } else if (n.startsWith('eth') || n.startsWith('usb')) {
      score += 30;
    }
    return score;
  }

  /// Lista todas las IPv4 locales activas de Wi-Fi / Hotspot / Ethernet ordenadas por prioridad
  Future<List<String>> _listLocalWifiIpv4Addresses() async {
    final scored = <MapEntry<int, String>>[];

    try {
      final wifiIp = await NetworkInfo().getWifiIP();
      if (wifiIp != null &&
          wifiIp.isNotEmpty &&
          wifiIp != '0.0.0.0' &&
          wifiIp != '127.0.0.1') {
        scored.add(MapEntry(200, wifiIp));
      }
    } catch (_) {}

    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        if (_isIgnoredInterfaceName(iface.name)) continue;
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (addr.isLoopback || ip == '0.0.0.0' || ip.startsWith('169.254.')) {
            continue;
          }
          scored.add(MapEntry(_interfacePriority(iface.name, ip), ip));
        }
      }
    } catch (_) {}

    scored.sort((a, b) => b.key.compareTo(a.key));
    final unique = <String>[];
    for (final entry in scored) {
      if (!unique.contains(entry.value)) {
        unique.add(entry.value);
      }
    }
    return unique;
  }

  /// Obtiene la mejor IP Wi-Fi / Hotspot local actual del dispositivo (jamás toma 4G/VPN)
  Future<String> getLocalIpAddress() async {
    final candidates = await _listLocalWifiIpv4Addresses();
    if (candidates.isNotEmpty) return candidates.first;
    return '127.0.0.1';
  }

  static String? _subnetBroadcastFor(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return null;
    if (!isPrivateLanIpv4(ip)) return null;
    return '${parts[0]}.${parts[1]}.${parts[2]}.255';
  }

  /// DIRECTOR: Anuncia su presencia vía mDNS + UDP Broadcast global y de subred,
  /// y actualiza automáticamente la IP si el usuario cambia a otra red Wi-Fi.
  Future<String> startAdvertisingDirector({
    String directorName = NetworkConstants.mdnsServiceName,
    int signalingPort = NetworkConstants.signalingPort,
    void Function(String newIp)? onLocalIpChanged,
  }) async {
    await stop();
    _currentAdvertisedIp = await getLocalIpAddress();

    Future<void> startMdns() async {
      try {
        await _mdnsBroadcast?.stop();
      } catch (_) {}
      try {
        final service = BonsoirService(
          name: directorName,
          type: NetworkConstants.mdnsServiceType,
          port: signalingPort,
        );
        _mdnsBroadcast = BonsoirBroadcast(service: service);
        await _mdnsBroadcast!.ready;
        await _mdnsBroadcast!.start();
      } catch (_) {
        // Si mDNS está bloqueado por el router, siguen operando UDP y el escaneo TCP
      }
    }

    await startMdns();

    try {
      _udpSenderSocket =
          await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _udpSenderSocket!.broadcastEnabled = true;
    } catch (_) {}

    Future<void> sendBeacons() async {
      final socket = _udpSenderSocket;
      if (socket == null) return;
      final ips = await _listLocalWifiIpv4Addresses();
      final primaryIp = ips.isNotEmpty ? ips.first : _currentAdvertisedIp;

      final payload = utf8.encode(jsonEncode({
        'magic': NetworkConstants.discoveryMagic,
        'name': directorName,
        'host': primaryIp,
        'port': signalingPort,
      }));

      final targets = <String>{'255.255.255.255'};
      for (final ip in ips) {
        final bcast = _subnetBroadcastFor(ip);
        if (bcast != null) targets.add(bcast);
      }

      for (final target in targets) {
        try {
          socket.send(
            payload,
            InternetAddress(target),
            NetworkConstants.udpDiscoveryPort,
          );
        } catch (_) {}
      }
    }

    await sendBeacons();
    _udpBroadcastTimer = Timer.periodic(
      NetworkConstants.discoveryBroadcastInterval,
      (_) => sendBeacons(),
    );

    // Vigilar cambios de Wi-Fi cada 4s para actualizar IP, QR y mDNS automáticamente
    _ipRefreshTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
      final latestIp = await getLocalIpAddress();
      if (latestIp != '127.0.0.1' && latestIp != _currentAdvertisedIp) {
        _currentAdvertisedIp = latestIp;
        onLocalIpChanged?.call(latestIp);
        await startMdns();
        await sendBeacons();
      }
    });

    return _currentAdvertisedIp;
  }

  /// CÁMARA: Escucha mDNS + UDP Broadcast + escaneo activo TCP `/24` para conectar en CUALQUIER Wi-Fi
  Future<void> startDiscoveringDirector({
    int signalingPort = NetworkConstants.signalingPort,
  }) async {
    await stop();
    _discovering = true;

    // 1. Escucha mDNS
    try {
      _mdnsDiscovery = BonsoirDiscovery(type: NetworkConstants.mdnsServiceType);
      await _mdnsDiscovery!.ready;
      _mdnsSubscription = _mdnsDiscovery!.eventStream?.listen((event) {
        if (event.type == BonsoirDiscoveryEventType.discoveryServiceFound) {
          event.service?.resolve(_mdnsDiscovery!.serviceResolver);
        } else if (event.type ==
            BonsoirDiscoveryEventType.discoveryServiceResolved) {
          final resolved = event.service;
          if (resolved is ResolvedBonsoirService &&
              resolved.host != null &&
              !_directorFoundController.isClosed) {
            _directorFoundController.add(
              DiscoveredDirector(
                host: resolved.host!,
                port: resolved.port,
                name: resolved.name,
              ),
            );
          }
        }
      });
      await _mdnsDiscovery!.start();
    } catch (_) {}

    // 2. Escucha UDP Broadcast (soporta 255.255.255.255 y broadcast de subred)
    try {
      _udpListenerSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        NetworkConstants.udpDiscoveryPort,
        reuseAddress: true,
      );
      _udpListenerSocket!.broadcastEnabled = true;

      _udpListenerSocket!.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = _udpListenerSocket!.receive();
        if (datagram == null) return;

        try {
          final data =
              jsonDecode(utf8.decode(datagram.data)) as Map<String, dynamic>;
          if (data['magic'] == NetworkConstants.discoveryMagic &&
              !_directorFoundController.isClosed) {
            // Priorizar la IP real de origen del paquete si es privada (más fiable en redes con varias interfaces)
            final senderIp = datagram.address.address;
            final reportedIp = data['host'] as String?;
            final host = isPrivateLanIpv4(senderIp)
                ? senderIp
                : (reportedIp ?? senderIp);
            _directorFoundController.add(
              DiscoveredDirector(
                host: host,
                port: (data['port'] as int?) ?? signalingPort,
                name: (data['name'] as String?) ?? 'Director',
              ),
            );
          }
        } catch (_) {}
      });
    } catch (_) {}

    // 3. Respaldo universal: escaneo paralelo TCP en la subred Wi-Fi `/24` (funciona aunque el router bloquee UDP y mDNS)
    Future<void>.delayed(const Duration(milliseconds: 1800), () {
      if (_discovering) {
        _scanLocalSubnetsForDirector(signalingPort);
      }
    });
    _subnetScanTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (_discovering) {
        _scanLocalSubnetsForDirector(signalingPort);
      }
    });
  }

  Future<void> _scanLocalSubnetsForDirector(int port) async {
    if (_isScanningSubnet || !_discovering) return;
    _isScanningSubnet = true;
    try {
      final myIps = await _listLocalWifiIpv4Addresses();
      final scannedPrefixes = <String>{};

      for (final myIp in myIps) {
        if (!_discovering) break;
        if (!isPrivateLanIpv4(myIp)) continue;
        final parts = myIp.split('.');
        if (parts.length != 4) continue;
        final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
        if (!scannedPrefixes.add(prefix)) continue;

        final myLastOctet = int.tryParse(parts[3]) ?? -1;
        // Ordenar candidatos más probables primero (.1..50, .100..150, luego el resto)
        final octets = <int>[];
        for (int i = 1; i <= 254; i++) {
          if (i != myLastOctet) octets.add(i);
        }

        const batchSize = 32;
        for (int start = 0; start < octets.length && _discovering; start += batchSize) {
          final end = (start + batchSize < octets.length)
              ? start + batchSize
              : octets.length;
          final batch = octets.sublist(start, end);
          final found = await Future.wait(
            batch.map((o) => _probeDirectorHttp('$prefix.$o', port)),
          );
          for (final director in found) {
            if (director != null &&
                _discovering &&
                !_directorFoundController.isClosed) {
              _directorFoundController.add(director);
              return;
            }
          }
        }
      }
    } catch (_) {
    } finally {
      _isScanningSubnet = false;
    }
  }

  Future<DiscoveredDirector?> _probeDirectorHttp(String ip, int port) async {
    HttpClient? client;
    try {
      // Primero verificar apertura TCP ultra rápida (~280 ms)
      final raw = await Socket.connect(
        ip,
        port,
        timeout: const Duration(milliseconds: 280),
      );
      await raw.close();

      // Confirmar que responde el servidor de señalización de NenoCam Studio
      client = HttpClient()
        ..connectionTimeout = const Duration(milliseconds: 500);
      final req = await client
          .getUrl(Uri.parse('http://$ip:$port/'))
          .timeout(const Duration(milliseconds: 600));
      final resp = await req.close().timeout(const Duration(milliseconds: 600));
      final body = await utf8.decodeStream(resp).timeout(
            const Duration(milliseconds: 600),
          );

      if (body.contains(NetworkConstants.discoveryMagic) ||
          body.contains('MultiCam Director Signaling Server OK')) {
        String name = 'Director ($ip)';
        try {
          final json = jsonDecode(body);
          if (json is Map && json['name'] is String) {
            name = json['name'] as String;
          }
        } catch (_) {}
        return DiscoveredDirector(host: ip, port: port, name: name);
      }
    } catch (_) {
    } finally {
      client?.close(force: true);
    }
    return null;
  }

  Future<void> stop() async {
    _discovering = false;
    _udpBroadcastTimer?.cancel();
    _udpBroadcastTimer = null;

    _ipRefreshTimer?.cancel();
    _ipRefreshTimer = null;

    _subnetScanTimer?.cancel();
    _subnetScanTimer = null;

    _udpSenderSocket?.close();
    _udpSenderSocket = null;

    _udpListenerSocket?.close();
    _udpListenerSocket = null;

    await _mdnsSubscription?.cancel();
    _mdnsSubscription = null;

    try {
      await _mdnsBroadcast?.stop();
    } catch (_) {}
    _mdnsBroadcast = null;

    try {
      await _mdnsDiscovery?.stop();
    } catch (_) {}
    _mdnsDiscovery = null;
  }

  Future<void> dispose() async {
    await stop();
    if (!_directorFoundController.isClosed) {
      await _directorFoundController.close();
    }
  }
}
