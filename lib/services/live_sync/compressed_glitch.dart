import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

Object? decodeLiveSyncCompressedGlitch(List<int> bytes) {
  final output = _CappedBytes();
  final decoder = gzip.decoder.startChunkedConversion(output);
  try {
    for (var start = 0; start < bytes.length; start += 8192) {
      decoder.addSlice(bytes, start, min(start + 8192, bytes.length), false);
    }
    decoder.close();
    return jsonDecode(utf8.decode(output.bytes.takeBytes()));
  } finally {
    try {
      decoder.close();
    } finally {
      output.bytes.clear();
    }
  }
}

class _CappedBytes extends ByteConversionSink {
  final bytes = BytesBuilder(copy: false);

  @override
  void add(List<int> chunk) {
    if (bytes.length + chunk.length > 16777216) {
      throw const FormatException('Response too large');
    }
    bytes.add(chunk);
  }

  @override
  void close() {}
}
