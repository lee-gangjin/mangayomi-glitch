import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/upscale/png_black_check_glitch.dart';

Uint8List encodePng({
  required int width,
  required int height,
  required int colorType,
  required int Function(int x, int y, int channel) sample,
  int filter = 0,
  List<int>? palette,
}) {
  final channels = switch (colorType) {
    0 => 1,
    2 => 3,
    3 => 1,
    4 => 2,
    6 => 4,
    _ => throw ArgumentError('color type'),
  };
  final stride = width * channels;
  final raw = BytesBuilder();
  var previous = Uint8List(stride);
  for (var y = 0; y < height; y++) {
    final row = Uint8List(stride);
    for (var x = 0; x < width; x++) {
      for (var c = 0; c < channels; c++) {
        row[x * channels + c] = sample(x, y, c);
      }
    }
    final filtered = Uint8List(stride);
    for (var i = 0; i < stride; i++) {
      final a = i >= channels ? row[i - channels] : 0;
      final b = previous[i];
      final predictor = switch (filter) {
        1 => a,
        2 => b,
        _ => 0,
      };
      filtered[i] = (row[i] - predictor) & 0xff;
    }
    raw.addByte(filter);
    raw.add(filtered);
    previous = row;
  }
  Uint8List chunk(String type, List<int> body) {
    final out = BytesBuilder();
    final length = ByteData(4)..setUint32(0, body.length);
    out.add(length.buffer.asUint8List());
    out.add(type.codeUnits);
    out.add(body);
    out.add(const [0, 0, 0, 0]);
    return out.takeBytes();
  }

  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, colorType)
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);
  final png = BytesBuilder()
    ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    ..add(chunk('IHDR', ihdr.buffer.asUint8List()));
  if (palette != null) png.add(chunk('PLTE', palette));
  png
    ..add(chunk('IDAT', zlib.encode(raw.takeBytes())))
    ..add(chunk('IEND', const []));
  return png.takeBytes();
}

void main() {
  test('all-black pages are black, in every colour type and filter', () {
    for (final colorType in [0, 2, 4, 6]) {
      for (final filter in [0, 1, 2]) {
        final png = encodePng(
          width: 300,
          height: 200,
          colorType: colorType,
          filter: filter,
          sample: (x, y, c) =>
              (colorType == 4 && c == 1) || (colorType == 6 && c == 3)
              ? 255
              : 0,
        );
        expect(
          pngLooksBlackGlitch(png),
          isTrue,
          reason: 'type $colorType filter $filter',
        );
      }
    }
  });

  test('a page with any content is not black', () {
    final page = encodePng(
      width: 1200,
      height: 1800,
      colorType: 0,
      filter: 2,
      sample: (x, y, c) => (x ~/ 8 + y ~/ 8).isEven ? 255 : 0,
    );
    expect(pngLooksBlackGlitch(page), isFalse);
    final mostlyBlack = encodePng(
      width: 640,
      height: 640,
      colorType: 2,
      sample: (x, y, c) => x > 300 && x < 330 && y > 300 && y < 330 ? 200 : 0,
    );
    expect(pngLooksBlackGlitch(mostlyBlack), isFalse);
  });

  test('near-black noise below the threshold is black', () {
    final noisy = encodePng(
      width: 64,
      height: 64,
      colorType: 2,
      sample: (x, y, c) => (x + y + c) % 6,
    );
    expect(pngLooksBlackGlitch(noisy), isTrue);
  });

  test('palette images use the palette luminance', () {
    final black = encodePng(
      width: 20,
      height: 20,
      colorType: 3,
      palette: const [0, 0, 0, 255, 255, 255],
      sample: (x, y, c) => 0,
    );
    final white = encodePng(
      width: 20,
      height: 20,
      colorType: 3,
      palette: const [0, 0, 0, 255, 255, 255],
      sample: (x, y, c) => 1,
    );
    expect(pngLooksBlackGlitch(black), isTrue);
    expect(pngLooksBlackGlitch(white), isFalse);
  });

  test('non-PNG or unsupported input is unknown', () {
    expect(
      pngLooksBlackGlitch(Uint8List.fromList([0xff, 0xd8, 0xff, 0])),
      isNull,
    );
    expect(pngLooksBlackGlitch(Uint8List(0)), isNull);
  });
}
