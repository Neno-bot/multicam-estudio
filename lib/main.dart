import 'package:flutter/material.dart';

import 'core/constants/app_constants.dart';
import 'features/mode_selection/mode_selection_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Límite equilibrado de caché de imágenes en RAM (96 MB / 60 imágenes):
  // cambios instantáneos entre placas/overlays sin saturar la memoria ni trabar la Tablet.
  PaintingBinding.instance.imageCache.maximumSize = 60;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 96 << 20;
  runApp(const MultiCamStudioApp());
}

class MultiCamStudioApp extends StatelessWidget {
  const MultiCamStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B0E14),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFEF4444),
          brightness: Brightness.dark,
        ),
      ),
      home: const ModeSelectionScreen(),
    );
  }
}
