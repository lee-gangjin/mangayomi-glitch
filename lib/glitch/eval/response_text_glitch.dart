import 'dart:convert';
import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:http/http.dart';
import 'package:mangayomi/glitch/utils/rust_library_glitch.dart';

final _lib = openRustLibraryGlitch();
final _decode = _lib
    .lookupFunction<
      Pointer<Utf8> Function(Pointer<Uint8>, Size, Pointer<Utf8>),
      Pointer<Utf8> Function(Pointer<Uint8>, int, Pointer<Utf8>)
    >('glitch_decode_text');
final _free = _lib
    .lookupFunction<Void Function(Pointer<Utf8>), void Function(Pointer<Utf8>)>(
      'glitch_mihon_free',
    );

final _header = RegExp(
  r'''charset\s*=\s*["']?([\w.:-]+)''',
  caseSensitive: false,
);
final _meta = RegExp(
  r'''<meta[^>]+charset\s*=\s*["']?(?!utf-?8)([\w.:-]+)''',
  caseSensitive: false,
);

String? foreignTextGlitch(Uint8List bytes, Map<String, String> headers) {
  if (bytes.isEmpty) return null;
  final type = headers['content-type'] ?? '';
  var label = _header.firstMatch(type)?[1];
  if (label == null && (type.isEmpty || type.toLowerCase().contains('html'))) {
    final head = latin1.decode(
      Uint8List.sublistView(bytes, 0, min(bytes.length, 5120)),
    );
    label = _meta.firstMatch(head)?[1];
  }
  if (label == null || Encoding.getByName(label) != null) return null;
  if (label.toLowerCase() == 'utf8') {
    return utf8.decode(bytes, allowMalformed: true);
  }
  final name = label.toNativeUtf8();
  final data = malloc<Uint8>(bytes.length);
  try {
    data.asTypedList(bytes.length).setAll(0, bytes);
    final text = _decode(data, bytes.length, name);
    if (text == nullptr) return null;
    try {
      return text.toDartString();
    } finally {
      _free(text);
    }
  } finally {
    malloc.free(data);
    malloc.free(name);
  }
}

extension ResponseTextGlitch on Response {
  String get textGlitch => foreignTextGlitch(bodyBytes, headers) ?? body;
}

extension ClientTextGlitch on Client {
  Future<String> readTextGlitch(Uri url, {Map<String, String>? headers}) async {
    final response = await this.get(url, headers: headers);
    if (response.statusCode >= 400) {
      throw ClientException(
        'Request to $url failed with status ${response.statusCode}.',
        url,
      );
    }
    return response.textGlitch;
  }
}
