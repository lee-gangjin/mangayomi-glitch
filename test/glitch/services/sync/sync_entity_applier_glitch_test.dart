@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/manga/reader/providers/reader_controller_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/glitch/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/services/sync/sync_entity_applier.dart';
import 'package:mangayomi/glitch/services/sync/sync_chapters_glitch.dart';

void main() {
  late Isar db;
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
    dir = await Directory.systemTemp.createTemp('mangayomi-sync-applier-');
    db = await Isar.open(
      [
        MangaSchema,
        ChapterSchema,
        DownloadSchema,
        SyncChapterAliasGlitchSchema,
        CategorySchema,
        TrackSchema,
        HistorySchema,
        UpdateSchema,
        SettingsSchema,
        SourceSchema,
      ],
      directory: dir.path,
      name: 'sync_applier_glitch_test',
    );
    app.isar = db;
  });

  tearDown(() async {
    await db.close(deleteFromDisk: true);
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Map<String, dynamic> mangaWire({
    required int clientId,
    required int updatedAt,
    String link = '/m/1',
    String name = 'Series',
    List<int>? categoryClientIds,
  }) => {
    'clientId': clientId,
    'source': 'Source',
    'sourceId': 1,
    'link': link,
    'itemType': 'MANGA',
    'name': name,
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
    'categoryClientIds': ?categoryClientIds,
    'updatedAt': updatedAt,
  };

  Map<String, dynamic> chapterWire({
    required int clientId,
    required int mangaClientId,
    required int updatedAt,
    String url = '/c/1',
    String name = 'Chapter 1',
    bool isRead = false,
  }) => {
    'clientId': clientId,
    'mangaClientId': mangaClientId,
    'name': name,
    'url': url,
    'scanlator': 'g',
    'dateUpload': 100,
    'isFiller': false,
    'thumbnailUrl': null,
    'description': null,
    'downloadSize': null,
    'duration': null,
    'isRead': isRead,
    'isBookmarked': false,
    'lastPageRead': '3',
    'updatedAt': updatedAt,
  };

  Manga localManga({int? clientId, String link = '/m/1', int updatedAt = 0}) =>
      Manga(
        clientId: clientId,
        source: 'Source',
        author: 'a',
        artist: 'b',
        genre: const [],
        imageUrl: null,
        lang: 'en',
        link: link,
        name: 'Local name',
        status: Status.ongoing,
        description: '',
        sourceId: 1,
        favorite: true,
        updatedAt: updatedAt,
      );

  for (final read in [false, true]) {
    test(
      'duplicate manga resumes merged progress or reread position (read=$read)',
      () async {
        final manga = localManga();
        late Chapter keep;
        db.writeTxnSync(() {
          db.mangas.putSync(manga);
          keep = Chapter(
            name: '1',
            mangaId: manga.id,
            url: '/1',
            lastPageRead: '3',
            updatedAt: 20,
            isRead: read,
          );
          final drop = Chapter(
            name: '1',
            mangaId: manga.id,
            url: '/1',
            lastPageRead: '8',
            updatedAt: 10,
          );
          db.chapters.putAllSync([keep, drop]);
          db.settings.putSync(
            Settings()
              ..id = 227
              ..updatedAt = 100
              ..chapterPageIndexList = [
                ChapterPageIndex(chapterId: keep.id, index: 2),
                ChapterPageIndex(chapterId: drop.id, index: 7),
              ],
          );
        });
        await repairSyncChaptersGlitch();
        final merged = db.chapters.getSync(keep.id!)!;
        expect(merged.lastPageRead, '8');
        expect(db.settings.getSync(227)!.updatedAt, 100);
        expect(
          db.settings.getSync(227)!.chapterPageIndexList!.single.chapterId,
          keep.id,
        );
        final reader = ProviderContainer();
        addTearDown(reader.dispose);
        expect(
          reader
              .read(readerControllerProvider(chapter: merged).notifier)
              .getPageIndex(),
          read ? 2 : 7,
        );
      },
    );
  }

  Future<void> appliesPage(String? cut) async {
    final response = <String, dynamic>{
      'categories': [
        {
          'clientId': 900,
          'name': 'Cat',
          'forItemType': 'MANGA',
          'pos': 0,
          'hide': false,
          'shouldUpdate': true,
          'updatedAt': 10,
        },
      ],
      'manga': [
        mangaWire(clientId: 100, updatedAt: 10, categoryClientIds: [900]),
      ],
      'chapters': [
        chapterWire(clientId: 200, mangaClientId: 100, updatedAt: 10),
        chapterWire(
          clientId: 201,
          mangaClientId: 100,
          updatedAt: 10,
          url: '/c/2',
          name: 'Chapter 2',
        ),
      ],
      'tracks': [
        {
          'clientId': 300,
          'mangaClientId': 100,
          'syncId': 1,
          'mediaId': 5,
          'libraryId': null,
          'title': 't',
          'lastChapterRead': 1,
          'totalChapter': 10,
          'score': 0,
          'status': 'READING',
          'startedReadingDate': null,
          'finishedReadingDate': null,
          'trackingUrl': null,
          'itemType': 'MANGA',
          'updatedAt': 10,
        },
      ],
      'histories': [
        {
          'clientId': 400,
          'mangaClientId': 100,
          'chapterClientId': 200,
          'itemType': 'MANGA',
          'date': 123,
          'readingTimeSeconds': 60,
          'updatedAt': 10,
        },
      ],
      'updates': [
        {
          'clientId': 500,
          'mangaClientId': 100,
          'chapterName': 'Chapter 2',
          'date': 124,
          'updatedAt': 10,
        },
      ],
    };

    if (cut != null) {
      await expectLater(
        const SyncEntityApplier(rowsPerTransaction: 1).apply({
          ...response,
          cut: [...(response[cut] as List).take(1), <String, dynamic>{}],
        }),
        throwsA(anything),
      );
    }
    final changed = await const SyncEntityApplier().apply(response);
    expect(changed, isFalse);
    expect(db.categorys.countSync(), 1);
    expect(db.mangas.countSync(), 1);
    expect(db.chapters.countSync(), 2);
    expect(db.tracks.countSync(), 1);
    expect(db.historys.countSync(), 1);
    expect(db.updates.countSync(), 1);

    final manga = db.mangas.where().clientIdEqualTo(100).findFirstSync()!;
    expect(manga.name, 'Series');
    final category = db.categorys.where().clientIdEqualTo(900).findFirstSync()!;
    expect(manga.categories, [category.id]);

    final chapters = db.chapters
        .where()
        .mangaIdEqualToAnyIsRead(manga.id!)
        .findAllSync();
    expect(chapters.map((c) => c.clientId).toSet(), {200, 201});
    for (final c in chapters) {
      c.manga.loadSync();
      expect(c.manga.value?.id, manga.id);
    }

    final track = db.tracks.where().clientIdEqualTo(300).findFirstSync()!;
    expect(track.mangaId, manga.id);

    final history = db.historys.where().clientIdEqualTo(400).findFirstSync()!;
    final chapter1 = chapters.firstWhere((c) => c.clientId == 200);
    expect(history.chapterId, chapter1.id);
    history.chapter.loadSync();
    expect(history.chapter.value?.id, chapter1.id);

    final update = db.updates.where().clientIdEqualTo(500).findFirstSync()!;
    expect(update.mangaId, manga.id);
    expect(update.chapterName, 'Chapter 2');
  }

  for (final cut in [
    null,
    'manga',
    'chapters',
    'tracks',
    'histories',
    'updates',
  ]) {
    test(
      'applies a page with every entity and wires the links'
      '${cut == null ? '' : ' when an earlier apply was cut in $cut'}',
      () => appliesPage(cut),
    );
  }

  test(
    'newest-wins: an older incoming row leaves the local row alone',
    () async {
      db.writeTxnSync(
        () => db.mangas.putSync(localManga(clientId: 100, updatedAt: 50)),
      );
      await const SyncEntityApplier().apply({
        'manga': [mangaWire(clientId: 100, updatedAt: 40, name: 'Remote')],
      });
      final manga = db.mangas.where().clientIdEqualTo(100).findFirstSync()!;
      expect(manga.name, 'Local name');
      expect(manga.updatedAt, 50);

      await const SyncEntityApplier().apply({
        'manga': [mangaWire(clientId: 100, updatedAt: 60, name: 'Remote')],
      });
      final after = db.mangas.where().clientIdEqualTo(100).findFirstSync()!;
      expect(after.id, manga.id, reason: 'same row updated, not duplicated');
      expect(after.name, 'Remote');
      expect(after.updatedAt, 60);
    },
  );

  test('adopts a local row without clientId by natural key', () async {
    final local = localManga(link: '/m/9');
    db.writeTxnSync(() => db.mangas.putSync(local));
    final chapter = Chapter(mangaId: local.id, name: 'c', url: '/c/9')
      ..manga.value = local;
    db.writeTxnSync(() {
      db.chapters.putSync(chapter);
      chapter.manga.saveSync();
    });

    await const SyncEntityApplier().apply({
      'manga': [mangaWire(clientId: 100, updatedAt: 10, link: '/m/9')],
      'chapters': [
        chapterWire(
          clientId: 200,
          mangaClientId: 100,
          updatedAt: 10,
          url: '/c/9',
          isRead: true,
        ),
      ],
    });

    expect(db.mangas.countSync(), 1);
    expect(db.chapters.countSync(), 1);
    final manga = db.mangas.getSync(local.id!)!;
    expect(manga.clientId, 100);
    final adopted = db.chapters.getSync(chapter.id!)!;
    expect(adopted.clientId, 200);
    expect(adopted.isRead, isTrue);
  });

  test(
    'upstream getByClientId semantics: falls back to the primary key',
    () async {
      final local = localManga();
      db.writeTxnSync(() => db.mangas.putSync(local));
      await const SyncEntityApplier().apply({
        'chapters': [
          chapterWire(clientId: 200, mangaClientId: local.id!, updatedAt: 10),
        ],
      });
      final chapter = db.chapters.where().clientIdEqualTo(200).findFirstSync();
      expect(chapter?.mangaId, local.id);
    },
  );

  test('remaps a manga clientId before applying the page', () async {
    db.writeTxnSync(() => db.mangas.putSync(localManga(clientId: 100)));
    await const SyncEntityApplier().apply({
      'mangaClientIdRemap': {'100': 777},
      'chapters': [
        chapterWire(clientId: 200, mangaClientId: 777, updatedAt: 10),
      ],
    });
    expect(db.mangas.where().clientIdEqualTo(100).findFirstSync(), isNull);
    final manga = db.mangas.where().clientIdEqualTo(777).findFirstSync()!;
    final chapter = db.chapters.where().clientIdEqualTo(200).findFirstSync()!;
    expect(chapter.mangaId, manga.id);
  });

  test('tombstones delete local rows', () async {
    db.writeTxnSync(() => db.mangas.putSync(localManga(clientId: 100)));
    await const SyncEntityApplier().apply({
      'tombstones': {
        'manga': [100],
      },
    });
    expect(db.mangas.countSync(), 0);
  });

  test(
    'applies settings only when newer and keeps device-local fields',
    () async {
      final local = Repo(jsonUrl: 'https://example.org/local.json?key=local');
      final shared = Repo(jsonUrl: 'https://example.org/shared.json');
      db.writeTxnSync(
        () => db.settings.putSync(
          Settings(mangaExtensionsRepo: [local])
            ..id = 227
            ..updatedAt = 10
            ..jrePath = '/local/jre',
        ),
      );
      final stale = await const SyncEntityApplier().apply({
        'settings': {
          'updatedAt': 5,
          'data': (Settings()..jrePath = '/remote/jre').toJson(),
        },
      });
      expect(stale, isFalse);

      final fresh = await const SyncEntityApplier().apply({
        'settings': {
          'updatedAt': 20,
          'data': (Settings(
            mangaExtensionsRepo: [shared],
          )..jrePath = '/remote/jre').toJson(),
        },
      });
      expect(fresh, isTrue);
      final settings = db.settings.getSync(227)!;
      expect(settings.updatedAt, 20);
      expect(settings.mangaExtensionsRepo, [local, shared]);
      expect(settings.jrePath, '/local/jre', reason: 'device-local, preserved');
    },
  );

  test('a page larger than one transaction is applied completely', () async {
    const rows = 2500;
    final response = <String, dynamic>{
      'manga': [mangaWire(clientId: 100, updatedAt: 10)],
      'chapters': [
        for (var i = 0; i < rows; i++)
          chapterWire(
            clientId: 1000 + i,
            mangaClientId: 100,
            updatedAt: 10,
            url: '/c/$i',
            name: 'Chapter $i',
          ),
      ],
    };
    await const SyncEntityApplier(rowsPerTransaction: 400).apply(response);
    expect(db.chapters.countSync(), rows);
    final manga = db.mangas.where().clientIdEqualTo(100).findFirstSync()!;
    expect(
      db.chapters.where().mangaIdEqualToAnyIsRead(manga.id!).countSync(),
      rows,
    );
  });

  test(
    'URL migrations stay one chapter across pages, remaps and old histories',
    () async {
      final manga = localManga(clientId: 100);
      late Chapter original;
      db.writeTxnSync(() {
        db.mangas.putSync(manga);
        original = Chapter(
          mangaId: manga.id,
          clientId: 200,
          name: 'Series 21화',
          url: '/bbs/board.php?bo_table=toons&is=36427&wr_id=1828815',
          scanlator: null,
          isRead: true,
          isBookmarked: true,
          lastPageRead: '8',
          updatedAt: 50,
        )..manga.value = manga;
        db.chapters.putSync(original);
        original.manga.saveSync();
      });
      final remote = chapterWire(
        clientId: 900,
        mangaClientId: 100,
        updatedAt: 20,
        name: original.name!,
        url: '/board.php?bo_table=toons&wr_id=1828815&is=36427',
      )..['scanlator'] = '';
      for (var i = 0; i < 3; i++) {
        await const SyncEntityApplier(rowsPerTransaction: 1).apply({
          'chapters': [remote],
        });
        expect(db.chapters.countSync(), 1);
        final kept = db.chapters.getSync(original.id!)!;
        expect(kept.clientId, 200);
        expect(kept.isRead, true);
        expect(kept.isBookmarked, true);
        expect(kept.lastPageRead, '8');
        expect(kept.url, original.url);
      }
      await const SyncEntityApplier().apply({
        'chapterClientIdRemap': {'200': 500},
      });
      expect(syncChapterByClientIdGlitch(900)?.clientId, 500);
      await const SyncEntityApplier().apply({
        'chapterClientIdRemap': {'900': 901},
      });
      expect(syncChapterByClientIdGlitch(901)?.clientId, 500);
      expect(syncChapterByClientIdGlitch(500)?.id, original.id);

      await const SyncEntityApplier().apply({
        'histories': [
          {
            'clientId': 800,
            'mangaClientId': 100,
            'chapterClientId': 900,
            'itemType': 'MANGA',
            'date': 30,
            'readingTimeSeconds': 60,
            'updatedAt': 30,
          },
        ],
      });
      expect(db.historys.where().findFirstSync()!.chapterId, original.id);
      await const SyncEntityApplier().apply({
        'chapters': [
          {...remote, 'updatedAt': 60, 'isRead': false},
        ],
      });
      expect(
        db.chapters.getSync(original.id!)!.isRead,
        false,
        reason: 'an explicit newer unread change still syncs',
      );
      await const SyncEntityApplier().apply({
        'tombstones': {
          'chapters': [900],
        },
      });
      expect(
        db.chapters.countSync(),
        1,
        reason: 'deleting an alias keeps the chapter',
      );
      await const SyncEntityApplier().apply({
        'tombstones': {
          'chapters': [500],
        },
      });
      expect(db.chapters.countSync(), 0);
      expect(db.syncChapterAliasGlitchs.countSync(), 0);
    },
  );

  test(
    'repairs existing duplicates and retains downloads, links and progress',
    () async {
      final manga = localManga(clientId: 100);
      late Chapter keep, drop;
      db.writeTxnSync(() {
        db.mangas.putSync(manga);
        keep = Chapter(
          mangaId: manga.id,
          clientId: 200,
          name: 'Series 21화',
          url: '/bbs/board.php?is=36427&wr_id=1828815',
          isRead: false,
          isBookmarked: true,
          updatedAt: 10,
        )..manga.value = manga;
        drop = Chapter(
          mangaId: manga.id,
          clientId: 900,
          name: 'Series 21화',
          url: '/board.php?wr_id=1828815&is=36427',
          scanlator: null,
          isRead: true,
          lastPageRead: '8',
          updatedAt: 50,
        )..manga.value = manga;
        for (final c in [keep, drop]) {
          db.chapters.putSync(c);
          c.manga.saveSync();
        }
        final download = Download(
          id: keep.id,
          succeeded: 10,
          failed: 0,
          total: 10,
          isDownload: true,
          isStartDownload: false,
        )..chapter.value = keep;
        db.downloads.putSync(download);
        download.chapter.saveSync();
        final history = History(
          clientId: 800,
          itemType: ItemType.manga,
          chapterId: drop.id,
          mangaId: manga.id,
          date: '30',
        )..chapter.value = drop;
        db.historys.putSync(history);
        history.chapter.saveSync();
        final update = Update(
          mangaId: manga.id,
          chapterName: drop.name,
          date: '30',
        )..chapter.value = drop;
        db.updates.putSync(update);
        update.chapter.saveSync();
        db.settings.putSync(
          Settings()
            ..id = 227
            ..chapterPageIndexList = [
              ChapterPageIndex(chapterId: drop.id, index: 7),
            ],
        );
      });
      await repairSyncChaptersGlitch();
      await repairSyncChaptersGlitch();
      expect(db.chapters.countSync(), 1);
      final merged = db.chapters.getSync(keep.id!)!;
      expect(merged.isRead, true);
      expect(merged.isBookmarked, true);
      expect(merged.lastPageRead, '8');
      expect(merged.url, keep.url);
      final download = db.downloads.getSync(keep.id!)!;
      download.chapter.loadSync();
      expect(download.chapter.value?.id, keep.id);
      final history = db.historys.where().findFirstSync()!;
      history.chapter.loadSync();
      expect(history.chapterId, keep.id);
      expect(history.chapter.value?.id, keep.id);
      final update = db.updates.where().findFirstSync()!;
      update.chapter.loadSync();
      expect(update.chapter.value?.id, keep.id);
      expect(
        db.settings.getSync(227)!.chapterPageIndexList!.single.chapterId,
        keep.id,
      );
      expect(syncChapterByClientIdGlitch(900)?.id, keep.id);
      await const SyncEntityApplier().apply({
        'chapters': [
          chapterWire(
            clientId: 900,
            mangaClientId: 100,
            updatedAt: 50,
            name: drop.name!,
            url: drop.url!,
          )..['scanlator'] = '',
        ],
      });
      expect(db.chapters.countSync(), 1);
      expect(db.chapters.getSync(keep.id!)!.isRead, true);
    },
  );

  test('keeps seasons, fractions, groups, split parts and unknown specials separate', () async {
    final chapters = [
      ('Series Season 1 Episode 12', 'g'),
      ('Series Season 2 Episode 12', 'g'),
      ('Series Season 2 Episode 12.5', 'g'),
      ('Series Season 2 Episode 12', 'other'),
      ('Series Chapter 12 part A', 'g'),
      ('Series Chapter 12 part B', 'g'),
      ('Special', 'g'),
      ('Special', 'g'),
    ];
    await const SyncEntityApplier(rowsPerTransaction: 1).apply({
      'manga': [mangaWire(clientId: 100, updatedAt: 1)],
      'chapters': [
        for (var i = 0; i < chapters.length; i++)
          chapterWire(
            clientId: 1000 + i,
            mangaClientId: 100,
            updatedAt: 10,
            url: '/c/$i',
            name: chapters[i].$1,
          )..['scanlator'] = chapters[i].$2,
      ],
    });
    await repairSyncChaptersGlitch();
    expect(db.chapters.countSync(), chapters.length);
  });

  test(
    'server remaps preserve a downloaded chapter and its disk directory name',
    () async {
      final manga = localManga(clientId: 100);
      late Chapter original, target;
      db.writeTxnSync(() {
        db.mangas.putSync(manga);
        original = Chapter(
          mangaId: manga.id,
          clientId: 200,
          name: 'Chapter 1 old title',
          url: '/old/1',
          scanlator: 'group',
        )..manga.value = manga;
        target = Chapter(
          mangaId: manga.id,
          clientId: 900,
          name: 'Chapter 1',
          url: '/new/1',
        )..manga.value = manga;
        for (final c in [original, target]) {
          db.chapters.putSync(c);
          c.manga.saveSync();
        }
        final download = Download(
          id: original.id,
          succeeded: 10,
          failed: 0,
          total: 10,
          isDownload: true,
          isStartDownload: false,
        )..chapter.value = original;
        db.downloads.putSync(download);
        download.chapter.saveSync();
      });
      await const SyncEntityApplier().apply({
        'chapterClientIdRemap': {'200': 900},
      });
      expect(db.chapters.countSync(), 1);
      final kept = db.chapters.getSync(target.id!)!;
      expect(kept.name, original.name);
      expect(kept.scanlator, original.scanlator);
      final download = db.downloads.getSync(target.id!)!;
      download.chapter.loadSync();
      expect(download.chapter.value?.id, kept.id);
      expect(download.isDownload, true);
      expect(db.downloads.getSync(original.id!), isNull);
      expect(syncChapterByClientIdGlitch(200)?.id, kept.id);
    },
  );
}
