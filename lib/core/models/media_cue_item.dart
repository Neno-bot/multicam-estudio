import 'media_overlay_config.dart';

enum MediaCueType {
  image,
  video,
}

/// Elemento pautado en la Bandeja Switcher (Imagen o Video listo para salir al aire en 1 toque)
class MediaCueItem {
  final String id;
  final String label;
  final String filePath;
  final MediaCueType type;
  final ImageOverlayPlacement imagePlacement;

  const MediaCueItem({
    required this.id,
    required this.label,
    required this.filePath,
    required this.type,
    this.imagePlacement = ImageOverlayPlacement.fullscreenSlide,
  });

  bool get isCornerLogo =>
      type == MediaCueType.image &&
      imagePlacement != ImageOverlayPlacement.fullscreenSlide;

  MediaCueItem copyWith({
    String? label,
    ImageOverlayPlacement? imagePlacement,
  }) {
    return MediaCueItem(
      id: id,
      label: label ?? this.label,
      filePath: filePath,
      type: type,
      imagePlacement: imagePlacement ?? this.imagePlacement,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'filePath': filePath,
        'type': type.name,
        'imagePlacement': imagePlacement.name,
      };

  factory MediaCueItem.fromJson(Map<String, dynamic> json) {
    final rawType = json['type'] as String?;
    final type = rawType == MediaCueType.video.name
        ? MediaCueType.video
        : MediaCueType.image;
    final rawPlacement = json['imagePlacement'] as String?;
    ImageOverlayPlacement placement = ImageOverlayPlacement.fullscreenSlide;
    for (final p in ImageOverlayPlacement.values) {
      if (p.name == rawPlacement) {
        placement = p;
        break;
      }
    }
    return MediaCueItem(
      id: (json['id'] as String?) ?? '',
      label: (json['label'] as String?) ?? 'MEDIA',
      filePath: (json['filePath'] as String?) ?? '',
      type: type,
      imagePlacement: placement,
    );
  }
}
