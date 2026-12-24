import 'package:mangayomi/glitch/services/translate/novel_translate_glitch.dart';
import 'package:mangayomi/glitch/repositories/download_store_glitch.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/glitch/services/translate/novel_translation_runtime_glitch.dart';
import 'package:mangayomi/models/source.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/providers/novel_translation_queue_glitch.dart';
import 'package:mangayomi/glitch/repositories/novel_translation_store_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/db.dart' as db;
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/services/get_html_content.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Store extends NovelTranslationStoreGlitch {
  _Store(super.directory);
  int writes = 0;
  @override
  Future<void> saveQueue(List<NovelTranslationJobGlitch> jobs) {
    writes++;
    return super.saveQueue(jobs);
  }
}

class _Runtime extends NovelTranslationRuntimeGlitch {
  _Runtime({super.ios});
  bool background = false;
  @override
  Future<bool> check({
    required int remaining,
    required bool foreground,
    required bool wifiOnly,
  }) async => foreground || background;
  @override
  Future<void> close() async {}
}

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
  @override
  Future<String?> getTemporaryPath() async => path;
}

class _Setting extends PageTranslateNotifierGlitch {
  @override
  Future<PageTranslateSettingGlitch> build() async =>
      const PageTranslateSettingGlitch(
        enabled: false,
        source: 'ja',
        target: 'ko',
        ocr: 'assistant:nova',
      );
}

class _Assistant extends RemoteUpscaleConfigNotifierGlitch {
  _Assistant(this.url);
  final String url;
  @override
  Future<RemoteUpscaleConfigGlitch> build() async =>
      RemoteUpscaleConfigGlitch(url: url);
}

