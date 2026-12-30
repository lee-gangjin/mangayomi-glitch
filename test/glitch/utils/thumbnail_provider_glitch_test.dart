import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:extended_image/extended_image.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/cached_network.dart';

Future<Uint8List> png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawPaint(ui.Paint()..color = const ui.Color(0xff336699));
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return bytes!.buffer.asUint8List();
}

Future<ImageInfo> decoded(ImageProvider provider) async {
  final stream = provider.resolve(ImageConfiguration.empty);
  final result = Completer<ImageInfo>();
  final listener = ImageStreamListener(
    (image, _) => result.complete(image),
    onError: (Object e, StackTrace? s) => result.completeError(e, s),
  );
  stream.addListener(listener);
  try {
    return await result.future;
  } finally {
    stream.removeListener(listener);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'compressed high-resolution covers have a deterministic pixel bound',
    () async {
      final bytes = await png(1920, 2880);
      expect(bytes.length, lessThan(200 << 10));
      final original = await decoded(
        ExtendedResizeImage(MemoryImage(bytes), maxBytes: 200 << 10),
      );
      final resized = await decoded(
        thumbnailProviderGlitch(MemoryImage(bytes)),
      );
      expect((original.image.width, original.image.height), (1920, 2880));
      expect((resized.image.width, resized.image.height), (400, 600));
      original.dispose();
      resized.dispose();
      final small = await decoded(
        thumbnailProviderGlitch(MemoryImage(await png(80, 120))),
      );
      expect((small.image.width, small.image.height), (80, 120));
      small.dispose();
      final wide = await decoded(
        thumbnailProviderGlitch(MemoryImage(await png(1200, 600))),
      );
      expect((wide.image.width, wide.image.height), (400, 200));
      wide.dispose();
      final network =
          coverProvider('https://example.test/cover') as ResizeImage;
      expect((network.width, network.height), (400, 600));
      expect(network.policy, ResizeImagePolicy.fit);
      PaintingBinding.instance.imageCache.clear();
    },
  );
}
