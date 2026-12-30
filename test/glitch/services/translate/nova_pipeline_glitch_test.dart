import 'dart:ui';

import 'package:archive/archive.dart';
import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';

import 'dart:async';

import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/utils/extension_request.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late File image;
  late PathProviderPlatform previous;
  late RemoteUpscaleConfigGlitch previousConfig;
  late List<MethodCall> calls;
  late HttpOverrides? previousHttp;
  const channel = MethodChannel('glitch/page_translate');
  setUp(() {
    previousHttp = HttpOverrides.current;
    HttpOverrides.global = null;
    directory = Directory.systemTemp.createTempSync('nova-pipeline');
    previous = PathProviderPlatform.instance;
    previousConfig = RemoteUpscaleConfigStoreGlitch.current;
    PathProviderPlatform.instance = _Paths(directory.path);
    image = File('${directory.path}/page.png')
      ..writeAsBytesSync(img.encodePng(img.Image(width: 100, height: 200)));
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'translate') {
            expect(call.arguments['texts'], ['Nova text']);
            return ['translated'];
          }
          throw StateError(call.method);
        });
  });
  tearDown(() {
    HttpOverrides.global = previousHttp;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    RemoteUpscaleConfigStoreGlitch.current = previousConfig;
    PathProviderPlatform.instance = previous;
    directory.deleteSync(recursive: true);
  });
  test(
    'assistant receives the entire original page without native OCR',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var count = 0;
      var translations = 0;
      server.listen((request) async {
        if (request.uri.path == '/v1/health') {
          request.response.statusCode = 404;
          await request.response.close();
          return;
        }
        final body = jsonDecode(await utf8.decoder.bind(request).join());
        if (request.uri.path == '/v1/translate/manga') {
          translations++;
          expect(body['texts'], ['Nova text']);
          expect(body['source'], 'ja');
          expect(body['target'], 'ko');
          expect(body['series'], isNull);
          request.response.write(
            jsonEncode({
              'texts': ['translated'],
            }),
          );
          await request.response.close();
          return;
        }
        count++;
        expect(request.uri.path, '/v1/ocr/page');
        expect(base64Decode(body['image'] as String), image.readAsBytesSync());
        expect(body['lang'], 'ja');
        request.response.write(
          jsonEncode({
            'blocks': [
              {
                'rect': [.1, .1, .2, .5],
                'text': 'Nova text',
                'plain': false,
              },
            ],
          }),
        );
        await request.response.close();
      });
      RemoteUpscaleConfigStoreGlitch.current = RemoteUpscaleConfigGlitch(
        url: 'http://127.0.0.1:${server.port}',
      );
      final blocks = await translatePageGlitch(
        image.path,
        source: 'ja',
        target: 'ko',
        ocr: 'assistant:nova',
        series: 'src/name',
      );
      expect(blocks.single.source, 'Nova text');
      expect(blocks.single.target, 'translated');
      expect(blocks.single.plain, isFalse);
      expect(
        TranslatedBlockGlitch.fromJson(blocks.single.toJson()).plain,
        isFalse,
      );
      expect(calls, isEmpty);
      expect(count, 1);
      expect(translations, 1);
      await translatePageGlitch(
        image.path,
        source: 'ja',
        target: 'ko',
        ocr: 'assistant:nova',
        series: 'src/name',
      );
      expect(count, 1);
      expect(translations, 1);
      final cache =
          Directory('${directory.path}/glitch_translate').listSync().single
              as File;
      for (final corrupt in ['{', '{}', '[{"r": []}]']) {
        await cache.writeAsString(corrupt);
        final retried = await translatePageGlitch(
          image.path,
          source: 'ja',
          target: 'ko',
          ocr: 'assistant:nova',
          series: 'src/name',
        );
        expect(retried.single.target, 'translated');
      }
      expect(translations, 4);
      await Future.wait([
        for (final series in ['src/other', 'src/another'])
          translatePageGlitch(
            image.path,
            source: 'ja',
            target: 'ko',
            ocr: 'assistant:nova',
            series: series,
          ),
      ]);
      expect(translations, 6);
    },
  );
  test('OCR embedded translation is ignored and explicit translation carries chapter data', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final ocrBodies = <Map<String, dynamic>>[];
    final translateBodies = <Map<String, dynamic>>[];
    server.listen((request) async {
      if (request.uri.path == '/v1/health') {
        request.response.statusCode = 404;
        await request.response.close();
        return;
      }
      final body = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
      if (request.uri.path == '/v1/translate/manga') {
        translateBodies.add(body);
        request.response.write(
          jsonEncode({
            'texts': ['translated'],
          }),
        );
        await request.response.close();
        return;
      }
      ocrBodies.add(body);
      final cached = body['series'] == 'src/cached';
      request.response.write(
        jsonEncode({
          'page_hash': 'ab' * 32,
          'cached': cached,
          'blocks': [
            {
              'rect': [.1, .1, .2, .5],
              'text': 'Nova text',
              'plain': false,
              if (cached) 'translation': 'served',
            },
          ],
        }),
      );
      await request.response.close();
    });
    RemoteUpscaleConfigStoreGlitch.current = RemoteUpscaleConfigGlitch(
      url: 'http://127.0.0.1:${server.port}',
    );
    final fresh = await translatePageGlitch(
      image.path,
      source: 'ja',
      target: 'ko',
      ocr: 'assistant:nova',
      series: 'src/name',
      chapter: 'Chapter 3',
      page: 7,
    );
    expect(fresh.single.target, 'translated');
    expect(ocrBodies.single['target'], isNull);
    expect(ocrBodies.single['series'], 'src/name');
    expect(ocrBodies.single['chapter'], 'Chapter 3');
    expect(ocrBodies.single['page'], 7);
    final sent = translateBodies.single;
    expect(sent['chapter'], 'Chapter 3');
    expect(sent['page'], 7);
    expect(sent['page_hash'], 'ab' * 32);
    expect(sent['blocks'], [
      {
        'rect': [.1, .1, .2, .5],
        'plain': false,
      },
    ]);
    final served = await translatePageGlitch(
      image.path,
      source: 'ja',
      target: 'ko',
      ocr: 'assistant:nova',
      series: 'src/cached',
      chapter: 'Chapter 3',
      page: 7,
    );
    expect(served.single.target, 'translated');
    expect(served.single.source, 'Nova text');
    expect(served.single.plain, isFalse);
    expect(ocrBodies, hasLength(2));
    expect(translateBodies, hasLength(2));
  });
  test(
    'CBZ translation survives extraction cleanup and offline relocation',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var requests = 0;
      server.listen((request) async {
        if (request.uri.path == '/v1/health') {
          request.response.statusCode = 404;
          await request.response.close();
          return;
        }
        await request.drain<void>();
        if (request.uri.path == '/v1/translate/manga') {
          request.response.write(
            jsonEncode({
              'texts': ['saved'],
            }),
          );
          await request.response.close();
          return;
        }
        requests++;
        request.response.write(
          jsonEncode({
            'blocks': [
              {
                'rect': [.1, .1, .2, .5],
                'text': 'Nova text',
                'translation': 'saved',
              },
            ],
          }),
        );
        await request.response.close();
      });
      RemoteUpscaleConfigStoreGlitch.current = RemoteUpscaleConfigGlitch(
        url: 'http://127.0.0.1:${server.port}',
      );
      final manga = Manga.fromJson({
        'id': 7,
        'favorite': true,
        'name': 'Work',
        'source': 'Src',
        'lang': 'ja',
        'status': 0,
        'itemType': 0,
      });
      final chapter = Chapter(id: 3, mangaId: 7, name: 'Ch 1')
        ..manga.value = manga;
      final archive = File('${directory.path}/chapter.cbz');
      final bytes = image.readAsBytesSync();
      await archive.writeAsBytes(
        ZipEncoder().encode(
          Archive()..addFile(ArchiveFile('001.png', bytes.length, bytes)),
        ),
      );
      await translateDownloadedChapterGlitch(
        chapter: chapter,
        downloaded: DownloadedChapter.fromArchive(archive),
        setting: const PageTranslateSettingGlitch(
          enabled: true,
          ocr: 'assistant:nova',
        ),
        locale: const Locale('ko'),
        archivePages: zipPagesGlitch,
        translate: translatePageGlitch,
      );
      expect(requests, 1);
      final moved = await image.copy('${directory.path}/reader.png');
      Future<List<TranslatedBlockGlitch>> read() => translatePageGlitch(
        moved.path,
        source: 'ja',
        target: 'ko',
        ocr: 'assistant:nova',
        series: 'Src/Work',
        chapter: 'Ch 1',
        page: 0,
        cacheOwner: '7:3',
      );
      await server.close(force: true);
      expect((await read()).single.target, 'saved');
      expect(requests, 1);
      final changed = [...bytes];
      changed[changed.length - 1] ^= 1;
      await moved.writeAsBytes(changed);
      await expectLater(read(), throwsA(anything));
    },
  );
  for (final keepSubscriber in [false, true]) {
    test('cancel OCR, shared subscriber=$keepSubscriber', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final entered = Completer<void>();
      final release = Completer<void>();
      var ocrCalls = 0;
      var translations = 0;
      server.listen((request) async {
        if (request.uri.path == '/v1/health') {
          request.response.statusCode = 404;
          await request.response.close();
          return;
        }
        await request.drain<void>();
        if (request.uri.path == '/v1/ocr/page') {
          ocrCalls++;
          if (ocrCalls == 1) {
            entered.complete();
            await release.future;
          }
          request.response.write(
            jsonEncode({
              'blocks': [
                {
                  'rect': [.1, .1, .2, .5],
                  'text': 'Nova text',
                },
              ],
            }),
          );
        } else {
          translations++;
          request.response.write(
            jsonEncode({
              'texts': ['translated'],
            }),
          );
        }
        try {
          await request.response.close();
        } catch (_) {}
      });
      RemoteUpscaleConfigStoreGlitch.current = RemoteUpscaleConfigGlitch(
        url: 'http://127.0.0.1:${server.port}',
      );
      Future<List<TranslatedBlockGlitch>> run([
        GlitchRequestCancellation? cancel,
      ]) => translatePageGlitch(
        image.path,
        source: 'ja',
        target: 'ko',
        ocr: 'assistant:nova',
        cancellation: cancel,
      );
      final cancellation = GlitchRequestCancellation();
      final first = run(cancellation);
      final canceled = expectLater(
        first,
        throwsA(isA<GlitchRequestCancelled>()),
      );
      await entered.future;
      final second = keepSubscriber ? run() : null;
      cancellation.cancel();
      await canceled;
      expect(translations, 0);
      expect(
        Directory('${directory.path}/glitch_translate').existsSync(),
        isFalse,
      );
      release.complete();
      if (second != null) {
        expect((await second).single.target, 'translated');
        expect(
          ocrCalls,
          1,
          reason: 'canceling one owner must keep shared OCR alive',
        );
      } else {
        expect((await run()).single.target, 'translated');
        expect(
          ocrCalls,
          2,
          reason: 'canceled OCR must not be reused or translated',
        );
      }
      expect(translations, 1);
    });
  }
  test(
    'missing assistant configuration is explicit, without native fallback',
    () async {
      RemoteUpscaleConfigStoreGlitch.current =
          const RemoteUpscaleConfigGlitch();
      await expectLater(
        translatePageGlitch(
          image.path,
          source: 'ja',
          target: 'ko',
          ocr: 'assistant:nova',
        ),
        throwsA(
          isA<HttpException>().having(
            (e) => e.message,
            'code',
            'assistant_not_configured',
          ),
        ),
      );
      expect(calls, isEmpty);
    },
  );
  test('empty detection persists without repeated requests', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/v1/health') {
        request.response.statusCode = 404;
        await request.response.close();
        return;
      }
      await request.drain<void>();
      request.response.write(jsonEncode({'blocks': []}));
      await request.response.close();
    });
    RemoteUpscaleConfigStoreGlitch.current = RemoteUpscaleConfigGlitch(
      url: 'http://127.0.0.1:${server.port}',
    );
    Future<List<TranslatedBlockGlitch>> read() => translatePageGlitch(
      image.path,
      source: 'ja',
      target: 'ko',
      ocr: 'assistant:nova',
    );
    expect(await read(), isEmpty);
    await server.close(force: true);
    expect(await read(), isEmpty);
    expect(calls, isEmpty);
  });
}
