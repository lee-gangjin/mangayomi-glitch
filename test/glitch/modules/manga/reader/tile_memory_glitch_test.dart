import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/src/tiling_engine.dart';

void main() {
  test('long upscaled pages fit both the pixel and texture bounds', () {
    for (final size in [
      (2000, 3000),
      (4000, 60000),
      (60000, 4000),
      (800, 100000),
    ]) {
      final (width, height) = size;
      final sample = boundedPageSampleGlitch(width, height, 1);
      expect(
        (width ~/ sample) * (height ~/ sample),
        lessThanOrEqualTo(8 * 1024 * 1024),
      );
      expect(width ~/ sample, lessThanOrEqualTo(8192));
      expect(height ~/ sample, lessThanOrEqualTo(8192));
    }
    expect(boundedPageSampleGlitch(2000, 3000, 1), 1);
    expect(() => boundedPageSampleGlitch(100, 100, 0), throwsArgumentError);
  });

  test('tiles cover odd-sized pages within the decoded allocation bound', () {
    final engine = TilingEngine();
    addTearDown(engine.dispose);
    engine.initialiseTileMap(
      sWidth: 4097,
      sHeight: 20001,
      maxTileWidth: 2048,
      maxTileHeight: 2048,
      baseSampleSize: 4,
      viewWidth: 1000,
      viewHeight: 1500,
    );
    for (final layer in engine.tileMap.entries) {
      var area = 0.0;
      for (final tile in layer.value) {
        expect(tile.sRect.width ~/ layer.key, inInclusiveRange(1, 2048));
        expect(tile.sRect.height ~/ layer.key, inInclusiveRange(1, 2048));
        area += tile.sRect.width * tile.sRect.height;
      }
      expect(area, 4097 * 20001);
    }
  });

  test(
    'panning releases offscreen tiles and rotation selects physical regions',
    () {
      final engine = TilingEngine();
      addTearDown(engine.dispose);
      engine.initialiseTileMap(
        sWidth: 4000,
        sHeight: 12000,
        maxTileWidth: 2000,
        maxTileHeight: 2000,
        baseSampleSize: 2,
        viewWidth: 1000,
        viewHeight: 1000,
      );
      void refresh(Offset offset, int rotation) => engine.refreshRequiredTiles(
        scale: 1,
        vTranslate: offset,
        viewSize: const Size(1000, 1000),
        rotation: rotation,
        sWidth: 4000,
        sHeight: 12000,
        targetSampleSize: 1,
        loadTileCallback: (tile) {},
      );
      refresh(Offset.zero, 0);
      final first = engine.tileMap[1]!.first;
      final epoch = first.beginDecodeGlitch();
      expect(first.visible, isTrue);
      expect(engine.isBaseLayerReady(), isFalse);
      expect(engine.tileMap[1]!.where((tile) => tile.visible), hasLength(1));
      refresh(const Offset(0, -6000), 0);
      expect(first.visible, isFalse);
      expect(first.isCurrentDecodeGlitch(epoch), isFalse);
      refresh(Offset.zero, 90);
      final rotated = engine.tileMap[1]!.singleWhere((tile) => tile.visible);
      expect(rotated.sRect, const Rect.fromLTRB(0, 10000, 2000, 12000));
    },
  );
}
