import 'dart:io';
import 'dart:typed_data';

bool? pngLooksBlackGlitch(Uint8List bytes) {
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (bytes.length < 33) return null;
  for (var i = 0; i < 8; i++) {
    if (bytes[i] != signature[i]) return null;
  }
  final data = ByteData.sublistView(bytes);
  var offset = 8;
  int width = 0, height = 0, bitDepth = 0, colorType = 0, interlace = 0;
  final idat = BytesBuilder(copy: false);
  final palette = <int>[];
  while (offset + 8 <= bytes.length) {
    final length = data.getUint32(offset);
    final type = String.fromCharCodes(bytes, offset + 4, offset + 8);
    final start = offset + 8, end = start + length;
    if (end > bytes.length) return null;
    switch (type) {
      case 'IHDR':
        width = data.getUint32(start);
        height = data.getUint32(start + 4);
        bitDepth = bytes[start + 8];
        colorType = bytes[start + 9];
        interlace = bytes[start + 12];
      case 'PLTE':
        for (var i = start; i + 2 < end; i += 3) {
          palette.add(
            (bytes[i] * 299 + bytes[i + 1] * 587 + bytes[i + 2] * 114) ~/ 1000,
          );
        }
      case 'IDAT':
        idat.add(Uint8List.sublistView(bytes, start, end));
      case 'IEND':
        offset = bytes.length;
        continue;
    }
    offset = end + 4;
  }
  if (width <= 0 || height <= 0 || bitDepth != 8 || interlace != 0) {
    return null;
  }
  final channels = switch (colorType) {
    0 => 1,
    2 => 3,
    3 => 1,
    4 => 2,
    6 => 4,
    _ => 0,
  };
  if (channels == 0 || (colorType == 3 && palette.isEmpty)) return null;
  final List<int> raw;
  try {
    raw = zlib.decode(idat.takeBytes());
  } catch (_) {
    return null;
  }
  final stride = width * channels;
  if (raw.length < (stride + 1) * height) return null;

  final stepX = width > 64 ? width ~/ 64 : 1;
  final stepY = height > 64 ? height ~/ 64 : 1;
  var previous = Uint8List(stride);
  var current = Uint8List(stride);
  var position = 0;
  for (var y = 0; y < height; y++) {
    final filter = raw[position++];
    current.setRange(0, stride, raw, position);
    position += stride;
    for (var x = 0; x < stride; x++) {
      final a = x >= channels ? current[x - channels] : 0;
      final b = previous[x];
      final c = x >= channels ? previous[x - channels] : 0;
      final predictor = switch (filter) {
        1 => a,
        2 => b,
        3 => (a + b) >> 1,
        4 => _paeth(a, b, c),
        _ => 0,
      };
      current[x] = (current[x] + predictor) & 0xff;
    }
    if (y % stepY == 0) {
      for (var x = 0; x < width; x += stepX) {
        final o = x * channels;
        final luma = switch (colorType) {
          3 => palette[current[o].clamp(0, palette.length - 1)],
          2 || 6 =>
            (current[o] * 299 + current[o + 1] * 587 + current[o + 2] * 114) ~/
                1000,
          _ => current[o],
        };
        if (luma >= 8) return false;
      }
    }
    final swap = previous;
    previous = current;
    current = swap;
  }
  return true;
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs(), pb = (p - b).abs(), pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}
