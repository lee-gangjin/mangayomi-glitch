import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:mangayomi/utils/avif.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';

final _text = 'GlitchUpscale\u0000v1'.codeUnits;
final _pngMarker = () {
  final text = [...'tEXt'.codeUnits, ..._text];
  final chunk = Uint8List(text.length + 8);
  final data = ByteData.sublistView(chunk);
  data.setUint32(0, text.length - 4);
  chunk.setRange(4, 4 + text.length, text);
  data.setUint32(4 + text.length, getCrc32(text));
  return chunk;
}();
final _jpegMarker = Uint8List.fromList([
  0xff,
  0xfe,
  0,
  _text.length + 2,
  ..._text,
  0xff,
  0xd9,
]);
final _webpMarker = () {
  final chunk = Uint8List(8 + _text.length + (_text.length & 1));
  chunk.setRange(0, 4, 'GLUP'.codeUnits);
  ByteData.sublistView(chunk).setUint32(4, _text.length, Endian.little);
  chunk.setRange(8, 8 + _text.length, _text);
  return chunk;
}();
final _avifMarker = () {
  final box = Uint8List(8 + _text.length);
  ByteData.sublistView(box).setUint32(0, box.length);
  box.setRange(4, 8, 'free'.codeUnits);
  box.setRange(8, box.length, _text);
  return box;
}();

String? _extension(Uint8List bytes) {
  if (isPngImage(bytes)) return '.png';
  if (isJpegImage(bytes)) return '.jpg';
  if (isWebpImage(bytes)) return '.webp';
  if (isAvifImage(bytes)) return '.avif';
  return null;
}

bool _matches(Uint8List bytes, int offset, List<int> marker) {
  if (offset < 0 || offset + marker.length > bytes.length) return false;
  for (var i = 0; i < marker.length; i++) {
    if (bytes[offset + i] != marker[i]) return false;
  }
  return true;
}

bool _marked(Uint8List header, Uint8List tail) => switch (_extension(header)) {
  '.png' => _matches(header, 33, _pngMarker),
  '.jpg' => _matches(tail, tail.length - _jpegMarker.length, _jpegMarker),
  '.webp' => _matches(tail, tail.length - _webpMarker.length, _webpMarker),
  '.avif' => _matches(tail, tail.length - _avifMarker.length, _avifMarker),
  _ => false,
};

bool isUpscaledImageBytesGlitch(Uint8List bytes) => _marked(bytes, bytes);

Future<bool> isUpscaledImageGlitch(String path) async {
  try {
    final file = await File(path).open();
    try {
      final header = await file.read(64);
      if (isPngImage(header)) return _matches(header, 33, _pngMarker);
      if (_extension(header) == null) return false;
      final size = await file.length();
      await file.setPosition(size > 64 ? size - 64 : 0);
      return _marked(header, await file.read(64));
    } finally {
      await file.close();
    }
  } on FileSystemException {
    return false;
  }
}

Uint8List _webpExtendedHeader(Uint8List header) {
  final type = String.fromCharCodes(header.sublist(12, 16));
  if (type == 'VP8X') return Uint8List(0);
  int width, height;
  var alpha = false;
  final data = ByteData.sublistView(header);
  if (type == 'VP8 ' &&
      header.length >= 30 &&
      _matches(header, 23, [0x9d, 0x01, 0x2a])) {
    width = data.getUint16(26, Endian.little) & 0x3fff;
    height = data.getUint16(28, Endian.little) & 0x3fff;
  } else if (type == 'VP8L' && header.length >= 25 && header[20] == 0x2f) {
    final bits = data.getUint32(21, Endian.little);
    width = (bits & 0x3fff) + 1;
    height = ((bits >> 14) & 0x3fff) + 1;
    alpha = bits & (1 << 28) != 0;
  } else {
    throw const FormatException('Invalid WebP image header');
  }
  if (width == 0 || height == 0) throw const FormatException('Empty WebP');
  final chunk = Uint8List(18);
  chunk.setRange(0, 4, 'VP8X'.codeUnits);
  final fields = ByteData.sublistView(chunk);
  fields.setUint32(4, 10, Endian.little);
  chunk[8] = alpha ? 0x10 : 0;
  for (var i = 0; i < 3; i++) {
    chunk[12 + i] = ((width - 1) >> (8 * i)) & 0xff;
    chunk[15 + i] = ((height - 1) >> (8 * i)) & 0xff;
  }
  return chunk;
}

