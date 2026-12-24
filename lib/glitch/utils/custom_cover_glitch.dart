import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;

const liveSyncCoverEdgeGlitch = 600;
const liveSyncCoverBytesGlitch = 70 * 1024;

final _coverHashes = Expando<String>();

String liveSyncCoverHashGlitch(List<int>? bytes) =>
    bytes == null || bytes.isEmpty
    ? ''
    : _coverHashes[bytes] ??= sha1.convert(bytes).toString();

Uint8List? liveSyncCoverShrinkGlitch(List<int> bytes) {
  final source = Uint8List.fromList(bytes);
  final decoded = img.decodeImage(source);
  if (decoded == null) return null;
  final edge = decoded.width > decoded.height ? decoded.width : decoded.height;
  if (source.length <= liveSyncCoverBytesGlitch &&
      edge <= liveSyncCoverEdgeGlitch) {
    return source;
  }
  var image = decoded;
  for (final (size, quality) in const [
    (600, 80),
    (600, 60),
    (450, 60),
    (360, 50),
  ]) {
    if (image.width > size || image.height > size) {
      image = decoded.width >= decoded.height
          ? img.copyResize(
              decoded,
              width: size,
              interpolation: img.Interpolation.average,
            )
          : img.copyResize(
              decoded,
              height: size,
              interpolation: img.Interpolation.average,
            );
    }
    final encoded = img.encodeJpg(image, quality: quality);
    if (encoded.length <= liveSyncCoverBytesGlitch) return encoded;
  }
  return null;
}

String liveSyncCoverEncodeGlitch(List<int>? bytes) {
  if (bytes == null || bytes.isEmpty) return '';
  final shrunk = liveSyncCoverShrinkGlitch(bytes);
  return shrunk == null ? '' : base64Encode(shrunk);
}

List<int>? liveSyncCoverApplyGlitch(List<int>? local, Object? value) {
  if (value is! String) return local;
  if (value.isEmpty) return null;
  final Uint8List incoming;
  try {
    incoming = base64Decode(value);
  } on FormatException {
    return local;
  }
  if (local == null || local.isEmpty) return incoming;
  final hash = liveSyncCoverHashGlitch(incoming);
  if (hash == liveSyncCoverHashGlitch(local)) return local;
  final shrunk = liveSyncCoverShrinkGlitch(local);
  if (shrunk != null && liveSyncCoverHashGlitch(shrunk) == hash) return local;
  return incoming;
}
