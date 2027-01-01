import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';

void main() {
  late Isar db;
  late Directory directory;
  late LiveSyncJournalGlitch journal;
  const scope = '["https://sync.example","account-a","device-a"]';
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
    directory = Directory.systemTemp.createTempSync('live_sync_apply');
    db = await Isar.open(
      [
        LiveSyncRecordGlitchSchema,
        MangaSchema,
        ChapterSchema,
        DownloadSchema,
        CategorySchema,
        HistorySchema,
        SettingsSchema,
        SourceSchema,
        UpdateSchema,
        SyncChapterAliasGlitchSchema,
      ],
      directory: directory.path,
      name: 'test',
    );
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

  test('a batch with an empty outbox skips pending checks only then', () {
    final manga = Manga(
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
    late Chapter chapter;
    final apply = LiveSyncApplyGlitch(journal);
    final entity = <String, dynamic>{
      'kind': 'chapter',
      'work_url': '/work/1',
      'url': '/chapter/1',
    };
    final state = <String, dynamic>{
      'id': 'remote-chapter',
      'entity': entity,
      'fields': {
        'read_state': {
          'value': {'read': true},
        },
      },
    };
    db.writeTxnSync(() {
      db.mangas.liveGlitch.putSync(manga);
      chapter = Chapter(mangaId: manga.id, name: 'chapter', url: '/chapter/1');
      db.chapters.liveGlitch.putSync(chapter);
      entity['source_key'] = LiveSyncCodecGlitch(journal)
          .identity('work/${manga.id}')['source_key'];
      apply.map({
        'kind': 'work',
        'source_key': entity['source_key'],
        'url': '/work/1',
      }, 'work/${manga.id}');
      apply.map(entity, 'chapter/${chapter.id}');
    });
    List<LiveSyncRecordGlitch> outbox() =>
        journal.records.where().scopeKindEqualTo(scope, 'outbox').findAllSync();
    expect(outbox(), isNotEmpty);
    db.writeTxnSync(
      () => apply.batch(() {
        expect(apply.apply(state, reading: false), false);
        expect(apply.deferredReason, 'pending_local');
      }),
    );
    expect(db.chapters.getSync(chapter.id!)!.isRead, isNot(true));
    db.writeTxnSync(() {
      for (final row in outbox()) {
        journal.records.deleteSync(row.id);
      }
      db.settings.putSync(
        Settings()
          ..chapterPageIndexList = [
            ChapterPageIndex(chapterId: chapter.id, index: 7),
          ],
      );
    });
    db.writeTxnSync(
      () => apply.batch(() {
        expect(apply.apply(state, reading: false), true);
      }),
    );
    expect(db.chapters.getSync(chapter.id!)!.isRead, true);
    expect(db.settings.getSync(227)!.chapterPageIndexList!.single.index, 7);
    db.writeTxnSync(
      () =>
          liveSyncReaderPageIndexGlitch(db, db.chapters.getSync(chapter.id!)!),
    );
    expect(db.settings.getSync(227)!.chapterPageIndexList!.single.index, 7);
    expect(outbox(), isEmpty);
  });
}
