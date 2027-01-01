import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/services/live_sync/ghost_chapters_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';

void main() {
  late Isar db;
  late Directory directory;
  late LiveSyncJournalGlitch journal;
  const scope = '["https://sync.example","account-a","device-a"]';
  final schemas = [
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
    directory = Directory.systemTemp.createTempSync('live_sync_ghosts');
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
    favorite: true,
    sourceId: 1,
  );

  (Manga, Map<String, dynamic>) seedWork(LiveSyncApplyGlitch apply) {
    final manga = work();
    late Map<String, dynamic> entity;
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      journal.captureSync(db.sources.getSync(1)!);
      apply.remember(manga);
      final sourceKey =
          LiveSyncCodecGlitch(journal)
                  .identity('work/${manga.id}')['source_key']
              as String;
      final workEntity = {
        'kind': 'work',
        'source_key': sourceKey,
        'url': '/work/1',
      };
      apply.map(workEntity, 'work/${manga.id}');
      journal.records.putSync(
        journal.row('remote', 'work/${manga.id}', {
          'id': 'remote-work',
          'entity': workEntity,
          'generation': '1',
          'read_generation': '1',
          'revision': '1',
          'lifecycle_revision': '1',
          'deleted': false,
          'fields': {
            'favorite': {'revision': '1', 'value': true},
          },
        }),
      );
      entity = {
        'kind': 'chapter',
        'source_key': sourceKey,
        'work_url': '/work/1',
        'url': '/chapter/old',
      };
    });
    return (manga, entity);
  }

  Map<String, dynamic> state(
    Map<String, dynamic> entity,
    Map<String, dynamic> fields, {
    List<Map<String, dynamic>> aliases = const [],
  }) => {
    'id': 'remote-${entity['url']}',
    'entity': entity,
    'generation': '1',
    'work_generation': '1',
    'read_generation': '1',
    'revision': '10',
    'lifecycle_revision': '10',
    'deleted': false,
    'fields': fields,
    if (aliases.isNotEmpty) 'aliases': aliases,
  };

  test('an unmapped work entity reuses the local work with the same source and address', () {
    final apply = LiveSyncApplyGlitch(journal);
    final (manga, chapterEntity) = seedWork(apply);
    final workEntity = {
      'kind': 'work',
      'source_key': chapterEntity['source_key'],
      'url': '/work/1',
    };
    db.writeTxnSync(() {
      for (final kind in ['local', 'remote', 'mapping']) {
        journal.records
            .where()
            .scopeKindEqualTo(journal.scope, kind)
            .deleteAllSync();
      }
    });
    final incoming = state(workEntity, {
      'metadata': {
        'value': {
          'name': 'work',
          'source_id': 1,
          'source_name': 'source',
          'source_lang': 'ko',
        },
      },
      'favorite': {'value': true},
    });
    db.writeTxnSync(() {
      expect(apply.apply(incoming, reading: false), true);
    });
    expect(db.mangas.where().countSync(), 1);
    expect(apply.mapped(workEntity), 'work/${manga.id}');
  });

  test('a chapter entity without metadata does not create a stub', () {
    final apply = LiveSyncApplyGlitch(journal);
    final (manga, entity) = seedWork(apply);
    final historyOnly = state(entity, {
      'history': {
        'value': {'at': '1792463317085', 'reading_seconds': 1},
      },
    });
    db.writeTxnSync(() {
      expect(apply.apply(historyOnly, reading: false), true);
    });
    expect(db.chapters.filter().mangaIdEqualTo(manga.id).countSync(), 0);
    expect(db.historys.where().countSync(), 0);

    final withMetadata = state(entity, {
      'metadata': {
        'value': {'name': '1화', 'date_upload': '1', 'scanlator': ''},
      },
      'history': {
        'value': {'at': '1792463317085', 'reading_seconds': 1},
      },
    });
    db.writeTxnSync(() {
      expect(apply.apply(withMetadata, reading: false), true);
    });
    final created = db.chapters.filter().mangaIdEqualTo(manga.id).findAllSync();
    expect(created.single.name, '1화');
    expect(db.historys.where().countSync(), 1);
  });

  test('a renumbered chapter is matched through the entity aliases', () {
    final apply = LiveSyncApplyGlitch(journal);
    final (manga, entity) = seedWork(apply);
    final local = Chapter(mangaId: manga.id, name: '1화', url: '/chapter/new');
    db.writeTxnSync(() => db.chapters.putSync(local));
    final remote = state(
      entity,
      {
        'metadata': {
          'value': {'name': '1화', 'date_upload': '1', 'scanlator': ''},
        },
        'read_state': {
          'value': {'read': true, 'generation': '1'},
        },
      },
      aliases: [
        {...entity, 'url': '/chapter/new'},
      ],
    );
    db.writeTxnSync(() {
      expect(apply.apply(remote, reading: false), true);
    });
    final rows = db.chapters.filter().mangaIdEqualTo(manga.id).findAllSync();
    expect(rows, hasLength(1), reason: '별칭 주소의 회차를 다시 만들면 안 된다');
    expect(rows.single.id, local.id);
    expect(rows.single.isRead, true);
    expect(rows.single.url, '/chapter/new');
  });

  test('ghost chapters are removed with their histories, real ones stay', () {
    final apply = LiveSyncApplyGlitch(journal);
    final (manga, entity) = seedWork(apply);
    final ghost = Chapter(mangaId: manga.id, name: '', url: '/cv?num=1');
    final named = Chapter(mangaId: manga.id, name: '2화', url: '/chapter/2');
    final emptyButDescribed = Chapter(
      mangaId: manga.id,
      name: '',
      url: '/chapter/3',
    );
    final archive = Chapter(mangaId: manga.id, name: '', url: '/local/4')
      ..archivePath = '/tmp/x.cbz';
    db.writeTxnSync(() {
      db.chapters.putAllSync([ghost, named, emptyButDescribed, archive]);
      final history = History(
        mangaId: manga.id,
        chapterId: ghost.id,
        date: '1',
        itemType: ItemType.manga,
      );
      db.historys.putSync(history);
      apply.remember(ghost);
      apply.remember(history);
      apply.map({...entity, 'url': '/cv?num=1'}, 'chapter/${ghost.id}');
      journal.records.putSync(
        journal.row(
          'remote',
          'chapter/${ghost.id}',
          state(
            {...entity, 'url': '/cv?num=1'},
            {
              'history': {
                'value': {'at': '1', 'reading_seconds': 1},
              },
            },
          ),
        ),
      );
      journal.records.putSync(
        journal.row(
          'remote',
          'chapter/${emptyButDescribed.id}',
          state(
            {...entity, 'url': '/chapter/3'},
            {
              'metadata': {
                'value': {'name': '', 'date_upload': '1', 'scanlator': ''},
              },
            },
          ),
        ),
      );
      journal.records.putSync(
        journal.row(
          'remote',
          'chapter/${archive.id}',
          state(
            {...entity, 'url': '/local/4'},
            {
              'history': {
                'value': {'at': '1', 'reading_seconds': 1},
              },
            },
          ),
        ),
      );
    });
    expect(isGhostChapterGlitch(journal, ghost), true);
    expect(isGhostChapterGlitch(journal, named), false);
    expect(isGhostChapterGlitch(journal, emptyButDescribed), false);
    expect(isGhostChapterGlitch(journal, archive), false);

    late int removed;
    db.writeTxnSync(() => removed = removeGhostChaptersGlitch(journal));
    expect(removed, 1);
    expect(db.chapters.getSync(ghost.id!), isNull);
    expect(db.historys.where().countSync(), 0);
    expect(db.chapters.where().countSync(), 3);
    final outbox = journal.records
        .where()
        .scopeKindEqualTo(scope, 'outbox')
        .findAllSync();
    expect(
      outbox.map(
        (r) => (r.entity.split('/').first, jsonDecode(r.data)['deleted']),
      ),
      [('history', true)],
      reason: '히스토리 삭제 이벤트만 올라가야 한다',
    );
    expect(
      jsonDecode(
        journal.getSync('local', 'chapter/${ghost.id}')!.data,
      )['deleted'],
      true,
    );
  });

  test('a mapped alias row yields to the local chapter with the exact url', () {
    final apply = LiveSyncApplyGlitch(journal);
    final (manga, entity) = seedWork(apply);
    final merged = Chapter(
      mangaId: manga.id,
      name: '54 - 48.5화',
      url: '/chapter/48.5',
    )..isRead = true;
    final real = Chapter(
      mangaId: manga.id,
      name: '61 - 54화',
      url: '/chapter/old',
    );
    db.writeTxnSync(() {
      db.chapters.putAllSync([merged, real]);
      apply.map(entity, 'chapter/${merged.id}');
    });
    final remote = state(
      entity,
      {
        'metadata': {
          'value': {'name': '61 - 54화', 'date_upload': '1', 'scanlator': ''},
        },
        'read_state': {
          'value': {'read': true, 'generation': '1'},
        },
      },
      aliases: [
        {...entity, 'url': '/chapter/48.5'},
      ],
    );
    db.writeTxnSync(() {
      expect(apply.apply(remote, reading: false), true);
    });
    expect(db.chapters.getSync(real.id!)!.isRead, true);
    expect(db.chapters.getSync(real.id!)!.url, '/chapter/old');
    expect(db.chapters.getSync(merged.id!)!.name, '54 - 48.5화');
    expect(apply.mapped(entity), 'chapter/${real.id}');
  });
  test(
    'batch URL lookup sees new rows and discards cache before external writes',
    () {
      final apply = LiveSyncApplyGlitch(journal);
      final (manga, entity) = seedWork(apply);
      final metadata = {
        'metadata': {
          'value': {'name': 'chapter'},
        },
      };
      db.writeTxnSync(
        () => apply.batch(() {
          expect(apply.apply(state(entity, metadata), reading: false), true);
          expect(
            apply.apply(
              state(
                {...entity, 'url': '/other-identity'},
                metadata,
                aliases: [entity],
              ),
              reading: false,
            ),
            true,
          );
        }),
      );
      expect(db.chapters.countSync(), 1);
      final old = db.chapters.where().findFirstSync()!;
      final exact = Chapter(
        mangaId: manga.id,
        name: 'external',
        url: '/other-identity',
      );
      db.writeTxnSync(() => db.chapters.putSync(exact));
      db.writeTxnSync(
        () => apply.batch(() {
          expect(
            apply.apply(
              state({...entity, 'url': '/other-identity'}, metadata),
              reading: false,
            ),
            true,
          );
        }),
      );
      expect(
        apply.mapped({...entity, 'url': '/other-identity'}),
        'chapter/${exact.id}',
      );
      expect(db.chapters.getSync(old.id!)!.url, '/chapter/old');
      expect(db.chapters.countSync(), 2);
    },
  );
}
