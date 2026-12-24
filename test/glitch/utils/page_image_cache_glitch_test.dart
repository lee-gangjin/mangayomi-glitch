import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('page-cache-');
  });

  tearDown(() => directory.delete(recursive: true));

  Future<File> cache(FutureOr<Uint8List> Function() bytes) =>
      cacheImageBytesToTempFile(
        tempDir: directory,
        baseName: 'page',
        extension: '.png',
        bytesProvider: bytes,
      );

  test('a late writer leaves the published page intact', () async {
    final started = Completer<void>();
    final pending = Completer<Uint8List>();
    final slow = cache(() {
      started.complete();
      return pending.future;
    });
    await started.future;
    final page = await cache(() => Uint8List.fromList([1, 2, 3]));
    pending.complete(Uint8List.fromList([4]));
    expect((await slow).path, page.path);
    expect(await page.readAsBytes(), [1, 2, 3]);
    expect(await directory.list().toList(), hasLength(1));
  });

  test('an interrupted empty file is rebuilt once', () async {
    await File('${directory.path}/page.png').create();
    await cache(() => Uint8List.fromList([1, 2, 3]));
    final page = await cache(() => fail('unexpected cache miss'));
    expect(await page.readAsBytes(), [1, 2, 3]);
  });
}
