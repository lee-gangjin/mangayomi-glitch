import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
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
  String sourceKey(String repo) => jsonEncode(['dart', repo, '1', 'ko']);
  final first = sourceKey('https://a.example/index.json');
  final own = sourceKey('https://b.example/index.json');
  final last = sourceKey('https://c.example/index.json');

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
    directory = Directory.systemTemp.createTempSync('live_sync_twins');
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
      db.settings.putSync(Settings());
      final source = Source(
        id: 1,
        name: 'source',
        lang: 'ko',
        repo: Repo(jsonUrl: 'https://b.example/index.json'),
      );
      db.sources.putSync(source);
      LiveSyncApplyGlitch(journal).remember(source);
    });
  });
  tearDown(() async {
    LiveSyncJournalGlitch.active.remove(db);
    await db.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });

  Map<String, dynamic> work(
    String key, {
    required bool favorite,
    required int revision,
    bool deleted = false,
  }) => {
    'id': 'work-$key',
    'entity': {'kind': 'work', 'source_key': key, 'url': '/work/1'},
    'revision': '$revision',
    'generation': '1',
    'read_generation': '1',
    'deleted': deleted,
    'fields': {
      'metadata': {
        'revision': '$revision',
        'value': {
          'name': 'work',
          'item_type': 'manga',
          'source_id': '1',
          'source_name': 'source',
          'source_lang': 'ko',
        },
      },
      'favorite': {'revision': '$revision', 'value': favorite},
    },
  };

  Map<String, dynamic> chapter(
    String key, {
    required bool read,
    required int revision,
  }) => {
    'id': 'chapter-$key',
    'entity': {
      'kind': 'chapter',
      'source_key': key,
      'work_url': '/work/1',
      'url': '/chapter/1',
    },
    'revision': '$revision',
    'generation': '1',
    'work_generation': '1',
    'read_generation': '1',
    'deleted': false,
    'fields': {
      'metadata': {
        'revision': '$revision',
        'value': {'name': 'chapter'},
      },
      'read_state': {
        'revision': '$revision',
        'value': {'read': read, 'generation': '1'},
      },
    },
  };

  void receive(List<Map<String, dynamic>> states, {bool expected = true}) {
    final apply = LiveSyncApplyGlitch(journal);
    db.writeTxnSync(
      () => apply.batch(() {
        for (final state in states) {
          expect(apply.apply(state, reading: false), expected);
        }
      }),
    );
  }

  List<Map<String, dynamic>> push() {
    final sent = <Map<String, dynamic>>[];
    db.writeTxnSync(() {
      for (final row
          in journal.records
              .where()
              .scopeKindEqualTo(scope, 'outbox')
              .findAllSync()) {
        final event = LiveSyncCodecGlitch(journal).prepare(row);
        sent.addAll((event['mutations'] as List).cast());
        journal.records.deleteSync(row.id);
      }
    });
    return sent;
  }

  Manga local() => db.mangas.where().findAllSync().single;
  Chapter localChapter() => db.chapters.where().findAllSync().single;

  void addLocal({required bool favorite}) => db.writeTxnSync(() {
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
      favorite: favorite,
    );
    db.mangas.liveGlitch.putSync(manga);
    db.chapters.liveGlitch.putSync(
      Chapter(mangaId: manga.id, name: 'chapter', url: '/chapter/1'),
    );
  });

  void setFavorite(bool value) => db.writeTxnSync(
    () => db.mangas.liveGlitch.putSync(local()..favorite = value),
  );

  test('a change goes to the entity of another repository it is tied to', () {
    receive([
      work(first, favorite: true, revision: 5),
      chapter(first, read: false, revision: 6),
    ]);
    expect(local().favorite, true);
    setFavorite(false);
    db.writeTxnSync(
      () => db.chapters.liveGlitch.putSync(localChapter()..isRead = true),
    );
    final sent = push();
    expect(sent.map((m) => m['entity']['source_key']).toSet(), {first});
    expect(
      sent.map((m) => (m['field'], m['base_revision'])),
      containsAll([('favorite', '5'), ('read_state', '6')]),
    );
  });

  test('the repository in the metadata is the one in the key', () {
    db.writeTxnSync(() {
      final bare = Source(id: 2, name: 'bare', lang: 'ko');
      db.sources.putSync(bare);
      LiveSyncApplyGlitch(journal).remember(bare);
      db.mangas.liveGlitch.putSync(
        Manga(
          source: 'bare',
          author: '',
          artist: '',
          genre: [],
          imageUrl: '',
          lang: 'ko',
          link: '/work/2',
          name: 'bare',
          status: Status.unknown,
          description: '',
          sourceId: 2,
          favorite: true,
        ),
      );
    });
    addLocal(favorite: true);
    receive([work(first, favorite: false, revision: 5)], expected: false);
    final repos = {
      for (final m in push())
        if (m['field'] == 'metadata' && m['entity']['kind'] == 'work')
          (jsonDecode(m['entity']['source_key'] as String) as List)[1]:
              m['value']['source_repo'],
    };
    expect(repos, {
      'builtin': 'builtin',
      'https://a.example/index.json': 'https://a.example/index.json',
    });
  });

  test('a work waiting to upload joins the entity of another repository', () {
    addLocal(favorite: true);
    receive([work(first, favorite: false, revision: 5)], expected: false);
    final sent = push();
    expect(sent, isNotEmpty);
    expect(sent.map((m) => m['entity']['source_key']).toSet(), {first});
    receive([work(first, favorite: false, revision: 5)]);
    expect(db.mangas.countSync(), 1);
  });

  for (final order in ['winner first', 'winner last']) {
    test('a removed work stays removed beside a twin, $order', () {
      final winner = [
        work(first, favorite: true, revision: 5),
        chapter(first, read: true, revision: 6),
      ];
      final loser = [
        work(own, favorite: true, revision: 7),
        chapter(own, read: false, revision: 8),
      ];
      receive(order == 'winner first' ? winner : loser);
      receive(order == 'winner first' ? loser : winner);
      expect(db.mangas.countSync(), 1);
      expect(localChapter().isRead, true);
      setFavorite(false);
      expect(push().map((m) => m['entity']['source_key']).toSet(), {first});
      receive([
        work(first, favorite: false, revision: 9),
        work(own, favorite: true, revision: 10),
        work(last, favorite: true, revision: 11),
        chapter(last, read: false, revision: 12),
        work(own, favorite: true, revision: 13, deleted: true),
      ]);
      expect(local().favorite, false);
      expect(localChapter().isRead, true);
      setFavorite(true);
      final sent = push();
      expect(sent.single['entity']['source_key'], first);
      expect(sent.single['base_revision'], '9');
    });
  }

  test('a twin takes over when the tied entity is deleted', () {
    receive([
      work(first, favorite: true, revision: 5),
      work(own, favorite: true, revision: 6),
      work(first, favorite: true, revision: 7, deleted: true),
    ]);
    expect(local().favorite, false);
    receive([work(own, favorite: true, revision: 8)]);
    expect(local().favorite, true);
    setFavorite(false);
    expect(push().single['entity']['source_key'], own);
  });
}
