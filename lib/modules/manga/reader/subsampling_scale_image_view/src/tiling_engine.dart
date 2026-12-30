import 'dart:math' as math; // GLITCH

import 'coordinate_transformer.dart'; // GLITCH

import 'dart:ui' as ui;

import 'ffi_image_decoder.dart';

/// Represents an image tile in the grid
class Tile {
  // GLITCH
  int _decodeEpoch = 0;

  int beginDecodeGlitch() => ++_decodeEpoch;
  void invalidateDecodeGlitch() => _decodeEpoch++;
  bool isCurrentDecodeGlitch(int epoch) => epoch == _decodeEpoch;

  bool cancelQueuedDecodeGlitch() {
    final dropped = ffiImageDecoder.cancelQueuedGlitch(this);
    if (dropped) invalidateDecodeGlitch();
    return dropped;
  }

  final ui.Rect sRect;
  final int sampleSize;
  bool visible = false;
  bool loading = false;
  ui.Image? image;

  Tile({required this.sRect, required this.sampleSize});

  /// Releases the graphical memory of the tile
  void dispose() {
    invalidateDecodeGlitch(); // GLITCH
    image?.dispose();
    image = null;
    if (loading) {
      ffiImageDecoder.cancel(this);
      loading = false;
    }
  }
}

/// Manages tiling partition and memory recycling
class TilingEngine {
  Map<int, List<Tile>> tileMap = {};
  int fullImageSampleSize = 1;
  List<int> sortedKeys = [];
  final _visible = <Tile>[]; // GLITCH

  /// Initializes the tile grid for different sampleSizes (powers of 2)
  void initialiseTileMap({
    required int sWidth,
    required int sHeight,
    required double maxTileWidth,
    required double maxTileHeight,
    required int baseSampleSize,
    required double viewWidth,
    required double viewHeight,
  }) {
    // Clears the old grid
    dispose();

    fullImageSampleSize = baseSampleSize;
    int sampleSize = fullImageSampleSize;

    while (true) {
      sortedKeys.add(sampleSize); // GLITCH
      tileMap[sampleSize] = tileGridGlitch(
        sWidth,
        sHeight,
        maxTileWidth,
        maxTileHeight,
        sampleSize,
      ); // GLITCH

      if (sampleSize == 1) {
        break;
      } else {
        sampleSize = sampleSize ~/ 2;
      }
    }
  }

  // GLITCH
  void refreshRequiredTiles({
    required double scale,
    required ui.Offset vTranslate,
    required ui.Size viewSize,
    required int rotation,
    required int sWidth,
    required int sHeight,
    required int targetSampleSize,
    required Function(Tile tile) loadTileCallback,
  }) {
    final transformer = CoordinateTransformer(
      scale: scale,
      vTranslate: vTranslate,
      rotation: rotation,
      sWidth: sWidth,
      sHeight: sHeight,
    );
    final visible = transformer.fileSRect(
      ui.Rect.fromPoints(
        transformer.viewToSource(ui.Offset.zero),
        transformer.viewToSource(ui.Offset(viewSize.width, viewSize.height)),
      ),
    );
    for (final tile in _visible) {
      if ((tile.sampleSize != targetSampleSize &&
              tile.sampleSize != fullImageSampleSize) ||
          !tile.sRect.overlaps(visible)) {
        tile.visible = false;
        tile.dispose();
      }
    }
    _visible.clear();
    for (final sample in sortedKeys) {
      if (sample != fullImageSampleSize && sample != targetSampleSize) continue;
      final tiles = tileMap[sample]!;
      var start = 0;
      var end = tiles.length;
      while (start < end) {
        final mid = (start + end) >> 1;
        if (tiles[mid].sRect.bottom <= visible.top) {
          start = mid + 1;
        } else {
          end = mid;
        }
      }
      for (var i = start; i < tiles.length; i++) {
        final tile = tiles[i];
        if (tile.sRect.top >= visible.bottom) break;
        if (!tile.sRect.overlaps(visible)) continue;
        tile.visible = true;
        _visible.add(tile);
        if (!tile.loading && tile.image == null) loadTileCallback(tile);
      }
    }
  }

  bool isBaseLayerReady() {
    var any = false;
    for (final tile in _visible) {
      if (tile.sampleSize != fullImageSampleSize) continue;
      if (tile.image == null) return false;
      any = true;
    }
    return any;
  }

  /// Disposes of all tiles
  void dispose() {
    for (final grid in tileMap.values) {
      for (final tile in grid) {
        tile.dispose();
      }
    }
    _visible.clear();
    tileMap.clear();
    sortedKeys.clear();
  }
}

// GLITCH
const maxTileSizeGlitch = 2048.0;

List<Tile> tileGridGlitch(
  int sWidth,
  int sHeight,
  double maxTileWidth,
  double maxTileHeight,
  int sampleSize,
) {
  final tileWidth = math.min(maxTileWidth, maxTileSizeGlitch);
  final tileHeight = math.min(maxTileHeight, maxTileSizeGlitch);
  final columns = math.max(1, (sWidth / (tileWidth * sampleSize)).ceil());
  final rows = math.max(1, (sHeight / (tileHeight * sampleSize)).ceil());
  return [
    for (var row = 0; row < rows; row++)
      for (var column = 0; column < columns; column++)
        Tile(
          sRect: ui.Rect.fromLTRB(
            (column * sWidth / columns).floorToDouble(),
            (row * sHeight / rows).floorToDouble(),
            ((column + 1) * sWidth / columns).floorToDouble(),
            ((row + 1) * sHeight / rows).floorToDouble(),
          ),
          sampleSize: sampleSize,
        ),
  ];
}

// GLITCH
int sampleSizeForWidthGlitch({
  required int effWidth,
  required double drawnLogicalWidth,
  required double devicePixelRatio,
}) {
  final needed =
      drawnLogicalWidth * (devicePixelRatio > 0 ? devicePixelRatio : 1);
  if (needed <= 0 || effWidth <= needed) return 1;
  final ratio = effWidth / needed;
  var sample = 1;
  while (sample * 2 <= ratio) {
    sample *= 2;
  }
  return sample;
}

int baseSampleSizeGlitch({
  required int effWidth,
  required double fitScale,
  required double parentScale,
  required double devicePixelRatio,
}) => sampleSizeForWidthGlitch(
  effWidth: effWidth,
  drawnLogicalWidth: effWidth * fitScale * parentScale,
  devicePixelRatio: devicePixelRatio,
);

int webtoonDecodeWidthCapGlitch({
  required double viewportLogicalWidth,
  required double devicePixelRatio,
}) {
  final physical =
      viewportLogicalWidth * (devicePixelRatio > 0 ? devicePixelRatio : 1);
  return math.max(1, (physical * 2).round());
}

int boundedPageSampleGlitch(int width, int height, int sample) {
  if (width <= 0 || height <= 0 || sample <= 0) {
    throw ArgumentError('Image dimensions and sample must be positive');
  }
  while ((width ~/ sample) * (height ~/ sample) > 8 * 1024 * 1024 ||
      width ~/ sample > 8192 ||
      height ~/ sample > 8192) {
    sample *= 2;
  }
  return sample;
}
