import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Diálogo privado para conectar teléfonos cámara en la red Wi-Fi local.
/// Solo incluye emparejamiento local (sin enlace público de descarga de la app).
class DirectorQrDialog extends StatelessWidget {
  final String hostIp;
  final int port;

  const DirectorQrDialog({
    super.key,
    required this.hostIp,
    required this.port,
  });

  String get _connectionUri => 'multicam://$hostIp:$port';

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final isCompactHeight = screen.height < 520;
    final dialogWidth =
        isCompactHeight ? (screen.width * 0.78).clamp(390.0, 520.0) : 360.0;
    final contentHeight =
        isCompactHeight ? (screen.height * 0.58).clamp(165.0, 225.0) : 290.0;

    return Dialog(
      backgroundColor: const Color(0xFF141923),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: SizedBox(
        width: dialogWidth,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.qr_code_2_rounded,
                    color: Color(0xFF3B82F6),
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Conectar Teléfono Cámara',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 30),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text(
                      'Cerrar',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: contentHeight,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    if (isCompactHeight) {
                      final qrSize =
                          (constraints.maxHeight - 24).clamp(115.0, 190.0);
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: QrImageView(
                              data: _connectionUri,
                              version: QrVersions.auto,
                              size: qrSize,
                              backgroundColor: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SelectableText(
                                    '$hostIp:$port',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'En el mismo Wi-Fi las cámaras se conectan solas. Si no, abre Modo Cámara en tu otro teléfono y escanea este QR privado.',
                                    style: TextStyle(
                                      color: Colors.grey.shade300,
                                      fontSize: 12,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    }

                    final qrSize =
                        (constraints.maxHeight - 105).clamp(135.0, 195.0);
                    return SingleChildScrollView(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: QrImageView(
                              data: _connectionUri,
                              version: QrVersions.auto,
                              size: qrSize,
                              backgroundColor: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 12),
                          SelectableText(
                            '$hostIp:$port',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.7,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'En el mismo Wi-Fi se conecta solo. Si no, escanea este QR desde Modo Cámara.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.grey.shade400,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
