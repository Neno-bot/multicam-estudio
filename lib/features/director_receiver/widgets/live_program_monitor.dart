import 'dart:io';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:video_player/video_player.dart';

import '../../../core/models/broadcast_extras_config.dart';
import '../../../core/models/camera_node.dart';
import '../../../core/models/media_overlay_config.dart';
import '../../../core/models/overlay_config.dart';
import '../../../core/models/overlay_layer_item.dart';
import '../../../core/models/stream_stats.dart';
import '../../../core/models/video_filter_config.dart';
import '../../../core/models/virtual_set_config.dart';
import 'broadcast_ticker_bar.dart';
import 'virtual_set_stage.dart';

typedef CaptureRectCallback = void Function(
  int left,
  int top,
  int right,
  int bottom,
);

/// Monitor Principal EN VIVO (PGM):
/// - La barra técnica (EN VIVO, CAM, REC, STREAM, telemetría, LLENAR/AJUSTAR) vive ARRIBA
///   fuera del cuadro rojo, de modo que DENTRO del cuadro rojo solo existe video limpio.
/// - El motor nativo captura EXCLUSIVAMENTE el interior del cuadro rojo (16:9 completo,
///   sin bordes negros, sin botones del Director y sin notificaciones del teléfono).
class LiveProgramMonitor extends StatefulWidget {
  final RTCVideoRenderer programRenderer;
  final RTCVideoRenderer? secondaryRenderer;
  final CameraNode? activeCamera;
  final CameraNode? secondaryCamera;
  final ProgramLayoutMode programLayout;
  final PipCorner pipCorner;
  final bool isFadingTransition;
  final bool isStingerTransition;
  final OverlayConfig overlayConfig;
  final CountdownConfig countdownConfig;
  final TickerConfig tickerConfig;
  final VirtualSetConfig virtualSetConfig;
  final CustomVirtualSetItem? activeCustomVirtualSet;
  final VideoPlayerController? virtualSetVideoController;
  final int? virtualSetKeyedTextureId;
  final double virtualSetKeyedAspectRatio;
  final VideoFilterConfig videoFilterConfig;
  final ImageOverlayConfig imageOverlay;
  final List<OverlayLayerItem> overlayLayers;
  final VideoPlayerController? Function(String overlayId)?
      overlayVideoControllerFor;
  final WatermarkConfig watermarkConfig;
  final VideoPlayerController? localVideoController;
  final bool isPlayingLocalVideo;
  final bool isRecording;
  final Duration recordingDuration;
  final bool isRtmpLive;
  final String? rtmpBitrateKbps;
  final bool showTelemetry;
  final bool fillFrame;
  final VoidCallback? onToggleFillFrame;
  final VoidCallback? onCyclePipCorner;
  final ValueChanged<double>? onActiveCameraZoomDelta;
  final CaptureRectCallback? onCaptureRectChanged;
  final bool cleanMode;

  const LiveProgramMonitor({
    super.key,
    required this.programRenderer,
    required this.activeCamera,
    required this.isFadingTransition,
    required this.overlayConfig,
    required this.imageOverlay,
    required this.localVideoController,
    required this.isPlayingLocalVideo,
    required this.isRecording,
    required this.recordingDuration,
    required this.isRtmpLive,
    required this.rtmpBitrateKbps,
    required this.showTelemetry,
    this.secondaryRenderer,
    this.secondaryCamera,
    this.programLayout = ProgramLayoutMode.single,
    this.pipCorner = PipCorner.bottomRight,
    this.isStingerTransition = false,
    this.countdownConfig = const CountdownConfig(),
    this.tickerConfig = const TickerConfig(),
    this.virtualSetConfig = const VirtualSetConfig(),
    this.activeCustomVirtualSet,
    this.virtualSetVideoController,
    this.virtualSetKeyedTextureId,
    this.virtualSetKeyedAspectRatio = 16 / 9,
    this.videoFilterConfig = const VideoFilterConfig(),
    this.overlayLayers = const [],
    this.overlayVideoControllerFor,
    this.watermarkConfig = const WatermarkConfig(),
    this.fillFrame = true,
    this.onToggleFillFrame,
    this.onCyclePipCorner,
    this.onActiveCameraZoomDelta,
    this.onCaptureRectChanged,
    this.cleanMode = false,
  });

  @override
  State<LiveProgramMonitor> createState() => _LiveProgramMonitorState();
}

