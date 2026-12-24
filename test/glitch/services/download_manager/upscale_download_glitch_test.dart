import 'package:mangayomi/glitch/services/upscale/remote_upscale_server_limit_glitch.dart';

import 'dart:async';
import 'dart:io';

import 'package:mangayomi/glitch/modules/manga/reader/remote_upscale_glitch.dart';

import '../upscale/fake_assistant_token_glitch.dart';

import 'package:mangayomi/glitch/modules/manga/reader/upscale_limit_glitch.dart';

import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mangayomi/modules/manga/download/providers/convert_to_cbz.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/upscale_download_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/upscaled_image_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/download_receipt_glitch.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/reg_exp_matcher.dart';

int _enlarge((String, String, int, int, String) request) {
  File('${request.$1}.calls')
      .writeAsStringSync('${request.$4}', mode: FileMode.append);
  final image = img.decodeImage(File(request.$1).readAsBytesSync())!;
  File(request.$2).writeAsBytesSync(
    img.encodePng(
      img.copyResize(image, width: image.width * 2, height: image.height * 2),
    ),
  );
  return 1;
}

int _fail((String, String, int, int, String) request) {
  File('${request.$1}.failed').writeAsStringSync('failed');
  return -1;
}

int _failSecond((String, String, int, int, String) request) =>
    request.$1.endsWith('${padIndex(1)}.jpg')
    ? _fail(request)
    : _enlarge(request);
int _limitSecond((String, String, int, int, String) request) =>
    request.$1.endsWith('${padIndex(1)}.jpg') ? -2 : _enlarge(request);
int _badOutput((String, String, int, int, String) request) {
  File(request.$2).writeAsStringSync('not a PNG');
  return 1;
}

int _cancel() => 1;

