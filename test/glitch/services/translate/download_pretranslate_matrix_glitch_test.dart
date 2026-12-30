import 'package:crypto/crypto.dart';

import 'serve_glitch.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/modules/manga/download/providers/downloads_glitch.dart';
import 'package:mangayomi/glitch/providers/download_translate_setting_glitch.dart';
import 'package:mangayomi/glitch/repositories/download_store_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/novel_translation_runtime_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart' as db;
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'device_ocr_fake_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

class _Enabled extends DownloadTranslateSettingNotifierGlitch {
  @override
  Future<bool> build() async => true;
}

class _Runtime extends NovelTranslationRuntimeGlitch {
  @override
  Future<bool> check({
    required int remaining,
    required bool foreground,
    required bool wifiOnly,
  }) async => true;

  @override
  Future<void> close() async {}
}

class _Server {
  final ocr = <Map<String, dynamic>>[];
  final translated = <String>[];

  Future<void> handle(HttpRequest request) async {
    if (request.uri.path == '/v1/health') {
      request.response.write(jsonEncode({'ok': true}));
      await request.response.close();
      return;
    }
    if (request.uri.path == '/v1/capabilities') {
      request.response.statusCode = 404;
      await request.response.close();
      return;
    }
    final body = jsonDecode(await utf8.decoder.bind(request).join());
    final response = request.response..headers.contentType = ContentType.json;
    List<String> prompted(String user) => [
      for (final m in RegExp(r'"text":"(p\d+)"').allMatches(user)) m.group(1)!,
    ];
    String segments(List<String> texts) => jsonEncode({
      'segments': [
        for (var i = 0; i < texts.length; i++)
          {'id': i, 'text': 't-${texts[i]}'},
      ],
    });
    switch (request.uri.path) {
      case '/v1/ocr/page':
        ocr.add(body as Map<String, dynamic>);
        final target = body['target'] as String?;
        response.write(
          jsonEncode({
            'blocks': [
              {
                'rect': [.1, .1, .2, .3],
                'text': 'p${body['page']}',
                if (target != null) 'translation': 't-p${body['page']}',
              },
            ],
            'page_hash': 'h' * 64,
          }),
        );
      case '/v1/translate/manga':
        final texts = (body['texts'] as List).cast<String>();
        translated.addAll(texts);
        response.write(
          jsonEncode({
            'texts': [for (final t in texts) 't-$t'],
          }),
        );
      case '/v1/responses':
        final texts = prompted(body['input'][1]['content'] as String);
        translated.addAll(texts);
        response.write(
          jsonEncode({
            'status': 'completed',
            'output': [
              {
                'type': 'message',
                'content': [
                  {'type': 'output_text', 'text': segments(texts)},
                ],
              },
            ],
          }),
        );
      case '/v1/messages':
        final texts = prompted(body['messages'][0]['content'] as String);
        translated.addAll(texts);
        response.write(
          jsonEncode({
            'stop_reason': 'end_turn',
            'content': [
              {'type': 'text', 'text': segments(texts)},
            ],
          }),
        );
      case '/v1/chat/completions':
        expect(
          request.headers.value(HttpHeaders.authorizationHeader),
          body['response_format']?['type'] == 'json_schema'
              ? 'Bearer sk-test'
              : null,
        );
        final texts = prompted(body['messages'][1]['content'] as String);
        translated.addAll(texts);
        response.write(
          jsonEncode({
            'choices': [
              {
                'finish_reason': 'stop',
                'message': {'content': segments(texts)},
              },
            ],
          }),
        );
      default:
        response.statusCode = HttpStatus.notFound;
    }
    await response.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => Isar.initializeIsarCore(download: true));

  const platformChannel = MethodChannel('glitch/page_translate');
  final pages = [
    [0xFF, 0xD8, 0xFF, 1],
    [0xFF, 0xD8, 0xFF, 2],
  ];

