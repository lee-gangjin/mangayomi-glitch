import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/upscale/model_catalog_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/model_store_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart';
import 'package:mangayomi/glitch/providers/neural_engine_glitch.dart';

class _NeuralEnabled extends NeuralEngineNotifierGlitch {
  @override
  Future<bool> build() async => true;
}

class _Setting extends MangaUpscaleSettingGlitch {
  @override
  Future<MangaUpscaleModeGlitch> build() async =>
      MangaUpscaleModeGlitch.janaiSpan;
}

void main() {
  late Directory root;
  late HttpServer server;
  late List<int> zip;
  late Map<String, dynamic> metadata;
  late UpscaleModelStoreGlitch store;
  late Future<void> Function(HttpRequest) serve;
  setUp(() async {
    root = Directory.systemTemp.createTempSync('glitch-model-test');
    final bytes = List<int>.generate(4096, (i) => i % 251);
    zip = ZipEncoder().encode(
      Archive()..addFile(ArchiveFile('weights.bin', bytes.length, bytes)),
    );
    metadata = {
      'size': zip.length,
      'sha256': sha256.convert(zip).toString(),
      'files': {
        'weights.bin': {
          'size': bytes.length,
          'sha256': sha256.convert(bytes).toString(),
        },
      },
    };
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    serve = (request) async {
      request.response.add(zip);
      await request.response.close();
    };
    server.listen((request) => unawaited(serve(request)));
    store = UpscaleModelStoreGlitch(
      directory: () async => root,
      platform: 'desktop',
      baseUrl: 'http://127.0.0.1:${server.port}',
      catalog: {
        for (final mode in [1, 2, 3, 4, 8]) 'desktop-$mode': metadata,
      },
    );
  });
  tearDown(() async {
    await server.close(force: true);
    store.dispose();
    await root.delete(recursive: true);
  });

  test('no startup download; offline installed model can be leased and deletion waits', () async {
    var requests = 0;
    serve = (request) async {
      requests++;
      request.response.add(zip);
      await request.response.close();
    };
    await store.load();
    expect(requests, 0);
    await Future.wait([store.download(8), store.download(8)]);
    expect(requests, 1);
    serve = (request) async {
      request.response.statusCode = 503;
      await request.response.close();
    };
    final path = await store.acquire(8);
    expect(path, isNotNull);
    await expectLater(store.remove(8), throwsStateError);
    store.release(8);
    await store.remove(8);
    await expectLater(store.download(8), throwsA(isA<HttpException>()));
    expect(store.progress, isEmpty);
    serve = (request) async {
      request.response.add(zip);
      await request.response.close();
    };
    await store.download(8);
    expect(await store.pathFor(8), isNotNull);
  });

  test('corrupt or symlinked installed bytes never reach a loader', () async {
    await store.download(1);
    final path = (await store.pathFor(1))!;
    final file = File('$path/weights.bin');
    await file.writeAsBytes([0]);
    expect(await store.acquire(1), isNull);
    expect(store.installedModes, isEmpty);
    await store.download(1);
    final outside = File('${root.path}/original')
      ..writeAsBytesSync(await file.readAsBytes());
    await file.delete();
    await Link(file.path).create(outside.path);
    expect(await store.acquire(1), isNull);
    await store.remove(1);
    expect(await outside.exists(), isTrue);
  });

  test('write failure leaves no installation and allows retry', () async {
    await store.load();
    final blocked = Directory(
      '${root.path}/glitch_models/1/desktop/1.zip.part',
    );
    await blocked.create();
    await expectLater(store.download(1), throwsA(isA<FileSystemException>()));
    expect(store.progress, isEmpty);
    expect(await store.pathFor(1), isNull);
    await blocked.delete();
    await store.download(1);
    expect(await store.pathFor(1), isNotNull);
  });

  test(
    'restart removes abandoned staging and links without touching originals',
    () async {
      final directory = Directory('${root.path}/glitch_models/1/desktop');
      await directory.create(recursive: true);
      final original = File('${root.path}/original')..writeAsStringSync('keep');
      await Link('${directory.path}/1.zip.part').create(original.path);
      await Directory('${directory.path}/2.part').create();
      await store.load();
      expect(await Link('${directory.path}/1.zip.part').exists(), isFalse);
      expect(await Directory('${directory.path}/2.part').exists(), isFalse);
      await store.download(1);
      expect(await original.readAsString(), 'keep');
    },
  );

  test('download verifies, installs atomically, survives reload and deletes locally', () async {
    await store.load();
    expect(await store.pathFor(8), isNull);
    await store.download(8);
    final path = await store.pathFor(8);
    expect(path, isNotNull);
    expect(File('$path/weights.bin').lengthSync(), 4096);
    final fresh = UpscaleModelStoreGlitch(
      directory: () async => root,
      platform: 'desktop',
      catalog: store.catalog,
    );
    await fresh.load();
    expect(fresh.installedModes, {8});
    await store.remove(8);
    expect(await store.pathFor(8), isNull);
    expect(await Directory(path!).exists(), isFalse);
    fresh.dispose();
  });

  test(
    'bad checksum and truncated downloads never become selectable',
    () async {
      final good = zip;
      zip = [for (final b in zip) b ^ 1];
      await expectLater(store.download(1), throwsFormatException);
      expect(store.installedModes, isEmpty);
      zip = good.sublist(0, good.length - 1);
      await expectLater(store.download(1), throwsFormatException);
      expect(store.progress, isEmpty);
      expect(await store.pathFor(1), isNull);
      expect(
        await root
            .list(recursive: true)
            .where((f) => f.path.endsWith('.part'))
            .isEmpty,
        isTrue,
      );
    },
  );

  test(
    'unexpected archive files are rejected even with a valid zip checksum',
    () async {
      zip = ZipEncoder().encode(
        Archive()..addFile(ArchiveFile('../escaped.bin', 3, [1, 2, 3])),
      );
      metadata['size'] = zip.length;
      metadata['sha256'] = sha256.convert(zip).toString();
      await expectLater(store.download(1), throwsFormatException);
      expect(store.installedModes, isEmpty);
      expect(store.progress, isEmpty);
      expect(
        await root.list(recursive: true).where((file) => file is File).isEmpty,
        isTrue,
      );
    },
  );

  test('an incomplete archive cannot be installed', () async {
    (metadata['files'] as Map)['missing.bin'] = {'size': 0, 'sha256': ''};
    await expectLater(store.download(1), throwsFormatException);
    expect(store.installedModes, isEmpty);
    expect(store.progress, isEmpty);
    expect(
      await root.list(recursive: true).where((file) => file is File).isEmpty,
      isTrue,
    );
  });

  test(
    'a large entry is extracted and verified without loading it whole',
    () async {
      final big = Uint8List(96 << 20);
      final zipFile = File('${root.path}/big.zip');
      final encoder = ZipFileEncoder()..create(zipFile.path);
      encoder.addArchiveFile(ArchiveFile.bytes('weights.bin', big));
      await encoder.close();
      final spec = {
        'files': {
          'weights.bin': {
            'size': big.length,
            'sha256': sha256.convert(big).toString(),
          },
        },
      };
      final staged = Directory('${root.path}/staged');
      final before = ProcessInfo.currentRss;
      extractUpscaleModelGlitch((zipFile.path, staged.path, spec));
      expect(verifyUpscaleModelGlitch((staged.path, spec)), isTrue);
      expect(ProcessInfo.currentRss - before, lessThan(big.length));
      expect(File('${staged.path}/weights.bin').lengthSync(), big.length);
    },
  );

  test('cancel cleans partial data and retry succeeds', () async {
    final started = Completer<void>();
    final finish = Completer<void>();
    serve = (request) async {
      request.response.add(zip.sublist(0, 8));
      await request.response.flush();
      started.complete();
      await finish.future;
      await request.response.close();
    };
    final download = store.download(3);
    await started.future;
    store.cancel(3);
    finish.complete();
    await download;
    expect(store.installedModes, isEmpty);
    expect(store.progress, isEmpty);
    serve = (request) async {
      request.response.add(zip);
      await request.response.close();
    };
    await store.download(3);
    expect(store.installedModes, {3});
  });

  test('reload rejects files deleted or corrupted outside the app', () async {
    await store.download(4);
    File('${await store.pathFor(4)}/weights.bin').writeAsStringSync('broken');
    final fresh = UpscaleModelStoreGlitch(
      directory: () async => root,
      platform: 'desktop',
      catalog: store.catalog,
    );
    await fresh.load();
    expect(fresh.installedModes, isEmpty);
    fresh.dispose();
  });

  group('models kept in the old cache folder', () {
    late Directory old;
    late UpscaleModelStoreGlitch moved;
    File weights(Directory base, int mode) =>
        File('${base.path}/glitch_models/1/desktop/$mode/weights.bin');
    setUp(() async {
      old = Directory('${root.path}/cache')..createSync();
      final cached = UpscaleModelStoreGlitch(
        directory: () async => old,
        platform: 'desktop',
        baseUrl: store.baseUrl,
        catalog: store.catalog,
      );
      await cached.download(1);
      await cached.download(4);
      cached.dispose();
      moved = UpscaleModelStoreGlitch(
        directory: () async => root,
        oldDirectory: () async => old,
        platform: 'desktop',
        baseUrl: store.baseUrl,
        catalog: store.catalog,
      );
    });
    tearDown(() => moved.dispose());

    test('move once without another download', () async {
      serve = (request) async => fail('downloaded again');
      await moved.load();
      expect(moved.installedModes, {1, 4});
      expect(await moved.pathFor(4), weights(root, 4).parent.path);
      expect(Directory('${old.path}/glitch_models').existsSync(), isFalse);
    });

    test('stay in use where they are when the move fails', () async {
      // A file in the way fails the rename for root too, which CI runs as.
      final targets = [
        for (final mode in [1, 4])
          File(weights(root, mode).parent.path)..createSync(recursive: true),
      ];
      await moved.load();
      for (final target in targets) {
        target.deleteSync();
      }
      expect(moved.installedModes, {1, 4});
      expect(await moved.pathFor(1), weights(old, 1).parent.path);
      await moved.remove(1);
      expect(weights(old, 1).existsSync(), isFalse);
      await moved.download(1);
      expect(await moved.pathFor(1), weights(root, 1).parent.path);
      expect(weights(old, 4).existsSync(), isTrue);
    }, skip: Platform.isWindows);

    test('stay behind when the system removed some of their files', () async {
      weights(old, 1).renameSync('${weights(old, 1).path}.rest');
      await moved.load();
      expect(moved.installedModes, {4});
      expect(weights(root, 1).parent.existsSync(), isFalse);
      expect(File('${weights(old, 1).path}.rest').existsSync(), isTrue);
    });

    test('never replace a model already in the new folder', () async {
      await store.download(1);
      weights(old, 1).writeAsStringSync('broken');
      await moved.load();
      expect(moved.installedModes, {1, 4});
      expect(await moved.pathFor(1), weights(root, 1).parent.path);
    });
  });

  test(
    'a model that cannot be read is kept and works on the next load',
    () async {
      await store.download(4);
      final file = File('${await store.pathFor(4)}/weights.bin');
      UpscaleModelStoreGlitch again() => UpscaleModelStoreGlitch(
        directory: () async => root,
        platform: 'desktop',
        catalog: store.catalog,
      );
      // A folder in its place is unreadable for root too, which CI runs as.
      final aside = file.renameSync('${file.path}.aside');
      Directory(file.path).createSync();
      final blocked = again();
      await blocked.load();
      Directory(file.path).deleteSync();
      aside.renameSync(file.path);
      expect(blocked.installedModes, isEmpty);
      expect(file.existsSync(), isTrue);
      final fresh = again();
      await fresh.load();
      expect(fresh.installedModes, {4});
      file.writeAsBytesSync(List.filled(4096, 0));
      final corrupt = again();
      await corrupt.load();
      expect(corrupt.installedModes, isEmpty);
      expect(file.existsSync(), isFalse);
      blocked.dispose();
      fresh.dispose();
      corrupt.dispose();
    },
    skip: Platform.isWindows,
  );

  test('download remains busy until temporary file cleanup finishes', () async {
    await store.load();
    var finished = false;
    var unlockedWithPartial = false;
    final task = store.download(1).whenComplete(() => finished = true);
    final partial = File('${root.path}/glitch_models/1/desktop/1.zip.part');
    while (!finished) {
      if (!store.progress.containsKey(1) && partial.existsSync()) {
        unlockedWithPartial = true;
      }
      await Future<void>.delayed(Duration.zero);
    }
    await task;
    expect(unlockedWithPartial, isFalse);
  });

  test('prepared NPU choices remain available without GPU files', () async {
    final previous = (
      NeuralEngineGlitch.android,
      NeuralEngineGlitch.platform,
      NeuralEngineGlitch.current,
      NeuralEngineGlitch.npuDir,
    );
    NeuralEngineGlitch.android = true;
    NeuralEngineGlitch.platform = true;
    NeuralEngineGlitch.current = true;
    NeuralEngineGlitch.npuDir = '/prepared';
    addTearDown(() {
      NeuralEngineGlitch.android = previous.$1;
      NeuralEngineGlitch.platform = previous.$2;
      NeuralEngineGlitch.current = previous.$3;
      NeuralEngineGlitch.npuDir = previous.$4;
    });
    final container = ProviderContainer(
      overrides: [
        installedUpscaleModelsProviderGlitch.overrideWith((ref) async => {}),
        neuralEngineProviderGlitch.overrideWith(_NeuralEnabled.new),
      ],
    );
    addTearDown(container.dispose);
    await container.read(installedUpscaleModelsProviderGlitch.future);
    final available = container.read(availableMangaUpscaleModesProviderGlitch);
    expect(available, contains(MangaUpscaleModeGlitch.janaiSpan));
    expect(available, isNot(contains(MangaUpscaleModeGlitch.anime4k)));
  });

  test('missing local model never invokes native code', () async {
    final source = File('${root.path}/source')..writeAsBytesSync([1, 2, 3]);
    final engine = UpscaleEngineGlitch(
      directory: () async => root,
      modelDirectory: store.pathFor,
      cancelNative: () => 1,
      pauseNative: (_) {},
      process: (_) => throw StateError('native must not run'),
    );
    final job = UpscaleJobGlitch();
    expect(await engine.run(job, source.path, 8), isNull);
    expect(job.failure, 'model_missing');
  });

  test('synced selection stays stored while unavailable locally and resumes after install', () async {
    var installed = <int>{};
    final container = ProviderContainer(
      overrides: [
        mangaUpscaleProviderGlitch.overrideWith(_Setting.new),
        installedUpscaleModelsProviderGlitch.overrideWith(
          (ref) async => installed,
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(mangaUpscaleProviderGlitch.future);
    await container.read(installedUpscaleModelsProviderGlitch.future);
    expect(
      container.read(effectiveMangaUpscaleProviderGlitch(null)).value,
      MangaUpscaleModeGlitch.off,
    );
    expect(
      container.read(mangaUpscaleProviderGlitch).value,
      MangaUpscaleModeGlitch.janaiSpan,
    );
    expect(
      container.read(availableMangaUpscaleModesProviderGlitch),
      isNot(contains(MangaUpscaleModeGlitch.janaiSpan)),
    );
    installed = {8};
    container.invalidate(installedUpscaleModelsProviderGlitch);
    await container.read(installedUpscaleModelsProviderGlitch.future);
    expect(
      container.read(effectiveMangaUpscaleProviderGlitch(null)).value,
      MangaUpscaleModeGlitch.janaiSpan,
    );
    installed = {};
    container.invalidate(installedUpscaleModelsProviderGlitch);
    await container.read(installedUpscaleModelsProviderGlitch.future);
    expect(
      container.read(effectiveMangaUpscaleProviderGlitch(null)).value,
      MangaUpscaleModeGlitch.off,
    );
    expect(
      container.read(mangaUpscaleProviderGlitch).value,
      MangaUpscaleModeGlitch.janaiSpan,
    );
  });

  test('a platform bundle overrides the shared one and a broken folder is deleted on load', () async {
    final other = List<int>.generate(2048, (i) => (i * 7) % 253);
    final otherZip = ZipEncoder().encode(
      Archive()..addFile(ArchiveFile('weights.bin', other.length, other)),
    );
    final requested = <String>[];
    serve = (request) async {
      requested.add(request.uri.path);
      request.response.add(
        request.uri.path.contains('android-') ? otherZip : zip,
      );
      await request.response.close();
    };
    final android = UpscaleModelStoreGlitch(
      directory: () async => root,
      platform: 'android',
      baseUrl: 'http://127.0.0.1:${server.port}',
      catalog: {
        'desktop-20': metadata,
        'android-20': {
          'size': otherZip.length,
          'sha256': sha256.convert(otherZip).toString(),
          'files': {
            'weights.bin': {
              'size': other.length,
              'sha256': sha256.convert(other).toString(),
            },
          },
        },
        'desktop-1': metadata,
      },
    );
    expect(android.bundleName(20), 'android-20');
    expect(android.bundleName(1), 'desktop-1');
    await android.download(20);
    expect(requested, ['/android-20.zip']);
    final path = (await android.pathFor(20))!;
    File('$path/weights.bin').writeAsBytesSync(zip);
    final fresh = UpscaleModelStoreGlitch(
      directory: () async => root,
      platform: 'android',
      catalog: android.catalog,
    );
    await fresh.load();
    expect(fresh.installedModes, isEmpty);
    expect(Directory(path).existsSync(), isFalse);
    android.dispose();
    fresh.dispose();
  });

  test('a folder of a mode without a catalog entry is deleted on load and prepare is visible', () async {
    final stale = Directory(
      '${root.path}/glitch_models/$upscaleModelRevisionGlitch/android/20',
    )..createSync(recursive: true);
    File('${stale.path}/weights.bin').writeAsBytesSync([1, 2, 3]);
    final android = UpscaleModelStoreGlitch(
      directory: () async => root,
      platform: 'android',
      catalog: {'android-21': metadata, 'desktop-1': metadata},
    );
    await android.load();
    expect(stale.existsSync(), isFalse);
    expect(android.installedModes, isEmpty);
    var seen = <bool>[];
    android.addListener(() => seen.add(android.preparing.contains(21)));
    await android.prepare(21, () async {});
    expect(seen, [true, false]);
    android.dispose();
  });
}
