import 'dart:async';
import 'dart:typed_data';

import 'package:protobuf/protobuf.dart';

class CastPacketGlitch {
  const CastPacketGlitch(
    this.source,
    this.destination,
    this.namespace,
    this.payload,
  );
  final String source;
  final String destination;
  final String namespace;
  final String payload;

  Uint8List encode() {
    final writer = CodedBufferWriter()
      ..writeField(1, PbFieldType.OU3, 0)
      ..writeField(2, PbFieldType.OS, source)
      ..writeField(3, PbFieldType.OS, destination)
      ..writeField(4, PbFieldType.OS, namespace)
      ..writeField(5, PbFieldType.OU3, 0)
      ..writeField(6, PbFieldType.OS, payload);
    final bytes = writer.toBuffer();
    if (bytes.length > 65536) throw const FormatException('cast_message_size');
    final frame = Uint8List(bytes.length + 4);
    ByteData.sublistView(frame).setUint32(0, bytes.length);
    frame.setRange(4, frame.length, bytes);
    return frame;
  }

  static CastPacketGlitch? _decode(Uint8List bytes) {
    final reader = CodedBufferReader(bytes);
    int? version, type;
    String? source, destination, namespace, payload;
    while (!reader.isAtEnd()) {
      final tag = reader.readTag();
      switch (tag) {
        case 8:
          version = reader.readUint32();
        case 18:
          source = reader.readString();
        case 26:
          destination = reader.readString();
        case 34:
          namespace = reader.readString();
        case 40:
          type = reader.readUint32();
        case 50:
          payload = reader.readString();
        default:
          if (!reader.skipField(tag)) {
            throw const FormatException('cast_message');
          }
      }
    }
    if (version != 0 ||
        source == null ||
        destination == null ||
        namespace == null ||
        type == null) {
      throw const FormatException('cast_message');
    }
    if (type == 1) return null;
    if (type != 0 || payload == null) {
      throw const FormatException('cast_payload');
    }
    return CastPacketGlitch(source, destination, namespace, payload);
  }

  static Stream<CastPacketGlitch> decode(Stream<List<int>> input) async* {
    var pending = Uint8List(0);
    await for (final chunk in input) {
      final bytes = Uint8List(pending.length + chunk.length)
        ..setAll(0, pending)
        ..setAll(pending.length, chunk);
      var offset = 0;
      while (bytes.length - offset >= 4) {
        final length = ByteData.sublistView(bytes, offset).getUint32(0);
        if (length == 0 || length > 65536) {
          throw const FormatException('cast_message_size');
        }
        if (bytes.length - offset < length + 4) break;
        final packet = _decode(
          Uint8List.sublistView(bytes, offset + 4, offset + 4 + length),
        );
        if (packet != null) yield packet;
        offset += length + 4;
      }
      pending = Uint8List.sublistView(bytes, offset);
    }
    if (pending.isNotEmpty) {
      throw const FormatException('cast_truncated_message');
    }
  }
}
