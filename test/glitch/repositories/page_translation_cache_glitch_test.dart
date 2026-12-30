import 'dart:io';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart';
import 'package:mangayomi/utils/extension_request.dart';

void main() {
  late Directory dir;
  late PageTranslationCacheGlitch store;
  late File file;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('page-cache-test');
    store = PageTranslationCacheGlitch(() async => dir);
    file = File('${dir.path}/glitch_translate/${'a' * 64}.json');
  });
  tearDown(() async {
    store.dispose();
    await dir.delete(recursive: true);
  });
  Future<void> save(File target, String owner, [int? expected]) =>
      store.write(target, owner, expected ?? store.version(owner), () async {
        await target.parent.create(recursive: true);
        await target.writeAsString('[]');
      });
  Future<String?> read(String owner) =>
      store.read(file, owner, store.version(owner), file.readAsString);

  test(
    'unknown page deletion invalidates only unclassified completion markers',
    () async {
      final old = File('${dir.path}/glitch_translate/${'c' * 32}.json');
      final marker = File('${dir.path}/glitch_translate/chapters/${'d' * 32}');
      final known = File(
        '${dir.path}/glitch_translate/chapters-v2/${'e' * 32}',
      );
      await old.create(recursive: true);
      await marker.create(recursive: true);
      await save(known, '3:4');
      expect((await store.list())[null]!.length, 2);
      await store.delete(null, onlyPath: '${'c' * 32}.json');
      expect(await old.exists(), isFalse);
      expect(await marker.exists(), isFalse);
      expect(await known.exists(), isTrue);
    },
  );
  test(
    'shared page keeps the other series and final owner removes bytes',
    () async {
      await save(file, '1:2');
      await read('3:4');
      await store.delete('1:2');
      expect(await file.exists(), isTrue);
      expect((await store.list()).keys, ['3:4']);
      await store.delete('3:4');
      expect(await file.exists(), isFalse);
      expect(await store.list(), isEmpty);
    },
  );
  test(
    'legacy is explicit and deleting it keeps known shared owners',
    () async {
      await file.create(recursive: true);
      await file.writeAsString('[]');
      await read('1:2');
      expect((await store.list()).keys, containsAll([null, '1:2']));
      await store.delete(null, onlyPath: '${'a' * 64}.json');
      expect((await store.list()).keys, ['1:2']);
      expect(await file.exists(), isTrue);
      await store.delete('1:2');
      expect(await file.exists(), isFalse);
    },
  );
  test('series deletion invalidates pending writes without affecting another series', () async {
    final first = store.version('1:2');
    final other = store.version('3:4');
    await store.delete('1:0', series: true);
    await expectLater(
      save(file, '1:2', first),
      throwsA(isA<GlitchRequestCancelled>()),
    );
    await save(file, '3:4', other);
    expect(await file.exists(), isTrue);
  });
  test(
    'delete waits for a running writer then removes its file and ownership',
    () async {
      final entered = Completer<void>(), release = Completer<void>();
      final writing = store.write(file, '1:2', store.version('1:2'), () async {
        entered.complete();
        await release.future;
        await file.writeAsString('[]');
      });
      await entered.future;
      final stopped = expectLater(
        writing,
        throwsA(isA<GlitchRequestCancelled>()),
      );
      final deleting = store.delete('1:2');
      release.complete();
      await stopped;
      await deleting;
      expect(await file.exists(), isFalse);
      expect(await store.list(), isEmpty);
    },
  );
  test('invalid metadata fails closed and preserves cached bytes', () async {
    await save(file, '1:2');
    await File('${dir.path}/glitch_translate/owners-v1/${'a' * 64}.json')
        .writeAsString('{bad');
    final reopened = PageTranslationCacheGlitch(() async => dir);
    await expectLater(reopened.delete('1:2'), throwsFormatException);
    expect(await file.readAsString(), '[]');
    reopened.dispose();
  });
  test('path traversal and symlink reads cannot enter the cache', () async {
    final outside = File('${dir.path}/outside')..writeAsStringSync('original');
    await expectLater(
      store.write(outside, '1:2', 0, () async {}),
      throwsFormatException,
    );
    await file.parent.create(recursive: true);
    await Link(file.path).create(outside.path);
    await expectLater(read('1:2'), throwsA(isA<FileSystemException>()));
    expect(await outside.readAsString(), 'original');
    expect(
      () => store.delete(null, onlyPath: '../outside'),
      throwsFormatException,
    );
  });
  test(
    'known legacy completion marker is owned and removed with its chapter',
    () async {
      final marker = File(
        '${dir.path}/glitch_translate/chapters-v2/${'b' * 32}',
      );
      await marker.create(recursive: true);
      await store.read(marker, '1:2', 0, () async => true);
      expect((await store.list()).keys, ['1:2']);
      await store.delete('1:2');
      expect(await marker.exists(), isFalse);
    },
  );
  test('full clear invalidates writers and forgets the old index', () async {
    await save(file, '1:2');
    final version = store.version('1:2');
    await store.clearAll(() => file.parent.delete(recursive: true));
    await expectLater(
      save(file, '1:2', version),
      throwsA(isA<GlitchRequestCancelled>()),
    );
    await save(file, '3:4');
    expect((await store.list()).keys, ['3:4']);
  });
}
