import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/glitch/eval/mihon/detail_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/failure_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/glitch/services/update_manga_detail_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/modules/manga/detail/providers/update_manga_detail_providers.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _FixturePaths extends PathProviderPlatform {
  _FixturePaths(this.path);
  final String path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

MManga _catalog() => MManga(
  name: 'Updated fixture',
  link: '/work',
  chapters: [
    MChapter(name: 'Chapter 2', url: '/chapter/2'),
    MChapter(name: 'Chapter 1', url: '/chapter/1'),
  ],
);

void main() {
  late Directory directory;
  late Isar db;
  late PathProviderPlatform previousPaths;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = previous;
    }
  });
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('detail-refresh-');
    previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FixturePaths(directory.path);
    ChapterCache().customCacheDir = Directory(p.join(directory.path, 'cache'));
    db = await Isar.open(
      [
        MangaSchema,
        ChapterSchema,
        SettingsSchema,
        SourceSchema,
        UpdateSchema,
        HistorySchema,
        DownloadSchema,
      ],
      directory: directory.path,
      name: 'detail_refresh',
    );
    app.isar = db;
    db.writeTxnSync(() {
      db.settings.putSync(
        Settings()
          ..chapterPageIndexList = [ChapterPageIndex(chapterId: 10, index: 2)],
      );
      db.sources.putSync(
        Source(id: 1, name: 'Fixture', lang: 'en', isAdded: true),
      );
      final manga = Manga(
        id: 1,
        name: 'Fixture',
        sourceId: 1,
        source: 'Fixture',
        lang: 'en',
        link: '/work',
        author: '',
        artist: '',
        genre: [],
        imageUrl: '',
        status: Status.ongoing,
        description: '',
        favorite: true,
      );
      db.mangas.putSync(manga);
      final chapter = Chapter(
        id: 10,
        mangaId: 1,
        name: 'Chapter 1',
        url: '/chapter/1',
      )..manga.value = manga;
      db.chapters.putSync(chapter);
      chapter.manga.saveSync();
    });
  });
  tearDown(() async {
    for (final id in [10, 11, 12]) {
      unscheduleDownload(id);
    }
    await dbWriteQueue.run(() {});
    await db.close(deleteFromDisk: true);
    await directory.delete(recursive: true);
    ChapterCache().customCacheDir = null;
    PathProviderPlatform.instance = previousPaths;
  });

  test('restricted chapters keep progress and differ from a successful empty response', () async {
    db.writeTxnSync(() {
      db.chapters.putSync(
        db.chapters.getSync(10)!
          ..lastPageRead = '17'
          ..isBookmarked = true
          ..isRead = true,
      );
      db.mangas.putSync(db.mangas.getSync(1)!..lastUpdate = 42);
    });
    final detail = MihonDetailGlitch(
      name: 'remote',
      description: 'public',
      author: 'author',
    );
    final container = ProviderContainer(
      overrides: [getDetailProvider.overrideWith((ref, args) async => detail)],
    );
    addTearDown(container.dispose);
    final status = container.listen(chapterAccessGlitch(1), (_, _) {});
    final update = updateMangaDetailProvider(
      mangaId: 1,
      isInit: false,
      showToast: false,
    );
    for (final code in [401, 403]) {
      await detail.loadChapters(
        () async =>
            throw UnsupportedError('Mihon APK — getChapterList: HTTP $code'),
      );
      expect(detail.chapters, isNull);
      await expectLater(
        container.refresh(update.future),
        throwsA(
          predicate((error) => error.toString().contains('Mihon HTTP $code')),
        ),
      );
      expect(status.read(), code);
      final stored = db.mangas.getSync(1)!;
      expect(stored.name, 'Fixture');
      expect(stored.description, 'public');
      expect(stored.author, 'author');
      expect(stored.lastUpdate, 42);
      final chapter = db.chapters.getSync(10)!;
      expect(chapter.lastPageRead, '17');
      expect(chapter.isRead, isTrue);
      expect(chapter.isBookmarked, isTrue);
      expect(db.chapters.countSync(), 1);
    }
    db.writeTxnSync(
      () => db.mangas.putSync(db.mangas.getSync(1)!..description = null),
    );
    await detail.loadChapters(
      () async => throw MihonFailureGlitch.fromRuntime(
        'unsupported date format',
        'getEpisodeList',
      ),
    );
    await expectLater(
      container.refresh(update.future),
      throwsA(
        predicate(
          (error) => error.toString().endsWith(
            '(getEpisodeList: unsupported date format)',
          ),
        ),
      ),
    );
    expect(status.read(), isNull);
    expect(db.mangas.getSync(1)!.description, 'public');
    expect(db.chapters.getSync(10)!.isRead, isTrue);
    await detail.loadChapters(() async => []);
    expect(detail.chapters, isEmpty);
    await container.refresh(update.future);
    expect(status.read(), isNull);
  });

  test(
    'live catalog URLs keep independent state when old labels collide',
    () async {
      db.writeTxnSync(() {
        final second = Chapter(
          id: 11,
          mangaId: 1,
          name: 'Chapter 1',
          url: '/chapter/2',
          isRead: true,
        )..manga.value = db.mangas.getSync(1);
        db.chapters.putSync(second);
        second.manga.saveSync();
      });
      final container = ProviderContainer(
        overrides: [
          getDetailProvider.overrideWith((ref, args) async => _catalog()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(
        updateMangaDetailProvider(
          mangaId: 1,
          isInit: false,
          showToast: false,
        ).future,
      );
      expect(db.chapters.getSync(10)?.url, '/chapter/1');
      expect(db.chapters.getSync(10)?.isRead ?? false, false);
      expect(db.chapters.getSync(11)?.url, '/chapter/2');
      expect(db.chapters.getSync(11)?.isRead, true);
    },
  );

  group('known chapter hint', () {
    const sourceId = 12569124;
    String url(int n) => '/comics/9/chapters/$n';
    MChapter listed(int n, [String? name]) =>
        MChapter(name: name ?? '$n - Episode', url: url(n));
    late File file;
    late List<List<String>> hinted;
    late int fullCalls;
    late MManga full;
    late MManga partial;
    late Future<MManga> Function(Ref, Source, String, List<String>) previous;

    setUp(() {
      file = File(
        p.join(directory.path, 'glitch_chapter_hint', '${sourceId}_2.json'),
      );
      hinted = [];
      fullCalls = 0;
      full = MManga(
        name: 'Hinted',
        link: '/comics/9',
        chapters: [
          listed(5),
          listed(5),
          listed(4, '1 - Prologue'),
          listed(3),
          listed(2),
          listed(1, '1 - Prologue'),
        ],
      );
      partial = MManga(
        name: 'Hinted',
        link: '/comics/9',
        chapters: [
          listed(6, '1 - Prologue'),
          listed(5),
          listed(4, '1 - Prologue'),
          listed(3),
        ],
      );
      previous = hintedDetailGlitch;
      hintedDetailGlitch = (ref, source, link, known) async {
        hinted.add(known);
        return partial;
      };
      db.writeTxnSync(() {
        db.sources.putSync(
          Source(id: sourceId, name: 'xtoon', lang: 'ko', isAdded: true)
            ..sourceCode = ''
            ..sourceCodeLanguage = SourceCodeLanguage.javascript,
        );
        final manga = Manga(
          id: 2,
          name: 'Hinted',
          sourceId: sourceId,
          source: 'xtoon',
          lang: 'ko',
          link: '/comics/9',
          author: '',
          artist: '',
          genre: [],
          imageUrl: '',
          status: Status.ongoing,
          description: '',
          favorite: true,
          lastUpdate: 1,
        );
        db.mangas.putSync(manga);
        for (var n = 1; n <= 5; n++) {
          final chapter = Chapter(
            id: 20 + n,
            mangaId: 2,
            name: n == 1 || n == 4 ? '1 - Prologue' : '$n - Episode',
            url: url(n),
            scanlator: '',
            isRead: n == 2,
            lastPageRead: n == 3 ? '7' : '',
          )..manga.value = manga;
          db.chapters.putSync(chapter);
          chapter.manga.saveSync();
        }
      });
    });
    tearDown(() {
      hintedDetailGlitch = previous;
    });

    Future<void> refresh({
      bool background = true,
      Future<MManga> Function()? detail,
      bool merge = false,
    }) async {
      final container = ProviderContainer(
        overrides: [
          getDetailProvider.overrideWith((ref, args) async {
            fullCalls++;
            return detail == null ? full : await detail();
          }),
          if (merge)
            libraryUpdateConfigGlitchProvider.overrideWithBuild(
              (ref, notifier) =>
                  const LibraryUpdateConfigGlitch(refreshOnOpen: true),
            ),
        ],
      );
      try {
        Future<dynamic> run() => container.read(
          updateMangaDetailProvider(
            mangaId: 2,
            isInit: false,
            showToast: !background,
          ).future,
        );
        await (background ? runBackgroundExtensionGlitch(run) : run());
      } finally {
        container.dispose();
      }
    }

    Map saved() => jsonDecode(file.readAsStringSync()) as Map;
    void save(int age, List<String> known) {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        jsonEncode({
          'full': DateTime.now().millisecondsSinceEpoch - age,
          'known': known,
        }),
      );
    }

    List<Chapter> chapters() =>
        db.chapters.filter().mangaIdEqualTo(2).findAllSync();

    test(
      'the first background sync is full and records the raw order',
      () async {
        await refresh();
        expect(hinted, isEmpty);
        expect(fullCalls, 1);
        expect(saved()['known'], [for (var n = 5; n >= 1; n--) url(n)]);
        expect(chapters().map((c) => c.id), [21, 22, 23, 24, 25]);
      },
    );

    test(
      'a hinted partial list adds new chapters and leaves the rest alone',
      () async {
        await refresh();
        final recorded = saved()['full'];
        await refresh();
        expect(fullCalls, 1);
        expect(hinted, [
          [for (var n = 5; n >= 1; n--) url(n)],
        ]);
        final all = chapters();
        expect(all.map((c) => c.id).take(5), [21, 22, 23, 24, 25]);
        expect(all.map((c) => c.url), [for (var n = 1; n <= 6; n++) url(n)]);
        expect(all.map((c) => c.name).take(5), [
          '1 - Prologue',
          '2 - Episode',
          '3 - Episode',
          '1 - Prologue',
          '5 - Episode',
        ]);
        expect(all[1].isRead, true);
        expect(all[2].lastPageRead, '7');
        expect(all.last.name, '1 - Prologue');
        expect(all.last.isRead ?? false, false);
        expect((all.last..manga.loadSync()).manga.value?.id, all.last.mangaId);
        expect(db.updates.where().findAllSync().map((u) => u.chapterName), [
          '1 - Prologue',
        ]);
        expect(saved()['known'], [for (var n = 6; n >= 1; n--) url(n)]);
        expect(saved()['full'], recorded);
      },
    );

    test('a manual refresh never sends the hint', () async {
      await refresh();
      await refresh(background: false);
      expect(hinted, isEmpty);
      expect(fullCalls, 2);
    });

    test('the hint is omitted when it is due, short or unverifiable', () async {
      final known = [for (var n = 5; n >= 1; n--) url(n)];
      save(chapterHintFullEveryGlitch.inMilliseconds, known);
      await refresh();
      expect(
        saved()['full'],
        greaterThan(DateTime.now().millisecondsSinceEpoch - 60000),
      );
      save(-60000, known);
      await refresh();
      save(0, known.take(2).toList());
      await refresh();
      save(0, [url(7), ...known]);
      await refresh();
      save(0, [known.first, ...known]);
      await refresh();
      file.writeAsStringSync('{');
      await refresh();
      expect(hinted, isEmpty);
      expect(fullCalls, 6);
      save(
        chapterHintFullEveryGlitch.inMilliseconds - 60000,
        known.take(3).toList(),
      );
      await refresh();
      expect(hinted, [known.take(3).toList()]);
      expect(fullCalls, 6);
    });

    test('a failed hinted request makes the next sync full', () async {
      await refresh();
      hintedDetailGlitch = (ref, source, link, known) async {
        hinted.add(known);
        throw StateError('hinted');
      };
      await expectLater(refresh(), throwsStateError);
      expect(file.existsSync(), isFalse);
      await refresh();
      expect(hinted, hasLength(1));
      expect(fullCalls, 2);
    });

    test('a target id on another runtime is never hinted', () async {
      db.writeTxnSync(() {
        db.sources.putSync(
          db.sources.getSync(sourceId)!
            ..sourceCodeLanguage = SourceCodeLanguage.dart,
        );
      });
      await refresh();
      await refresh();
      expect(hinted, isEmpty);
      expect(file.existsSync(), isFalse);
    });

    test('a first sync without a catalog is full', () async {
      db.writeTxnSync(() {
        db.mangas.putSync(db.mangas.getSync(2)!..lastUpdate = 0);
      });
      save(0, [for (var n = 5; n >= 1; n--) url(n)]);
      await refresh();
      expect(hinted, isEmpty);
      expect(fullCalls, 1);
    });

    test('full and hinted requests for one work stay separate', () async {
      await refresh();
      final gate = Completer<MManga>();
      final manual = refresh(
        background: false,
        merge: true,
        detail: () => gate.future,
      );
      final second = refresh(
        background: false,
        merge: true,
        detail: () => gate.future,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await refresh(merge: true);
      expect(hinted, hasLength(1));
      expect(fullCalls, 2);
      gate.complete(full..chapters!.insert(0, partial.chapters!.first));
      await Future.wait([manual, second]);
      expect(chapters().map((c) => c.url), [
        for (var n = 1; n <= 6; n++) url(n),
      ]);
    });
  });
}
