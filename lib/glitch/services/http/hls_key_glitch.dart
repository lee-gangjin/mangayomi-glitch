import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class HlsKeyGlitch {
  HlsKeyGlitch(Map<String, String> source) : headers = Map.of(source) {
    for (final name in source.keys) {
      switch (name.toLowerCase()) {
        case 'x-hls-key':
          key = _parse(headers.remove(name)!);
        case 'x-hls-keys':
          final decoded = jsonDecode(headers.remove(name)!);
          if (decoded is! Map) {
            throw const FormatException('HLS keys must map addresses to keys');
          }
          for (final entry in decoded.entries) {
            final address = Uri.tryParse('${entry.key}');
            final value = entry.value;
            if (address == null || !address.hasScheme || value is! String) {
              throw const FormatException(
                'HLS keys must map addresses to keys',
              );
            }
            keys['$address'] = _parse(value);
          }
      }
    }
  }

  static Uint8List _parse(String value) {
    if (!RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(value)) {
      throw const FormatException('HLS key must contain 16 hexadecimal bytes');
    }
    return Uint8List.fromList([
      for (var i = 0; i < value.length; i += 2)
        int.parse(value.substring(i, i + 2), radix: 16),
    ]);
  }

  static Map<String, String>? strip(Map<String, String>? source) =>
      source == null ? null : HlsKeyGlitch(source).headers;

  final Map<String, String> headers;
  final keys = <String, Uint8List>{};
  Uint8List? key;

  Uint8List? of(Object address) =>
      keys['${address is Uri ? address : Uri.tryParse('$address')}'] ?? key;

  Future<bool> serve(HttpRequest request, [Uri? upstream]) async {
    final path = request.uri.pathSegments;
    if (path.length < 2 || path[1] != 'key.bin') return false;
    final key = upstream == null ? this.key : of(upstream);
    if (key == null) return false;
    request.response.headers.contentType = ContentType.binary;
    request.response.contentLength = key.length;
    if (request.method == 'GET') request.response.add(key);
    await request.response.close();
    return true;
  }
}
