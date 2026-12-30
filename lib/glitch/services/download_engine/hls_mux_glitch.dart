import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:mangayomi/glitch/models/download_job_glitch.dart';

typedef HlsMuxTrackGlitch = ({
  int first,
  String language,
  String name,
  bool preferred,
});
typedef _Packet = ({int pts, Uint8List data, bool key});

Future<void> muxHlsGlitch(
  String output,
  List<String> files,
  List<HlsMuxTrackGlitch> tracks,
  (int, int) size,
) => Isolate.run(() => _mux(output, files, tracks, size));

void _require(bool ok) {
  if (!ok) {
    throw const DownloadFatalGlitch(
      'Missing, damaged or unsupported HLS media',
    );
  }
}

int hlsMuxSegmentLimitGlitch({required bool video}) =>
    (video ? 64 : 4) * 1024 * 1024;

Iterable<_Packet> _packets(
  Iterable<String> files, {
  required bool video,
  int? last,
}) sync* {
  for (final path in files) {
    final file = File(path);
    final size = file.lengthSync();
    _require(
      size > 0 &&
          size <= hlsMuxSegmentLimitGlitch(video: video) &&
          size % 188 == 0,
    );
    const chunk = 188 * 1024;
    late Uint8List bytes;
    final pes = BytesBuilder(copy: false);
    int? pid;
    int? counter;

    for (var pos = 0; pos <= size; pos += 188) {
      final end = pos == size;
      final i = pos % chunk;
      if (i == 0 && !end) {
        final reader = file.openSync();
        try {
          reader.setPositionSync(pos);
          bytes = reader.readSync(chunk);
          _require(bytes.length == (size - pos).clamp(0, chunk));
        } finally {
          reader.closeSync();
        }
      }
      final start = !end && bytes[i + 1] & 0x40 != 0;
      var offset = i + 4;
      if (!end) {
        _require(bytes[i] == 0x47 && bytes[i + 1] & 0x80 == 0);
        final id = (bytes[i + 1] & 31) << 8 | bytes[i + 2];
        final flags = bytes[i + 3];
        if (flags & 16 == 0 || (pid != null && pid != id)) continue;
        if (flags & 32 != 0) offset += 1 + bytes[offset];
        _require(offset < i + 188);
        if (pid == null) {
          if (!start ||
              offset + 4 > i + 188 ||
              bytes[offset] != 0 ||
              bytes[offset + 1] != 0 ||
              bytes[offset + 2] != 1 ||
              (video
                  ? bytes[offset + 3] >> 4 != 14
                  : bytes[offset + 3] >> 5 != 6)) {
            continue;
          }
          pid = id;
        }
        _require(flags & 192 == 0);
        _require(counter == null || flags & 15 == (counter + 1) & 15);
        counter = flags & 15;
      }
      if ((start || end) && pes.isNotEmpty) {
        final p = pes.takeBytes();
        _require(
          p.length >= 14 &&
              p[0] == 0 &&
              p[1] == 0 &&
              p[2] == 1 &&
              p[7] & 128 != 0 &&
              p[8] >= 5 &&
              p[9] & p[11] & p[13] & 1 == 1 &&
              9 + p[8] < p.length,
        );
        final length = p[4] << 8 | p[5];
        _require(length == 0 || length + 6 == p.length);
        var pts =
            ((p[9] & 14) << 29) |
            (p[10] << 22) |
            ((p[11] & 254) << 14) |
            (p[12] << 7) |
            (p[13] >> 1);
        if (last != null) {
          pts = last + (pts - last).toSigned(33);
          _require((pts - last).abs() < 180000);
        }
        last = pts;
        yield (pts: pts, data: Uint8List.sublistView(p, 9 + p[8]), key: false);
      }
      if (end) break;

      pes.add(Uint8List.sublistView(bytes, offset, i + 188));
      _require(pes.length <= (video ? 16 * 1024 * 1024 : 65541));
    }
    _require(pid != null);
  }
}

class _Audio {
  int rate = 0;
  int channels = 0;
  int config = 0;

