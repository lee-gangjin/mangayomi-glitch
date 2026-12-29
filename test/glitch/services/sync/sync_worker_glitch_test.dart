@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/sync/sync_change_collector.dart';
import 'package:mangayomi/services/sync/sync_entity_applier.dart';
import 'package:mangayomi/glitch/services/sync/sync_worker_glitch.dart';
import 'package:mangayomi/utils/client_id.dart';

void main() {
  late Directory dir;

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
    dir = await Directory.systemTemp.createTemp('mangayomi-sync-worker-');
    app.isar = await StorageProvider().initDB(dir.path);
    app.isar.writeTxnSync(
      () => app.isar.settings.putSync(
        Settings()
          ..id = 227
          ..updatedAt = 60,
      ),
    );
  });

  tearDown(() async {
    await GlitchSyncWorker.stopActive();
    await app.isar.close(deleteFromDisk: true);
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Manga seedManga({int clientId = 100, int updatedAt = 50}) {
    final m = Manga(
      clientId: clientId,
      source: 'Source',
      author: 'a',
      artist: 'b',
      genre: const ['Action'],
      imageUrl: null,
      lang: 'en',
      link: '/m/$clientId',
      name: 'Series $clientId',
      status: Status.ongoing,
      description: '',
      sourceId: 1,
      favorite: true,
      updatedAt: updatedAt,
    );
    app.isar.writeTxnSync(() {
      app.isar.mangas.putSync(m);
      final c = Chapter(
        clientId: clientId * 10,
        mangaId: m.id,
        name: 'c1',
        url: '/c/$clientId',
        updatedAt: updatedAt,
      )..manga.value = m;
      app.isar.chapters.putSync(c);
      c.manga.saveSync();
    });
    return m;
  }

  Future<GlitchSyncWorker> startWorker() async {
    final w = await GlitchSyncWorker.start(
      dbPath: dir.path,
      initCore: true,
      allowWithoutRootToken: true,
    );
    expect(w, isNotNull, reason: 'worker should spawn in tests');
    return w!;
  }

  test('collects the same wire rows as the in-process collector', () async {
    seedManga(clientId: 100, updatedAt: 50);
    seedManga(clientId: 101, updatedAt: 5);

    final inProcess = collectWireRows(since: 10);
    final worker = await startWorker();
    final fromWorker = await worker.collectWire(since: 10);
    await worker.stop();

    expect(fromWorker['manga'], inProcess['manga']);
    expect(fromWorker['chapters'], inProcess['chapters']);
    expect((fromWorker['manga'] as List).length, 1);
    expect((fromWorker['chapters'] as List).length, 1);
    expect((fromWorker['manga'] as List).first['clientId'], 100);
    expect(
      fromWorker['settings'],
      isNotNull,
      reason: 'settings.updatedAt >= since',
    );
  });

  test(
    'applies a page from the worker; rows are visible on the main isolate',
    () async {
      final worker = await startWorker();
      GlitchSyncWorker.active = worker;

      final changed = await const SyncEntityApplier().apply({
        'manga': [
          {
            'clientId': 200,
            'source': 'Source',
            'sourceId': 1,
            'link': '/m/200',
            'itemType': 'MANGA',
            'name': 'Remote',
            'imageUrl': null,
            'description': 'd',
            'author': 'a',
            'artist': 'b',
            'status': 'ONGOING',
            'genre': ['Action'],
            'lang': 'en',
            'lastUpdate': 5,
            'favorite': true,
            'dateAdded': 1,
            'lastRead': 2,
            'isLocalArchive': false,
            'customCoverFromTracker': null,
            'smartUpdateDays': 7,
            'updatedAt': 10,
          },
        ],
        'chapters': [
          {
            'clientId': 2000,
            'mangaClientId': 200,
            'name': 'Chapter 1',
            'url': '/c/200',
            'scanlator': 'g',
            'dateUpload': 100,
            'isFiller': false,
            'thumbnailUrl': null,
            'description': null,
            'downloadSize': null,
            'duration': null,
            'isRead': true,
            'isBookmarked': false,
            'lastPageRead': '3',
            'updatedAt': 10,
          },
        ],
      });
      expect(changed, isFalse);
      await GlitchSyncWorker.stopActive();

      final manga = app.isar.mangas
          .where()
          .clientIdEqualTo(200)
          .findFirstSync();
      expect(manga, isNotNull);
      expect(manga!.name, 'Remote');
      final chapter = app.isar.chapters
          .where()
          .clientIdEqualTo(2000)
          .findFirstSync();
      expect(chapter?.mangaId, manga.id);
      expect(chapter?.isRead, isTrue);
    },
  );

  test(
    'without an active worker, apply runs in-process (upstream entry point)',
    () async {
      expect(GlitchSyncWorker.active, isNull);
      await const SyncEntityApplier().apply({
        'tombstones': {
          'manga': [999],
        },
      });
      expect(app.isar.mangas.countSync(), 0);
    },
  );

  test('rebuilds ChangedRows from wire with deletions', () {
    final rows = ChangedRows.fromWire(
      {
        'categories': [],
        'manga': [
          {'clientId': 1},
        ],
        'chapters': [],
        'tracks': [],
        'histories': [],
        'updates': [],
        'settings': null,
      },
      deleted: {
        'manga': [7],
      },
    );
    expect(rows.manga.single['clientId'], 1);
    expect(rows.deleted, {
      'manga': [7],
    });
    final chunk = rows.chunked(5000).single;
    expect(chunk['deleted'], {
      'manga': [7],
    });
    expect(chunk.containsKey('settings'), isFalse);
  });

  test(
    'indexed backfill assigns missing IDs once and preserves existing rows',
    () async {
      final manga = seedManga()..clientId = null;
      final chapter = Chapter(mangaId: manga.id, name: 'missing', updatedAt: 70)
        ..manga.value = manga;
      final category = Category(name: 'test', forItemType: ItemType.manga);
      final track = Track(mangaId: manga.id, status: TrackStatus.reading);
      final history = History(
        itemType: ItemType.manga,
        chapterId: null,
        mangaId: manga.id,
        date: '1',
      );
      final update = Update(
        mangaId: manga.id,
        chapterName: 'missing',
        date: '1',
      );
      app.isar.writeTxnSync(() {
        app.isar.mangas.putSync(manga);
        app.isar.chapters.putSync(chapter);
        chapter.manga.saveSync();
        app.isar.categorys.putSync(category);
        app.isar.tracks.putSync(track);
        app.isar.historys.putSync(history);
        app.isar.updates.putSync(update);
      });
      List<int?> ids() => [
        app.isar.mangas.getSync(manga.id!)!.clientId,
        app.isar.chapters.getSync(chapter.id!)!.clientId,
        app.isar.categorys.getSync(category.id!)!.clientId,
        app.isar.tracks.getSync(track.id!)!.clientId,
        app.isar.historys.getSync(history.id!)!.clientId,
        app.isar.updates.getSync(update.id!)!.clientId,
      ];
      await backfillMissingClientIds();
      final assigned = ids();
      expect(assigned, everyElement(isNotNull));
      expect(assigned, everyElement(inInclusiveRange(1, 0xFFFFFFFFFFFFF)));
      expect(assigned.toSet(), hasLength(6));
      await backfillMissingClientIds();
      expect(ids(), assigned);
      final saved = app.isar.chapters.getSync(chapter.id!)!;
      expect(saved.updatedAt, 70);
      expect(saved.manga.value!.id, manga.id);
      expect(app.isar.chapters.where().clientIdEqualTo(1000).countSync(), 1);
      expect(app.isar.chapters.countSync(), 2);
    },
  );
}
