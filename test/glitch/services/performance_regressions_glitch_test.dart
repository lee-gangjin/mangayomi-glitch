import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/modules/history/providers/isar_providers.dart';
import 'package:mangayomi/modules/library/providers/library_filter_provider.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/models/track.dart';

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/glitch/models/sync_chapter_alias_glitch.dart';

void main() {
  late Isar db;
  late Directory directory;
  late LiveSyncJournalGlitch journal;
  const scope = '["https://sync.example","account-a","device-a"]';
  final schemas = [
    LiveSyncRecordGlitchSchema,
    MangaSchema,
    TrackSchema,
    ChapterSchema,
    DownloadSchema,
    CategorySchema,
    HistorySchema,
    SettingsSchema,
    SourceSchema,
    UpdateSchema,
    SyncChapterAliasGlitchSchema,
  ];
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
  });
  setUp(() async {
    directory = Directory.systemTemp.createTempSync('live_sync_journal');
    db = await Isar.open(schemas, directory: directory.path, name: 'test');
    app.isar = db;
    journal = LiveSyncJournalGlitch(db, scope);
    LiveSyncJournalGlitch.active[db] = journal;
    db.writeTxnSync(() {
      db.sources.putSync(
        Source(
          id: 1,
          name: 'source',
          lang: 'ko',
          repo: Repo(jsonUrl: 'https://example.com/repo/index.json'),
        ),
      );
    });
  });
  tearDown(() async {
    LiveSyncJournalGlitch.active.remove(db);
    await db.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });
  Manga work() => Manga(
    source: 'source',
    author: '',
    artist: '',
    genre: [],
    imageUrl: '',
    lang: 'ko',
    link: '/work/1',
    name: 'work',
    status: Status.unknown,
    description: '',
    sourceId: 1,
    favorite: true,
  );
  test('PERF: indexed and filtered chapter lookup', () async {
    LiveSyncJournalGlitch.active.remove(db);
    db.writeTxnSync(
      () => db.chapters.putAllSync([
        for (var i = 0; i < 60000; i++)
          Chapter(mangaId: i % 300 + 1, name: 'Chapter $i', url: '/$i'),
      ]),
    );
    for (var pass = 0; pass < 4; pass++) {
      final a = Stopwatch()..start();
      for (var i = 0; i < 100; i++) {
        expect(
          db.chapters.filter().mangaIdEqualTo(i % 300 + 1).findAllSync().length,
          200,
        );
      }
      final filter = a.elapsedMicroseconds;
      a.reset();
      for (var i = 0; i < 100; i++) {
        expect(
          db.chapters
              .where()
              .mangaIdEqualToAnyIsRead(i % 300 + 1)
              .findAllSync()
              .length,
          200,
        );
      }
      debugPrint(
        'PERF_QUERY pass=$pass filter_us=$filter indexed_us=${a.elapsedMicroseconds}',
      );
    }
    db.writeTxnSync(
      () => db.mangas.putAllSync([
        for (var i = 0; i < 300; i++) work()..id = i + 1,
      ]),
    );
    final parents = {for (final m in db.mangas.where().findAllSync()) m.id: m};
    db.writeTxnSync(() {
      for (final c in db.chapters.where().findAllSync()) {
        c.manga.value = parents[c.mangaId];
        c.manga.saveSync();
      }
    });
    for (var pass = 0; pass < 3; pass++) {
      final timer = Stopwatch()..start();
      for (var i = 0; i < 10; i++) {
        expect(
          db.chapters
              .filter()
              .manga((q) => q.idEqualTo(i + 1))
              .findAllSync()
              .length,
          200,
        );
      }
      final linked = timer.elapsedMicroseconds;
      timer.reset();
      for (var i = 0; i < 10; i++) {
        expect(chapterRepository.getAllByMangaId(i + 1).length, 200);
      }
      debugPrint(
        'PERF_LINK pass=$pass linked_us=$linked indexed_us=${timer.elapsedMicroseconds}',
      );
    }
    for (var i = 0; i < 4; i++) {
      final timer = Stopwatch()..start();
      final result = await computeLibraryCountsGlitch(db, i);
      debugPrint(
        'PERF_COUNTS rows=60000 works=${result.byManga.length} elapsed_ms=${timer.elapsedMilliseconds}',
      );
    }
  });
  for (final count in [1000]) {
    test('PERF: apply $count chapters into one fresh work', () {
      LiveSyncJournalGlitch.active.remove(db);
      final m = work();
      final apply = LiveSyncApplyGlitch(journal);
      late Map<String, dynamic> parent;
      db.writeTxnSync(() {
        db.mangas.putSync(m);
        journal.captureSync(m);
        parent = LiveSyncCodecGlitch(journal)
            .identity('work/${m.id}', LiveSyncJournalGlitch.value(m));
        apply.map(parent, 'work/${m.id}');
      });
      final timer = Stopwatch()..start();
      for (var offset = 0; offset < count; offset += 32) {
        db.writeTxnSync(
          () => apply.batch(() {
            for (var i = offset; i < count && i < offset + 32; i++) {
              expect(
                apply.apply({
                  'id': 'c$i',
                  'entity': {
                    'kind': 'chapter',
                    'source_key': parent['source_key'],
                    'work_url': parent['url'],
                    'url': '/c/$i',
                  },
                  'revision': '${i + 1}',
                  'generation': '1',
                  'work_generation': '1',
                  'read_generation': '1',
                  'deleted': false,
                  'fields': {
                    'metadata': {
                      'revision': '1',
                      'value': {'name': 'Chapter $i'},
                    },
                  },
                }, reading: false),
                true,
              );
            }
          }),
        );
      }
      debugPrint(
        'PERF_APPLY count=$count elapsed_ms=${timer.elapsedMilliseconds}',
      );
      expect(db.chapters.countSync(), count);
    });
  }
  test(
    'indexed lookup preserves ID order across read states and nullable parents',
    () async {
      final rows = [
        Chapter(id: 9, mangaId: 1, name: 'read', isRead: true),
        Chapter(id: 10, mangaId: 1, name: 'unread'),
        Chapter(id: 11, mangaId: null, name: 'orphan'),
      ];
      db.writeTxnSync(() => db.chapters.putAllSync(rows));
      expect(chapterRepository.getAllByMangaId(1).map((c) => c.id), [9, 10]);
      expect(chapterRepository.getAllByMangaId(null), isEmpty);
      expect(
        (await chapterRepository.watchByMangaId(1).first).map((c) => c.id),
        [9, 10],
      );
    },
  );

  test(
    'history hydration drops dangling references and refreshes metadata',
    () async {
      final m = work();
      final chapter = Chapter(mangaId: 1, name: 'chapter');
      db.writeTxnSync(() {
        db.mangas.putSync(m);
        chapter.mangaId = m.id;
        db.chapters.putSync(chapter);
      });
      final entries = [
        History(
          date: '1',
          itemType: ItemType.manga,
          chapterId: chapter.id,
          mangaId: m.id,
        ),
        History(
          date: '1',
          itemType: ItemType.manga,
          chapterId: 999,
          mangaId: m.id,
        ),
      ];
      final first = await resolveHistoryDataGlitch(db, entries);
      expect(first.entries, hasLength(1));
      db.writeTxnSync(() => db.mangas.putSync(m..name = 'renamed'));
      expect(
        (await resolveHistoryDataGlitch(db, entries)).mangas[m.id]!.name,
        'renamed',
      );
      db.writeTxnSync(() => db.mangas.deleteSync(m.id!));
      expect((await resolveHistoryDataGlitch(db, entries)).entries, isEmpty);
    },
  );
  test(
    'history provider reuses prepared data and refilters when a title changes',
    () async {
      final m = work();
      final c = Chapter(mangaId: 1, name: 'chapter');
      db.writeTxnSync(() {
        db.mangas.putSync(m);
        c.mangaId = m.id;
        c.manga.value = m;
        db.chapters.putSync(c);
        c.manga.saveSync();
        final h = History(
          date: '1',
          itemType: ItemType.manga,
          chapterId: c.id,
          mangaId: m.id,
        )..chapter.value = c;
        db.historys.putSync(h);
        h.chapter.saveSync();
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final provider = historyDataGlitchProvider((ItemType.manga, 'renamed'));
      container.listen(provider, (_, _) {});
      final initial = await container.read(provider.future);
      expect(initial.entries, isEmpty);
      expect(identical(await container.read(provider.future), initial), true);
      db.writeTxnSync(() => db.mangas.putSync(m..name = 'renamed'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final updated = await container.read(provider.future);
      expect(updated.entries, hasLength(1));
      expect(updated.mangas[m.id]!.name, 'renamed');
    },
  );
}
