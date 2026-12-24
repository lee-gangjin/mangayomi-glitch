import 'package:mangayomi/glitch/services/live_sync/database_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/glitch/modules/mass_migration/services/migration_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/detail_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/failure_glitch.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/models/track.dart';

import 'dart:convert';
import 'dart:io';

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
  List<LiveSyncRecordGlitch> outbox() => db.liveSyncRecordGlitchs
      .filter()
      .scopeEqualTo(scope)
      .kindEqualTo('outbox')
      .findAllSync();

  final destination = Source(
    id: 2,
    name: 'destination',
    lang: 'ko',
    repo: Repo(jsonUrl: 'https://example.com/destination'),
  );
  MManga preview() => MManga(
    name: 'new title',
    link: '/migrated',
    chapters: [MChapter(name: 'Chapter 1', url: '/new/1')],
  );

  test(
    'migration retires the old favorite and keeps both sync identities stable',
    () async {
      final manga = work();
      late Chapter chapter;
      db.writeTxnSync(() {
        db.sources.putSync(destination);
        db.mangas.liveGlitch.putSync(manga);
        chapter = Chapter(
          mangaId: manga.id,
          name: 'Chapter 1',
          url: '/old/1',
          isRead: true,
          isBookmarked: true,
          lastPageRead: '12',
        )..manga.value = manga;
        db.chapters.liveGlitch.putSync(chapter);
        chapter.manga.saveSync();
        final h = History(
          mangaId: manga.id,
          chapterId: chapter.id,
          date: '100',
          itemType: ItemType.manga,
        )..chapter.value = chapter;
        db.historys.liveGlitch.putSync(h);
        h.chapter.saveSync();
        final download = Download(
          id: chapter.id,
          succeeded: 1,
          failed: 0,
          total: 1,
          isDownload: true,
          isStartDownload: false,
        )..chapter.value = chapter;
        db.downloads.putSync(download);
        download.chapter.saveSync();
        db.tracks.putSync(
          Track(mangaId: manga.id, status: TrackStatus.reading),
        );
      });
      var codec = LiveSyncCodecGlitch(journal);
      final original = codec.identity('work/${manga.id}');
      await migrateLibraryItemGlitch(manga, preview(), preview(), destination);
      LiveSyncJournalGlitch.active.remove(db);
      await db.close();
      db = await Isar.open(schemas, directory: directory.path, name: 'test');
      app.isar = db;
      journal = LiveSyncJournalGlitch(db, scope);
      LiveSyncJournalGlitch.active[db] = journal;
      codec = LiveSyncCodecGlitch(journal);
      final target = db.mangas
          .filter()
          .favoriteEqualTo(true)
          .findAllSync()
          .single;
      expect(target.id, isNot(manga.id));
      expect(target.sourceId, 2);
      expect(db.mangas.getSync(manga.id!)!.favorite, false);
      expect(codec.identity('work/${manga.id}'), original);
      expect(db.chapters.getSync(chapter.id!)!.mangaId, manga.id);
      final moved = db.chapters
          .filter()
          .mangaIdEqualTo(target.id)
          .findAllSync()
          .single;
      expect(moved.isRead, true);
      expect(moved.isBookmarked, true);
      expect(moved.lastPageRead, '12');
      expect(
        db.historys
            .filter()
            .mangaIdEqualTo(target.id)
            .findAllSync()
            .single
            .chapterId,
        moved.id,
      );
      expect(
        db.downloads.getSync(chapter.id!)!.chapter.value!.mangaId,
        manga.id,
      );
      expect(db.tracks.where().findAllSync().single.mangaId, target.id);
      final mutations = db.writeTxnSync(
        () => [
          for (final row in outbox())
            ...codec.prepare(row)['mutations'] as List,
        ],
      );
      expect(
        mutations.any(
          (m) =>
              jsonEncode(m['entity']) == jsonEncode(original) &&
              m['field'] == 'favorite' &&
              m['value'] == false,
        ),
        true,
      );
      expect(
        mutations
            .where((m) => m['entity']['url'] == '/old/1')
            .every((m) => m['entity']['work_url'] == original['url']),
        true,
      );
    },
  );

  test('migration keeps existing destination download labels', () async {
    final original = work();
    final target = work()
      ..sourceId = 2
      ..link = '/migrated'
      ..name = 'Saved work label';
    late Chapter chapter;
    db.writeTxnSync(() {
      db.sources.putSync(destination);
      db.mangas.liveGlitch.putSync(original);
      db.mangas.liveGlitch.putSync(target);
      chapter = Chapter(
        mangaId: target.id,
        name: 'Saved chapter label',
        url: '/new/1',
      )..manga.value = target;
      db.chapters.liveGlitch.putSync(chapter);
      chapter.manga.saveSync();
      final download = Download(
        id: chapter.id,
        succeeded: 1,
        failed: 0,
        total: 1,
        isDownload: true,
        isStartDownload: false,
      )..chapter.value = chapter;
      db.downloads.putSync(download);
      download.chapter.saveSync();
    });
    await migrateLibraryItemGlitch(original, preview(), preview(), destination);
    expect(db.mangas.getSync(target.id!)!.name, 'Saved work label');
    expect(db.chapters.getSync(chapter.id!)!.name, 'Saved chapter label');
    expect(db.downloads.getSync(chapter.id!)!.isDownload, true);
  });

  test('existing destination is reused without clearing read state or duplicating chapters', () async {
    final manga = work();
    final target = work()
      ..sourceId = 2
      ..link = '/migrated#old'
      ..favorite = true;
    late Chapter kept;
    db.writeTxnSync(() {
      db.sources.putSync(destination);
      db.mangas.liveGlitch.putSync(manga);
      db.mangas.liveGlitch.putSync(target);
      kept = Chapter(
        mangaId: target.id,
        name: 'Chapter 1',
        url: '/new/1',
        isRead: true,
        lastPageRead: '20',
      );
      db.chapters.liveGlitch.putSync(kept);
      db.chapters.liveGlitch.putSync(
        Chapter(
          mangaId: manga.id,
          name: 'Chapter 1',
          url: '/old/1',
          isBookmarked: true,
        ),
      );
    });
    await migrateLibraryItemGlitch(manga, preview(), preview(), destination);
    await migrateLibraryItemGlitch(manga, preview(), preview(), destination);
    expect(
      db.mangas.filter().favoriteEqualTo(true).findAllSync().single.id,
      target.id,
    );
    final chapters = db.chapters
        .filter()
        .mangaIdEqualTo(target.id)
        .findAllSync();
    expect(chapters, hasLength(1));
    expect(chapters.single.id, kept.id);
    expect(chapters.single.isRead, true);
    expect(chapters.single.isBookmarked, true);
    expect(chapters.single.lastPageRead, '20');
  });

  test('same-source migration matches zero, decimal and season chapters without clearing originals', () async {
    final manga = work();
    final source = db.sources.getSync(1)!;
    final names = ['Chapter 0', 'Chapter 1.5', 'Season 2 Episode 1'];
    db.writeTxnSync(() {
      db.mangas.liveGlitch.putSync(manga);
      for (var i = 0; i < names.length; i++) {
        db.chapters.liveGlitch.putSync(
          Chapter(
            mangaId: manga.id,
            name: names[i],
            url: '/old/$i',
            lastPageRead: '${i + 3}',
            isRead: true,
          ),
        );
      }
    });
    final next = MManga(
      name: 'new',
      link: '/same-source-new',
      chapters: [
        for (var i = 0; i < names.length; i++)
          MChapter(name: names[i], url: '/new/$i'),
      ],
    );
    await migrateLibraryItemGlitch(manga, next, next, source);
    final target = db.mangas
        .filter()
        .favoriteEqualTo(true)
        .findAllSync()
        .single;
    expect(target.id, isNot(manga.id));
    for (var i = 0; i < names.length; i++) {
      final chapter = db.chapters
          .filter()
          .mangaIdEqualTo(target.id)
          .urlEqualTo('/new/$i')
          .findFirstSync()!;
      expect(chapter.isRead, true);
      expect(chapter.lastPageRead, '${i + 3}');
    }
    expect(
      db.chapters.filter().mangaIdEqualTo(manga.id).countSync(),
      names.length,
    );
  });

  test('extensions can migrate opaque work IDs without LiveSync', () async {
    LiveSyncJournalGlitch.active.remove(db);
    final manga = work();
    db.writeTxnSync(() {
      db.sources.putSync(destination);
      db.mangas.putSync(manga);
    });
    final next = preview()..link = 'extension-specific-id';
    await migrateLibraryItemGlitch(manga, next, next, destination);
    final target = db.mangas
        .filter()
        .favoriteEqualTo(true)
        .findAllSync()
        .single;
    expect(target.link, 'extension-specific-id');
    await migrateLibraryItemGlitch(manga, next, next, destination);
    expect(db.mangas.filter().favoriteEqualTo(true).countSync(), 1);
  });

  test(
    'access denied cannot replace an existing library or write sync changes',
    () async {
      final manga = work();
      db.writeTxnSync(() {
        db.sources.putSync(destination);
        db.mangas.liveGlitch.putSync(manga);
      });
      final count = outbox().length;
      for (final status in [401, 403]) {
        final denied = MihonDetailGlitch(link: '/new')
          ..chapterFailure = MihonFailureGlitch.http(status);
        await expectLater(
          migrateLibraryItemGlitch(manga, preview(), denied, destination),
          throwsA(
            isA<MihonFailureGlitch>()
                .having(
                  (error) => error.kind,
                  'kind',
                  MihonFailureKindGlitch.http,
                )
                .having((error) => error.status, 'status', status),
          ),
        );
        expect(db.mangas.countSync(), 1);
        expect(db.mangas.getSync(manga.id!)!.favorite, true);
        expect(outbox(), hasLength(count));
      }
    },
  );
  test('invalid destination chapter rolls back the entire migration', () async {
    final manga = work();
    db.writeTxnSync(() {
      db.sources.putSync(destination);
      db.mangas.liveGlitch.putSync(manga);
    });
    final count = outbox().length;
    final invalid = preview()
      ..chapters = [MChapter(name: 'Chapter 1', url: '')];
    await expectLater(
      migrateLibraryItemGlitch(manga, invalid, invalid, destination),
      throwsStateError,
    );
    expect(db.mangas.countSync(), 1);
    expect(db.mangas.getSync(manga.id!)!.favorite, true);
    expect(outbox(), hasLength(count));
  });
  test('migration restores the unread reader resume index offline', () async {
    LiveSyncJournalGlitch.active.remove(db);
    final old = work();
    db.writeTxnSync(() {
      db.sources.putSync(destination);
      db.mangas.putSync(old);
      final c = Chapter(
        mangaId: old.id,
        name: 'Chapter 1',
        url: '/old/1',
        lastPageRead: '12',
      );
      db.chapters.putSync(c);
      db.settings.putSync(
        Settings()
          ..chapterPageIndexList = [
            ChapterPageIndex(chapterId: c.id, index: 11),
          ],
      );
    });
    await migrateLibraryItemGlitch(old, preview(), preview(), destination);
    final target = db.mangas
        .filter()
        .favoriteEqualTo(true)
        .findAllSync()
        .single;
    final c = db.chapters
        .filter()
        .mangaIdEqualTo(target.id)
        .findAllSync()
        .single;
    expect(c.isRead, false);
    expect(c.lastPageRead, '12');
    expect(
      db.settings
          .getSync(227)!
          .chapterPageIndexList!
          .where((p) => p.chapterId == c.id)
          .single
          .index,
      11,
    );
  });
  test(
    'replacement clears nullable online works but preserves local archives',
    () async {
      LiveSyncJournalGlitch.active.remove(db);
      final old = work()..isLocalArchive = null;
      final archive = work()..isLocalArchive = true;
      db.writeTxnSync(() {
        db.mangas.putSync(archive);
        db.mangas.putSync(old);
        db.chapters.putSync(
          Chapter(
            mangaId: old.id,
            name: 'Chapter 1',
            url: '/old/1',
            isRead: true,
          ),
        );
      });
      await LiveSyncDatabaseGlitch(journal, dbWriteQueue.run).replaceLocal();
      expect(db.mangas.getSync(old.id!)!.favorite, false);
      expect(db.mangas.getSync(archive.id!)!.favorite, true);
      expect(db.chapters.where().findAllSync().single.isRead, false);
    },
  );
  test('work deletion waits for the reader and pending chapter changes', () {
    final old = work();
    late Chapter c;
    final apply = LiveSyncApplyGlitch(journal);
    final codec = LiveSyncCodecGlitch(journal);
    db.writeTxnSync(() {
      db.mangas.putSync(old);
      journal.captureSync(old);
      for (final row in outbox()) {
        journal.records.deleteSync(row.id);
      }
      apply.map(codec.identity('work/${old.id}'), 'work/${old.id}');
      journal.records.putSync(
        journal.row('remote', 'work/${old.id}', {'generation': '1'}),
      );
      c = Chapter(
        mangaId: old.id,
        name: 'Chapter 1',
        url: '/old/1',
        isRead: true,
        lastPageRead: '12',
      );
      db.chapters.liveGlitch.putSync(c);
      final state = <String, dynamic>{
        'id': 'work-state',
        'entity': codec.identity('work/${old.id}'),
        'revision': '10',
        'generation': '1',
        'read_generation': '1',
        'deleted': true,
        'fields': {},
      };
      expect(apply.hasPending('chapter/${c.id}'), true);
      expect(apply.apply(state, reading: true), false);
      expect(apply.apply(state, reading: false), false);
      expect(db.chapters.getSync(c.id!)!.lastPageRead, '12');
      for (final row in outbox()) {
        journal.records.deleteSync(row.id);
      }
      expect(apply.apply(state, reading: true), false);
      final history = History(
        mangaId: old.id,
        chapterId: c.id,
        date: '100',
        itemType: ItemType.manga,
      );
      db.historys.liveGlitch.putSync(history);
      expect(apply.hasPending('history/${history.id}'), true);
      expect(apply.apply(state, reading: false), false);
      expect(db.historys.getSync(history.id!), isNotNull);
      for (final row in outbox()) {
        journal.records.deleteSync(row.id);
      }
      expect(apply.apply(state, reading: false), true);
      expect(db.historys.getSync(history.id!), isNull);
    });
    expect(db.chapters.getSync(c.id!)!.isRead, false);
    expect(db.chapters.getSync(c.id!)!.lastPageRead, '');
  });
  test(
    'migration merges duplicate trackers and preserves newer metadata',
    () async {
      LiveSyncJournalGlitch.active.remove(db);
      final old = work();
      final target = work()
        ..sourceId = 2
        ..link = '/migrated';
      db.writeTxnSync(() {
        db.sources.putSync(destination);
        db.mangas.putAllSync([old, target]);
        for (final m in [old, target]) {
          db.tracks.putSync(
            Track(
              mangaId: m.id,
              syncId: 1,
              mediaId: 100,
              status: m.id == old.id
                  ? TrackStatus.completed
                  : TrackStatus.reading,
              lastChapterRead: m.id == old.id ? 10 : 20,
              updatedAt: m.id == old.id ? 200 : 100,
            ),
          );
        }
      });
      await migrateLibraryItemGlitch(old, preview(), preview(), destination);
      expect(
        db.tracks
            .filter()
            .mangaIdEqualTo(target.id)
            .syncIdEqualTo(1)
            .countSync(),
        1,
      );
      final kept = db.tracks
          .filter()
          .mangaIdEqualTo(target.id)
          .findAllSync()
          .single;
      expect(kept.status, TrackStatus.completed);
      expect(kept.lastChapterRead, 20);
      expect(db.tracks.filter().mangaIdEqualTo(old.id).countSync(), 0);
      await migrateLibraryItemGlitch(old, preview(), preview(), destination);
      expect(db.tracks.countSync(), 1);
    },
  );
}
