import 'dart:typed_data';

import 'package:mangayomi/glitch/modules/manga/reader/subsampling_scale_image_view/src/webtoon_decode_cap_glitch.dart';

import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/manga/reader/subsampling_scale_image_view/src/source_rect_image_glitch.dart';

Future<ui.Image> image(int width, int height) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF123456),
  );
  return recorder.endRecording().toImage(width, height);
}

void main() {
  testWidgets(
    'a split fallback keeps source coordinates while whole pages stay capped',
    (tester) async {
      final provider = MemoryImage(Uint8List(0));
      late ImageProvider split;
      late ImageProvider whole;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              split = capWebtoonProviderGlitch(
                context,
                provider,
                sourceRect: const Rect.fromLTWH(2000, 0, 2000, 3000),
              );
              whole = capWebtoonProviderGlitch(context, provider);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(split, same(provider));
      final capped = whole as ResizeImage;
      expect(capped.width, tester.view.physicalSize.width * 2);
      expect(capped.height, isNull);
      expect(capped.allowUpscaling, isFalse);
    },
  );

  test('shown size follows the source rect', () {
    expect(shownSizeGlitch(null, 200, 100), const Size(200, 100));
    expect(
      shownSizeGlitch(const Rect.fromLTWH(100, 0, 100, 100), 200, 100),
      const Size(100, 100),
    );
    expect(
      clampSourceRectGlitch(const Rect.fromLTWH(100, 0, 100, 100), 150, 100),
      const Rect.fromLTWH(100, 0, 50, 100),
    );
  });

  testWidgets('a half page takes the half rect aspect in a vertical list', (
    tester,
  ) async {
    final wide = await image(200, 100);
    addTearDown(wide.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ListView(
          children: [
            SizedBox(
              width: 300,
              child: SourceRectImageGlitch(
                image: wide,
                srcRect: const Rect.fromLTWH(100, 0, 100, 100),
              ),
            ),
          ],
        ),
      ),
    );
    final size = tester.getSize(find.byType(SourceRectImageGlitch));
    expect(size.width, tester.getSize(find.byType(ListView)).width);
    expect(size.height, size.width);
  });
}