class _LiveProgramMonitorState extends State<LiveProgramMonitor> {
  final GlobalKey _canvasKey = GlobalKey();
  int _lastL = -1;
  int _lastT = -1;
  int _lastR = -1;
  int _lastB = -1;
  Size? _lastScreenSize;
  Size? _lastCanvasSize;
  bool? _lastCleanMode;
  bool _rectReportScheduled = false;

  void _scheduleRectReportIfNeeded(BuildContext context, {Size? canvasSize}) {
    if (widget.onCaptureRectChanged == null || _rectReportScheduled) return;
    final screen = MediaQuery.sizeOf(context);
    final layoutChanged = _lastL < 0 ||
        _lastScreenSize != screen ||
        _lastCleanMode != widget.cleanMode ||
        (canvasSize != null && _lastCanvasSize != canvasSize);
    if (!layoutChanged) return;

    _lastScreenSize = screen;
    _lastCleanMode = widget.cleanMode;
    if (canvasSize != null) _lastCanvasSize = canvasSize;
    _rectReportScheduled = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _rectReportScheduled = false;
      if (!mounted) return;
      final ctx = _canvasKey.currentContext;
      if (ctx == null) return;
      final renderObj = ctx.findRenderObject();
      if (renderObj is! RenderBox || !renderObj.hasSize) return;

      final topLeft = renderObj.localToGlobal(Offset.zero);
      final size = renderObj.size;
      if (size.width < 16 || size.height < 16) return;

      final dpr = MediaQuery.devicePixelRatioOf(ctx);
      final l = (topLeft.dx * dpr).round();
      final t = (topLeft.dy * dpr).round();
      final r = ((topLeft.dx + size.width) * dpr).round();
      final b = ((topLeft.dy + size.height) * dpr).round();

      if (l != _lastL || t != _lastT || r != _lastR || b != _lastB) {
        _lastL = l;
        _lastT = t;
        _lastR = r;
        _lastB = b;
        widget.onCaptureRectChanged!(l, t, r, b);
      }
    });
  }

  String _formatDuration(Duration d) {
    final hours = d.inHours.toString().padLeft(2, '0');
    final minutes = (d.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$hours:$minutes:$seconds';
  }

  Color _healthColor(SignalHealth health) {
    switch (health) {
      case SignalHealth.good:
        return const Color(0xFF22C55E);
      case SignalHealth.fair:
        return const Color(0xFFF59E0B);
      case SignalHealth.poor:
        return const Color(0xFFEF4444);
    }
  }

  @override
  Widget build(BuildContext context) {
    _scheduleRectReportIfNeeded(context);

    final hasCameraFeed =
        widget.activeCamera != null && widget.activeCamera!.stream != null;
    final hasSecondaryCameraFeed = widget.secondaryRenderer != null &&
        widget.secondaryCamera != null &&
        widget.secondaryCamera!.stream != null;
    final hasVideoFeed = widget.isPlayingLocalVideo &&
        widget.localVideoController != null &&
        widget.localVideoController!.value.isInitialized;
    final hasFullscreenImage = widget.imageOverlay.isVisible &&
        widget.imageOverlay.hasImage &&
        widget.imageOverlay.placement == ImageOverlayPlacement.fullscreenSlide;
    final hasCornerLogo = widget.imageOverlay.isVisible &&
        widget.imageOverlay.hasImage &&
        widget.imageOverlay.placement != ImageOverlayPlacement.fullscreenSlide;
    final hasFullscreenMedia = hasFullscreenImage || hasVideoFeed;
    final hasAnyLiveFeed = hasCameraFeed ||
        hasSecondaryCameraFeed ||
        hasVideoFeed ||
        hasFullscreenImage ||
        widget.virtualSetConfig.isEnabled;
    final stats = widget.activeCamera?.stats;

    // Determinar qué va en la ventanita PiP (si el modo PiP está activo):
    // - Si hay diapositiva o video en grande -> la cámara del predicador va en la esquina PiP.
    // - Si no hay media -> la cámara secundaria (CAM B) va en la esquina PiP.
    final RTCVideoRenderer? pipRenderer =
        widget.programLayout == ProgramLayoutMode.pipCorner
            ? (hasFullscreenMedia
                ? (hasCameraFeed ? widget.programRenderer : null)
                : (hasSecondaryCameraFeed ? widget.secondaryRenderer : null))
            : null;
    final bool useSplitDual =
        widget.programLayout == ProgramLayoutMode.splitDual &&
            ((hasFullscreenMedia && hasCameraFeed) ||
                (!hasFullscreenMedia && hasCameraFeed && hasSecondaryCameraFeed));

    final pureCanvas = Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius:
            widget.cleanMode ? BorderRadius.zero : BorderRadius.circular(10),
        border: widget.cleanMode
            ? null
            : Border.all(
                color:
                    hasAnyLiveFeed ? const Color(0xFFEF4444) : Colors.white12,
                width: hasAnyLiveFeed ? 2.5 : 1,
              ),
      ),
      clipBehavior: Clip.antiAlias,
      child: KeyedSubtree(
        key: _canvasKey,
        child: LayoutBuilder(
          builder: (context, constraints) {
            _scheduleRectReportIfNeeded(context, canvasSize: constraints.biggest);
            final cw = constraints.maxWidth;
            final logoWidth =
                (cw * widget.imageOverlay.sizeFactor).clamp(64.0, 260.0);
            final watermarkWidth =
                (cw * widget.watermarkConfig.scale).clamp(48.0, 280.0);
            final ltTitleSize = (cw * 0.032).clamp(9.0, 18.0);
            final ltSubtitleSize = (cw * 0.022).clamp(7.0, 12.5);
            final ltPadH = (cw * 0.022).clamp(6.0, 13.0);
            final ltPadV = (cw * 0.013).clamp(3.5, 7.5);
            final ltMargin = (cw * 0.028).clamp(6.0, 15.0);
            final ltBarW = (cw * 0.008).clamp(2.5, 4.5);
            final pipW = (cw * 0.27).clamp(76.0, 250.0);
            final pipMargin = (cw * 0.026).clamp(6.0, 16.0);
            final showTicker = widget.tickerConfig.isVisible &&
                widget.tickerConfig.hasActiveText;
            final tickerH =
                showTicker ? BroadcastTickerBar.barHeightFor(cw) : 0.0;

            Widget buildFullscreenImageWidget() => Container(
                  color: Colors.black,
                  alignment: Alignment.center,
                  child: Image.file(
                    File(widget.imageOverlay.filePath!),
                    width: double.infinity,
                    height: double.infinity,
                    cacheWidth: 1280,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                    fit: widget.fillFrame ? BoxFit.cover : BoxFit.contain,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                );

            Widget buildPrimaryLiveContent() {
              if (useSplitDual) {
                return Row(
                  children: [
                    Expanded(
                      flex: hasFullscreenMedia ? 58 : 50,
                      child: hasFullscreenImage
                          ? buildFullscreenImageWidget()
                          : hasVideoFeed
                              ? _buildVideoLayer(widget.localVideoController!)
                              : RTCVideoView(
                                  widget.programRenderer,
                                  filterQuality: FilterQuality.medium,
                                  objectFit: RTCVideoViewObjectFit
                                      .RTCVideoViewObjectFitCover,
                                ),
                    ),
                    Container(
                      width: 2.0,
                      color: Colors.white.withAlpha(110),
                    ),
                    Expanded(
                      flex: hasFullscreenMedia ? 42 : 50,
                      child: RTCVideoView(
                        hasFullscreenMedia
                            ? widget.programRenderer
                            : widget.secondaryRenderer!,
                        filterQuality: FilterQuality.medium,
                        objectFit:
                            RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                      ),
                    ),
                  ],
                );
              }
              if (hasFullscreenImage) return buildFullscreenImageWidget();
              if (hasVideoFeed) {
                return _buildVideoLayer(widget.localVideoController!);
              }
              if (hasCameraFeed) {
                return RTCVideoView(
                  widget.programRenderer,
                  key: const ValueKey('pgm-rtc-view'),
                  filterQuality: FilterQuality.medium,
                  objectFit: widget.fillFrame
                      ? RTCVideoViewObjectFit.RTCVideoViewObjectFitCover
                      : RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
                );
              }
              return const SizedBox.shrink();
            }

            final hasRealVisualFeed =
                hasCameraFeed || hasVideoFeed || hasFullscreenImage;
            final isPureCameraFeed =
                hasCameraFeed && !hasFullscreenImage && !hasVideoFeed && !useSplitDual;

            final Widget baseVisualLayer = widget.virtualSetConfig.isEnabled
                ? VirtualSetStage(
                    config: widget.virtualSetConfig,
                    customSet: widget.activeCustomVirtualSet,
                    customVideoController: widget.virtualSetVideoController,
                    hasLiveFeed: hasRealVisualFeed,
                    isCameraFeed: isPureCameraFeed,
                    keyedTextureId: widget.virtualSetKeyedTextureId,
                    keyedAspectRatio: widget.virtualSetKeyedAspectRatio,
                    liveFeedChild:
                        hasRealVisualFeed ? buildPrimaryLiveContent() : null,
                  )
                : hasRealVisualFeed
                    ? buildPrimaryLiveContent()
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.live_tv_rounded,
                            size: 46,
                            color: Colors.grey.shade700,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'ESPERANDO SEÑAL DE CÁMARAS EN LA RED WI-FI',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.grey.shade500,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.9,
                            ),
                          ),
                        ],
                      );

            return Stack(
              fit: StackFit.expand,
              children: [
                // === NIVEL 1 (BASE): Escenario 3D o Cámara/Video + Filtro de color GPU ===
                if (widget.videoFilterConfig.isActive)
                  ColorFiltered(
                    colorFilter: ColorFilter.matrix(
                      widget.videoFilterConfig.buildColorMatrix(),
                    ),
                    child: baseVisualLayer,
                  )
                else
                  baseVisualLayer,

                // === VENTANA PICTURE-IN-PICTURE (PiP) EN ESQUINA (16:9 CON BORDE LIMPIO) ===
                if (pipRenderer != null)
                  Positioned(
                    top: (widget.pipCorner == PipCorner.topLeft ||
                            widget.pipCorner == PipCorner.topRight)
                        ? pipMargin
                        : null,
                    bottom: (widget.pipCorner == PipCorner.bottomLeft ||
                            widget.pipCorner == PipCorner.bottomRight)
                        ? pipMargin + tickerH
                        : null,
                    left: (widget.pipCorner == PipCorner.topLeft ||
                            widget.pipCorner == PipCorner.bottomLeft)
                        ? pipMargin
                        : null,
                    right: (widget.pipCorner == PipCorner.topRight ||
                            widget.pipCorner == PipCorner.bottomRight)
                        ? pipMargin
                        : null,
                    child: IgnorePointer(
                      child: Container(
                        width: pipW,
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Colors.white.withAlpha(200),
                            width: 1.8,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(180),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: RTCVideoView(
                            pipRenderer,
                            filterQuality: FilterQuality.medium,
                            objectFit: RTCVideoViewObjectFit
                                .RTCVideoViewObjectFitCover,
                          ),
                        ),
                      ),
                    ),
                  ),

                // Cortina FADE del Nivel Base (Capas DSK y Marca de Agua quedan firmes encima)
                IgnorePointer(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 160),
                    opacity: widget.isFadingTransition ? 1.0 : 0.0,
                    child: Container(color: Colors.black),
                  ),
                ),

                // === NIVEL 2 (MEDIO — DOWNSTREAM KEYER): Solo decodifica capas activas (0 RAM cuando están OFF) ===
                ...widget.overlayLayers.map((layer) {
                  final vc = layer.format.isVideo && layer.isActive
                      ? widget.overlayVideoControllerFor?.call(layer.id)
                      : null;
                  final canRender = layer.isActive &&
                      (!layer.format.isVideo ||
                          (vc != null && vc.value.isInitialized));

                  return IgnorePointer(
                    key: ValueKey('dsk_${layer.id}'),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: !canRender
                          ? const SizedBox.shrink()
                          : Opacity(
                              key: ValueKey('dsk_on_${layer.id}'),
                              opacity: layer.opacity,
                              child: Align(
                                alignment: layer.position.alignment,
                                child: layer.format.isVideo
                                    ? AspectRatio(
                                        aspectRatio: vc!.value.aspectRatio > 0
                                            ? vc.value.aspectRatio
                                            : 16 / 9,
                                        child: VideoPlayer(vc),
                                      )
                                    : Image.file(
                                        File(layer.filePath),
                                        cacheWidth:
                                            layer.format == OverlayMediaFormat.gif
                                                ? null
                                                : 1280,
                                        filterQuality: FilterQuality.medium,
                                        fit: BoxFit.contain,
                                        gaplessPlayback: true,
                                        errorBuilder: (_, __, ___) =>
                                            const SizedBox.shrink(),
                                      ),
                              ),
                            ),
                    ),
                  );
                }),

                // Logo de esquina rápido desde Pauta (compatibilidad)
                if (hasCornerLogo)
                  Positioned(
                    top: 14,
                    right: widget.imageOverlay.placement ==
                            ImageOverlayPlacement.topRightLogo
                        ? 14
                        : null,
                    left: widget.imageOverlay.placement ==
                            ImageOverlayPlacement.topLeftLogo
                        ? 14
                        : null,
                    child: IgnorePointer(
                      child: SizedBox(
                        width: logoWidth,
                        child: Image.file(
                          File(widget.imageOverlay.filePath!),
                          cacheWidth: 512,
                          filterQuality: FilterQuality.medium,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),

                // Rótulo de texto Lower Third compacto, proporcional y con estilos de TV (Nivel Medio)
                Positioned(
                  left: ltMargin,
                  bottom: ltMargin + tickerH,
                  child: IgnorePointer(
                    child: AnimatedSlide(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      offset: widget.overlayConfig.isVisible
                          ? Offset.zero
                          : const Offset(-0.25, 0),
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 220),
                        opacity: widget.overlayConfig.isVisible ? 1.0 : 0.0,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            constraints: BoxConstraints(maxWidth: cw * 0.60),
                            decoration: _lowerThirdDecoration(
                              widget.overlayConfig.style,
                              ltBarW,
                            ),
                            padding: EdgeInsets.symmetric(
                              horizontal: ltPadH,
                              vertical: ltPadV,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.overlayConfig.title.isNotEmpty)
                                  Text(
                                    widget.overlayConfig.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: ltTitleSize,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                      height: 1.15,
                                    ),
                                  ),
                                if (widget.overlayConfig.subtitle.isNotEmpty) ...[
                                  const SizedBox(height: 1),
                                  Text(
                                    widget.overlayConfig.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: ltSubtitleSize,
                                      color: widget.overlayConfig.style ==
                                              LowerThirdStyle.ministryGold
                                          ? const Color(0xFFFDE68A)
                                          : Colors.grey.shade300,
                                      fontWeight: FontWeight.w500,
                                      height: 1.15,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // === NIVEL 3 (SUPERIOR): Marca de Agua / Logo fija con opacidad y escala ===
                if (widget.watermarkConfig.hasImage)
                  Positioned(
                    top: (widget.watermarkConfig.corner ==
                                WatermarkCorner.topRight ||
                            widget.watermarkConfig.corner ==
                                WatermarkCorner.topLeft)
                        ? 14.0
                        : null,
                    bottom: (widget.watermarkConfig.corner ==
                                WatermarkCorner.bottomRight ||
                            widget.watermarkConfig.corner ==
                                WatermarkCorner.bottomLeft)
                        ? 14.0
                        : null,
                    right: (widget.watermarkConfig.corner ==
                                WatermarkCorner.topRight ||
                            widget.watermarkConfig.corner ==
                                WatermarkCorner.bottomRight)
                        ? 14.0
                        : null,
                    left: (widget.watermarkConfig.corner ==
                                WatermarkCorner.topLeft ||
                            widget.watermarkConfig.corner ==
                                WatermarkCorner.bottomLeft)
                        ? 14.0
                        : null,
                    child: IgnorePointer(
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeInOut,
                        opacity: widget.watermarkConfig.isVisible
                            ? widget.watermarkConfig.opacity
                            : 0.0,
                        child: SizedBox(
                          width: watermarkWidth,
                          child: Image.file(
                            File(widget.watermarkConfig.filePath!),
                            cacheWidth: 512,
                            filterQuality: FilterQuality.medium,
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                            errorBuilder: (_, __, ___) =>
                                const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  ),

                // === CUENTA REGRESIVA ANIMADA DE INICIO ("INICIAMOS EN 05:00") ===
                if (widget.countdownConfig.isVisible)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: _CountdownBroadcastCard(
                          config: widget.countdownConfig,
                          canvasWidth: cw,
                        ),
                      ),
                    ),
                  ),

                // === CINTILLO DESLIZANTE INFERIOR (TICKER ESTILO TV) ===
                if (showTicker)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: BroadcastTickerBar(
                      config: widget.tickerConfig,
                      canvasWidth: cw,
                    ),
                  ),

                // === TRANSICIÓN STINGER CON TU LOGO (BARRIDO DE TV) ===
                IgnorePointer(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeInOutCubic,
                    opacity: widget.isStingerTransition ? 1.0 : 0.0,
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFF070B14),
                            Color(0xFF132038),
                            Color(0xFF070B14),
                          ],
                        ),
                      ),
                      child: Center(
                        child: AnimatedScale(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutBack,
                          scale: widget.isStingerTransition ? 1.0 : 0.65,
                          child: widget.watermarkConfig.hasImage
                              ? Container(
                                  constraints: BoxConstraints(
                                    maxWidth: cw * 0.42,
                                    maxHeight: cw * 0.26,
                                  ),
                                  decoration: BoxDecoration(
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(0xFF3B82F6)
                                            .withAlpha(85),
                                        blurRadius: 28,
                                        spreadRadius: 4,
                                      ),
                                    ],
                                  ),
                                  child: Image.file(
                                    File(widget.watermarkConfig.filePath!),
                                    cacheWidth: 512,
                                    fit: BoxFit.contain,
                                    gaplessPlayback: true,
                                    errorBuilder: (_, __, ___) =>
                                        const SizedBox.shrink(),
                                  ),
                                )
                              : Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withAlpha(18),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: const Color(0xFF3B82F6)
                                          .withAlpha(180),
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.live_tv_rounded,
                                        color: Color(0xFF60A5FA),
                                        size: 22,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'EN VIVO',
                                        style: TextStyle(
                                          fontSize: (cw * 0.042)
                                              .clamp(12.0, 24.0),
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 2.0,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );

    // Marco exacto 16:9 (1920x1080 / 1280x720) para que imágenes, videos, cámaras y capas
    // salgan sin recortes, sin deformación y 100% fieles al encuadre final de YouTube/Facebook/Galería.
    final framed16x9Canvas = Container(
      width: double.infinity,
      color: const Color(0xFF070A0F),
      alignment: Alignment.center,
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: pureCanvas,
      ),
    );

    if (widget.cleanMode) {
      return framed16x9Canvas;
    }

    // En Modo Director: barra técnica delgada FUERA del cuadro rojo (arriba)
    // para que la grabación y transmisión salgan 100% limpias sin ningún badge encima.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 22,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: hasAnyLiveFeed
                      ? const Color(0xFFEF4444)
                      : Colors.grey.shade800,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.circle, size: 7, color: Colors.white),
                    const SizedBox(width: 4),
                    Text(
                      hasFullscreenImage
                          ? 'PLACA EN VIVO'
                          : hasVideoFeed
                              ? 'VIDEO EN VIVO'
                              : hasCameraFeed
                                  ? 'EN VIVO (PGM)'
                                  : 'SIN SEÑAL',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 9.5,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (hasCameraFeed && !hasVideoFeed && !hasFullscreenImage) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'CAM ${widget.activeCamera!.slotIndex + 1} • ${widget.activeCamera!.name}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Colors.white70,
                    ),
                  ),
                ),
              ] else
                const Spacer(),
              if (hasCameraFeed && !hasVideoFeed && !hasFullscreenImage)
                const Spacer(),
              if (widget.isRtmpLive)
                Container(
                  margin: const EdgeInsets.only(right: 5),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    widget.rtmpBitrateKbps != null
                        ? 'LIVE ${widget.rtmpBitrateKbps!}k'
                        : 'LIVE',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 9,
                    ),
                  ),
                ),
              if (widget.isRecording)
                Container(
                  margin: const EdgeInsets.only(right: 5),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF97316).withAlpha(45),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: const Color(0xFFF97316)),
                  ),
                  child: Text(
                    '● REC ${_formatDuration(widget.recordingDuration)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 9,
                      color: Color(0xFFFDBA74),
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              if (widget.showTelemetry &&
                  hasCameraFeed &&
                  !hasVideoFeed &&
                  stats != null) ...[
                Icon(
                  Icons.signal_cellular_alt_rounded,
                  size: 12,
                  color: _healthColor(stats.health),
                ),
                const SizedBox(width: 3),
                Text(
                  stats.compactSummary,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white60,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (widget.onActiveCameraZoomDelta != null &&
                  hasCameraFeed &&
                  !hasVideoFeed &&
                  !hasFullscreenImage) ...[
                Container(
                  margin: const EdgeInsets.only(right: 5),
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: Colors.white10,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        onTap: () => widget.onActiveCameraZoomDelta!(-0.5),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          child: Icon(Icons.remove_rounded, size: 12),
                        ),
                      ),
                      Text(
                        '${widget.activeCamera!.zoomLevel.toStringAsFixed(1)}x',
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF4ADE80),
                        ),
                      ),
                      InkWell(
                        onTap: () => widget.onActiveCameraZoomDelta!(0.5),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          child: Icon(Icons.add_rounded, size: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (widget.programLayout == ProgramLayoutMode.pipCorner &&
                  widget.onCyclePipCorner != null) ...[
                InkWell(
                  onTap: widget.onCyclePipCorner,
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    margin: const EdgeInsets.only(right: 5),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF06B6D4).withAlpha(42),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: const Color(0xFF06B6D4).withAlpha(150),
                      ),
                    ),
                    child: Text(
                      'PiP: ${widget.pipCorner.label}',
                      style: const TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF67E8F9),
                      ),
                    ),
                  ),
                ),
              ],
              if (widget.onToggleFillFrame != null)
                InkWell(
                  onTap: widget.onToggleFillFrame,
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white10,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      widget.fillFrame ? 'LLENAR' : 'AJUSTAR',
                      style: const TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF60A5FA),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 3),
        Expanded(child: framed16x9Canvas),
      ],
    );
  }

  BoxDecoration _lowerThirdDecoration(LowerThirdStyle style, double barW) {
    switch (style) {
      case LowerThirdStyle.classicRed:
        return BoxDecoration(
          color: const Color(0xFF0F172A).withAlpha(225),
          border: Border(
            left: BorderSide(color: const Color(0xFFEF4444), width: barW),
          ),
        );
      case LowerThirdStyle.broadcastBlue:
        return BoxDecoration(
          gradient: LinearGradient(
            colors: [
              const Color(0xFF0B1936).withAlpha(235),
              const Color(0xFF1E3A8A).withAlpha(210),
            ],
          ),
          border: Border(
            left: BorderSide(color: const Color(0xFF60A5FA), width: barW),
          ),
        );
      case LowerThirdStyle.ministryGold:
        return BoxDecoration(
          gradient: LinearGradient(
            colors: [
              const Color(0xFF14110B).withAlpha(235),
              const Color(0xFF2B2111).withAlpha(215),
            ],
          ),
          border: Border(
            left: BorderSide(color: const Color(0xFFF59E0B), width: barW),
          ),
        );
      case LowerThirdStyle.minimalGlass:
        return BoxDecoration(
          color: const Color(0xFF090D16).withAlpha(182),
          border: Border(
            left: BorderSide(color: Colors.white, width: barW),
          ),
        );
    }
  }

  Widget _buildVideoLayer(VideoPlayerController vc) {
    final aspect = vc.value.aspectRatio > 0 ? vc.value.aspectRatio : 16 / 9;
    if (widget.fillFrame) {
      return ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: aspect * 100,
            height: 100,
            child: VideoPlayer(vc),
          ),
        ),
      );
    }
    return Center(
      child: AspectRatio(
        aspectRatio: aspect,
        child: VideoPlayer(vc),
      ),
    );
  }
}

