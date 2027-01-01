import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/live_sync/compressed_glitch.dart';

class _TrackedBytes extends ListBase<int> {
  _TrackedBytes(this.bytes);
  final List<int> bytes;
  int highestRead = -1;
  @override
  int get length => bytes.length;
  @override
  set length(int value) => throw UnsupportedError('read only');
  @override
  int operator [](int index) {
    if (index > highestRead) highestRead = index;
    return bytes[index];
  }

  @override
  void operator []=(int index, int value) =>
      throw UnsupportedError('read only');
}

void main() {
  test('valid high-ratio JSON and exact decoded limit are accepted', () {
    final text = '{"value":"${'x' * (16777216 - 12)}"}';
    expect(utf8.encode(text).length, 16777216);
    final result = decodeLiveSyncCompressedGlitch(
      gzip.encode(utf8.encode(text)),
    );
    expect((result as Map)['value'], 'x' * (16777216 - 12));
  });

  test('truncated gzip payload and invalid JSON are rejected', () async {
    final bytes = gzip.encode(utf8.encode('{"value":42}'));
    await expectLater(
      Future.sync(
        () =>
            decodeLiveSyncCompressedGlitch(bytes.sublist(0, bytes.length ~/ 2)),
      ),
      throwsFormatException,
    );
    await expectLater(
      Future.sync(() => decodeLiveSyncCompressedGlitch(gzip.encode([123]))),
      throwsFormatException,
    );
  });

  test(
    'over-limit expansion stops reading input and next decode is clean',
    () async {
      final bytes = _TrackedBytes(
        gzip.encode(
          Uint8List(64 * 1024 * 1024)..fillRange(0, 64 * 1024 * 1024, 32),
        ),
      );
      await expectLater(
        Future.sync(() => decodeLiveSyncCompressedGlitch(bytes)),
        throwsFormatException,
      );
      expect(bytes.highestRead, lessThan(bytes.length - 1));
      expect(
        decodeLiveSyncCompressedGlitch(gzip.encode(utf8.encode('{"ok":true}'))),
        {'ok': true},
      );
    },
  );
}