Future<int> _heldRemoteDownload(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled,
) async {
  File('${request.$1}.started').writeAsStringSync('1');
  var stop = false;
  unawaited(cancelled.then((_) => stop = true));
  final hold = File('${request.$1}.hold');
  while (hold.existsSync()) {
    if (stop) {
      hold.deleteSync();
      return 0;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  if (stop) return 0;
  if (File('${request.$1}.fail').existsSync()) return -1;
  return _enlarge((
    request.$1,
    request.$2,
    request.$3,
    request.$4,
    "test-models",
  ));
}

Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Remote download did not progress');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  fakeAssistantTokenGlitch();
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory pages;
  setUp(() {
    root = Directory.systemTemp.createTempSync('upscale-download');
    pages = Directory('${root.path}/chapter')..createSync();
  });
  tearDown(() => root.deleteSync(recursive: true));
  File source(int i) =>
      File('${pages.path}/${padIndex(i)}.jpg')
        ..writeAsBytesSync(img.encodeJpg(img.Image(width: 3 + i, height: 5)));
  UpscaleEngineGlitch engine([
    int Function((String, String, int, int, String)) run = _enlarge,
  ]) => UpscaleEngineGlitch(
    modelDirectory: (_) async => "test-models",
    serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
    directory: () async => root,
    process: run,
    coreMLProcess: (_, _, _, _, _) async => -3,
    cancelNative: _cancel,
  );

  UpscaleEngineGlitch remoteEngine({int serverCapacity = 10}) {
    const config = RemoteUpscaleConfigGlitch(
      enabled: true,
      url: 'http://test.invalid',
      concurrency: 10,
    );
    return UpscaleEngineGlitch(
      modelDirectory: (_) async => "test-models",
      serverLimit: RemoteUpscaleServerLimitGlitch(
        fetch: (_, _) async => serverCapacity,
      ),
      directory: () async => root,
      cancelNative: _cancel,
      pauseNative: (_) {},
      remoteActive: () => true,
      remoteConcurrency: () => 10,
      remoteSnapshot: () => config,
      remoteConfig: () async => config,
      remoteProcess: _heldRemoteDownload,
    );
  }

  test(
    'MetalFX keeps oversized original and marks following upscaled pages',
    () async {
      final files = List.generate(3, source);
      final original = files.first.readAsBytesSync();
      final progress = <int>[];
      var calls = 0;
      final local = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        directory: () async => root,
        remoteConfig: () async => throw StateError('unexpected remote config'),
        metalFXProcess: (input, output, limit, cancelled) async {
          calls++;
          return input == files.first.path
              ? -2
              : _enlarge((input, output, 0, 7, "test-models"));
        },
      );
      await DownloadUpscalerGlitch(
        cancelled: () => false,
        engine: local,
      ).process(
        pages,
        3,
        7,
        onPage: (done) async {
          progress.add(done);
        },
      );
      expect(calls, 3);
      expect(progress, [1, 2, 3]);
      expect(files.first.readAsBytesSync(), original);
      for (var i = 1; i < 3; i++) {
        final png = File('${pages.path}/${padIndex(i)}.png');
        expect(await isUpscaledImageGlitch(png.path), true);
        expect(files[i].existsSync(), false);
        expect(img.decodePng(png.readAsBytesSync())!.width, (3 + i) * 2);
      }
    },
  );

  test(
    'server two caps a ten-request download and refills both slots',
    () async {
      final files = List.generate(4, source);
      for (final f in files) {
        File('${f.path}.hold').writeAsStringSync('1');
      }
      final engine = remoteEngine(serverCapacity: 2);
      final task = DownloadUpscalerGlitch(
        cancelled: () => false,
        engine: engine,
      ).process(pages, 4, 3, onPage: (_) async {});
      await _until(
        () =>
            files.take(2).every((f) => File('${f.path}.started').existsSync()),
      );
      expect(engine.concurrencyLimit, 2);
      expect(File('${files[2].path}.started').existsSync(), isFalse);
      File('${files[1].path}.hold').deleteSync();
      await _until(() => File('${files[2].path}.started').existsSync());
      expect(File('${files[3].path}.started').existsSync(), isFalse);
      for (final f in files) {
        final hold = File('${f.path}.hold');
        if (hold.existsSync()) hold.deleteSync();
      }
      await task;
    },
  );

  test(
    'ten remote slots refill before slower pages finish, with ordered progress',
    () async {
      final oldLimit = UpscaleLimitGlitch.current;
      UpscaleLimitGlitch.current = 250000;
      addTearDown(() => UpscaleLimitGlitch.current = oldLimit);
      final files = List.generate(12, source);
      for (final f in files.take(10)) {
        File('${f.path}.hold').writeAsStringSync('1');
      }
      final progress = <int>[];
      var reporting = false;
      final task =
          DownloadUpscalerGlitch(
            cancelled: () => false,
            engine: remoteEngine(),
          ).process(
            pages,
            12,
            3,
            onPage: (done) async {
              expect(reporting, isFalse);
              reporting = true;
              await Future<void>.delayed(const Duration(milliseconds: 5));
              progress.add(done);
              reporting = false;
            },
          );
      await _until(
        () =>
            files.take(10).every((f) => File('${f.path}.started').existsSync()),
      );
      expect(File('${files[10].path}.started').existsSync(), isFalse);
      File('${files[5].path}.hold').deleteSync();
      await _until(() => File('${files[11].path}.started').existsSync());
      expect(File('${files[0].path}.hold').existsSync(), isTrue);
      for (final f in files.take(10)) {
        final hold = File('${f.path}.hold');
        if (hold.existsSync()) hold.deleteSync();
      }
      await task;
      expect(progress, List.generate(12, (i) => i + 1));
      for (var i = 0; i < files.length; i++) {
        expect(
          await isUpscaledImageGlitch('${pages.path}/${padIndex(i)}.png'),
          isTrue,
        );
        expect(files[i].existsSync(), isFalse);
      }
    },
  );

  test(
    'parallel cancellation settles every worker and preserves originals',
    () async {
      final oldLimit = UpscaleLimitGlitch.current;
      UpscaleLimitGlitch.current = 250000;
      addTearDown(() => UpscaleLimitGlitch.current = oldLimit);
      final files = List.generate(10, source);
      for (final f in files) {
        File('${f.path}.hold').writeAsStringSync('1');
      }
      var cancelled = false;
      final progress = <int>[];
      final task = DownloadUpscalerGlitch(
        cancelled: () => cancelled,
        engine: remoteEngine(),
      ).process(pages, 10, 3, onPage: (done) async => progress.add(done));
      final assertion = expectLater(task, throwsStateError);
      await _until(
        () => files.every((f) => File('${f.path}.started').existsSync()),
      );
      cancelled = true;
      await assertion;
      await _until(
        () => files.every((f) => !File('${f.path}.hold').existsSync()),
      );
      expect(progress, isEmpty);
      expect(files.every((f) => f.existsSync()), isTrue);
      expect(
        pages.listSync().any((f) => f.path.endsWith('.upscale-part')),
        isFalse,
      );
    },
  );

  test('remote failure preserves unsubmitted originals and settles in-flight pages', () async {
    final oldLimit = UpscaleLimitGlitch.current;
    UpscaleLimitGlitch.current = 250000;
    addTearDown(() => UpscaleLimitGlitch.current = oldLimit);
    final files = List.generate(12, source);
    for (final f in files.take(10)) {
      File('${f.path}.hold').writeAsStringSync('1');
    }
    File('${files.first.path}.fail').writeAsStringSync('1');
    final progress = <int>[];
    final task = DownloadUpscalerGlitch(
      cancelled: () => false,
      engine: remoteEngine(),
    ).process(pages, 12, 3, onPage: (done) async => progress.add(done));
    await _until(
      () => files.take(10).every((f) => File('${f.path}.started').existsSync()),
    );
    File('${files.first.path}.hold').deleteSync();
    await _until(() => progress.length == 3);
    for (final f in files.skip(10)) {
      expect(f.existsSync(), isTrue);
      expect(File('${f.path}.started').existsSync(), isFalse);
    }
    for (final f in files.skip(1).take(9)) {
      File('${f.path}.hold').deleteSync();
    }
    await task;
    expect(progress, List.generate(12, (i) => i + 1));
    expect(files.first.existsSync(), isTrue);
    for (var i = 1; i < 10; i++) {
      expect(
        await isUpscaledImageGlitch('${pages.path}/${padIndex(i)}.png'),
        isTrue,
      );
    }
  });

  for (final publicationFailure in [false, true]) {
    test(
      'parallel failure drains workers (publication: $publicationFailure)',
      () async {
        final oldLimit = UpscaleLimitGlitch.current;
        UpscaleLimitGlitch.current = 250000;
        addTearDown(() => UpscaleLimitGlitch.current = oldLimit);
        final files = List.generate(10, source);
        for (final f in files) {
          File('${f.path}.hold').writeAsStringSync('1');
        }
        if (publicationFailure) {
          Directory('${pages.path}/${padIndex(0)}.png').createSync();
        }
        final progressFailure = StateError('progress write failed');
        final task = DownloadUpscalerGlitch(
          cancelled: () => false,
          engine: remoteEngine(),
        ).process(pages, 10, 3, onPage: (_) async => throw progressFailure);
        final assertion = expectLater(
          task,
          publicationFailure
              ? throwsA(isA<FileSystemException>())
              : throwsA(same(progressFailure)),
        );
        await _until(
          () => files.every((f) => File('${f.path}.started').existsSync()),
        );
        File('${files.first.path}.hold').deleteSync();
        await assertion;
        await _until(
          () => files.every((f) => !File('${f.path}.hold').existsSync()),
        );
        expect(files.skip(1).every((f) => f.existsSync()), isTrue);
        expect(
          pages.listSync().any((f) => f.path.endsWith('.upscale-part')),
          isFalse,
        );
        if (publicationFailure) expect(files.first.existsSync(), isTrue);
      },
    );
  }

  test(
    'single-channel PNG retains marker and Flutter grayscale pixels',
    () async {
      final image = img.Image(width: 7, height: 5, numChannels: 1);
      for (var y = 0; y < image.height; y++) {
        for (var x = 0; x < image.width; x++) {
          image.setPixelR(x, y, (x * 37 + y * 17) % 256);
        }
      }
      final source = File('${root.path}/gray.png')
        ..writeAsBytesSync(img.encodePng(image));
      final marked = File('${root.path}/marked.png');
      await writeUpscaledImageGlitch(source.path, marked.path);
      final bytes = await marked.readAsBytes();
      expect(bytes[25], 0);
      expect(await isUpscaledImageGlitch(marked.path), isTrue);
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final pixels = (await frame.image.toByteData())!.buffer.asUint8List();
      expect((frame.image.width, frame.image.height), (7, 5));
      for (var y = 0; y < 5; y++) {
        for (var x = 0; x < 7; x++) {
          final value = (x * 37 + y * 17) % 256;
          final offset = (y * 7 + x) * 4;
          expect(pixels.sublist(offset, offset + 4), [
            value,
            value,
            value,
            255,
          ]);
        }
      }
      frame.image.dispose();
      codec.dispose();
    },
  );

  test('saved PNG survives restart and CBZ, decodes and bypasses every engine mode', () async {
    final originals = [source(0), source(1)];
    final done = <int>[];
    final worker = DownloadUpscalerGlitch(
      cancelled: () => false,
      engine: engine(),
    );
    await worker.process(pages, 2, 3, onPage: (n) async => done.add(n));
    expect(done, [1, 2]);
    for (var i = 0; i < 2; i++) {
      final file = findDownloadedPageFile(pages, i)!;
      expect(file.path, endsWith('.png'));
      expect(await isUpscaledImageGlitch(file.path), isTrue);
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      final frame = await codec.getNextFrame();
      expect((frame.image.width, frame.image.height), ((3 + i) * 2, 10));
      frame.image.dispose();
      codec.dispose();
      expect(originals[i].existsSync(), isFalse);
      expect(File('${originals[i].path}.calls').readAsStringSync(), '3');
    }
    source(0);
    await DownloadUpscalerGlitch(
      cancelled: () => false,
      engine: engine(_fail),
    ).process(pages, 2, 1, onPage: (_) async {});
    expect(originals[0].existsSync(), isFalse);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(
      convertToCBZProvider(pages.path, root.path, 'chapter', [
        'page0',
        'page1',
      ]).future,
    );
    expect(pages.existsSync(), isFalse);
    final archive = ZipDecoder().decodeBytes(
      File('${root.path}/chapter.cbz').readAsBytesSync(),
    );
    expect(archive.files, hasLength(2));
    for (final entry in archive.files) {
      expect(isUpscaledImageBytesGlitch(entry.content), isTrue);
      final restored = File('${root.path}/${entry.name}')
        ..writeAsBytesSync(entry.content);
      for (final mode in [1, 2, 3]) {
        final job = UpscaleJobGlitch();
        final fresh = engine(_fail);
        expect(await fresh.run(job, restored.path, mode), isNull);
        expect(job.failure, 'already_upscaled');
        fresh.cancel(job);
      }
    }
  });

  test(
    'engine failure falls back while cancellation still stops the chapter',
    () async {
      final original = source(0);
      var pagesDone = 0;
      await DownloadUpscalerGlitch(
        cancelled: () => false,
        engine: engine(_fail),
      ).process(pages, 1, 3, onPage: (_) async => pagesDone++);
      expect(original.existsSync(), isTrue);
      expect(await isUpscaledImageGlitch(original.path), isFalse);
      expect(pagesDone, 1);
      pagesDone = 0;
      final paused = engine();
      final owner = Object();
      paused.setPaused(owner, true);
      var cancelled = false;
      final task = DownloadUpscalerGlitch(
        cancelled: () => cancelled,
        engine: paused,
      ).process(pages, 1, 2, onPage: (_) async => pagesDone++);
      final assertion = expectLater(
        task.timeout(const Duration(seconds: 3)),
        throwsStateError,
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      cancelled = true;
      await assertion;
      paused.setPaused(owner, false);
      expect(original.existsSync(), isTrue);
      expect(pagesDone, 0);
      await DownloadUpscalerGlitch(
        cancelled: () => false,
        engine: engine(),
      ).process(pages, 1, 2, onPage: (_) async => pagesDone++);
      expect(pagesDone, 1);
      expect(
        await isUpscaledImageGlitch(findDownloadedPageFile(pages, 0)!.path),
        isTrue,
      );
    },
  );

  test(
    'fallback preserves every original and archives the complete chapter',
    () async {
      final originals = List.generate(3, source);
      final bytes = [for (final f in originals) f.readAsBytesSync()];
      final done = <int>[];
      await DownloadUpscalerGlitch(
        cancelled: () => false,
        engine: engine(_fail),
      ).process(pages, 3, 3, onPage: (n) async => done.add(n));
      expect(done, [1, 2, 3]);
      for (var i = 0; i < 3; i++) {
        expect(originals[i].readAsBytesSync(), bytes[i]);
        expect(File('${originals[i].path}.failed').existsSync(), i == 0);
        expect(File('${pages.path}/${padIndex(i)}.png').existsSync(), false);
      }
      File('${originals.first.path}.failed').deleteSync();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(
        convertToCBZProvider(
          pages.path,
          root.path,
          'fallback',
          List.generate(3, (i) => '${pages.path}/${padIndex(i)}'),
        ).future,
      );
      final archive = ZipDecoder().decodeBytes(
        File('${root.path}/fallback.cbz').readAsBytesSync(),
      );
      expect(archive.files, hasLength(3));
      for (var i = 0; i < 3; i++) {
        final entry = archive.files.singleWhere(
          (e) => e.name.endsWith('${padIndex(i)}.jpg'),
        );
        expect(entry.content, bytes[i]);
      }
    },
  );

  test(
    'mid-chapter failure keeps completed upscales and remaining originals',
    () async {
      final originals = List.generate(3, source);
      await DownloadUpscalerGlitch(
        cancelled: () => false,
        engine: engine(_failSecond),
      ).process(pages, 3, 3, onPage: (_) async {});
      expect(
        await isUpscaledImageGlitch(findDownloadedPageFile(pages, 0)!.path),
        true,
      );
      expect(originals[0].existsSync(), false);
      expect(originals[1].existsSync(), true);
      expect(originals[2].existsSync(), true);
      expect(File('${originals[2].path}.calls').existsSync(), false);
    },
  );

  test(
    'malformed upscale output preserves an original PNG byte for byte',
    () async {
      final original = File('${pages.path}/${padIndex(0)}.png')
        ..writeAsBytesSync(img.encodePng(img.Image(width: 3, height: 5)));
      final bytes = original.readAsBytesSync();
      await DownloadUpscalerGlitch(
        cancelled: () => false,
        engine: engine(_badOutput),
      ).process(pages, 1, 3, onPage: (_) async {});
      expect(original.readAsBytesSync(), bytes);
      expect(await isUpscaledImageGlitch(original.path), false);
      expect(File('${original.path}.upscale-part').existsSync(), false);
    },
  );

  test(
    'missing or empty later originals never finish a fallback chapter',
    () async {
      source(0);
      for (final empty in [false, true]) {
        if (empty) {
          File('${pages.path}/${padIndex(1)}.jpg').writeAsBytesSync([]);
        }
        final done = <int>[];
        await expectLater(
          DownloadUpscalerGlitch(
            cancelled: () => false,
            engine: engine(_fail),
          ).process(pages, 2, 3, onPage: (n) async => done.add(n)),
          throwsA(isA<FileSystemException>()),
        );
        expect(done, [1]);
      }
    },
  );

  test('publication failure is not swallowed as an engine fallback', () async {
    final original = source(0);
    Directory('${pages.path}/${padIndex(0)}.png').createSync();
    var done = 0;
    await expectLater(
      DownloadUpscalerGlitch(
        cancelled: () => false,
        engine: engine(),
      ).process(pages, 1, 3, onPage: (_) async => done++),
      throwsA(isA<FileSystemException>()),
    );
    expect(done, 0);
    expect(original.existsSync(), true);
  });
  test(
    'pages are upscaled as they arrive and survive a page that never does',
    () async {
      var arrival = Completer<bool>();
      void signal(bool more) {
        final current = arrival;
        if (more) arrival = Completer<bool>();
        current.complete(more);
      }

      PageUrl page(int i) =>
          PageUrl('u$i', fileName: '${pages.path}/${padIndex(i)}');
      Future<void> receive(int i) async {
        await writeDownloadReceipt(page(i), source(i), extension: '.jpg');
        signal(true);
      }

      final progress = <int>[];
      final task =
          DownloadUpscalerGlitch(
            cancelled: () => false,
            engine: engine(),
          ).process(
            pages,
            3,
            3,
            onPage: (done) async => progress.add(done),
            arrived: (i) async {
              while (true) {
                final more = arrival.future;
                if (verifiedDownloadImageGlitch(page(i)) != null ||
                    !await more) {
                  return;
                }
              }
            },
          );
      final failure = expectLater(task, throwsA(isA<FileSystemException>()));
      await receive(1);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(progress, isEmpty);
      await receive(0);
      await _until(() => progress.length == 2);
      signal(false);
      await failure;
      for (var i = 0; i < 2; i++) {
        final saved = verifiedDownloadImageGlitch(page(i))!;
        expect(saved.path, endsWith('.png'));
        expect(await isUpscaledImageGlitch(saved.path), true);
      }
    },
  );

  test(
    'a page over the size limit stays original and the rest continue',
    () async {
      final files = List.generate(3, source);
      final original = files[1].readAsBytesSync();
      await DownloadUpscalerGlitch(
        cancelled: () => false,
        engine: engine(_limitSecond),
      ).process(pages, 3, 3, onPage: (_) async {});
      expect(files[1].readAsBytesSync(), original);
      for (final i in [0, 2]) {
        expect(
          await isUpscaledImageGlitch('${pages.path}/${padIndex(i)}.png'),
          true,
        );
      }
    },
  );

  test(
    'a generated result leaves the reader cache and a reader result is reused',
    () async {
      final files = List.generate(2, source);
      final cache = Directory('${root.path}/upscale_glitch_v1');
      final shared = engine();
      final read = File('${root.path}/read.jpg')
        ..writeAsBytesSync(files[0].readAsBytesSync());
      final reader = UpscaleJobGlitch();
      expect(await shared.run(reader, read.path, 3), isNotNull);
      shared.cancel(reader);
      final made = cache.listSync().single.path;
      await DownloadUpscalerGlitch(
        cancelled: () => false,
        engine: shared,
      ).process(pages, 2, 3, onPage: (_) async {});
      expect(cache.listSync().map((file) => file.path), [made]);
      expect(File('${files[0].path}.calls').existsSync(), false);
      expect(File('${files[1].path}.calls').readAsStringSync(), '3');
      for (var i = 0; i < 2; i++) {
        expect(
          await isUpscaledImageGlitch('${pages.path}/${padIndex(i)}.png'),
          true,
        );
      }
    },
  );

  test('a result stays in the cache while a reader page is open', () async {
    source(0);
    final shared = engine();
    final read = File('${root.path}/read.jpg')
      ..writeAsBytesSync(img.encodeJpg(img.Image(width: 9, height: 9)));
    final reader = UpscaleJobGlitch();
    await shared.run(reader, read.path, 3);
    await DownloadUpscalerGlitch(
      cancelled: () => false,
      engine: shared,
    ).process(pages, 1, 3, onPage: (_) async {});
    expect(
      Directory('${root.path}/upscale_glitch_v1').listSync(),
      hasLength(2),
    );
    shared.cancel(reader);
  });
}