Future<String> writeUpscaledImageGlitch(String source, String target) async {
  final input = File(source);
  final handle = await input.open();
  late int size;
  late Uint8List header, tail;
  int? avifOpenBox;
  late String extension;
  try {
    size = await handle.length();
    header = await handle.read(64);
    await handle.setPosition(size > 64 ? size - 64 : 0);
    tail = await handle.read(64);
    final type = _extension(header);
    if (type == null) throw const FormatException('Unsupported upscale image');
    extension = type;
    if (type == '.avif') {
      for (var offset = 0; offset < size;) {
        await handle.setPosition(offset);
        final box = await handle.read(16);
        if (box.length < 8) throw const FormatException('Truncated AVIF box');
        final fields = ByteData.sublistView(box);
        var length = fields.getUint32(0);
        final large = length == 1;
        if (large) {
          if (box.length < 16) {
            throw const FormatException('Truncated AVIF box');
          }
          length = fields.getUint64(8);
        }
        if (length == 0) {
          if (size - offset > 0xffffffff) {
            throw const FormatException('AVIF box too large');
          }
          avifOpenBox = offset;
          break;
        }
        if (length < (large ? 16 : 8) || length > size - offset) {
          throw const FormatException('Invalid AVIF box size');
        }
        offset += length;
      }
    }
  } finally {
    await handle.close();
  }
  var start = 0, end = size;
  final prefix = <int>[];
  final suffix = <int>[];
  if (!_marked(header, tail)) {
    switch (extension) {
      case '.png':
        if (header.length < 33 ||
            ByteData.sublistView(header).getUint32(8) != 13 ||
            !_matches(header, 12, 'IHDR'.codeUnits)) {
          throw const FormatException('Invalid PNG header');
        }
        prefix.addAll([...header.take(33), ..._pngMarker]);
        start = 33;
      case '.jpg':
        if (!_matches(tail, tail.length - 2, [0xff, 0xd9])) {
          throw const FormatException('Truncated JPEG');
        }
        end -= 2;
        suffix.addAll(_jpegMarker);
      case '.webp':
        if (header.length < 30 ||
            ByteData.sublistView(header).getUint32(4, Endian.little) + 8 !=
                size) {
          throw const FormatException('Invalid WebP size');
        }
        final extended = _webpExtendedHeader(header);
        final newSize = size - 8 + extended.length + _webpMarker.length;
        if (newSize > 0xfffffff6 || size.isOdd) {
          throw const FormatException('Invalid WebP size');
        }
        final riff = Uint8List.fromList(header.take(12).toList());
        ByteData.sublistView(riff).setUint32(4, newSize, Endian.little);
        prefix.addAll([...riff, ...extended]);
        start = 12;
        suffix.addAll(_webpMarker);
      case '.avif':
        suffix.addAll(_avifMarker);
    }
  }
  final output = File(target).openWrite();
  try {
    output.add(prefix);
    if (avifOpenBox != null && suffix.isNotEmpty) {
      await output.addStream(input.openRead(0, avifOpenBox));
      final length = Uint8List(4);
      ByteData.sublistView(length).setUint32(0, size - avifOpenBox);
      output.add(length);
      start = avifOpenBox + 4;
    }
    await output.addStream(input.openRead(start, end));
    output.add(suffix);
    await output.flush();
  } finally {
    await output.close();
  }
  return extension;
}

Future<String> moveUpscaledImageGlitch(String source, String target) async {
  final file = File(source);
  final handle = await file.open(mode: FileMode.append);
  var jpeg = false;
  try {
    final size = await handle.length();
    await handle.setPosition(0);
    final header = await handle.read(3);
    await handle.setPosition(size > 2 ? size - 2 : 0);
    jpeg =
        isJpegImage(header) && _matches(await handle.read(2), 0, [0xff, 0xd9]);
    if (jpeg) {
      await handle.setPosition(size - 2);
      await handle.writeFrom(_jpegMarker);
      await handle.flush();
    }
  } finally {
    await handle.close();
  }
  if (!jpeg) {
    final extension = await writeUpscaledImageGlitch(source, target);
    await file.delete();
    return extension;
  }
  try {
    await file.rename(target);
  } on FileSystemException {
    await file.copy(target);
    await file.delete();
  }
  return '.jpg';
}