class _CountdownBroadcastCard extends StatelessWidget {
  final CountdownConfig config;
  final double canvasWidth;

  const _CountdownBroadcastCard({
    required this.config,
    required this.canvasWidth,
  });

  List<Color> _accentGradient(LowerThirdStyle style) {
    switch (style) {
      case LowerThirdStyle.classicRed:
        return const [Color(0xFFEF4444), Color(0xFFF43F5E)];
      case LowerThirdStyle.broadcastBlue:
        return const [Color(0xFF3B82F6), Color(0xFF06B6D4)];
      case LowerThirdStyle.ministryGold:
        return const [Color(0xFFF59E0B), Color(0xFFFDE047)];
      case LowerThirdStyle.minimalGlass:
        return const [Color(0xFFFFFFFF), Color(0xFFCBD5E1)];
    }
  }

  Color _accentColor(LowerThirdStyle style) => _accentGradient(style).first;

  Color _accentGlow(LowerThirdStyle style) => _accentGradient(style).last;

  @override
  Widget build(BuildContext context) {
    final accent = _accentColor(config.style);
    final glow = _accentGlow(config.style);
    final grad = _accentGradient(config.style);

    final safe = config.remainingSeconds < 0 ? 0 : config.remainingSeconds;
    final minsStr = (safe ~/ 60).toString().padLeft(2, '0');
    final secsStr = (safe % 60).toString().padLeft(2, '0');
    final colonBright = !config.isRunning || (safe % 2 == 0);

    final digitSize = (canvasWidth * 0.088).clamp(22.0, 56.0);
    final headlineSize = (canvasWidth * 0.021).clamp(7.5, 13.5);
    final unitSize = (canvasWidth * 0.015).clamp(6.0, 9.5);
    final padH = (canvasWidth * 0.036).clamp(12.0, 26.0);
    final padV = (canvasWidth * 0.024).clamp(8.0, 18.0);
    final tileW = (canvasWidth * 0.145).clamp(44.0, 96.0);
    final tileH = (canvasWidth * 0.125).clamp(38.0, 84.0);
    final barW = tileW * 2 + (canvasWidth * 0.045).clamp(14.0, 28.0);
    final barH = (canvasWidth * 0.0085).clamp(3.0, 5.5);

    Widget buildDigitTile(String digits, String unit, {required bool animate}) {
      final textWidget = Text(
        digits,
        key: ValueKey('${unit}_$digits'),
        style: TextStyle(
          fontSize: digitSize,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.2,
          color: Colors.white,
          height: 1.0,
          fontFeatures: const [FontFeature.tabularFigures()],
          shadows: [
            Shadow(
              color: glow.withAlpha(110),
              blurRadius: 12,
            ),
          ],
        ),
      );

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: tileW,
            height: tileH,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFF1D263A).withAlpha(235),
                  const Color(0xFF0D1322).withAlpha(245),
                ],
              ),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: Colors.white.withAlpha(36),
                width: 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withAlpha(130),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Brillo superior sutil estilo cristal
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: tileH * 0.45,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withAlpha(22),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
                // Línea central sutil estilo reloj flip moderno
                Positioned(
                  left: 0,
                  right: 0,
                  child: Container(
                    height: 1,
                    color: Colors.black.withAlpha(90),
                  ),
                ),
                animate
                    ? AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: ScaleTransition(
                            scale: Tween<double>(begin: 0.92, end: 1.0)
                                .animate(anim),
                            child: child,
                          ),
                        ),
                        child: textWidget,
                      )
                    : textWidget,
              ],
            ),
          ),
          const SizedBox(height: 3),
          Text(
            unit,
            style: TextStyle(
              fontSize: unitSize,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.3,
              color: Colors.white.withAlpha(165),
            ),
          ),
        ],
      );
    }

    return RepaintBoundary(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              const Color(0xFF0A0F1D).withAlpha(232),
              const Color(0xFF111827).withAlpha(224),
              const Color(0xFF080C17).withAlpha(238),
            ],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: accent.withAlpha(155),
            width: 1.4,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(195),
              blurRadius: 26,
              offset: const Offset(0, 10),
            ),
            BoxShadow(
              color: glow.withAlpha(55),
              blurRadius: 24,
              spreadRadius: -2,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Cápsula superior moderna con degradado suave y punto luminoso
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: (canvasWidth * 0.024).clamp(8.0, 16.0),
                vertical: (canvasWidth * 0.007).clamp(2.5, 5.0),
              ),
              decoration: BoxDecoration(
                color: accent.withAlpha(38),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: accent.withAlpha(135),
                  width: 1.0,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: (headlineSize * 0.52).clamp(5.0, 8.0),
                    height: (headlineSize * 0.52).clamp(5.0, 8.0),
                    decoration: BoxDecoration(
                      color: colonBright ? glow : accent.withAlpha(120),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: glow.withAlpha(160),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    config.headline.toUpperCase(),
                    style: TextStyle(
                      fontSize: headlineSize,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.8,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: (canvasWidth * 0.018).clamp(6.0, 12.0)),

            // Reloj moderno dividido en tarjetas de cristal (MIN : SEG)
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                buildDigitTile(minsStr, 'MIN', animate: false),
                Padding(
                  padding: EdgeInsets.only(
                    left: (canvasWidth * 0.012).clamp(4.0, 8.0),
                    right: (canvasWidth * 0.012).clamp(4.0, 8.0),
                    top: tileH * 0.24,
                  ),
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 280),
                    opacity: colonBright ? 1.0 : 0.35,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: (digitSize * 0.14).clamp(4.0, 7.5),
                          height: (digitSize * 0.14).clamp(4.0, 7.5),
                          decoration: BoxDecoration(
                            color: glow,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: glow.withAlpha(170),
                                blurRadius: 8,
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: (digitSize * 0.24).clamp(6.0, 12.0)),
                        Container(
                          width: (digitSize * 0.14).clamp(4.0, 7.5),
                          height: (digitSize * 0.14).clamp(4.0, 7.5),
                          decoration: BoxDecoration(
                            color: glow,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: glow.withAlpha(170),
                                blurRadius: 8,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                buildDigitTile(secsStr, 'SEG', animate: true),
              ],
            ),
            SizedBox(height: (canvasWidth * 0.016).clamp(5.0, 10.0)),

            // Barra de progreso degradada con brillo en el extremo
            Container(
              width: barW,
              height: barH,
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(20),
                borderRadius: BorderRadius.circular(barH),
              ),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: config.progress,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: grad),
                    borderRadius: BorderRadius.circular(barH),
                    boxShadow: [
                      BoxShadow(
                        color: glow.withAlpha(160),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
