import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mangayomi/modules/manga/download/providers/convert_to_cbz.dart';
import 'package:mangayomi/services/archive_reader/providers/archive_reader_providers.dart';
import 'package:mangayomi/glitch/services/download_manager/upscale_download_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/upscaled_image_glitch.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_server_limit_glitch.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/extensions/others.dart';
import 'package:mangayomi/utils/reg_exp_matcher.dart';

const _fixtures = 'test/glitch/services/download_manager/fixtures';
File _fixture(String extension) =>
    File('$_fixtures/upscale_output_glitch.$extension');

Future<int> _remote(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled,
) async {
  final ext = request.$7 == 'jpeg' ? 'jpg' : request.$7;
  File('${request.$1}.called').writeAsStringSync('called');
  await _fixture(ext).copy(request.$2);
  return 1;
}

Future<Uint8List> _pixels(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  try {
    expect([frame.image.width, frame.image.height], [32, 24]);
    return (await frame.image.toByteData())!.buffer.asUint8List();
  } finally {
    frame.image.dispose();
    codec.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('upscale-formats');
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('legacy PNG download marker remains readable and unchanged', () async {
    final legacy = File('$_fixtures/upscale_legacy_glitch.png');
    expect(await isUpscaledImageGlitch(legacy.path), isTrue);
    final target = File('${root.path}/legacy.png');
    await writeUpscaledImageGlitch(legacy.path, target.path);
    expect(target.readAsBytesSync(), legacy.readAsBytesSync());
    expect(
      await _pixels(target.readAsBytesSync()),
      await _pixels(_fixture('png').readAsBytesSync()),
    );
  });

  for (final ext in ['png', 'jpg', 'webp', 'avif']) {
    test(
      '$ext keeps encoded pixels, marker and reader dimensions through CBZ and restart',
      () async {
        final pages = Directory('${root.path}/chapter')..createSync();
        final cache = Directory('${root.path}/cache')..createSync();
        final source = File('${pages.path}/${padIndex(0)}.png')
          ..writeAsBytesSync(img.encodePng(img.Image(width: 16, height: 12)));
        final config = RemoteUpscaleConfigGlitch(
          enabled: true,
          url: 'http://test.invalid',
          format: ext == 'jpg' ? 'jpeg' : ext,
        );
        UpscaleEngineGlitch engine() => UpscaleEngineGlitch(
          modelDirectory: (_) async => "test-models",
          directory: () async => cache,
          remoteConfig: () async => config,
          remoteActive: () => true,
          remoteSnapshot: () => config,
          cancelNative: () => 1,
          pauseNative: (_) {},
          remoteProcess: _remote,
          serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 1),
        );
        final worker = DownloadUpscalerGlitch(
          cancelled: () => false,
          engine: engine(),
        );
        await worker.process(pages, 1, 3, onPage: (_) async {});
        final saved = findDownloadedPageFile(pages, 0)!;
        expect(saved.path, endsWith('.$ext'));
        expect(await isUpscaledImageGlitch(saved.path), isTrue);
        final bytes = await saved.readAsBytes();
        expect(isUpscaledImageBytesGlitch(bytes), isTrue);
        final original = await _fixture(ext).readAsBytes();
        if (ext != 'avif' || Platform.isMacOS) {
          expect(await _pixels(bytes), await _pixels(original));
        }
        if (ext == 'avif') {
          expect(bytes.sublist(0, original.length), original);
        }
        expect(isUpscaledImageBytesGlitch(original), isFalse);
        final corrupted = Uint8List.fromList(bytes);
        corrupted[latin1.decode(corrupted).indexOf('GlitchUpscale')] ^= 1;
        expect(isUpscaledImageBytesGlitch(corrupted), isFalse);
        final twice = '${root.path}/twice.$ext';
        expect(await writeUpscaledImageGlitch(saved.path, twice), '.$ext');
        expect(await File(twice).readAsBytes(), bytes);
        final folderData = UChapDataPreload(
          null,
          pages,
          null,
          true,
          null,
          0,
          null,
          0,
        );
        expect(await folderData.getLocalFilePath, saved.path);
        final old = File(
          '${pages.path}/${padIndex(0)}.${ext == 'jpg' ? 'png' : 'jpg'}',
        )..writeAsBytesSync(img.encodeJpg(img.Image(width: 16, height: 12)));
        await File('${source.path}.called').delete();
        await DownloadUpscalerGlitch(
          cancelled: () => false,
          engine: engine(),
        ).process(pages, 1, 3, onPage: (_) async {});
        expect(old.existsSync(), isFalse);
        expect(File('${source.path}.called').existsSync(), isFalse);
        final container = ProviderContainer();
        try {
          await container.read(
            convertToCBZProvider(pages.path, root.path, 'chapter', [
              'page',
            ]).future,
          );
          final archive = await container.read(
            getArchiveDataFromFileProvider('${root.path}/chapter.cbz').future,
          );
          expect(archive.images, hasLength(1));
          final data = UChapDataPreload(
            null,
            root,
            null,
            true,
            archive.images!.single.image,
            0,
            null,
            0,
          );
          final path = (await data.getLocalFilePath)!;
          try {
            expect(path, endsWith('.$ext'));
            expect(await File(path).readAsBytes(), bytes);
            expect(await isUpscaledImageGlitch(path), isTrue);
            for (final mode in [1, 3, 5, 7]) {
              final job = UpscaleJobGlitch();
              expect(await engine().run(job, path, mode), isNull);
              expect(job.failure, 'already_upscaled');
            }
          } finally {
            await File(path).delete();
          }
        } finally {
          container.dispose();
        }
      },
    );
  }

  test(
    'lossless transparent WebP and already extended WebP preserve pixels',
    () async {
      final input = File('$_fixtures/upscale_lossless_glitch.webp');
      final marked = File('${root.path}/marked.webp');
      await writeUpscaledImageGlitch(input.path, marked.path);
      final bytes = marked.readAsBytesSync();
      expect(await _pixels(bytes), await _pixels(input.readAsBytesSync()));
      expect(isUpscaledImageBytesGlitch(bytes), isTrue);
      final chunkLength = 8 + 'GlitchUpscale\u0000v1'.length;
      final extended = Uint8List.fromList(
        bytes.sublist(0, bytes.length - chunkLength),
      );
      ByteData.sublistView(extended)
          .setUint32(4, extended.length - 8, Endian.little);
      final other = File('${root.path}/extended.webp')
        ..writeAsBytesSync(extended);
      await writeUpscaledImageGlitch(other.path, marked.path);
      expect(
        await _pixels(marked.readAsBytesSync()),
        await _pixels(input.readAsBytesSync()),
      );
    },
  );

  test('AVIF open-ended final box is closed before appending marker', () async {
    final bytes = _fixture('avif').readAsBytesSync();
    var offset = 0, last = 0;
    while (offset < bytes.length) {
      last = offset;
      offset += ByteData.sublistView(bytes).getUint32(offset);
    }
    final open = Uint8List.fromList(bytes);
    ByteData.sublistView(open).setUint32(last, 0);
    final input = File('${root.path}/open.avif')..writeAsBytesSync(open);
    final target = File('${root.path}/closed.avif');
    await writeUpscaledImageGlitch(input.path, target.path);
    expect(target.readAsBytesSync().sublist(0, bytes.length), bytes);
    expect(await isUpscaledImageGlitch(target.path), isTrue);
  });

  test('AVIF extended-size box is preserved', () async {
    final original = _fixture('avif').readAsBytesSync();
    final large = Uint8List(16);
    final fields = ByteData.sublistView(large);
    fields.setUint32(0, 1);
    large.setRange(4, 8, 'free'.codeUnits);
    fields.setUint64(8, 16);
    final input = File('${root.path}/large.avif')
      ..writeAsBytesSync([...original, ...large]);
    final target = File('${root.path}/marked.avif');
    await writeUpscaledImageGlitch(input.path, target.path);
    expect(
      target.readAsBytesSync().sublist(0, original.length + large.length),
      input.readAsBytesSync(),
    );
    expect(await isUpscaledImageGlitch(target.path), isTrue);
  });

  test(
    'unknown or truncated containers never replace the publication target',
    () async {
      final invalid = <Uint8List>[
        Uint8List.fromList([1, 2, 3]),
        _fixture('jpg').readAsBytesSync().sublist(0, 30),
        _fixture('webp').readAsBytesSync().sublist(0, 30),
        _fixture('avif').readAsBytesSync().sublist(0, 30),
      ];
      final target = File('${root.path}/target')..writeAsStringSync('preserve');
      for (final bytes in invalid) {
        final input = File('${root.path}/invalid')..writeAsBytesSync(bytes);
        expect(await isUpscaledImageGlitch(input.path), isFalse);
        await expectLater(
          writeUpscaledImageGlitch(input.path, target.path),
          throwsFormatException,
        );
        expect(target.readAsStringSync(), 'preserve');
      }
    },
  );

  test('a moved result is marked exactly like a copied one', () async {
    for (final ext in ['jpg', 'png']) {
      final copied = File('${root.path}/copied.$ext');
      await writeUpscaledImageGlitch(_fixture(ext).path, copied.path);
      final input = await _fixture(ext).copy('${root.path}/input.$ext');
      final moved = File('${root.path}/moved.$ext');
      expect(await moveUpscaledImageGlitch(input.path, moved.path), '.$ext');
      expect(input.existsSync(), isFalse);
      expect(moved.readAsBytesSync(), copied.readAsBytesSync());
    }
  });
}
