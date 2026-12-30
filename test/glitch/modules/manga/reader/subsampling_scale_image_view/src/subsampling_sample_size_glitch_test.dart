import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/src/ffi_image_decoder.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/src/tiling_engine.dart';

void main() {
  group('sampleSizeForWidthGlitch', () {
    test('never goes below the display resolution', () {
      expect(
        sampleSizeForWidthGlitch(
          effWidth: 1500,
          drawnLogicalWidth: 704,
          devicePixelRatio: 2.625,
        ),
        1,
      );
      expect(
        sampleSizeForWidthGlitch(
          effWidth: 1990,
          drawnLogicalWidth: 1000,
          devicePixelRatio: 1,
        ),
        1,
      );
    });

    test('picks powers of two once the image is at least twice as wide', () {
      expect(
        sampleSizeForWidthGlitch(
          effWidth: 2000,
          drawnLogicalWidth: 1000,
          devicePixelRatio: 1,
        ),
        2,
      );
      expect(
        sampleSizeForWidthGlitch(
          effWidth: 3000,
          drawnLogicalWidth: 411,
          devicePixelRatio: 2.625,
        ),
        2,
      );
      expect(
        sampleSizeForWidthGlitch(
          effWidth: 4400,
          drawnLogicalWidth: 1000,
          devicePixelRatio: 1,
        ),
        4,
      );
    });

    test('upstream ratio without dpr would have been wrong', () {
      expect(
        sampleSizeForWidthGlitch(
          effWidth: 1500,
          drawnLogicalWidth: 704,
          devicePixelRatio: 1,
        ),
        2,
      );
    });

    test('degenerate inputs give 1', () {
      expect(
        sampleSizeForWidthGlitch(
          effWidth: 0,
          drawnLogicalWidth: 100,
          devicePixelRatio: 2,
        ),
        1,
      );
      expect(
        sampleSizeForWidthGlitch(
          effWidth: 1000,
          drawnLogicalWidth: 0,
          devicePixelRatio: 2,
        ),
        1,
      );
      expect(
        sampleSizeForWidthGlitch(
          effWidth: 1000,
          drawnLogicalWidth: 100,
          devicePixelRatio: 0,
        ),
        8,
      );
    });
  });

  test('baseSampleSizeGlitch uses the fit scale', () {
    expect(
      baseSampleSizeGlitch(
        effWidth: 3000,
        fitScale: 704 / 3000,
        parentScale: 1,
        devicePixelRatio: 2.625,
      ),
      1,
    );
    expect(
      baseSampleSizeGlitch(
        effWidth: 3000,
        fitScale: 411 / 3000,
        parentScale: 1,
        devicePixelRatio: 2.625,
      ),
      2,
    );
    expect(
      baseSampleSizeGlitch(
        effWidth: 3000,
        fitScale: 704 / 3000,
        parentScale: 0.5,
        devicePixelRatio: 2.625,
      ),
      2,
    );
  });

  test('webtoon cap is twice the physical viewport width', () {
    expect(
      webtoonDecodeWidthCapGlitch(
        viewportLogicalWidth: 411,
        devicePixelRatio: 2.625,
      ),
      2158,
    );
    expect(
      webtoonDecodeWidthCapGlitch(viewportLogicalWidth: 0, devicePixelRatio: 2),
      1,
    );
  });

  test('decoder slot is stable per file and spreads files', () {
    expect(slotForPathGlitch('/a/1.jpg', 1), 0);
    final a = slotForPathGlitch('/a/1.jpg', 2);
    expect(slotForPathGlitch('/a/1.jpg', 2), a);
    expect(a, inInclusiveRange(0, 1));
    final slots = {
      for (var i = 0; i < 50; i++) slotForPathGlitch('/a/$i.jpg', 2),
    };
    expect(slots, {0, 1});
  });
}
