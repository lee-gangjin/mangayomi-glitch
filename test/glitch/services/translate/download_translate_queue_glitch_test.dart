import 'package:mangayomi/glitch/repositories/download_store_glitch.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/providers/download_translate_setting_glitch.dart';
import 'package:mangayomi/glitch/services/reader/reading_session_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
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
  _Runtime({super.ios});
  int remaining = 0;
  int checks = 0;
  @override
  Future<bool> check({
    required int remaining,
    required bool foreground,
    required bool wifiOnly,
  }) async {
    checks++;
    this.remaining = remaining;
    return foreground || remaining > 0;
  }

  @override
  Future<void> close() async {
    remaining = 0;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => Isar.initializeIsarCore(download: true));

  test(
    'title override wakes skipped downloads and reader pause resumes',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'translate-queue',
      );
      final oldPaths = PathProviderPlatform.instance;
      final oldHttp = HttpOverrides.current;
      final oldConfig = RemoteUpscaleConfigStoreGlitch.current;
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
        name: 'translate-queue',
      );
      db.isar = database;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final requested = Completer<void>();
      var requests = 0;
      server.listen((request) async {
        if (request.uri.path == '/v1/health') {
          request.response.statusCode = 404;
          await request.response.close();
          return;
        }
        if (request.uri.path == '/v1/translate/manga') {
          await request.drain<void>();
          request.response.write(
            jsonEncode({
              'texts': ['saved'],
            }),
          );
          await request.response.close();
          return;
        }
        final body = jsonDecode(await utf8.decoder.bind(request).join());
        requests++;
        if (body['chapter'] == 'Ch 1' && requests <= 2) {
          request.response.statusCode = 500;
          request.response.write(
            jsonEncode({
              'error': {'code': 'failed'},
            }),
          );
          await request.response.close();
          return;
        }
        request.response.write(
          jsonEncode({
            'blocks': [
              {
                'rect': [.1, .1, .2, .5],
                'text': 'source',
                'translation': 'saved',
              },
            ],
          }),
        );
        await request.response.close();
        if (!requested.isCompleted) requested.complete();
      });
      final runtime = _Runtime(ios: true);
      final container = ProviderContainer(
        overrides: [
          pageTranslateSupportedProviderGlitch.overrideWith((_) async => false),
          downloadTranslateSettingProviderGlitch.overrideWith(_Enabled.new),
          downloadTranslateRunnerProviderGlitch.overrideWith((ref) {
            final runner = DownloadTranslateGlitch(
              ref,
              runtime: runtime,
              debounce: const Duration(seconds: 1),
            )..start();
            ref.onDispose(runner.dispose);
            return runner;
          }),
        ],
      );
      try {
        await RemoteUpscaleConfigStoreGlitch.write(
          RemoteUpscaleConfigGlitch(url: 'http://127.0.0.1:${server.port}'),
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
        final second = Chapter(id: 4, mangaId: 7, name: 'Ch 2')
          ..manga.value = manga;
        database.writeTxnSync(() {
          database.settings.putSync(Settings(id: 227));
          database.mangas.putSync(manga);
          database.chapters.putSync(chapter);
          chapter.manga.saveSync();
          database.chapters.putSync(second);
          second.manga.saveSync();
        });
        final folder = (await StorageProvider().getMangaMainDirectory(
          chapter,
        ))!;
        await folder.create(recursive: true);
        await File('${folder.path}/Ch 1.cbz').writeAsBytes(
          ZipEncoder().encode(
            Archive()..addFile(ArchiveFile('001.jpg', 3, [1, 2, 3])),
          ),
        );
        await File('${folder.path}/Ch 1.cbz').copy('${folder.path}/Ch 2.cbz');
        final baseline = File(
          '${directory.path}/glitch_translate/downloads_baseline.json',
        );
        await baseline.parent.create(recursive: true);
        await baseline.writeAsString('[]');
        await container
            .read(pageTranslateOverrideProviderGlitch(7).notifier)
            .set(
              const PageTranslateSettingGlitch(
                enabled: true,
                ocr: 'assistant:nova',
                target: 'ko',
                translator: 'platform',
              ),
            );
        await downloadRepository.enqueue(chapter);
        await downloadRepository.enqueue(second);
        await container.read(downloadTranslateSettingProviderGlitch.future);
        container.read(downloadTranslateRunnerProviderGlitch);
        for (var i = 0; i < 100 && runtime.remaining == 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(
          runtime.remaining,
          1,
          reason: 'reserve translation before images finish',
        );
        final checks = runtime.checks;
        for (var percent = 1; percent <= 10; percent++) {
          await const DownloadStoreGlitch().progress(
            3,
            downloadRepository.getById(3)!.generation,
            percent,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(
          runtime.checks - checks,
          lessThan(4),
          reason:
              'progress changes must not repeatedly renew translation runtime',
        );
        await const DownloadStoreGlitch().complete(
          3,
          downloadRepository.getById(3)!.generation,
        );
        await const DownloadStoreGlitch().complete(
          4,
          downloadRepository.getById(4)!.generation,
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(
          runtime.remaining,
          1,
          reason: 'retain lease through the queued handoff',
        );
        await Future<void>.delayed(const Duration(seconds: 2));
        expect(requests, 0);
        expect(downloadTranslateJobsGlitch, isEmpty);
        expect(downloadTranslateStatesGlitch.value, isEmpty);
        readingSessionActiveGlitch = true;
        await container
            .read(pageTranslateOverrideProviderGlitch(7).notifier)
            .set(
              const PageTranslateSettingGlitch(
                enabled: true,
                ocr: 'assistant:nova',
                target: 'ko',
              ),
            );
        await Future<void>.delayed(const Duration(seconds: 2));
        expect(requests, 0);
        readingSessionActiveGlitch = false;
        await requested.future.timeout(const Duration(seconds: 10));
        final markers = Directory(
          '${directory.path}/glitch_translate/chapters-v2',
        );
        for (
          var i = 0;
          i < 100 &&
              (!markers.existsSync() ||
                  markers.listSync().isEmpty ||
                  downloadTranslateStatesGlitch.value[4] != null);
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(markers.listSync(), hasLength(1));
        expect(requests, 3);
        expect(downloadTranslateStatesGlitch.value[3], (
          state: DownloadTranslateStateGlitch.failed,
          done: 0,
          total: 1,
          error: 'failed',
        ));
        expect(downloadTranslateStatesGlitch.value[4], isNull);
        final binding = TestWidgetsFlutterBinding.instance;
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        downloadTranslateJobsGlitch[3]!.retry!();
        await Future<void>.delayed(const Duration(seconds: 2));
        expect(requests, 3, reason: 'iPhone starts nothing in the background');
        expect(markers.listSync(), hasLength(1));
        binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        // The marker can appear before its Future clears the queue state.
        for (
          var i = 0;
          i < 400 &&
              (markers.listSync().length < 2 ||
                  downloadTranslateStatesGlitch.value.isNotEmpty);
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        expect(
          markers.listSync(),
          hasLength(2),
          reason: 'retry from the queue skips the 5 min wait',
        );
        expect(
          requests,
          4,
          reason:
              'another chapter cannot supply this chapter translation context',
        );
        expect(downloadTranslateStatesGlitch.value, isEmpty);
        for (var i = 0; i < 100 && runtime.remaining != 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(runtime.remaining, 0);
        await clearDownloadTranslationsGlitch();
        expect(markers.existsSync(), isFalse);
        expect(
          (jsonDecode(await baseline.readAsString()) as List).cast<int>(),
          unorderedEquals([3, 4]),
        );
        await container
            .read(pageTranslateOverrideProviderGlitch(7).notifier)
            .set(
              const PageTranslateSettingGlitch(
                enabled: true,
                ocr: 'assistant:nova',
                target: 'en',
              ),
            );
        await Future<void>.delayed(const Duration(seconds: 2));
        expect(
          requests,
          4,
          reason: 'a cache reset does not send downloaded chapters again',
        );
      } finally {
        container.dispose();
        readingSessionActiveGlitch = false;
        await server.close(force: true);
        await database.close();
        RemoteUpscaleConfigStoreGlitch.reset();
        RemoteUpscaleConfigStoreGlitch.current = oldConfig;
        RemoteUpscaleConfigStoreGlitch.fileProvider = oldConfigFile;
        PageTranslateSettingGlitch.file = oldSettingFile;
        PathProviderPlatform.instance = oldPaths;
        HttpOverrides.global = oldHttp;
        await directory.delete(recursive: true);
      }
    },
  );

  test('a second 429 from the AI API pauses the whole runner while the reader '
      'still translates', () async {
    final directory = await Directory.systemTemp.createTemp('translate-pause');
    final oldPaths = PathProviderPlatform.instance;
    final oldHttp = HttpOverrides.current;
    final oldSettingFile = PageTranslateSettingGlitch.file;
    final endpoints = {...aiApiEndpointsGlitch};
    PathProviderPlatform.instance = _Paths(directory.path);
    HttpOverrides.global = null;
    PageTranslateSettingGlitch.file = () async =>
        File('${directory.path}/setting');
    const channel = MethodChannel('glitch/page_translate');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final name = (call.arguments['source'] as String).split('/').last;
          return [
            {
              'x': .1,
              'y': .1,
              'w': .2,
              'h': .1,
              'text': 'p${RegExp(r'\d+').firstMatch(name)!.group(0)}',
            },
          ];
        });
    final database = await Isar.open(
      [
        MangaSchema,
        ChapterSchema,
        DownloadSchema,
        SettingsSchema,
        SourceSchema,
      ],
      directory: directory.path,
      name: 'translate-pause',
    );
    db.isar = database;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requests = <DateTime>[];
    server.listen((request) async {
      if (request.uri.path == '/v1/health') {
        request.response.statusCode = 404;
        await request.response.close();
        return;
      }
      if (request.uri.path == '/v1/translate/manga') {
        await request.drain<void>();
        request.response.write(
          jsonEncode({
            'texts': ['saved'],
          }),
        );
        await request.response.close();
        return;
      }
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      requests.add(DateTime.now());
      final response = request.response;
      if (requests.length <= 2) {
        response.statusCode = 429;
        response.headers.set('retry-after', '1');
        response.write('{"error":"rate"}');
      } else {
        final texts = [
          for (final m in RegExp(
            r'"text":"(p\d+)"',
          ).allMatches(body['input'][1]['content'] as String))
            m.group(1)!,
        ];
        response.write(
          jsonEncode({
            'status': 'completed',
            'output': [
              {
                'type': 'message',
                'content': [
                  {
                    'type': 'output_text',
                    'text': jsonEncode({
                      'segments': [
                        for (var i = 0; i < texts.length; i++)
                          {'id': i, 'text': 't-${texts[i]}'},
                      ],
                    }),
                  },
                ],
              },
            ],
          }),
        );
      }
      await response.close();
    });
    aiApiEndpointsGlitch['openai'] = Uri.parse(
      'http://127.0.0.1:${server.port}/v1/',
    );
    aiApiPresetKeyGlitch('openai', 'sk-test');
    await aiApiSettingGlitch.load();
    await RemoteUpscaleConfigStoreGlitch.write(
      const RemoteUpscaleConfigGlitch(),
    );
    addTearDown(RemoteUpscaleConfigStoreGlitch.reset);
    final container = ProviderContainer(
      overrides: [
        downloadTranslateSettingProviderGlitch.overrideWith(_Enabled.new),
        downloadTranslateRunnerProviderGlitch.overrideWith((ref) {
          final runner = DownloadTranslateGlitch(
            ref,
            runtime: _Runtime(),
            pauseFloor: const Duration(seconds: 2),
          )..start();
          ref.onDispose(runner.dispose);
          return runner;
        }),
      ],
    );
    try {
      await container
          .read(pageTranslateOverrideProviderGlitch(7).notifier)
          .set(
            const PageTranslateSettingGlitch(
              enabled: true,
              translator: 'openai',
              target: 'ko',
            ),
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
      await container
          .read(pageTranslateOverrideProviderGlitch(8).notifier)
          .set(
            const PageTranslateSettingGlitch(
              enabled: true,
              ocr: 'assistant:nova',
              target: 'ko',
            ),
          );
      final missing = Manga.fromJson({
        ...manga.toJson(),
        'id': 8,
        'name': 'Unconfigured',
      });
      final chapters = [
        Chapter(id: 2, mangaId: 8, name: 'Missing')..manga.value = missing,
        for (final id in [3, 4])
          Chapter(id: id, mangaId: 7, name: 'Ch $id')..manga.value = manga,
      ];
      database.writeTxnSync(() {
        database.settings.putSync(Settings(id: 227));
        database.mangas.putSync(manga);
        database.mangas.putSync(missing);
        for (final chapter in chapters) {
          database.chapters.putSync(chapter);
          chapter.manga.saveSync();
        }
      });
      final folder = (await StorageProvider().getMangaMainDirectory(
        chapters.last,
      ))!;
      await folder.create(recursive: true);
      for (final chapter in chapters) {
        await File('${folder.path}/${chapter.name}.cbz').writeAsBytes(
          ZipEncoder().encode(
            Archive()
              ..addFile(
                ArchiveFile('000.jpg', 4, [0xFF, 0xD8, 0xFF, chapter.id!]),
              )
              ..addFile(
                ArchiveFile('001.jpg', 4, [0xFF, 0xD8, 0xFE, chapter.id!]),
              ),
          ),
        );
      }
      final baseline = File(
        '${directory.path}/glitch_translate/downloads_baseline.json',
      );
      await baseline.parent.create(recursive: true);
      await baseline.writeAsString('[]');
      for (final chapter in chapters) {
        await downloadRepository.enqueue(chapter);
      }
      await container.read(downloadTranslateSettingProviderGlitch.future);
      container.read(downloadTranslateRunnerProviderGlitch);
      for (final chapter in chapters) {
        await const DownloadStoreGlitch().complete(
          chapter.id!,
          downloadRepository.getById(chapter.id!)!.generation,
        );
      }
      for (var i = 0; i < 400 && requests.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(requests, hasLength(2), reason: 'one retry after the first 429');
      expect(
        downloadTranslateStatesGlitch.value[2]?.error,
        'assistant_address_missing',
      );
      cancelDownloadTranslateGlitch(2);
      final paused = DateTime.now();
      for (
        var i = 0;
        i < 400 &&
            downloadTranslateStatesGlitch.value[3]?.state !=
                DownloadTranslateStateGlitch.paused;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(
        downloadTranslateStatesGlitch.value[3]?.error,
        'rate limited · 1s',
      );
      final reader = File('${directory.path}/reader-p9.jpg')
        ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 9]);
      final shown = await translatePageGlitch(
        reader.path,
        source: 'ja',
        target: 'ko',
        translator: 'openai',
      );
      expect([for (final b in shown) b.target], ['t-p9']);
      expect(requests, hasLength(3), reason: 'the reader is not paused');
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(requests, hasLength(3), reason: 'the runner waits out the pause');
      final markers = Directory(
        '${directory.path}/glitch_translate/chapters-v2',
      );
      for (
        var i = 0;
        i < 400 &&
            (!markers.existsSync() ||
                markers.listSync().length < 2 ||
                downloadTranslateStatesGlitch.value.isNotEmpty);
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(markers.listSync(), hasLength(2));
      expect(
        requests[3].difference(paused),
        greaterThanOrEqualTo(const Duration(seconds: 2)),
        reason: 'the first runner request after the pause honours the floor',
      );
      expect(requests, hasLength(7));
      expect(downloadTranslateStatesGlitch.value, isEmpty);
    } finally {
      container.dispose();
      await server.close(force: true);
      await database.close();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      aiApiEndpointsGlitch = endpoints;
      aiApiPresetKeyGlitch(null);
      PageTranslateSettingGlitch.file = oldSettingFile;
      PathProviderPlatform.instance = oldPaths;
      HttpOverrides.global = oldHttp;
      await directory.delete(recursive: true);
    }
  });
}
