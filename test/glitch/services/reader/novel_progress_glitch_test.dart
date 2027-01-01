import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/reader/novel_progress_glitch.dart';

void main() {
  late Isar db;
  late Directory directory;
  late Chapter chapter;
  late LiveSyncJournalGlitch journal;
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
    directory = Directory.systemTemp.createTempSync('novel-progress-');
    db = await Isar.open(
      [
        MangaSchema,
        ChapterSchema,
        SettingsSchema,
        SourceSchema,
        HistorySchema,
        CategorySchema,
        LiveSyncRecordGlitchSchema,
        SyncChapterAliasGlitchSchema,
      ],
      name: 'novel-progress',
      directory: directory.path,
    );
    app.isar = db;
    journal = LiveSyncJournalGlitch(db, 'novel-test');
    LiveSyncJournalGlitch.active[db] = journal;
    db.writeTxnSync(() {
      db.sources.putSync(Source(id: 1, name: 'source', lang: 'ja'));
      final manga = Manga(
        id: 1,
        name: 'Novel',
        author: null,
        artist: null,
        genre: null,
        imageUrl: null,
        status: Status.ongoing,
        description: null,
        source: 'source',
        sourceId: 1,
        lang: 'ja',
        link: '/novel',
        favorite: true,
        itemType: ItemType.novel,
      );
      db.mangas.liveGlitch.putSync(manga);
      chapter = Chapter(
        id: 2,
        mangaId: 1,
        name: 'Chapter',
        url: '/novel/1',
        lastPageRead: '0.25',
        isRead: false,
      )..manga.value = manga;
      db.chapters.liveGlitch.putSync(chapter);
      chapter.manga.saveSync();
      db.settings.putSync(Settings());
    });
  });
  tearDown(() async {
    LiveSyncJournalGlitch.active.remove(db);
    await db.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });

  test('scroll updates coalesce, persist before closing and enter the sync journal', () async {
    final progress = NovelProgressGlitch(chapter, incognito: false);
    for (var n = 30; n <= 70; n++) {
      progress.update(n.toDouble(), 100, immediate: false);
    }
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(db.chapters.getSync(2)!.lastPageRead, '0.25');
    db.writeTxnSync(
      () => db.chapters.putSync(db.chapters.getSync(2)!..isBookmarked = true),
    );
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await progress.flush();
    expect(db.chapters.getSync(2)!.lastPageRead, '0.7');
    expect(db.chapters.getSync(2)!.isBookmarked, true);
    expect(
      jsonDecode(
        journal.getSync('local', 'chapter/2')!.data,
      )['value']['lastPageRead'],
      '0.7',
    );
    final pending = journal.records
        .where()
        .scopeKindEqualTo(journal.scope, 'outbox')
        .filter()
        .entityEqualTo('chapter/2')
        .findAllSync();
    expect(pending, hasLength(2));
    expect(jsonDecode(pending.last.data)['after']['lastPageRead'], '0.7');
    progress.update(75, 100, immediate: true);
    await progress.flush();
    final updated = journal.records
        .where()
        .scopeKindEqualTo(journal.scope, 'outbox')
        .filter()
        .entityEqualTo('chapter/2')
        .findAllSync();
    expect(updated, hasLength(pending.length));
    expect(jsonDecode(updated.last.data)['after']['lastPageRead'], '0.75');
    progress.close();
    await progress.flush();
  });

  test(
    'background flush and closing preserve latest progress without a timer',
    () async {
      final progress = NovelProgressGlitch(chapter, incognito: false);
      progress.update(80, 100, immediate: false);
      progress.update(85, 100, immediate: true);
      await progress.flush();
      expect(db.chapters.getSync(2)!.lastPageRead, '0.85');
      progress.update(95, 100, immediate: false);
      progress.close();
      await progress.flush();
      expect(db.chapters.getSync(2)!.lastPageRead, '0.95');
      expect(db.chapters.getSync(2)!.isRead, true);
      progress.update(0, 100, immediate: true);
      await progress.flush();
      expect(db.chapters.getSync(2)!.lastPageRead, '0.95');
    },
  );

  test(
    'loading, invalid metrics and incognito do not overwrite saved progress',
    () async {
      for (final hidden in [false, true]) {
        final progress = NovelProgressGlitch(chapter, incognito: hidden);
        progress.update(0, 0, immediate: true);
        progress.update(double.nan, 100, immediate: true);
        progress.update(20, double.infinity, immediate: true);
        if (hidden) progress.update(90, 100, immediate: true);
        progress.close();
        await progress.flush();
        expect(db.chapters.getSync(2)!.lastPageRead, '0.25');
      }
    },
  );
}
