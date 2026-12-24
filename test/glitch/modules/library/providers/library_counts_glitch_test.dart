@Timeout(Duration(minutes: 5))
library;

import 'package:mangayomi/glitch/modules/library/providers/library_activity_glitch.dart';

import 'dart:io';

import 'package:mangayomi/glitch/repositories/chapter_query_glitch.dart';
import 'package:mangayomi/glitch/modules/library/providers/library_stream_glitch.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/glitch/modules/library/providers/library_counts_glitch.dart';
import 'package:mangayomi/glitch/modules/library/providers/library_filter_cache_glitch.dart';
import 'package:mangayomi/modules/library/providers/library_filter_provider.dart';

void main() {
  late Isar database;
  late Directory databaseDirectory;

  setUpAll(() async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
  });

  setUp(() async {
    LibraryFilterCacheGlitch.clear();
    libraryCountsScanThresholdGlitch = 64;
    libraryCountsComputationsGlitch = 0;
    libraryDownloadScansGlitch = 0;
    libraryDownloadLookupsGlitch = 0;
    databaseDirectory = await Directory.systemTemp.createTemp(
      'mangayomi-library-counts-',
    );
    database = await Isar.open(
      [MangaSchema, ChapterSchema, DownloadSchema, TrackSchema],
      directory: databaseDirectory.path,
      name: 'library_counts_glitch_test',
    );
    app.isar = database;
  });

  tearDown(() async {
    await database.close(deleteFromDisk: true);
    if (await databaseDirectory.exists()) {
      await databaseDirectory.delete(recursive: true);
    }
  });

  Future<Manga> seed(
    String name, {
    bool favorite = true,
    List<({bool read, String? scanlator, bool bookmarked, String upload})>
        chapters =
        const [],
  }) async {
    final manga = Manga(
      source: 'Source',
      author: '',
      artist: '',
      genre: const [],
      imageUrl: null,
      lang: 'en',
      link: '/$name',
      name: name,
      status: Status.ongoing,
      description: '',
      sourceId: 1,
      favorite: favorite,
    );
    await database.writeTxn(() => database.mangas.put(manga));
    for (final spec in chapters) {
      final chapter = Chapter(
        mangaId: manga.id,
        name: '${manga.name} ${spec.upload}',
        isRead: spec.read,
        isBookmarked: spec.bookmarked,
        scanlator: spec.scanlator,
        dateUpload: spec.upload,
      )..manga.value = manga;
      await database.writeTxn(() async {
        await database.chapters.put(chapter);
        await chapter.manga.save();
      });
    }
    return (await database.mangas.get(manga.id!))!;
  }

  ({bool read, String? scanlator, bool bookmarked, String upload}) chapter({
    bool read = false,
    String? scanlator,
    bool bookmarked = false,
    String upload = '1',
  }) => (
    read: read,
    scanlator: scanlator,
    bookmarked: bookmarked,
    upload: upload,
  );

  test(
    'lazy queries preserve default, category and favorite selection',
    () async {
      final a = await seed('plain');
      final b = await seed('both');
      await seed('hidden', favorite: false);
      await database.writeTxn(
        () => database.mangas.put(b..categories = [1, 2]),
      );
      final all = await libraryFavoritesGlitch(ItemType.manga).first;
      expect(all.map((m) => m.id), unorderedEquals([a.id, b.id]));
      expect(
        (await libraryFavoritesGlitch(
          ItemType.manga,
          categoryId: 2,
        ).first).single.id,
        b.id,
      );
      expect(
        (await libraryFavoritesGlitch(
          ItemType.manga,
          uncategorized: true,
        ).first).single.id,
        a.id,
      );
    },
  );

  test('category totals count each visible work once per category', () async {
    final row = await seed('many');
    final other = await seed('multiple')
      ..categories = [0, 1, 1];
    for (final count in [10, 32, 40]) {
      row.categories = List.generate(count, (i) => i);
      final totals = categoryTotalsGlitch([
        row,
        other,
        await seed('none$count'),
      ]);
      expect(totals.length, count);
      expect(totals[1], 2);
      expect(totals[count - 1], 1);
    }
  });

  test(
    'two badge passes over 5000 works do not fill the filter cache',
    () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final data = List.generate(
        5000,
        (i) => Manga.fromJson({
          'id': i + 1,
          'name': 'Title $i',
          'status': 0,
          'favorite': true,
        }),
      );
      final settings = Settings();
      for (final n in [10, 32, 40]) {
        LibraryFilterCacheGlitch.clear();
        for (final (i, manga) in data.indexed) {
          manga.categories = [i % n];
        }
        for (var pass = 0; pass < 2; pass++) {
          final visible = c.read(
            filteredLibraryMangaProvider(
              data: List.of(data),
              downloadFilterType: 0,
              unreadFilterType: 0,
              startedFilterType: 0,
              bookmarkedFilterType: 0,
              completedFilterType: 0,
              trackingFilterType: 0,
              sortType: 0,
              downloadedOnly: false,
              searchQuery: 'title',
              ignoreFiltersOnSearch: true,
              sourceIds: const [],
              settings: settings,
            ),
          );
          final totals = categoryTotalsGlitch(visible);
          expect(totals.length, n);
          expect(totals.values.reduce((a, b) => a + b), 5000);
        }
        expect(
          (
            LibraryFilterCacheGlitch.misses,
            LibraryFilterCacheGlitch.hits,
            LibraryFilterCacheGlitch.length,
          ),
          (1, 1, 1),
        );
      }
    },
  );

  test(
    'first download scan skips chapter hydration, later removal recounts',
    () async {
      final a = await seed('done', chapters: [chapter()]);
      final id = database.chapters.where().findFirstSync()!.id!;
      expect(chapterIdsForUpdateGlitch(a.id), {id});
      await database.writeTxn(
        () => database.downloads.put(
          Download(
            id: id,
            succeeded: 1,
            failed: 0,
            total: 1,
            isDownload: true,
            isStartDownload: false,
          ),
        ),
      );
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.listen(libraryCountsGlitchProvider, (_, _) {});
      final first = await c.read(libraryCountsGlitchProvider.future);
      expect(first.of(a.id).downloaded, 1);
      expect(libraryDownloadLookupsGlitch, 0);
      await database.writeTxn(() => database.downloads.delete(id));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(
        c.read(libraryCountsGlitchProvider).requireValue.of(a.id).downloaded,
        0,
      );
      expect(libraryDownloadLookupsGlitch, 1);
    },
  );

  for (final threshold in [64, 0]) {
    test('aggregates favorites only, by scanlator, with downloads '
        '(scan threshold $threshold)', () async {
      libraryCountsScanThresholdGlitch = threshold;
      final a = await seed(
        'a',
        chapters: [
          chapter(upload: '100'),
          chapter(scanlator: 'x', upload: '200'),
          chapter(scanlator: 'x', read: true, bookmarked: true, upload: '300'),
        ],
      );
      final b = await seed('b', chapters: [chapter(read: true, upload: '50')]);
      final hidden = await seed('c', favorite: false, chapters: [chapter()]);
      final downloadedId = (await database.chapters
          .filter()
          .mangaIdEqualTo(a.id)
          .idProperty()
          .findFirst())!;
      await database.writeTxn(
        () => database.downloads.put(
          Download(
            id: downloadedId,
            succeeded: 1,
            failed: 0,
            total: 1,
            isDownload: true,
            isStartDownload: false,
          ),
        ),
      );

      final counts = await computeLibraryCountsGlitch(database, 7);
      expect(counts.revision, 7);
      expect(counts.byManga.keys, unorderedEquals([a.id, b.id]));
      expect(counts.of(hidden.id).total, 0);
      final ca = counts.of(a.id);
      expect(ca.total, 3);
      expect(ca.unreadTotal, 2);
      expect(ca.unread(const ['x']), 1);
      expect(ca.unread(const ['x', '']), 0);
      expect(ca.downloaded, 1);
      expect(ca.bookmarked, 1);
      expect(ca.lastUpload, '300');
      final cb = counts.of(b.id);
      expect(cb.total, 1);
      expect(cb.unreadTotal, 0);
      expect(cb.lastUpload, '50');
      expect(a.chapters.isLoaded, isFalse);
      expect(b.chapters.isLoaded, isFalse);
    });
  }

  test('unrelated chapter edits do not emit identical counts', () async {
    final manga = await seed('stable', chapters: [chapter()]);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    var changes = 0;
    c.listen(libraryCountsGlitchProvider, (_, next) {
      if (next.hasValue) changes++;
    });
    final first = await c.read(libraryCountsGlitchProvider.future);
    final before = changes;
    final item = (await database.chapters
        .filter()
        .mangaIdEqualTo(manga.id)
        .findFirst())!;
    await database.writeTxn(
      () => database.chapters.put(item..lastPageRead = '3'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(libraryCountsComputationsGlitch, greaterThan(1));
    expect(changes, before);
    expect(identical(c.read(libraryCountsGlitchProvider).value, first), isTrue);
  });

  test('search and source selection preserve commas, case and empty terms', () {
    final data = [
      Manga.fromJson({
        'favorite': false,
        'status': 0,
        'id': 1,
        'name': 'Alpha',
        'source': 'One',
        'genre': ['Drama'],
      }),
      Manga.fromJson({
        'favorite': false,
        'status': 0,
        'id': 2,
        'name': 'Beta',
        'source': 'Two',
        'genre': ['Action'],
      }),
      Manga.fromJson({
        'favorite': false,
        'status': 0,
        'id': 3,
        'name': 'Gamma',
      }),
    ];
    final container = ProviderContainer();
    addTearDown(container.dispose);
    List<int?> run(
      String query, {
      List<String> sources = const [],
      bool bypass = false,
    }) => container
        .read(
          filteredLibraryMangaProvider(
            data: data,
            downloadFilterType: 0,
            unreadFilterType: 0,
            startedFilterType: 0,
            bookmarkedFilterType: 0,
            completedFilterType: 0,
            trackingFilterType: 0,
            sortType: -1,
            downloadedOnly: false,
            searchQuery: query,
            ignoreFiltersOnSearch: bypass,
            sourceIds: sources,
            settings: Settings(),
          ),
        )
        .map((m) => m.id)
        .toList();
    expect(run(' ALPHA , action ,,'), [1, 2]);
    expect(run('two'), [2]);
    expect(run(' , , '), isEmpty);
    expect(run('', sources: ['Two', 'Two']), [2]);
    expect(run('alpha', sources: ['Two']), isEmpty);
    expect(run('alpha', sources: ['Two'], bypass: true), [1]);
    expect(run('gamma'), [3]);
  });

  test('filter and sort use the aggregate without loading links', () async {
    final many = await seed(
      'many',
      chapters: [
        chapter(upload: '1'),
        chapter(upload: '2'),
        chapter(upload: '9'),
      ],
    );
    final some = await seed(
      'some',
      chapters: [
        chapter(read: true, upload: '3'),
        chapter(bookmarked: true, upload: '4'),
      ],
    );
    final none = await seed(
      'none',
      chapters: [chapter(read: true, upload: '5')],
    );
    final data = [some, none, many];
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final subscription = container.listen(
      libraryCountsGlitchProvider,
      (_, _) {},
    );
    addTearDown(subscription.close);
    final counts = await container.read(libraryCountsGlitchProvider.future);
    expect(counts.byManga, hasLength(3));

    List<Manga> run({
      int sortType = 0,
      int unread = 0,
      int bookmarked = 0,
      int download = 0,
      Settings? settings,
      List<Manga>? subset,
    }) => container.read(
      filteredLibraryMangaProvider(
        data: subset ?? data,
        downloadFilterType: download,
        unreadFilterType: unread,
        startedFilterType: 0,
        bookmarkedFilterType: bookmarked,
        completedFilterType: 0,
        trackingFilterType: 0,
        sortType: sortType,
        downloadedOnly: false,
        searchQuery: '',
        ignoreFiltersOnSearch: false,
        sourceIds: const [],
        settings: settings ?? Settings(),
      ),
    );

    expect(run(sortType: 3).map((m) => m.name), ['some', 'many', 'none']);
    final duplicateFilters = Settings()
      ..filterScanlatorList = [
        FilterScanlator(mangaId: many.id, scanlators: null),
        FilterScanlator(mangaId: many.id, scanlators: ['']),
      ];
    expect(run(sortType: 3, settings: duplicateFilters).map((m) => m.name), [
      'some',
      'many',
      'none',
    ]);
    final excluded = Settings()
      ..filterScanlatorList = [
        FilterScanlator(mangaId: many.id, scanlators: ['']),
        FilterScanlator(mangaId: many.id, scanlators: null),
      ];
    expect(run(sortType: 3, settings: excluded).first.name, 'some');
    expect(
      run(sortType: 3, settings: excluded).skip(1).map((m) => m.name),
      unorderedEquals(['many', 'none']),
    );
    expect(run(sortType: 4).map((m) => m.name), ['none', 'some', 'many']);
    expect(run(sortType: 5).map((m) => m.name), ['some', 'none', 'many']);
    expect(run(unread: 1).map((m) => m.name), ['many', 'some']);
    expect(run(unread: 2).map((m) => m.name), ['none']);
    expect(run(bookmarked: 1).map((m) => m.name), ['some']);
    expect(run(download: 2).map((m) => m.name), ['many', 'none', 'some']);
    for (final manga in data) {
      expect(manga.chapters.isLoaded, isFalse, reason: manga.name);
    }
    expect(libraryCountsComputationsGlitch, 1);

    final stable = Settings();
    final outside = run(unread: 1, settings: stable, subset: [some, none]);
    final chapters = await database.chapters
        .filter()
        .mangaIdEqualTo(many.id)
        .findAll();
    await database.writeTxn(() async {
      for (final c in chapters) {
        c.isRead = true;
      }
      await database.chapters.putAll(chapters);
    });
    LibraryCountsGlitch? updated;
    for (var i = 0; i < 100 && updated == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final current = container.read(libraryCountsGlitchProvider).asData?.value;
      if (current != null && current.of(many.id).unreadTotal == 0) {
        updated = current;
      }
    }
    expect(updated, isNotNull, reason: 'aggregate refreshed after writes');
    updated!;
    expect(updated.revision, greaterThan(counts.revision));
    final hits = LibraryFilterCacheGlitch.hits;
    expect(
      run(unread: 1, settings: stable, subset: [some, none]),
      same(outside),
    );
    expect(LibraryFilterCacheGlitch.hits, hits + 1);
    expect(run(unread: 1).map((m) => m.name), ['some']);
    final resorted = run(sortType: 3).map((m) => m.name).toList();
    expect(resorted.first, 'some');
    expect(resorted.skip(1), unorderedEquals(['many', 'none']));
  });

  test(
    'chapter changes reuse download ids; hidden libraries stop and resume',
    () async {
      final manga = await seed('active', chapters: [chapter()]);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final subscription = c.listen(libraryCountsGlitchProvider, (_, _) {});
      await c.read(libraryCountsGlitchProvider.future);
      final row = (await database.chapters
          .filter()
          .mangaIdEqualTo(manga.id)
          .findFirst())!;
      final scans = libraryDownloadScansGlitch;
      await database.writeTxn(() => database.chapters.put(row..isRead = true));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(
        c
            .read(libraryCountsGlitchProvider)
            .requireValue
            .of(manga.id)
            .unreadTotal,
        0,
      );
      expect(libraryDownloadScansGlitch, scans);
      subscription.pause();
      final paused = libraryCountsComputationsGlitch;
      await database.writeTxn(
        () => database.chapters.put(row..isBookmarked = true),
      );
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(libraryCountsComputationsGlitch, paused);
      subscription.resume();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(
        c
            .read(libraryCountsGlitchProvider)
            .requireValue
            .of(manga.id)
            .bookmarked,
        1,
      );

      c
          .read(libraryActivityGlitchProvider.notifier)
          .setLocation('/mangaReaderView');
      await c.pump();
      final before = libraryCountsComputationsGlitch;
      await database.writeTxn(() => database.chapters.put(row..isRead = false));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(libraryCountsComputationsGlitch, before);
      c
          .read(libraryActivityGlitchProvider.notifier)
          .setLocation('/MangaLibrary?category=1');
      await c.pump();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(
        c
            .read(libraryCountsGlitchProvider)
            .requireValue
            .of(manga.id)
            .unreadTotal,
        1,
      );

      subscription.close();
      await c.pump();
      final disposed = libraryCountsComputationsGlitch;
      await database.writeTxn(() => database.chapters.put(row..isRead = true));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(libraryCountsComputationsGlitch, disposed);
      final resumedSubscription = c.listen(
        libraryCountsGlitchProvider,
        (_, _) {},
      );
      expect(
        (await c.read(libraryCountsGlitchProvider.future))
            .of(manga.id)
            .unreadTotal,
        0,
      );
      resumedSubscription.close();
    },
  );

  test('unfinished download progress never recounts the library', () async {
    final manga = await seed('throttled', chapters: [chapter()]);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.listen(libraryCountsGlitchProvider, (_, _) {});
    await c.read(libraryCountsGlitchProvider.future);
    final chapterId = (await database.chapters
        .filter()
        .mangaIdEqualTo(manga.id)
        .idProperty()
        .findFirst())!;
    final before = libraryCountsComputationsGlitch;
    for (var i = 0; i < 10; i++) {
      await database.writeTxn(
        () => database.downloads.put(
          Download(
            id: chapterId,
            succeeded: i,
            failed: 0,
            total: 10,
            isDownload: false,
            isStartDownload: true,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(libraryCountsComputationsGlitch, before);
  });

  test(
    'a chapter write is observed while an unfinished download is present',
    () async {
      final manga = await seed('prompt', chapters: [chapter()]);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.listen(libraryCountsGlitchProvider, (_, _) {});
      await c.read(libraryCountsGlitchProvider.future);
      final item = (await database.chapters
          .filter()
          .mangaIdEqualTo(manga.id)
          .findFirst())!;
      final before = libraryCountsComputationsGlitch;
      await database.writeTxn(
        () => database.downloads.put(
          Download(
            id: item.id!,
            succeeded: 0,
            failed: 0,
            total: 1,
            isDownload: false,
            isStartDownload: true,
          ),
        ),
      );
      await database.writeTxn(() => database.chapters.put(item..isRead = true));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(libraryCountsComputationsGlitch, greaterThan(before));
    },
  );
  test('partial recount preserves other works and tracks downloads, membership and deletion', () async {
    final a = await seed('partial-a', chapters: [chapter()]);
    final b = await seed('partial-b', chapters: [chapter()]);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.listen(libraryCountsGlitchProvider, (_, _) {});
    final first = await c.read(libraryCountsGlitchProvider.future);
    final row = database.chapters
        .where()
        .mangaIdEqualToAnyIsRead(a.id)
        .findFirstSync()!;
    await database.writeTxn(() => database.chapters.put(row..isRead = true));
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final second = c.read(libraryCountsGlitchProvider).requireValue;
    expect(second.of(a.id).unreadTotal, 0);
    expect(identical(first.of(b.id), second.of(b.id)), true);
    await database.writeTxn(
      () => database.downloads.put(
        Download(
          id: row.id!,
          succeeded: 1,
          failed: 0,
          total: 1,
          isDownload: true,
          isStartDownload: false,
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(
      c.read(libraryCountsGlitchProvider).requireValue.of(a.id).downloaded,
      1,
    );
    await database.writeTxn(() async {
      await database.chapters.delete(row.id!);
      await database.mangas.put(b..favorite = false);
    });
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final last = c.read(libraryCountsGlitchProvider).requireValue;
    expect(last.of(a.id).total, 0);
    expect(last.byManga.containsKey(b.id), false);
    await database.writeTxn(() => database.mangas.put(b..favorite = true));
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(c.read(libraryCountsGlitchProvider).requireValue.of(b.id).total, 1);
  });
}
