import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/http/download_stream_glitch.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('apk_stream'));
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'chunks go straight to the file with progress and a done callback',
    () async {
      final file = File('${dir.path}/a.apk');
      final progress = <int>[];
      final done = Completer<void>();
      downloadToFileGlitch(
        Stream.fromIterable([List.filled(1000, 1), List.filled(500, 2)]),
        file,
        onProgress: progress.add,
        onError: (e, st) => fail('error $e'),
        onWriteFailed: (e, st) => fail('write $e'),
        onDone: () async => done.complete(),
      );
      await done.future;
      expect(progress, [1000, 1500]);
      expect(file.lengthSync(), 1500);
      expect(file.readAsBytesSync().last, 2);
    },
  );

  test('a stream error reports a network error and no done', () async {
    final file = File('${dir.path}/b.apk');
    final errored = Completer<Object>();
    var done = false;
    final controller = StreamController<List<int>>();
    downloadToFileGlitch(
      controller.stream,
      file,
      onProgress: (_) {},
      onError: (e, st) => errored.complete(e),
      onWriteFailed: (e, st) => fail('write $e'),
      onDone: () async => done = true,
    );
    controller.add([1, 2, 3]);
    controller.addError(const SocketException('reset'));
    await controller.close();
    expect(await errored.future, isA<SocketException>());
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(done, isFalse);
  });

  test('a write failure is reported as such', () async {
    final file = File('${dir.path}/missing/c.apk');
    final failed = Completer<Object>();
    downloadToFileGlitch(
      Stream.fromIterable([
        [1],
      ]),
      file,
      onProgress: (_) {},
      onError: (e, st) => fail('error $e'),
      onWriteFailed: (e, st) => failed.complete(e),
      onDone: () async => fail('done'),
    );
    expect(await failed.future, isA<FileSystemException>());
  });
}
