import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/rgba_image_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'RGBA conversion preserves pixels and supports target dimensions',
    () async {
      final image = await rgbaImageGlitch(
        Uint8List.fromList([255, 0, 0, 255, 0, 255, 0, 255]),
        2,
        1,
      );
      try {
        expect(image.width, 2);
        expect(image.height, 1);
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        expect(bytes!.buffer.asUint8List(), [255, 0, 0, 255, 0, 255, 0, 255]);
      } finally {
        image.dispose();
      }
      final scaled = await rgbaImageGlitch(
        Uint8List(4 * 4 * 4),
        4,
        4,
        targetWidth: 2,
        targetHeight: 2,
      );
      expect(scaled.width, 2);
      expect(scaled.height, 2);
      scaled.dispose();
    },
  );

  test(
    'invalid pixels fail through the returned future instead of hanging',
    () async {
      await expectLater(
        rgbaImageGlitch(Uint8List(4), 1000, 1000),
        throwsArgumentError,
      );
      await expectLater(
        rgbaImageGlitch(Uint8List(0), 0, 0),
        throwsArgumentError,
      );
    },
  );
}