  Iterable<_Packet> frames(Iterable<String> files, int origin) sync* {
    const rates = [
      96000,
      88200,
      64000,
      48000,
      44100,
      32000,
      24000,
      22050,
      16000,
      12000,
      11025,
      8000,
      7350,
    ];
    int? expected;
    for (final packet in _packets(files, video: false, last: origin)) {
      if (expected != null) _require((packet.pts - expected).abs() < 4500);
      final b = packet.data;
      var frame = 0;
      for (var i = 0; i < b.length;) {
        _require(
          i + 7 <= b.length &&
              b[i] == 255 &&
              b[i + 1] & 246 == 240 &&
              b[i + 6] & 3 == 0,
        );
        final index = b[i + 2] >> 2 & 15;
        final count = (b[i + 2] & 1) << 2 | b[i + 3] >> 6;
        final value = ((b[i + 2] >> 6) + 1) << 11 | index << 7 | count << 3;
        _require(
          index < rates.length && count > 0 && (config == 0 || config == value),
        );
        config = value;
        channels = count == 7 ? 8 : count;
        rate = rates[index];
        final header = b[i + 1] & 1 == 1 ? 7 : 9;
        final length = (b[i + 3] & 3) << 11 | b[i + 4] << 3 | b[i + 5] >> 5;
        _require(length > header && i + length <= b.length);
        int time() => packet.pts + (frame * 1024 * 90000 / rate).round();
        yield (
          pts: time(),
          data: Uint8List.sublistView(b, i + header, i + length),
          key: true,
        );
        frame++;
        expected = time();
        i += length;
      }
    }
  }
}

Iterable<_Packet> _video(Iterable<String> files, BytesBuilder config) sync* {
  Uint8List? sps;
  for (final packet in _packets(files, video: true)) {
    final b = packet.data;
    final out = BytesBuilder(copy: false);
    var start = 0;
    var key = false;
    var picture = false;
    void unit(int end) {
      _require(start > 0 && start < end);
      final type = b[start] & 31;
      if (type == 5) key = true;
      if (type == 5 || type == 1) picture = true;
      final nal = Uint8List.sublistView(b, start, end);
      if (type == 7) sps = nal;
      if (type == 8 && config.isEmpty) {
        final header = sps;
        _require(
          header != null &&
              header.length >= 4 &&
              header.length <= 65535 &&
              nal.length <= 65535,
        );
        config.add([
          1,
          header![1],
          header[2],
          header[3],
          255,
          225,
          ..._uint(header.length, 2),
          ...header,
          1,
          ..._uint(nal.length, 2),
          ...nal,
        ]);
      }
      out
        ..add(_uint(nal.length, 4))
        ..add(nal);
    }

    for (var i = 2; i < b.length; i++) {
      if (b[i] != 1 || b[i - 1] != 0 || b[i - 2] != 0) continue;
      if (start != 0) unit(i > 2 && b[i - 3] == 0 ? i - 3 : i - 2);
      start = i + 1;
      i += 2;
    }
    unit(b.length);
    _require(picture);
    yield (pts: packet.pts, data: out.takeBytes(), key: key);
  }
}

Uint8List _uint(int value, [int? width]) {
  final bytes = ByteData(8)..setUint64(0, value);
  return bytes.buffer.asUint8List(
    8 - (width ?? (value.bitLength + 7) ~/ 8).clamp(1, 8),
  );
}

Uint8List _float(double n) =>
    (ByteData(8)..setFloat64(0, n)).buffer.asUint8List();

Uint8List _length(int n) {
  final bits = ((n + 1).bitLength + 6) ~/ 7 * 7;
  return _uint((1 << bits) | n);
}

Uint8List _element(int id, Object data) {
  final bytes = switch (data) {
    int n => _uint(n),
    String s => utf8.encode(s),
    List<int> b => b,
    _ => throw StateError('Invalid element'),
  };
  return (BytesBuilder(copy: false)
        ..add(_uint(id))
        ..add(_length(bytes.length))
        ..add(bytes))
      .takeBytes();
}

Uint8List _tracks(
  Uint8List config,
  (int, int) size,
  List<HlsMuxTrackGlitch> tracks,
  List<_Audio> audio,
) {
  final preferred = tracks
      .indexWhere((t) => t.preferred)
      .clamp(0, tracks.length - 1);
  Uint8List entry(
    int id,
    int type,
    String codec,
    Uint8List data,
    List<int> fields,
  ) => _element(0xae, [
    ..._element(0xd7, id),
    ..._element(0x73c5, id),
    ..._element(0x83, type),
    ..._element(0x86, codec),
    ..._element(0x63a2, data),
    ...fields,
  ]);
  return _element(0x1654ae6b, [
    ...entry(1, 1, 'V_MPEG4/ISO/AVC', config, [
      ..._element(0x22b59c, 'und'),
      ..._element(0xe0, [
        ..._element(0xb0, size.$1),
        ..._element(0xba, size.$2),
      ]),
    ]),
    for (final (i, track) in tracks.indexed)
      ...entry(i + 2, 2, 'A_AAC', _uint(audio[i].config, 2), [
        ..._element(0x88, i == preferred ? 1 : 0),
        ..._element(0x22b59c, track.language),
        ..._element(0x536e, track.name),
        ..._element(0xe1, [
          ..._element(0xb5, _float(audio[i].rate.toDouble())),
          ..._element(0x9f, audio[i].channels),
        ]),
      ]),
  ]);
}