Future<void> waitFor(FutureOr<bool> Function() done) async {
  final caller = StackTrace.current;
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!await done()) {
    if (DateTime.now().isAfter(end)) fail('queue did not settle: $caller');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => Isar.initializeIsarCore(download: true));
  Future<void> scenario(bool ios) async {
    final dir = await Directory.systemTemp.createTemp('novel-queue-');
    final oldPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir.path);
    final oldHttp = HttpOverrides.current;
    HttpOverrides.global = null;
    final database = await Isar.open(
      [
        MangaSchema,
        ChapterSchema,
        DownloadSchema,
        SettingsSchema,
        SourceSchema,
      ],
      directory: dir.path,
      name: 'novel-queue',
    );
    db.isar = database;
    final manga = Manga.fromJson({
      'id': 2,
      'name': 'novel',
      'favorite': true,
      'status': 0,
      'itemType': 2,
      'sourceId': 1,
      'source': 'test',
      'lang': 'ja',
      'link': 'https://source/novel',
    });
    final chapters = [
      for (var i = 1; i <= 2; i++)
        Chapter(id: i, mangaId: 2, name: 'chapter $i', url: 'https://source/$i')
          ..manga.value = manga,
    ];
    database.writeTxnSync(() {
      database.settings.putSync(Settings(id: 227));
      database.mangas.putSync(manga);
      database.chapters.putAllSync(chapters);
      for (final c in chapters) {
        c.manga.saveSync();
      }
    });
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var calls = 0, active = 0, peak = 0;
    var failRequest = false;
    var responseDelay = const Duration(milliseconds: 50);
    server.listen((req) async {
      if (req.uri.path == '/v1/health') {
        req.response.write('{}');
        await req.response.close();
        return;
      }
      final body = jsonDecode(await utf8.decoder.bind(req).join());
      calls++;
      active++;
      if (active > peak) peak = active;
      await Future<void>.delayed(responseDelay);
      active--;
      if (failRequest) {
        req.response.statusCode = 504;
        req.response.write(
          jsonEncode({
            'error': {'code': 'timeout'},
          }),
        );
        await req.response.close();
        return;
      }
      req.response.write(
        jsonEncode({
          'texts': (body['texts'] as List).map((e) => 'translated $e').toList(),
        }),
      );
      try {
        await req.response.close();
      } catch (_) {}
    });
    final store = _Store(() async => dir);
    final runtime = _Runtime(ios: ios);
    ProviderContainer make() => ProviderContainer(
      overrides: [
        novelTranslationStoreProviderGlitch.overrideWithValue(store),
        novelTranslationRuntimeProviderGlitch.overrideWithValue(runtime),
        pageTranslateSupportedProviderGlitch.overrideWith((_) async => false),
        pageTranslateProviderGlitch.overrideWith(_Setting.new),
        remoteUpscaleConfigProviderGlitch.overrideWith(
          () => _Assistant('http://127.0.0.1:${server.port}'),
        ),
        getHtmlContentProvider.overrideWith(
          (ref, chapter) async => ('<p>original ${chapter.id}</p>', null),
        ),
      ],
    );
    var container = make();
    try {
      await container
          .read(pageTranslateOverrideProviderGlitch(2).notifier)
          .set(
            const PageTranslateSettingGlitch(
              enabled: true,
              source: 'ja',
              target: 'ko',
              ocr: 'assistant:nova',
            ),
          );
      await container.read(novelTranslationQueueProviderGlitch.future);
      for (final c in chapters) {
        await downloadRepository.enqueue(c);
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(calls, 0);
      for (final c in chapters) {
        await const DownloadStoreGlitch().complete(
          c.id!,
          downloadRepository.getById(c.id!)!.generation,
        );
      }
      await waitFor(
        () async =>
            (await store.loadQueue()).where((j) => j.finished).length == 2,
      );
      expect(calls, 2);
      expect(peak, 1);
      final job = NovelTranslationJobGlitch.forChapter(
        chapters.first,
        manga,
        'ja',
        'ko',
      );
      expect(
        await store.read(
          job,
          '<p>original 1</p>',
          context: (await novelContextGlitch(
            chapters.first,
            'assistant',
            'ja',
            'ko',
            'http://127.0.0.1:${server.port}',
            '',
            false,
          )).key,
        ),
        contains('translated original 1'),
      );
      container.dispose();
      container = make();
      await container.read(novelTranslationQueueProviderGlitch.future);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(calls, 2);
      final unchangedWrites = store.writes;
      await Future.wait([
        for (var i = 0; i < 20; i++)
          container
              .read(novelTranslationQueueProviderGlitch.notifier)
              .prepareDownloaded(),
      ]);
      expect(store.writes, unchangedWrites);
      expect(calls, 2);
      Future<Chapter> download(int id) async {
        final chapter = Chapter(
          id: id,
          mangaId: 2,
          name: 'chapter $id',
          url: 'https://source/$id',
        )..manga.value = manga;
        database.writeTxnSync(() {
          database.chapters.putSync(chapter);
          chapter.manga.saveSync();
        });
        await downloadRepository.enqueue(chapter);
        await const DownloadStoreGlitch().complete(
          id,
          downloadRepository.getById(id)!.generation,
        );
        return chapter;
      }

      failRequest = true;
      await download(3);
      await waitFor(
        () =>
            container
                .read(novelTranslationQueueProviderGlitch)
                .asData
                ?.value
                .any(
                  (j) =>
                      j.chapterId == 3 && j.error == 'HttpException: timeout',
                ) ??
            false,
      );
      expect(downloadRepository.getById(3)!.isDownload, isTrue);
      final failed = container
          .read(novelTranslationQueueProviderGlitch)
          .requireValue
          .firstWhere((j) => j.chapterId == 3);
      failRequest = false;
      await container
          .read(novelTranslationQueueProviderGlitch.notifier)
          .enqueue(failed);
      await waitFor(
        () => container
            .read(novelTranslationQueueProviderGlitch)
            .requireValue
            .any((j) => j.chapterId == 3 && j.finished),
      );
      final beforeCancel = calls;
      final fourth = await download(4);
      await waitFor(() => calls > beforeCancel);
      await container
          .read(novelTranslationQueueProviderGlitch.notifier)
          .cancel(4);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final canceled = container
          .read(novelTranslationQueueProviderGlitch)
          .requireValue
          .firstWhere((j) => j.chapterId == 4);
      expect(canceled.finished, isTrue);
      expect(canceled.error, 'cancelled');
      expect(downloadRepository.getById(4)!.isDownload, isTrue);
      expect(
        await store.contains(
          NovelTranslationJobGlitch.forChapter(fourth, manga, 'ja', 'ko'),
        ),
        isFalse,
      );
      final binding = TestWidgetsFlutterBinding.instance;
      bool done(int id) => container
          .read(novelTranslationQueueProviderGlitch)
          .requireValue
          .any((j) => j.chapterId == id && j.finished);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      final inactiveCalls = calls;
      await download(10);
      if (ios) {
        await waitFor(() => done(10));
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(calls, inactiveCalls);
      }
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await waitFor(() => done(10));
      expect(calls, inactiveCalls + 1);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      final pausedCalls = calls;
      await download(5);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(calls, pausedCalls);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await waitFor(() {
        final jobs = container
            .read(novelTranslationQueueProviderGlitch)
            .requireValue;
        final fifth = jobs.where((j) => j.chapterId == 5).firstOrNull;
        if (fifth?.error != null) fail('resume failed: ${fifth!.error}');
        return fifth?.finished == true;
      });
      runtime.background = true;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await download(6);
      await waitFor(
        () => container
            .read(novelTranslationQueueProviderGlitch)
            .requireValue
            .any((j) => j.chapterId == 6 && j.finished),
      );
      responseDelay = const Duration(seconds: 2);
      final beforeExpiry = calls;
      final seventh = await download(7);
      await waitFor(() => calls > beforeExpiry);
      responseDelay = const Duration(milliseconds: 50);
      runtime.background = false;
      await waitFor(
        () => container
            .read(novelTranslationQueueProviderGlitch)
            .requireValue
            .any(
              (j) =>
                  j.chapterId == 7 &&
                  !j.running &&
                  !j.finished &&
                  j.error == null,
            ),
      );
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(
        await store.contains(
          NovelTranslationJobGlitch.forChapter(seventh, manga, 'ja', 'ko'),
        ),
        isFalse,
      );
      expect(downloadRepository.getById(7)!.isDownload, isTrue);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await waitFor(
        () => container
            .read(novelTranslationQueueProviderGlitch)
            .requireValue
            .any((j) => j.chapterId == 7 && j.finished),
      );
      final beforeDisable = calls;
      await container
          .read(novelTranslationQueueProviderGlitch.notifier)
          .enqueue(canceled);
      await waitFor(() => calls > beforeDisable);
      await container
          .read(pageTranslateOverrideProviderGlitch(2).notifier)
          .set(
            const PageTranslateSettingGlitch(
              enabled: false,
              source: 'ja',
              target: 'ko',
              ocr: 'assistant:nova',
            ),
          );
      await waitFor(
        () => container
            .read(novelTranslationQueueProviderGlitch)
            .requireValue
            .any((j) => j.chapterId == 4 && j.finished),
      );
      final offline = ProviderContainer();
      try {
        final (original, _) = await offline.read(
          getHtmlContentProvider(chapter: chapters.first).future,
        );
        expect(original, '<p>original 1</p>');
      } finally {
        offline.dispose();
      }
      await downloadRepository.deleteAll([1]);
      expect(await store.contains(job), isFalse);
      await container
          .read(pageTranslateOverrideProviderGlitch(2).notifier)
          .set(
            const PageTranslateSettingGlitch(
              enabled: true,
              source: 'ja',
              target: 'ko',
              ocr: 'assistant:nova',
            ),
          );
      responseDelay = const Duration(seconds: 2);
      final beforeClear = calls;
      final eighth = await download(8);
      await waitFor(() => calls > beforeClear);
      await container
          .read(novelTranslationQueueProviderGlitch.notifier)
          .clearCache(mangaId: 2);
      await Future<void>.delayed(const Duration(seconds: 2));
      final cleared = NovelTranslationJobGlitch.forChapter(
        eighth,
        manga,
        'ja',
        'ko',
      );
      expect(await store.contains(cleared), isFalse);
      expect(downloadRepository.getById(8)!.isDownload, isTrue);
      expect(
        container
            .read(pageTranslateOverrideProviderGlitch(2))
            .requireValue!
            .enabled,
        isTrue,
      );
      final afterClear = calls;
      container.dispose();
      container = make();
      await container.read(novelTranslationQueueProviderGlitch.future);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(calls, afterClear);
      final pending = Chapter(
        id: 9,
        mangaId: 2,
        name: 'pending',
        url: 'https://source/9',
      )..manga.value = manga;
      database.writeTxnSync(() {
        database.chapters.putSync(pending);
        pending.manga.saveSync();
      });
      await downloadRepository.enqueue(pending);
      final pendingJob = NovelTranslationJobGlitch.forChapter(
        pending,
        manga,
        'ja',
        'ko',
      );
      await store.save(pendingJob, 'original', 'translated before download');
      await downloadRepository.deleteAll([9]);
      expect(await store.contains(pendingJob), isFalse);

      await container
          .read(pageTranslateOverrideProviderGlitch(2).notifier)
          .set(
            const PageTranslateSettingGlitch(
              enabled: true,
              source: 'ja',
              target: 'ko',
              translator: 'apple_intelligence',
            ),
          );
      container.dispose();
      await downloadRepository.enqueue(pending);
      await const DownloadStoreGlitch().complete(
        9,
        downloadRepository.getById(9)!.generation,
      );
      container = make();
      await container.read(novelTranslationQueueProviderGlitch.future);
      await container
          .read(novelTranslationQueueProviderGlitch.notifier)
          .prepareDownloaded();
      expect(
        container
            .read(novelTranslationQueueProviderGlitch)
            .requireValue
            .any((j) => j.chapterId == 9),
        isFalse,
      );
      container.dispose();
      final savedRefusal = NovelTranslationJobGlitch.forChapter(
        pending,
        manga,
        'ja',
        'ko',
        generation: downloadRepository.getById(9)!.generation,
      ).withError('Apple Intelligence: refusal {mode: plain, stage: generate}');
      await store.saveQueue([savedRefusal]);
      container = make();
      await container.read(novelTranslationQueueProviderGlitch.future);
      await container
          .read(novelTranslationQueueProviderGlitch.notifier)
          .prepareDownloaded();
      expect(
        container.read(novelTranslationQueueProviderGlitch).requireValue,
        contains(savedRefusal),
      );
      expect(calls, afterClear);
    } finally {
      container.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await server.close(force: true);
      await database.close(deleteFromDisk: true);
      PathProviderPlatform.instance = oldPaths;
      HttpOverrides.global = oldHttp;
      await dir.delete(recursive: true);
    }
  }

  test(
    'download completion translates once, persists results and survives restart',
    () => scenario(false),
  );
  test(
    'iPhone keeps translating while inactive and holds only in the background',
    () => scenario(true),
  );
}
