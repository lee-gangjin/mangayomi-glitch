import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

final decodedSourceRectGlitch = Expando<Rect>();

Size shownSizeGlitch(Rect? srcRect, double width, double height) {
  if (srcRect == null || srcRect.isEmpty) return Size(width, height);
  return Size(srcRect.width, srcRect.height);
}

class SourceRectImageGlitch extends StatelessWidget {
  const SourceRectImageGlitch({
    super.key,
    required this.image,
    required this.srcRect,
    this.color,
    this.colorBlendMode,
  });

  final ui.Image image;
  final Rect srcRect;
  final Color? color;
  final BlendMode? colorBlendMode;

  @override
  Widget build(BuildContext context) {
    final rect = clampSourceRectGlitch(
      srcRect,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    if (rect.isEmpty) return const SizedBox.shrink();
    return AspectRatio(
      aspectRatio: rect.width / rect.height,
      child: CustomPaint(
        painter: SourceRectPainterGlitch(image, rect, color, colorBlendMode),
      ),
    );
  }
}

Rect clampSourceRectGlitch(Rect srcRect, double width, double height) =>
    srcRect.intersect(Rect.fromLTWH(0, 0, width, height));

class SourceRectPainterGlitch extends CustomPainter {
  SourceRectPainterGlitch(this.image, this.srcRect, this.color, this.mode);

  final ui.Image image;
  final Rect srcRect;
  final Color? color;
  final BlendMode? mode;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..filterQuality = FilterQuality.medium;
    if (color != null && mode != null) {
      paint.colorFilter = ColorFilter.mode(color!, mode!);
    }
    canvas.drawImageRect(image, srcRect, Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(SourceRectPainterGlitch old) =>
      old.image != image ||
      old.srcRect != srcRect ||
      old.color != color ||
      old.mode != mode;
}