void _mux(
  String output,
  List<String> files,
  List<HlsMuxTrackGlitch> tracks,
  (int, int) size,
) {
  _require(tracks.isNotEmpty && tracks.length <= 16);
  final config = BytesBuilder();
  final audio = [for (final _ in tracks) _Audio()];
  final video = _video(files.take(tracks.first.first), config).iterator;
  _require(video.moveNext() && config.isNotEmpty && video.current.key);
  final origin = video.current.pts;
  final iterators = [video];
  var start = origin;
  for (final (i, track) in tracks.indexed) {
    final end = i + 1 < tracks.length ? tracks[i + 1].first : files.length;
    final segments = files.getRange(track.first, end);
    final it = audio[i].frames(segments, origin).iterator;
    _require(it.moveNext());
    iterators.add(it);
    if (it.current.pts < start) start = it.current.pts;
  }
  _require(iterators.every((it) => it.current.pts - start < 90000));
  final stop = File('$output.stop');
  final sink = File(output).openSync(mode: FileMode.write);
  try {
    sink.writeFromSync(
      _element(0x1a45dfa3, [
        ..._element(0x4282, 'matroska'),
        ..._element(0x4287, 4),
        ..._element(0x4285, 2),
      ]),
    );
    int begin(int id) {
      sink.writeFromSync(_uint(id));
      sink.writeFromSync(_uint(1 << 56, 8));
      return sink.positionSync();
    }

    void finish(int start) {
      final end = sink.positionSync();
      sink.setPositionSync(start - 8);
      sink.writeFromSync(_uint((1 << 56) | (end - start), 8));
      sink.setPositionSync(end);
    }

    final segment = begin(0x18538067);
    final info = sink.positionSync();
    void writeInfo(int ms) => sink.writeFromSync(
      _element(0x1549a966, [
        ..._element(0x2ad7b1, 1000000),
        ..._element(0x4489, _float(ms.toDouble())),
        ..._element(0x4d80, 'Glitch'),
        ..._element(0x5741, 'Glitch'),
      ]),
    );
    writeInfo(0);
    sink.writeFromSync(_tracks(config.takeBytes(), size, tracks, audio));
    final active = List.generate(iterators.length, (i) => i);
    final ends = List.filled(iterators.length, 0);
    var pictures = 0;
    final blocks = BytesBuilder(copy: false);
    void flush() {
      if (blocks.isNotEmpty) sink.writeFromSync(blocks.takeBytes());
    }

    var cluster = -1;
    var position = 0;
    while (active.isNotEmpty) {
      final i = active.reduce(
        (a, b) => iterators[a].current.pts <= iterators[b].current.pts ? a : b,
      );
      final it = iterators[i];
      final frame = it.current;
      final ms = ((frame.pts - start) / 90).round();
      _require(ms >= 0 && ms - cluster >= -32768);
      if (cluster < 0 || (i == 0 && frame.key) || ms - cluster > 30000) {
        if (stop.existsSync()) throw const DownloadCancelledGlitch();
        flush();
        if (position != 0) finish(position);
        cluster = ms;
        position = begin(0x1f43b675);
        sink.writeFromSync(_element(0xe7, cluster));
      }
      blocks
        ..addByte(0xa3)
        ..add(_length(frame.data.length + 4))
        ..add([0x81 + i, ..._uint(ms - cluster, 2), frame.key ? 128 : 0])
        ..add(frame.data);
      if (blocks.length >= 65536) flush();
      if (i == 0) pictures++;
      if (ms > ends[i]) ends[i] = ms;
      if (!it.moveNext()) active.remove(i);
    }
    flush();
    final elapsed = ends.first - ((origin - start) / 90).round();
    _require(pictures > 1 && elapsed > 0);
    ends.first += (elapsed / (pictures - 1)).round();
    for (final (index, track) in audio.indexed) {
      ends[index + 1] += (1024000 / track.rate).round();
      _require((ends[index + 1] - ends.first).abs() < 500);
    }
    finish(position);
    finish(segment);
    sink.setPositionSync(info);
    writeInfo(ends.reduce((a, b) => a > b ? a : b));
    sink.flushSync();
  } finally {
    sink.closeSync();
  }
}
