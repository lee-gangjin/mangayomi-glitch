import 'dart:typed_data';
import 'dart:ui' as ui;

Future<ui.Image> rgbaImageGlitch(
  Uint8List pixels,
  int width,
  int height, {
  int? targetWidth,
  int? targetHeight,
}) async {
  if (width <= 0 || height <= 0 || pixels.length < width * height * 4) {
    throw ArgumentError('Invalid RGBA dimensions or buffer length');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
  try {
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    try {
      final codec = await descriptor.instantiateCodec(
        targetWidth: targetWidth,
        targetHeight: targetHeight,
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}
