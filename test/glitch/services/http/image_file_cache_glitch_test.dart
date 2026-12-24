// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/glitch/modules/widgets/browse_cover_glitch.dart';
import 'package:mangayomi/glitch/services/http/request_pace_glitch.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/utils/extensions/others.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationCachePath() async => path;
}

class _ImageProvider extends CustomExtendedNetworkImageProvider {
  _ImageProvider(super.url)
    : super(
        cache: true,
        cacheMaxAge: const Duration(days: 7),
        imageCacheFolderName: 'cacheimagemanga',
        headers: const {'Referer': 'https://source.test/'},
      );
  int decodes = 0;
  @override
  Future<ui.Codec> instantiateImageCodec(
    Uint8List data,
    ImageDecoderCallback decode,
  ) {
    decodes++;
    return super.instantiateImageCodec(data, decode);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late PathProviderPlatform paths;
  late HttpOverrides? overrides;
  late HttpServer server;
  late Uint8List bytes;
  var requests = 0;
  var fail = false;
  Completer<void>? finishResponse;
  Completer<void>? requestStarted;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('glitch-image-test-');
    paths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    resetImageCacheDirectoriesGlitch();
    overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    bytes = await File('assets/app_icons/icon.png').readAsBytes();
    requests = 0;
    fail = false;
    finishResponse = null;
    requestStarted = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests++;
      expect(request.headers.value('Referer'), 'https://source.test/');
      if (!(requestStarted?.isCompleted ?? true)) requestStarted!.complete();
      if (fail) {
        request.response.statusCode = 503;
      } else {
        request.response.contentLength = bytes.length;
        final split = bytes.length ~/ 2;
        request.response.add(bytes.sublist(0, split));
        await request.response.flush();
        if (finishResponse != null) await finishResponse!.future;
        request.response.add(bytes.sublist(split));
      }
      await request.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    PaintingBinding.instance.imageCache.clear();
    PathProviderPlatform.instance = paths;
    HttpOverrides.global = overrides;
    await directory.delete(recursive: true);
  });

  _ImageProvider provider(String name) =>
      _ImageProvider('http://127.0.0.1:${server.port}/$name');

  test(
    'reader and byte consumers share a complete file without decoding',
    () async {
      final image = provider('page.png');
      requestStarted = Completer<void>();
      finishResponse = Completer<void>();
      final fileResult = loadImageFileGlitch(image);
      final otherFileResult = loadImageFileGlitch(image);
      final byteResult = image.getNetworkImageData();
      await requestStarted!.future;
      final expected = File(
        '${directory.path}/cacheimagemanga/${keyToMd5(image.url)}',
      );
      expect(await expected.exists(), isFalse);
      finishResponse!.complete();
      final file = (await fileResult)!;
      expect((await otherFileResult)!.path, file.path);
      expect(await byteResult, bytes);
      expect(await file.readAsBytes(), bytes);
      expect(requests, 1);
      expect(image.decodes, 0);
      expect((await loadImageFileGlitch(image))!.path, file.path);
      expect(requests, 1);

      final decoded = Completer<void>();
      final stream = image.resolve(ImageConfiguration.empty);
      late ImageStreamListener listener;
      listener = ImageStreamListener((info, _) {
        info.dispose();
        decoded.complete();
      }, onError: decoded.completeError);
      stream.addListener(listener);
      await decoded.future;
      stream.removeListener(listener);
      expect(image.decodes, 0);
      expect(requests, 1);
    },
  );

  test('cleared cache directory is recreated on the first request', () async {
    final image = provider('cleared.png');
    final original = (await loadImageFileGlitch(image))!;
    await original.parent.delete(recursive: true);

    final restored = await loadImageFileGlitch(image);
    expect(restored, isNotNull);
    expect(await restored!.readAsBytes(), bytes);
    expect(requests, 2);
    expect((await loadImageFileGlitch(image))!.path, restored.path);
    expect(requests, 2);
  });

  test('expired and empty files reload; failed requests can retry', () async {
    final image = provider('expiry.png');
    final file = (await loadImageFileGlitch(image))!;
    await file.setLastModified(
      DateTime.now().subtract(const Duration(days: 8)),
    );
    expect(await loadImageFileGlitch(image), isNotNull);
    expect(requests, 2);
    await file.writeAsBytes([]);
    expect(await loadImageFileGlitch(image), isNotNull);
    expect(requests, 3);
    await image.evict();
    fail = true;
    expect(await loadImageFileGlitch(image), isNull);
    expect(await file.exists(), isFalse);
    fail = false;
    expect(await loadImageFileGlitch(image), isNotNull);
    expect(await file.readAsBytes(), bytes);
  });

  test('an answer that is no picture is downloaded once', () async {
    bytes = Uint8List.fromList([1, 2, 3, 4]);
    final failed = Completer<void>();
    final stream = provider('post').resolve(ImageConfiguration.empty);
    stream.addListener(
      ImageStreamListener((_, _) {}, onError: (_, _) => failed.complete()),
    );
    await failed.future;
    expect(requests, 1);
  });

  test(
    'a page is not kept as a picture, and a cover nobody shows is dropped',
    () async {
      final picture = bytes;
      bytes = Uint8List.fromList(
        ' <!DOCTYPE html><html>a post</html>'.codeUnits,
      );
      final image = provider('post.html');
      final file = File(
        '${directory.path}/cacheimagemanga/${keyToMd5(image.url)}',
      );
      expect(await loadImageFileGlitch(image), isNull);
      expect(file.existsSync(), isFalse);

      await file.writeAsBytes(bytes);
      bytes = picture;
      requests = 0;
      final shown = Completer<void>();
      image
          .resolve(ImageConfiguration.empty)
          .addListener(
            ImageStreamListener((info, _) {
              info.dispose();
              shown.complete();
            }, onError: shown.completeError),
          );
      await shown.future;
      expect(requests, 1);
      expect(await file.readAsBytes(), picture);

      final asked = Completer<void>();
      var left = false;
      final cover = CustomExtendedNetworkImageProvider(
        'http://127.0.0.1:${server.port}/cover',
        timeLimit: const Duration(seconds: 20),
        headers: SourcePaceGlitch.tie(
          {'Referer': 'https://source.test/'},
          Object(),
          (_) async => (const <(int, Duration)>[], true),
          null,
          (url, gone) {
            asked.complete();
            return gone!.then((_) {
              left = true;
              throw StateError('left');
            });
          },
        ),
      );
      final listener = ImageStreamListener((_, _) {}, onError: (_, _) {});
      final stream = cover.resolve(ImageConfiguration.empty)
        ..addListener(listener);
      await asked.future;
      stream.removeListener(listener);
      await pumpEventQueue();
      expect(left, isTrue);
      expect(requests, 1);
    },
  );

  test('browse thumbnail survives database arrival and metadata updates', () {
    final item = MManga(imageUrl: 'https://source.test/latest.jpg');
    final saved = Manga(
      source: 'source',
      author: '',
      artist: '',
      genre: [],
      imageUrl: 'https://source.test/cover.jpg',
      lang: 'ko',
      link: '/manga/1',
      name: 'title',
      status: Status.ongoing,
      description: '',
      sourceId: 1,
    );
    expect(browseCoverUrlGlitch(item, null), item.imageUrl);
    expect(browseCoverUrlGlitch(item, saved), item.imageUrl);
    saved.imageUrl = 'https://source.test/updated-cover.jpg';
    expect(browseCoverUrlGlitch(item, saved), item.imageUrl);
    saved.customCoverFromTracker = 'https://tracker.test/custom.jpg';
    expect(browseCoverUrlGlitch(item, saved), saved.customCoverFromTracker);
    saved.customCoverFromTracker = '';
    item.imageUrl = ' ';
    expect(browseCoverUrlGlitch(item, saved), saved.imageUrl);
  });
}