  test('delegated recovery with local translation off resumes a completed download and retries only the missing page', () async {
    final directory = await Directory.systemTemp.createTemp('delegated-resume');
    final oldPaths = PathProviderPlatform.instance;
    final oldHttp = HttpOverrides.current;
    final oldConfigFile = RemoteUpscaleConfigStoreGlitch.fileProvider;
    final oldSettingFile = PageTranslateSettingGlitch.file;
    PathProviderPlatform.instance = _Paths(directory.path);
    HttpOverrides.global = null;
    RemoteUpscaleConfigStoreGlitch.fileProvider = () async =>
        File('${directory.path}/assistant');
    PageTranslateSettingGlitch.file = () async =>
        File('${directory.path}/setting');
    final database = await Isar.open(
      [
        MangaSchema,
        ChapterSchema,
        DownloadSchema,
        SettingsSchema,
        SourceSchema,
      ],
      directory: directory.path,
      name: 'delegated-resume',
    );
    db.isar = database;
    final container = ProviderContainer();
    addTearDown(() async {
      container.dispose();
      await database.close();
      assistantClientResetGlitch();
      RemoteUpscaleConfigStoreGlitch.reset();
      RemoteUpscaleConfigStoreGlitch.fileProvider = oldConfigFile;
      PageTranslateSettingGlitch.file = oldSettingFile;
      PathProviderPlatform.instance = oldPaths;
      HttpOverrides.global = oldHttp;
      await directory.delete(recursive: true);
    });
    late Map<String, dynamic> state;
    var online = false;
    final gets = <int>[];
    final server = await serveGlitch((request) async {
      final response = request.response;
      if (request.uri.path == '/v1/health') {
        response.write(
          jsonEncode({
            'ok': true,
            'translate_model': 'test',
            'download_image_translation': {
              'version': 'image_translation_v1',
              'available': true,
              'model': 'test',
              'compatibility': [false],
            },
          }),
        );
      } else if (request.method == 'DELETE') {
        response.statusCode = 204;
      } else {
        final page = int.parse(request.uri.pathSegments.last);
        gets.add(page);
        if (page == 1 && !online) {
          response.statusCode = 409;
          response.write('{"error":{"code":"pending"}}');
        } else {
          response.write(
            jsonEncode({
              ...state['descriptor']['post'] as Map,
              'version': 'image_translation_v1',
              'job_key': state['key'],
              'descriptor_fingerprint': state['fingerprint'],
              'page': page,
              'total': 2,
              'prefix_end': page + 1,
              'cached': true,
              'blocks': [],
              'expires_at':
                  DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
              'page_hash': sha256.convert(pages[page]).toString(),
            }),
          );
        }
      }
      await response.close();
    });
    await RemoteUpscaleConfigStoreGlitch.write(
      RemoteUpscaleConfigGlitch(url: 'http://127.0.0.1:${server.port}'),
    );
    const setting = PageTranslateSettingGlitch(
      enabled: true,
      ocr: 'assistant:nova',
      target: 'ko',
    );
    await container
        .read(pageTranslateOverrideProviderGlitch(7).notifier)
        .set(setting);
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
    database.writeTxnSync(() {
      database.settings.putSync(Settings(id: 227));
      database.mangas.putSync(manga);
      database.chapters.putSync(chapter);
      chapter.manga.saveSync();
    });
    final folder = (await StorageProvider().getMangaMainDirectory(chapter))!;
    await folder.create(recursive: true);
    await File('${folder.path}/Ch 1.cbz').writeAsBytes(
      ZipEncoder().encode(
        Archive()
          ..addFile(ArchiveFile('000.jpg', 4, pages[0]))
          ..addFile(ArchiveFile('001.jpg', 4, pages[1])),
      ),
    );
    await downloadRepository.enqueue(chapter);
    final generation = downloadRepository.getById(3)!.generation;
    final job = (await downloadTranslateRequestGlitch(
      container,
      chapter,
      manga,
    ))!.delegated!;
    state = await job.prepare('fixture', generation, ['first', 'second']);
    await job.importAll(state);
    expect((await job.read())!['count'], 1);
    await const DownloadStoreGlitch().complete(3, generation);
    final marker = await downloadTranslationMarkerGlitch(
      3,
      source: 'ja',
      target: 'ko',
      ocr: setting.ocr,
      assistant: await downloadTranslationContextGlitch(setting),
    );
    expect(
      await container.read(downloadTranslateSettingProviderGlitch.future),
      false,
    );
    await container.read(remoteUpscaleConfigProviderGlitch.future);
    final runner = container.read(downloadTranslateRunnerProviderGlitch)!;
    Future<void> until(bool Function() check) async {
      for (var i = 0; i < 400 && !check(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(check(), true);
    }

    await until(
      () =>
          downloadTranslateStatesGlitch.value[3]?.state ==
          DownloadTranslateStateGlitch.failed,
    );
    expect(marker.existsSync(), false);
    expect(downloadTranslateStatesGlitch.value[3]?.done, 1);
    expect(downloadTranslateStatesGlitch.value[3]?.total, 2);
    online = true;
    runner.reconnected();
    await until(
      () =>
          marker.existsSync() && downloadTranslateStatesGlitch.value[3] == null,
    );
    expect((await job.read())!['count'], 2);
    expect(gets.where((page) => page == 0), hasLength(1));
    expect(gets.last, 1);
  });

  const translators = ['assistant', 'claude', aiApiCompatibleGlitch];
  for (final (i, ocr) in PageTranslateSettingGlitch.ocrs.indexed) {
    for (final translator in [translators[i], if (i == 2) 'gemini']) {
      test('a downloaded chapter is translated ahead and the reader key hits '
          '($ocr, $translator)', () async {
        final directory = await Directory.systemTemp.createTemp('pretranslate');
        final oldPaths = PathProviderPlatform.instance;
        final oldHttp = HttpOverrides.current;
        final oldConfig = RemoteUpscaleConfigStoreGlitch.current;
        final oldConfigFile = RemoteUpscaleConfigStoreGlitch.fileProvider;
        final oldSettingFile = PageTranslateSettingGlitch.file;
        final endpoints = {...aiApiEndpointsGlitch};
        PathProviderPlatform.instance = _Paths(directory.path);
        HttpOverrides.global = null;
        RemoteUpscaleConfigStoreGlitch.fileProvider = () async =>
            File('${directory.path}/assistant');
        PageTranslateSettingGlitch.file = () async =>
            File('${directory.path}/setting');
        final platformCalls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(platformChannel, (call) async {
              final source = call.arguments['source'] as String;
              platformCalls.add(call.method);
              return [
                {
                  'x': .1,
                  'y': .1,
                  'w': .2,
                  'h': .1,
                  'text':
                      'p${RegExp(r'\d+').firstMatch(source.split('/').last)!.group(0)}',
                },
              ];
            });
        final device = await DeviceOcrFakeGlitch.install();
        final fake = _Server();
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) => unawaited(fake.handle(request)));
        final base = 'http://127.0.0.1:${server.port}';
        for (final provider in aiApiEndpointsGlitch.keys) {
          aiApiEndpointsGlitch[provider] = Uri.parse('$base/v1/');
          aiApiPresetKeyGlitch(provider, 'sk-test');
        }
        aiApiPresetKeyGlitch(aiApiCompatibleGlitch, '');
        await aiApiSettingGlitch.load();
        await aiApiSettingGlitch.save(
          AiApiSettingGlitch(
            models: {aiApiCompatibleGlitch: 'local'},
            compatibleUrl: '$base/v1/',
          ),
        );
        final database = await Isar.open(
          [
            MangaSchema,
            ChapterSchema,
            DownloadSchema,
            SettingsSchema,
            SourceSchema,
          ],
          directory: directory.path,
          name: 'pretranslate-$ocr-$translator',
        );
        db.isar = database;
        final container = ProviderContainer(
          overrides: [
            downloadTranslateSettingProviderGlitch.overrideWith(_Enabled.new),
            downloadTranslateRunnerProviderGlitch.overrideWith((ref) {
              final runner = DownloadTranslateGlitch(ref, runtime: _Runtime())
                ..start();
              ref.onDispose(runner.dispose);
              return runner;
            }),
          ],
        );
        try {
          await RemoteUpscaleConfigStoreGlitch.write(
            RemoteUpscaleConfigGlitch(url: base),
          );
          final setting = PageTranslateSettingGlitch(
            enabled: true,
            ocr: ocr,
            translator: translator,
            target: 'ko',
          );
          await setting.copyWith(enabled: false).save();
          await container
              .read(pageTranslateOverrideProviderGlitch(7).notifier)
              .set(setting);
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
          database.writeTxnSync(() {
            database.settings.putSync(Settings(id: 227));
            database.mangas.putSync(manga);
            database.chapters.putSync(chapter);
            chapter.manga.saveSync();
          });
          final folder = (await StorageProvider().getMangaMainDirectory(
            chapter,
          ))!;
          await folder.create(recursive: true);
          await File('${folder.path}/Ch 1.cbz').writeAsBytes(
            ZipEncoder().encode(
              Archive()
                ..addFile(ArchiveFile('000.jpg', 4, pages[0]))
                ..addFile(ArchiveFile('001.jpg', 4, pages[1])),
            ),
          );
          final baseline = File(
            '${directory.path}/glitch_translate/downloads_baseline.json',
          );
          await baseline.parent.create(recursive: true);
          await baseline.writeAsString('[]');

          final delegated = await downloadTranslateRequestGlitch(
            container,
            chapter,
            manga,
          );
          expect(
            delegated,
            ocr == 'assistant:nova' && translator == 'assistant'
                ? isNotNull
                : isNull,
            reason:
                'the assistant translates a delegated download only when '
                'it also recognizes the text',
          );

          await downloadRepository.enqueue(chapter);
          await container.read(downloadTranslateSettingProviderGlitch.future);
          container.read(downloadTranslateRunnerProviderGlitch);
          await const DownloadStoreGlitch().complete(
            3,
            downloadRepository.getById(3)!.generation,
          );
          final assistant = await downloadTranslationContextGlitch(setting);
          final marker = await downloadTranslationMarkerGlitch(
            3,
            source: 'ja',
            target: 'ko',
            ocr: ocr,
            assistant: assistant,
          );
          for (var i = 0; i < 400 && !marker.existsSync(); i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
          expect(
            marker.existsSync(),
            isTrue,
            reason: 'marker after the runner',
          );

          final assistantOcr = ocr == 'assistant:nova';
          expect(fake.ocr, hasLength(assistantOcr ? 2 : 0));
          expect(device.detected, hasLength(ocr == 'device:nova' ? 2 : 0));
          expect(platformCalls, hasLength(ocr == 'platform' ? 2 : 0));
          if (assistantOcr) {
            expect([for (final b in fake.ocr) b['page']], [0, 1]);
            expect([for (final b in fake.ocr) b['target']], [null, null]);
            expect(
              [for (final b in fake.ocr) b['series']],
              ['Src/Work', 'Src/Work'],
            );
            expect([for (final b in fake.ocr) b['chapter']], ['Ch 1', 'Ch 1']);
          }
          expect(fake.translated, [
            'p0',
            'p1',
          ], reason: 'OCR and translation are separate requests');

          final reader = File('${directory.path}/reader-p1.jpg')
            ..writeAsBytesSync(pages[1]);
          final shown = await translatePageGlitch(
            reader.path,
            source: 'ja',
            target: 'ko',
            ocr: setting.ocr,
            translator: setting.translator,
            series: 'Src/Work',
            chapter: 'Ch 1',
            page: 1,
            cacheOwner: '7:3',
          );
          expect([for (final b in shown) b.target], ['t-p1']);
          expect(fake.ocr, hasLength(assistantOcr ? 2 : 0));
          expect(device.detected, hasLength(ocr == 'device:nova' ? 2 : 0));
          expect(platformCalls, hasLength(ocr == 'platform' ? 2 : 0));
          expect(fake.translated, [
            'p0',
            'p1',
          ], reason: 'the reader finds the translation in the phone cache');
        } finally {
          container.dispose();
          await server.close(force: true);
          await database.close();
          await device.uninstall();
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(platformChannel, null);
          assistantClientResetGlitch();
          aiApiEndpointsGlitch = endpoints;
          aiApiPresetKeyGlitch(null);
          RemoteUpscaleConfigStoreGlitch.reset();
          RemoteUpscaleConfigStoreGlitch.current = oldConfig;
          RemoteUpscaleConfigStoreGlitch.fileProvider = oldConfigFile;
          PageTranslateSettingGlitch.file = oldSettingFile;
          PathProviderPlatform.instance = oldPaths;
          HttpOverrides.global = oldHttp;
          await directory.delete(recursive: true);
        }
      });
    }
  }
}
