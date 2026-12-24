import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/providers/download_translate_setting_glitch.dart';

import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';

class _Disabled extends DownloadTranslateSettingNotifierGlitch {
  @override
  Future<bool> build() async => false;
}

void main() {
  test('desktop keeps translating when hidden; Android requires resumed; '
      'iPhone stops only in the real background', () {
    bool foreground(AppLifecycleState? state, bool ios, bool android) =>
        downloadTranslationForegroundGlitch(state, ios: ios, android: android);
    for (final state in [null, ...AppLifecycleState.values]) {
      final resumed = state == null || state == AppLifecycleState.resumed;
      expect(foreground(state, false, false), isTrue);
      expect(foreground(state, false, true), resumed);
      expect(
        foreground(state, true, false),
        resumed || state == AppLifecycleState.inactive,
      );
    }
  });
  test('iPhone holds a manual run in the background and resumes it once; '
      'a cancelled run stays cancelled', () async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    void life(AppLifecycleState state) =>
        binding.handleAppLifecycleStateChanged(state);
    void background() => [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ].forEach(life);
    void foreground() => [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(life);
    life(AppLifecycleState.resumed);
    final attempts = <GlitchRequestCancellation>[];
    var release = Completer<void>();
    Future<void> run(GlitchRequestCancellation attempt) async {
      attempts.add(attempt);
      final cancelled = Completer<void>();
      attempt.listen(cancelled.complete);
      await Future.any([release.future, cancelled.future]);
      attempt.throwIfCancelled();
    }

    final passthrough = GlitchRequestCancellation();
    release.complete();
    await foregroundTranslationGlitch(passthrough, run, ios: false);
    expect(attempts.single, same(passthrough));

    attempts.clear();
    release = Completer<void>();
    final parent = GlitchRequestCancellation();
    var finished = false;
    final job = foregroundTranslationGlitch(
      parent,
      run,
      ios: true,
    ).then((_) => finished = true);
    await pumpEventQueue();
    life(AppLifecycleState.inactive);
    await pumpEventQueue();
    expect(attempts, hasLength(1));
    expect(() => attempts.single.throwIfCancelled(), returnsNormally);
    life(AppLifecycleState.hidden);
    life(AppLifecycleState.paused);
    await pumpEventQueue();
    expect(() => attempts.single.throwIfCancelled(), throwsA(anything));
    expect(attempts, hasLength(1));
    expect(finished, isFalse);
    foreground();
    await pumpEventQueue();
    expect(attempts, hasLength(2));
    release.complete();
    await job;
    expect(finished, isTrue);
    expect(() => parent.throwIfCancelled(), returnsNormally);

    attempts.clear();
    release = Completer<void>();
    final manual = GlitchRequestCancellation();
    final cancelledJob = foregroundTranslationGlitch(manual, run, ios: true);
    await pumpEventQueue();
    background();
    await pumpEventQueue();
    expect(() => attempts.single.throwIfCancelled(), throwsA(anything));
    manual.cancel();
    await expectLater(cancelledJob, throwsA(isA<GlitchRequestCancelled>()));
    foreground();
    await pumpEventQueue();
    expect(attempts, hasLength(1));
  });
  late Directory directory;
  late Chapter chapter;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('download-translate');
    File('${directory.path}/001.jpg').writeAsBytesSync([1]);
    File('${directory.path}/002.png').writeAsBytesSync([2]);
    final manga = Manga(
      artist: null,
      author: null,
      genre: null,
      imageUrl: null,
      lang: 'ja',
      link: null,
      name: 'Work',
      status: Status.unknown,
      description: null,
      sourceId: null,
      source: 'Src',
      itemType: ItemType.manga,
    )..id = 7;
    chapter = Chapter(id: 3, mangaId: 7, name: 'Ch 1')..manga.value = manga;
  });
  tearDown(() => directory.delete(recursive: true));
  List<File> pages(int count) => [
    for (var i = 1; i <= count; i++)
      File('${directory.path}/00$i.${i == 2 ? 'png' : 'jpg'}'),
  ];

  test('downloaded folder pages translate in order with reader keys', () async {
    final calls = <(String, String, String, String?, String?, int?)>[];
    await translateDownloadedChapterGlitch(
      chapter: chapter,
      downloaded: DownloadedChapter.fromPages(directory, pageFiles: pages(2)),
      setting: const PageTranslateSettingGlitch(
        enabled: true,
        ocr: 'assistant:nova',
        compatible: true,
        consistencySummary: true,
      ),
      locale: const Locale('ko'),
      archivePages: (_) async => throw StateError('no archive'),
      translate:
          (
            path, {
            required source,
            required target,
            ocr = PageTranslateSettingGlitch.ocrPlatform,
            translator = PageTranslateSettingGlitch.translatorPlatform,
            compatible = false,
            consistencySummary = false,
            contextChapter,
            pageCount,
            series,
            chapter,
            cacheOwner,
            page,
            cancellation,
          }) async {
            expect(compatible, true);
            expect(consistencySummary, false);
            calls.add((path, source, target, series, chapter, page));
            if (page == 1) throw const HttpException('no_text_regions');
            return null;
          },
    );
    expect(calls, [
      ('${directory.path}/001.jpg', 'ja', 'ko', 'Src/Work', 'Ch 1', 0),
      ('${directory.path}/002.png', 'ja', 'ko', 'Src/Work', 'Ch 1', 1),
    ]);
  });

  test(
    'missing pages fail instead of marking a partial chapter complete',
    () async {
      var calls = 0;
      await expectLater(
        translateDownloadedChapterGlitch(
          chapter: chapter,
          downloaded: DownloadedChapter.fromPages(
            directory,
            pageFiles: pages(3),
          ),
          setting: const PageTranslateSettingGlitch(enabled: true),
          locale: const Locale('ko'),
          archivePages: (_) async => throw StateError('no archive'),
          translate:
              (
                path, {
                required source,
                required target,
                ocr = PageTranslateSettingGlitch.ocrPlatform,
                translator = PageTranslateSettingGlitch.translatorPlatform,
                compatible = false,
                consistencySummary = false,
                contextChapter,
                pageCount,
                series,
                chapter,
                cacheOwner,
                page,
                cancellation,
              }) async {
                calls++;
                return null;
              },
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(calls, 2);
    },
  );
  test('runtime expiry stops before reading the next page', () async {
    var calls = 0;
    await expectLater(
      translateDownloadedChapterGlitch(
        chapter: chapter,
        downloaded: DownloadedChapter.fromPages(directory, pageFiles: pages(2)),
        setting: const PageTranslateSettingGlitch(enabled: true),
        locale: const Locale('ko'),
        archivePages: zipPagesGlitch,
        allowed: () async => calls == 0,
        translate:
            (
              path, {
              required source,
              required target,
              ocr = PageTranslateSettingGlitch.ocrPlatform,
              translator = PageTranslateSettingGlitch.translatorPlatform,
              compatible = false,
              consistencySummary = false,
              contextChapter,
              pageCount,
              series,
              chapter,
              cacheOwner,
              page,
              cancellation,
            }) async {
              calls++;
              return null;
            },
      ),
      throwsA(isA<GlitchRequestCancelled>()),
    );
    expect(calls, 1);
    expect(File('${directory.path}/002.png').existsSync(), isTrue);
  });
  test('same language skips, other errors and cancellation stop', () async {
    var calls = 0;
    Future<Object?> translate(
      String path, {
      required String source,
      required String target,
      String ocr = PageTranslateSettingGlitch.ocrPlatform,
      String translator = PageTranslateSettingGlitch.translatorPlatform,
      bool compatible = false,
      bool consistencySummary = false,
      Chapter? contextChapter,
      int? pageCount,
      String? series,
      String? chapter,
      String? cacheOwner,
      int? page,
      GlitchRequestCancellation? cancellation,
    }) async {
      calls++;
      throw const HttpException('assistant_not_configured');
    }

    final downloaded = DownloadedChapter.fromPages(
      directory,
      pageFiles: pages(2),
    );
    await translateDownloadedChapterGlitch(
      chapter: chapter,
      downloaded: downloaded,
      setting: const PageTranslateSettingGlitch(enabled: true, target: 'ja'),
      locale: const Locale('ko'),
      archivePages: (_) async =>
          (pages: <Uint8List? Function()>[], close: () async {}),
      translate: translate,
    );
    expect(calls, 0);
    await expectLater(
      translateDownloadedChapterGlitch(
        chapter: chapter,
        downloaded: downloaded,
        setting: const PageTranslateSettingGlitch(enabled: true),
        locale: const Locale('ko'),
        archivePages: (_) async =>
            (pages: <Uint8List? Function()>[], close: () async {}),
        translate: translate,
      ),
      throwsA(isA<HttpException>()),
    );
    expect(calls, 1);
    await expectLater(
      translateDownloadedChapterGlitch(
        chapter: chapter,
        downloaded: downloaded,
        setting: const PageTranslateSettingGlitch(enabled: true),
        locale: const Locale('ko'),
        archivePages: (_) async =>
            (pages: <Uint8List? Function()>[], close: () async {}),
        translate: translate,
        cancellation: GlitchRequestCancellation()..cancel(),
      ),
      throwsA(isA<GlitchRequestCancelled>()),
    );
    expect(calls, 1);
  });
  test(
    'baseline excludes old downloads without treating chapter IDs as a clock',
    () async {
      final file = File('${directory.path}/baseline.json');
      final initial = await downloadTranslationBaselineGlitch(file, {
        1000,
        1500,
      });
      expect(initial, {1000, 1500});
      expect(initial.contains(500), isFalse);
      final afterRestart = await downloadTranslationBaselineGlitch(file, {
        500,
        1000,
        1500,
        2000,
      });
      expect(afterRestart, initial);
      expect(afterRestart.contains(500), isFalse);
      await file.writeAsString('corrupt');
      await expectLater(
        downloadTranslationBaselineGlitch(file, {}),
        throwsFormatException,
      );
      expect(await file.readAsString(), 'corrupt');
    },
  );

  test('overlapping starts retain the first completed snapshot', () async {
    final file = File('${directory.path}/concurrent-baseline.json');
    final snapshots = await Future.wait([
      downloadTranslationBaselineGlitch(file, {1000}),
      downloadTranslationBaselineGlitch(file, {500, 1000}),
    ]);
    expect(snapshots, [
      {1000},
      {1000},
    ]);
    expect(await downloadTranslationBaselineGlitch(file, {}), {1000});
  });

  test('disabled runner never opens the download database', () async {
    final container = ProviderContainer(
      overrides: [
        downloadTranslateSettingProviderGlitch.overrideWith(_Disabled.new),
      ],
    );
    addTearDown(container.dispose);
    await container.read(downloadTranslateSettingProviderGlitch.future);
    expect(container.read(downloadTranslateRunnerProviderGlitch), isNull);
  });

  for (final outcome in ['success', 'failure', 'cancel', 'read failure']) {
    test('CBZ input closes after $outcome', () async {
      final file = File('${directory.path}/chapter.cbz');
      await file.writeAsBytes(
        ZipEncoder().encode(
          Archive()..addFile(ArchiveFile('001.jpg', 3, [1, 2, 3])),
        ),
      );
      var closed = false;
      String? translatedPath;
      final cancellation = GlitchRequestCancellation();
      final work = translateDownloadedChapterGlitch(
        chapter: chapter,
        downloaded: DownloadedChapter.fromArchive(file),
        setting: const PageTranslateSettingGlitch(enabled: true),
        locale: const Locale('ko'),
        cancellation: cancellation,
        archivePages: (path) async {
          final opened = await zipPagesGlitch(path);
          if (outcome == 'cancel') {
            cancellation.cancel();
            downloadTranslateStateGlitch(chapter.id!, null);
          }
          return (
            pages: outcome == 'read failure'
                ? <Uint8List? Function()>[
                    () => throw const FormatException('bad page'),
                  ]
                : opened.pages,
            close: () async {
              await opened.close();
              closed = true;
            },
          );
        },
        translate:
            (
              path, {
              required source,
              required target,
              ocr = PageTranslateSettingGlitch.ocrPlatform,
              translator = PageTranslateSettingGlitch.translatorPlatform,
              compatible = false,
              consistencySummary = false,
              contextChapter,
              pageCount,
              series,
              chapter,
              cacheOwner,
              page,
              cancellation,
            }) async {
              translatedPath = path;
              expect(path, contains('glitch_download_translate_'));
              if (outcome == 'failure') throw const HttpException('failed');
              return null;
            },
      );
      if (outcome == 'success') {
        await work;
      } else {
        await expectLater(work, throwsA(anything));
      }
      expect(closed, isTrue);
      if (outcome == 'cancel') {
        expect(downloadTranslateStatesGlitch.value[chapter.id], isNull);
      }
      if (translatedPath != null) {
        expect(File(translatedPath!).parent.existsSync(), isFalse);
      }
    });
  }
}
