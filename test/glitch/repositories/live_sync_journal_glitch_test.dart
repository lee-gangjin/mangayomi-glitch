import 'package:mangayomi/repositories/chapter_consolidation.dart';
import 'package:mangayomi/glitch/services/live_sync/setting_start_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/providers/theme_mode_state_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/modules/more/settings/player/providers/player_state_provider.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:mangayomi/glitch/utils/custom_cover_glitch.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:archive/archive_io.dart';
import 'package:mangayomi/glitch/services/reader/reading_session_glitch.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/glitch/services/live_sync/worker_glitch.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/glitch/services/live_sync/cleanup_glitch.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/catalog_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/glitch/models/sync_chapter_alias_glitch.dart';

List<Map<String, dynamic>> _mutations(Map<String, dynamic> body) => [
  for (final group in body['groups'] as List)
    for (final change in group['changes'] as List)
      {
        for (final key in ['entity', 'generation', 'work_generation'])
          if (group.containsKey(key)) key: group[key],
        ...Map<String, dynamic>.from(change as Map),
      },
];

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

  test(
    'consolidation preserves distinct live URLs through an old alias',
    () async {
      final manga = work();
      final chapters = [
        Chapter(
          mangaId: 0,
          name: 'Chapter 1',
          url: '/old/1',
          isBookmarked: true,
        ),
        Chapter(mangaId: 0, name: 'Chapter 1', url: '/live/1', isRead: true),
        Chapter(mangaId: 0, name: 'Chapter 1', url: '/live/2'),
      ];
      db.writeTxnSync(() {
        db.mangas.liveGlitch.putSync(manga);
        db.settings.putSync(Settings()..id = 227);
        for (final chapter in chapters) {
          chapter.mangaId = manga.id;
          chapter.manga.value = manga;
          db.chapters.liveGlitch.putSync(chapter);
          chapter.manga.saveSync();
        }
      });
      final result = await db.writeTxn(
        () => consolidateChapterDuplicates(
          db,
          chapters,
          mangaName: manga.name!,
          now: 200,
          isScheduled: (_) => false,
          liveUrlsGlitch: {'/live/1', '/live/2'},
          resolveDirectories: (_, {Settings? settings}) async => [],
        ),
      );
      expect(result.chapters, hasLength(2));
      final merged = result.canonicalById[chapters[0].id]!;
      expect(result.canonicalById[chapters[1].id]!.id, merged.id);
      expect(result.canonicalById[chapters[2].id]!.id, isNot(merged.id));
      expect(merged.isBookmarked, true);
      expect(merged.isRead, true);
      expect(db.chapters.getSync(chapters[2].id!), isNotNull);
    },
  );

  test(
    'upstream consolidation keeps progress and encodable sync intents',
    () async {
      final manga = work();
      late Chapter first;
      late Chapter second;
      db.writeTxnSync(() {
        db.mangas.liveGlitch.putSync(manga);
        db.settings.putSync(Settings()..id = 227);
        first = Chapter(
          mangaId: manga.id,
          name: 'Chapter 1',
          url: '/old/1',
          isBookmarked: true,
        )..manga.value = manga;
        second = Chapter(
          mangaId: manga.id,
          name: 'Chapter 1',
          url: '/new/1',
          isRead: true,
          lastPageRead: '12',
        )..manga.value = manga;
        for (final chapter in [first, second]) {
          db.chapters.liveGlitch.putSync(chapter);
          chapter.manga.saveSync();
        }
        final history = History(
          mangaId: manga.id,
          chapterId: second.id,
          date: '100',
          itemType: ItemType.manga,
        )..chapter.value = second;
        db.historys.liveGlitch.putSync(history);
        history.chapter.saveSync();
      });
      final result = await db.writeTxn(
        () => consolidateChapterDuplicates(
          db,
          [first, second],
          mangaName: manga.name!,
          now: 200,
          isScheduled: (_) => false,
          resolveDirectories: (_, {Settings? settings}) async => [],
        ),
      );
      expect(result.chapters, hasLength(1));
      final kept = db.chapters.getSync(first.id!)!;
      expect(kept.isRead, true);
      expect(kept.isBookmarked, true);
      expect(kept.lastPageRead, '12');
      expect(db.historys.where().findFirstSync()!.chapterId, kept.id);
      expect(
        jsonDecode(
          journal.getSync('local', 'chapter/${second.id}')!.data,
        )['deleted'],
        true,
      );
      final codec = LiveSyncCodecGlitch(journal);
      for (final intent in outbox()) {
        expect(
          () => db.writeTxnSync(() => codec.prepare(intent)),
          returnsNormally,
        );
      }
    },
  );

  test('deleted category references do not block work or reading uploads', () {
    final manga = work()..categories = [37, 99];
    final category = Category(
      id: 37,
      name: 'kept',
      forItemType: ItemType.manga,
    );
    late Chapter chapter;
    db.writeTxnSync(() {
      db.categorys.putSync(category);
      db.mangas.putSync(manga);
      chapter = Chapter(
        mangaId: manga.id,
        name: 'chapter',
        url: '/chapter/1',
        isRead: true,
      );
      db.chapters.putSync(chapter);
      journal.captureSync(chapter);
    });
    final codec = LiveSyncCodecGlitch(journal);
    final prepared = db.writeTxnSync(
      () => [for (final row in outbox()) codec.prepare(row)],
    );
    final mutations = prepared
        .expand((batch) => batch['mutations'] as List)
        .toList();
    expect(mutations.where((m) => m['field'] == 'categories').single['value'], [
      codec.local('category/37')['identity'],
    ]);
    expect(mutations.any((m) => m['field'] == 'read_state'), true);
    expect(db.mangas.getSync(manga.id!)!.categories, [37, 99]);
    expect(db.chapters.getSync(chapter.id!)!.isRead, true);

    db.writeTxnSync(() {
      db.categorys.putSync(
        Category(id: 99, name: 'uncaptured', forItemType: ItemType.manga),
      );
    });
    expect(
      () => codec.fields(
        'work/${manga.id}',
        LiveSyncJournalGlitch.value(manga),
        {},
      ),
      throwsA(
        isA<LiveSyncErrorGlitch>().having(
          (e) => e.code,
          'code',
          'missing_local_identity',
        ),
      ),
    );
  });

  test('a work sends its cover only once it has one', () {
    final manga = work();
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      journal.captureSync(manga);
    });
    final codec = LiveSyncCodecGlitch(journal);
    List<Map<String, dynamic>> mutations() => db
        .writeTxnSync(() => [for (final row in outbox()) codec.prepare(row)])
        .expand((batch) => batch['mutations'] as List)
        .cast<Map<String, dynamic>>()
        .toList();
    expect(mutations().any((m) => m['field'] == 'cover'), isFalse);
    final page = img.Image(width: 900, height: 1200);
    final bytes = img.encodePng(page);
    db.writeTxnSync(() {
      db.mangas.putSync(manga..customCoverImage = bytes);
      journal.captureSync(manga);
    });
    final cover = mutations().where((m) => m['field'] == 'cover').last;
    expect(cover['value'], liveSyncCoverEncodeGlitch(bytes));
    expect((cover['value'] as String).length, lessThan(98304));
  });

  test('local archive reading history never enters the sync upload', () async {
    db.writeTxnSync(() {
      final local = work()..isLocalArchive = true;
      db.mangas.putSync(local);
      final chapter = Chapter(
        mangaId: local.id,
        name: 'local chapter',
        url: '/local/1',
        isRead: true,
      );
      db.chapters.putSync(chapter);
      final history = History(
        itemType: ItemType.manga,
        chapterId: chapter.id,
        mangaId: local.id,
        date: '1700000000000',
      );
      db.historys.putSync(history);
      journal.captureSync(chapter);
      journal.captureSync(history);
    });
    expect(outbox(), isEmpty);
    expect(db.historys.countSync(), 1);
    expect(db.chapters.where().findFirstSync()!.isRead, true);
  });

  test(
    'local archive reading never enters the upload on awaited writes',
    () async {
      final local = work()..isLocalArchive = true;
      await db.writeTxn(() async {
        await db.mangas.liveGlitch.put(local);
        final chapter = Chapter(
          mangaId: local.id,
          name: 'local',
          url: '/local/1',
        );
        await db.chapters.liveGlitch.putAll([chapter]);
        await db.historys.liveGlitch.put(
          History(
            itemType: ItemType.manga,
            chapterId: chapter.id,
            mangaId: local.id,
            date: '1700000000000',
          ),
        );
      });
      expect(outbox(), isEmpty);
    },
  );

  test(
    'chapters saved together leave the rows saving them one by one does',
    () {
      Map<String, List<String>> rows() {
        final found = <String, List<String>>{};
        for (final record in journal.records.where().findAllSync()) {
          final data = jsonDecode(record.data);
          if (data is Map) {
            data
              ..remove('id')
              ..remove('tail')
              ..remove('identity')
              ..remove('predecessor');
          }
          (found['${record.kind} ${record.entity}'] ??= []).add(
            '${record.urgent} ${jsonEncode(data)}',
          );
        }
        return found;
      }

      final manga = work();
      List<Chapter> chapters() => [
        for (var i = 0; i < 4; i++)
          Chapter(mangaId: manga.id, name: '$i', url: '/chapter/$i')
            ..id = i + 1,
      ];
      db.writeTxnSync(() {
        db.mangas.putSync(manga);
        for (final chapter in chapters()) {
          db.chapters.liveGlitch.putSync(chapter);
        }
        for (final chapter in chapters().take(2)) {
          db.chapters.liveGlitch.putSync(chapter..isRead = true);
        }
      });
      final single = rows();
      db.writeTxnSync(() {
        journal.records.clearSync();
        db.chapters.liveGlitch.putAllSync(chapters());
        db.chapters.liveGlitch.putAllSync([
          for (final chapter in chapters().take(2)) chapter..isRead = true,
        ]);
      });
      expect(rows(), single);
      expect(
        single.keys.where((key) => key.startsWith('outbox')),
        hasLength(5),
      );
    },
  );

  test('extended settings persist and refresh watched UI providers', () async {
    db.writeTxnSync(() => db.settings.putSync(Settings()));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(themeModeStateProvider, (_, _) {});
    container.listen(defaultReadingModeStateProvider, (_, _) {});
    container.listen(novelFontSizeStateProvider, (_, _) {});
    container.listen(defaultPlayBackSpeedStateProvider, (_, _) {});
    final changed = db.writeTxnSync(() {
      final settings = db.settings.getSync(227)!;
      final changed = applyLiveSyncAppSettingsGlitch(settings, {
        'appearance.themeIsDark': true,
        'reader.defaultReaderMode': ReaderMode.rtl.index,
        'novel_reader.novelFontSize': 24,
        'player.defaultPlayBackSpeed': 1.5,
      });
      db.settings.putSync(settings);
      return changed;
    });
    container.read(
      Provider((ref) => refreshLiveSyncAppSettingsGlitch(ref, changed)),
    );
    await container.pump();
    expect(container.read(themeModeStateProvider), true);
    expect(container.read(defaultReadingModeStateProvider), ReaderMode.rtl);
    expect(container.read(novelFontSizeStateProvider), 24);
    expect(container.read(defaultPlayBackSpeedStateProvider), 1.5);
    expect(db.settings.getSync(227)!.novelFontSize, 24);
    expect(outbox(), isEmpty);
  });

  test(
    'grouped reader settings retire legacy capture and pending field encoding',
    () {
      db.writeTxnSync(() {
        db.settings.putSync(Settings());
        journal.captureSync(Settings());
        journal.records.putSync(
          journal.row('control', 'grouped_reader_settings', true),
        );
      });
      final pending = outbox().single;
      final prepared = db.writeTxnSync(
        () => LiveSyncCodecGlitch(journal).prepare(pending),
      );
      expect(prepared['mutations'], isEmpty);
      db.writeTxnSync(() {
        journal.captureSync(Settings(defaultReaderMode: ReaderMode.rtl));
      });
      expect(outbox(), hasLength(1));
      final applied = db.writeTxnSync(
        () => LiveSyncApplyGlitch(journal).apply({
          'entity': {'kind': 'settings', 'url': 'reader'},
          'generation': '1',
          'deleted': false,
          'fields': {
            'preference.reader_mode': {
              'value': {'value': ReaderMode.rtl.index},
            },
          },
        }, reading: false),
      );
      expect(applied, true);
      expect(db.settings.getSync(227)!.defaultReaderMode, ReaderMode.vertical);
      expect(
        LiveSyncCodecGlitch(journal)
            .fields('settings/reader', {'defaultReaderMode': 2}, {}),
        isEmpty,
      );
    },
  );

  test('large settings batches keep later field sequences increasing', () {
    db.writeTxnSync(
      () => journal.captureSync(
        LiveSyncSettingsGlitch(liveSyncAppSettingsGlitch(Settings())),
      ),
    );
    final first = outbox().single;
    final prepared = db.writeTxnSync(
      () => LiveSyncCodecGlitch(journal).prepare(first),
    );
    final mutations = prepared['mutations'] as List;
    expect(mutations.length, greaterThan(64));
    final previous = mutations
        .map((m) => BigInt.parse(m['device_seq'] as String))
        .reduce((a, b) => a > b ? a : b);
    db.writeTxnSync(() {
      first.sealed = true;
      journal.records.putSync(first);
      journal.captureSync(
        const LiveSyncSettingsGlitch({'browse.showNSFW': true}),
      );
    });
    final last = outbox().reduce((a, b) => a.id > b.id ? a : b);
    final next = db.writeTxnSync(
      () => LiveSyncCodecGlitch(journal).prepare(last),
    );
    for (final m in next['mutations'] as List) {
      expect(BigInt.parse(m['device_seq'] as String), greaterThan(previous));
    }
    expect(next['mutations'], isNotEmpty);
  });

  test('re-enable publishes unchanged chosen group without other settings', () {
    const settings = LiveSyncSettingsGlitch({
      'sni_fragmentation': true,
      'ignore_certificate_errors': false,
    });
    db.writeTxnSync(() {
      LiveSyncApplyGlitch(journal).remember(settings);
      journal.captureSync(
        const LiveSyncSettingsGlitch({
          'sni_fragmentation': true,
          'ignore_certificate_errors': true,
        }),
      );
      prepareLiveSyncSettingStartGlitch(journal, 'sni_fragmentation');
      journal.captureSync(
        const LiveSyncSettingsGlitch({
          'sni_fragmentation': true,
          'ignore_certificate_errors': true,
        }),
      );
    });
    final prepared = db.writeTxnSync(
      () => LiveSyncCodecGlitch(journal).prepare(outbox().single),
    );
    expect((prepared['mutations'] as List).map((m) => m['field']).toSet(), {
      'preference.sni_fragmentation',
      'preference.ignore_certificate_errors',
    });
  });

  test('library replacement staging is separate from account secrets', () {
    db.writeTxnSync(() => E2eeJournalGlitch(journal).mark());
    final staging = LiveSyncJournalGlitch(db, '$scope/replace/temporary');
    expect(E2eeJournalGlitch(staging).migrated, isFalse);
    expect(E2eeJournalGlitch(journal).migrated, isTrue);
  });

  test('initial forced settings survive a queued repository merge', () {
    const original = LiveSyncSettingsGlitch({'sni_fragmentation': true});
    const merged = LiveSyncSettingsGlitch({
      'sni_fragmentation': true,
      'browse.mangaExtensionsRepo': [],
    });
    db.writeTxnSync(() {
      journal.records.putSync(
        journal.row('remote', 'settings/glitch', {
          'entity': {'kind': 'settings', 'url': 'glitch'},
          'generation': '1',
          'deleted': false,
          'fields': {
            'preference.browse.showNSFW': {
              'value': {'value': true},
              'revision': '1',
            },
          },
        }),
      );
      LiveSyncApplyGlitch(journal).remember(original);
      journal.captureSync(merged);
      journal.captureSync(merged, force: true);
    });
    final prepared = db.writeTxnSync(
      () => LiveSyncCodecGlitch(journal).prepare(outbox().single),
    );
    expect(
      (prepared['mutations'] as List).map((m) => m['field']),
      unorderedEquals([
        'preference.sni_fragmentation',
        'preference.browse.mangaExtensionsRepo',
      ]),
    );
  });

  test('settings keep only selected keys and coalesce unsent values', () {
    db.writeTxnSync(() {
      journal.captureSync(
        const LiveSyncSettingsGlitch({'smooth_page_transition': true}),
      );
      journal.captureSync(
        const LiveSyncSettingsGlitch({'smooth_page_transition': false}),
      );
    });
    expect(outbox(), hasLength(1));
    var prepared = db.writeTxnSync(
      () => LiveSyncCodecGlitch(journal).prepare(outbox().single),
    );
    expect((prepared['mutations'] as List).single['entity'], {
      'kind': 'settings',
      'url': 'glitch',
    });
    expect((prepared['mutations'] as List).single['value'], {'value': false});
    db.writeTxnSync(
      () => journal.captureSync(const LiveSyncSettingsGlitch({})),
    );
    prepared = db.writeTxnSync(
      () => LiveSyncCodecGlitch(journal).prepare(outbox().single),
    );
    expect(prepared['mutations'], isEmpty);
  });

  test(
    'shared repository map key order does not cause an echo on forced capture',
    () {
      const key = 'browse.mangaExtensionsRepo';
      const local = {
        'name': 'Repo',
        'website': '',
        'jsonUrl': 'https://repo.example/index.json',
        'hidden': false,
      };
      const remote = {
        'hidden': false,
        'jsonUrl': 'https://repo.example/index.json',
        'name': 'Repo',
        'website': '',
      };
      db.writeTxnSync(() {
        journal.records.putSync(
          journal.row('remote', 'settings/glitch', {
            'entity': {'kind': 'settings', 'url': 'glitch'},
            'generation': '1',
            'deleted': false,
            'fields': {
              'preference.$key': {
                'value': {
                  'value': [remote],
                },
                'revision': '1',
              },
            },
          }),
        );
        journal.captureSync(
          const LiveSyncSettingsGlitch({
            key: [local],
          }),
          force: true,
        );
      });
      final prepared = db.writeTxnSync(
        () => LiveSyncCodecGlitch(journal).prepare(outbox().single),
      );
      expect(prepared['mutations'], isEmpty);
    },
  );

  test(
    'worker shutdown during HTTP preserves the sealed batch for retry',
    () async {
      db.writeTxnSync(
        () => journal.captureSync(
          const LiveSyncSettingsGlitch({'smooth_page_transition': true}),
        ),
      );
      final worker = LiveSyncWorkerGlitch(journal);
      final started = Completer<void>(),
          response = Completer<Map<String, dynamic>>();
      final pending = worker.push(3, (_) {
        started.complete();
        return response.future;
      });
      final failure = expectLater(pending, throwsA(isA<LiveSyncErrorGlitch>()));
      await started.future;
      final saved = journal.getSync('control', 'batch_v3')!.data;
      final closing = worker.close();
      response.completeError(const LiveSyncErrorGlitch('network_error'));
      await failure;
      await closing;
      expect(journal.getSync('control', 'batch_v3')!.data, saved);
      expect(outbox().single.sealed, true);
      await dbWriteQueue.run(
        () => db.writeTxnSync(() {
          db.settings.putSync(Settings());
        }),
      );
      expect(db.settings.getSync(227), isNotNull);
    },
  );

  test('worker backup preserves library, chapters and reading state', () async {
    final manga = work();
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      db.chapters.putSync(
        Chapter(
          mangaId: manga.id,
          name: 'chapter',
          url: '/1',
          isRead: true,
          isBookmarked: true,
          lastPageRead: '12',
        ),
      );
      db.settings.putSync(Settings());
    });
    final worker = LiveSyncWorkerGlitch(journal);
    try {
      final path = await worker.backup(directory.path);
      final zip = ZipDecoder().decodeBytes(await File(path).readAsBytes());
      final content =
          jsonDecode(utf8.decode(zip.files.single.content as List<int>)) as Map;
      expect(content['manga'], hasLength(1));
      final chapter = (content['chapters'] as List).single as Map;
      expect(chapter['isRead'], true);
      expect(chapter['isBookmarked'], true);
      expect(chapter['lastPageRead'], '12');
      expect(content['settings'], hasLength(1));
      expect(db.chapters.countSync(), 1);
    } finally {
      await worker.close();
    }
  });

  for (final background in [false, true]) {
    test(
      'v3 retries the identical durable envelope after a lost response, worker=$background',
      () async {
        final worker = background ? LiveSyncWorkerGlitch(journal) : null;
        addTearDown(() async => worker?.close());
        db.writeTxnSync(() {
          journal.captureSync(
            const LiveSyncSettingsGlitch({'smooth_page_transition': true}),
          );
        });
        Map<String, dynamic>? first;
        Future<Map<String, dynamic>> send(Map<String, dynamic> body) async {
          if (first == null) {
            first = jsonDecode(jsonEncode(body)) as Map<String, dynamic>;
            await dbWriteQueue.run(
              () => db.writeTxnSync(() {
                db.settings.putSync(Settings()..themeIsDark = true);
              }),
            );
            throw const LiveSyncErrorGlitch('network_error');
          }
          expect(body, first);
          final group = (body['groups'] as List).single as Map;
          final changes = group['changes'] as List;
          return {
            'id': body['id'],
            'sequence': body['sequence'],
            'acks': [
              for (final change in changes)
                {
                  'id': change['id'],
                  'status': 'accepted',
                  'revision': '1',
                  'state_id': 'settings-state',
                },
            ],
            'states': [
              {
                'id': 'settings-state',
                'entity': group['entity'],
                'generation': '1',
                'read_generation': '1',
                'revision': '1',
                'lifecycle_revision': '1',
                'deleted': false,
                'fields': {
                  for (final change in changes)
                    change['field']: {
                      'revision': '1',
                      'value': change['value'],
                    },
                },
              },
            ],
            'changes': [],
            'next_cursor': 'durable-cursor',
            'has_more': false,
          };
        }

        Future<bool> push() =>
            worker?.push(3, send) ??
            LiveSyncOutboxGlitch(journal, send, protocol: 3).push();
        await expectLater(push(), throwsA(isA<LiveSyncErrorGlitch>()));
        expect(journal.getSync('control', 'batch_v3'), isNotNull);
        expect(await push(), true);
        expect(outbox(), isEmpty);
        expect(db.settings.getSync(227)!.themeIsDark, true);
        expect(journal.getSync('control', 'batch_v3'), isNull);
        expect(journal.getSync('control', 'cursor'), isNull);
      },
    );
  }

  test(
    'moving a history row to another chapter never aliases chapters',
    () async {
      final manga = work();
      late Chapter first, second;
      late History history;
      final codec = LiveSyncCodecGlitch(journal);
      db.writeTxnSync(() {
        db.mangas.liveGlitch.putSync(manga);
        first = Chapter(
          mangaId: manga.id,
          name: '1',
          url: '/chapter/1',
          lastPageRead: '8',
        );
        second = Chapter(
          mangaId: manga.id,
          name: '2',
          url: '/chapter/2',
          lastPageRead: '3',
        );
        db.chapters.liveGlitch.putAllSync([first, second]);
        history = History(
          mangaId: manga.id,
          chapterId: first.id,
          itemType: ItemType.manga,
          date: '100',
        );
        db.historys.liveGlitch.putSync(history);
        for (final c in [first, second]) {
          journal.records.putSync(
            journal.row('remote', 'chapter/${c.id}', {
              'entity': codec.identity('chapter/${c.id}'),
              'generation': '1',
              'read_generation': '1',
              'revision': '10',
              'lifecycle_revision': '1',
              'work_generation': '1',
              'deleted': false,
              'fields': {},
            }),
          );
        }
        journal.records.putSync(
          journal.row(
            'remote',
            'history/${history.id}',
            jsonDecode(journal.getSync('remote', 'chapter/${first.id}')!.data),
          ),
        );
        for (final r in outbox()) {
          journal.records.deleteSync(r.id);
        }
      });
      for (final c in [second, first, second]) {
        await db.writeTxn(() async {
          history.chapterId = c.id;
          history.date = '${int.parse(history.date!) + 1}';
          await db.historys.liveGlitch.put(history);
        });
        db.writeTxnSync(() {
          final row = outbox().singleWhere(
            (r) => r.entity.startsWith('history/'),
          );
          final mutations = codec.prepare(row)['mutations'] as List;
          expect(mutations, isNotEmpty);
          expect(mutations.every((m) => m['field'] == 'history'), true);
          expect(mutations.every((m) => m['entity']['url'] == c.url), true);
          for (final r in outbox()) {
            journal.records.deleteSync(r.id);
          }
        });
      }
    },
  );

  test(
    'catalog deduplication never deletes the shared chapter state',
    () async {
      final manga = work();
      late Chapter first, duplicate;
      db.writeTxnSync(() {
        db.mangas.liveGlitch.putSync(manga);
        first = Chapter(
          mangaId: manga.id,
          name: '1',
          url: '/chapter/1',
          lastPageRead: '8',
        )..manga.value = manga;
        duplicate = Chapter(mangaId: manga.id, name: '1', url: '/chapter/1')
          ..manga.value = manga;
        db.chapters.liveGlitch.putAllSync([first, duplicate]);
        journal.records.putSync(
          journal.row('remote', 'chapter/${first.id}', {
            'generation': '1',
            'deleted': false,
          }),
        );
        for (final r in outbox()) {
          journal.records.deleteSync(r.id);
        }
      });
      await db.writeTxn(() => db.chapters.liveGlitch.delete(first.id!));
      expect(outbox().where((r) => r.entity.startsWith('chapter/')), isEmpty);
      expect(db.chapters.getSync(duplicate.id!), isNotNull);
    },
  );

  for (final differentWork in [false, true]) {
    test(
      'reused chapter ID keeps separate identities (other work: $differentWork)',
      () async {
        final manga = work();
        final apply = LiveSyncApplyGlitch(journal);
        final codec = LiveSyncCodecGlitch(journal);
        late Chapter old, replacement;
        late Map<String, dynamic> oldState;
        db.writeTxnSync(() {
          db.mangas.liveGlitch.putSync(manga);
          old = Chapter(
            mangaId: manga.id,
            url: '/old',
            name: 'old',
            isRead: true,
          )..manga.value = manga;
          db.chapters.liveGlitch.putSync(old);
          old.manga.saveSync();
          oldState = {
            'id': 'old-state',
            'entity': codec.identity('chapter/${old.id}'),
            'generation': '3',
            'read_generation': '5',
            'work_generation': '1',
            'revision': '100',
            'lifecycle_revision': '100',
            'deleted': true,
            'fields': {},
          };
          apply.map(codec.identity('work/${manga.id}'), 'work/${manga.id}');
          apply.map(liveSyncMapGlitch(oldState['entity']), 'chapter/${old.id}');
          journal.records.putSync(
            journal.row('remote', 'chapter/${old.id}', oldState),
          );
          journal.records.putSync(
            journal.row('server', 'chapter/${old.id}', oldState),
          );
          db.chapters.liveGlitch.deleteSync(old.id!);
          for (final r in outbox()) {
            journal.records.deleteSync(r.id);
          }
        });
        var parent = manga;
        if (differentWork) {
          parent = work()..link = '/different';
          db.writeTxnSync(() {
            db.mangas.liveGlitch.putSync(parent);
            apply.map(codec.identity('work/${parent.id}'), 'work/${parent.id}');
            for (final r in outbox()) {
              journal.records.deleteSync(r.id);
            }
          });
        }
        db.writeTxnSync(() {
          for (final p in [manga, if (differentWork) parent]) {
            final state = {
              ...oldState,
              'entity': codec.identity('work/${p.id}'),
              'generation': '1',
              'deleted': false,
            };
            journal.records.putSync(
              journal.row('server', 'work/${p.id}', state),
            );
            journal.records.putSync(
              journal.row('remote', 'work/${p.id}', state),
            );
          }
        });
        replacement = Chapter(
          id: old.id,
          mangaId: parent.id,
          url: '/new',
          name: 'new',
          isBookmarked: true,
          lastPageRead: '6',
        )..manga.value = parent;
        await db.writeTxn(() async {
          await db.chapters.liveGlitch.put(replacement);
          await replacement.manga.save();
        });
        final pending = outbox().single;
        if (differentWork) {
          final event = jsonDecode(pending.data) as Map
            ..remove('reset_identity');
          pending.data = jsonEncode(event);
          db.writeTxnSync(() => journal.records.putSync(pending));
        }
        final target = codec.identity('chapter/${replacement.id}');
        final mutations =
            db.writeTxnSync(() => codec.prepare(pending))['mutations'] as List;
        expect(mutations, isNotEmpty);
        expect(
          mutations.every(
            (m) =>
                m['entity'] == target ||
                jsonEncode(m['entity']) == jsonEncode(target),
          ),
          true,
        );
        expect(
          mutations.every(
            (m) =>
                m['operation'] == 'set' &&
                m['generation'] == '1' &&
                m['base_revision'] == '0',
          ),
          true,
        );
        final sender = LiveSyncOutboxGlitch(journal, (body) async {
          final changes = _mutations(body);
          final state = {
            ...oldState,
            'id': 'new-state',
            'entity': target,
            'generation': '1',
            'read_generation': '1',
            'revision': '101',
            'lifecycle_revision': '0',
            'deleted': false,
            'fields': {
              for (final m in changes)
                m['field']: {'revision': '101', 'value': m['value']},
            },
          };
          return {
            'id': body['id'],
            'sequence': body['sequence'],
            'states': [state],
            'acks': [
              for (final m in changes)
                {
                  'id': m['id'],
                  'status': 'accepted',
                  'revision': '101',
                  'state_id': 'new-state',
                },
            ],
          };
        });
        expect(await sender.push(), true);
        final remote = jsonDecode(
          journal.getSync('remote', 'chapter/${replacement.id}')!.data,
        );
        expect(remote['entity'], target);
        expect(remote['deleted'], false);
        expect(remote['read_generation'], '1');
        expect(apply.mapped(liveSyncMapGlitch(oldState['entity'])), isNull);
        db.writeTxnSync(() {
          apply.stage({...oldState, 'revision': '102'});
          expect(
            journal.getSync('server', 'unmapped/${oldState['id']}'),
            isNotNull,
          );
          expect(apply.apply(oldState, reading: false), true);
          expect(
            journal.getSync('server', 'unmapped/${oldState['id']}'),
            isNull,
          );
        });
        final saved = db.chapters.getSync(replacement.id!)!;
        expect(saved.url, '/new');
        expect(saved.mangaId, parent.id);
        expect(saved.isBookmarked, true);
        expect(saved.lastPageRead, '6');
        expect(
          jsonDecode(
            journal.getSync('server', 'chapter/${replacement.id}')!.data,
          )['id'],
          'new-state',
        );
      },
    );
  }

  test(
    'received tombstones preserve the source catalog and can be read again',
    () {
      final manga = work();
      final chapter = Chapter(
        mangaId: 1,
        name: '1',
        url: '/chapter/1',
        lastPageRead: '8',
      );
      final apply = LiveSyncApplyGlitch(journal);
      final codec = LiveSyncCodecGlitch(journal);
      db.writeTxnSync(() {
        db.mangas.liveGlitch.putSync(manga);
        chapter.mangaId = manga.id;
        chapter.manga.value = manga;
        db.chapters.liveGlitch.putSync(chapter);
        final entity = codec.identity('chapter/${chapter.id}');
        apply.map(codec.identity('work/${manga.id}'), 'work/${manga.id}');
        apply.map(entity, 'chapter/${chapter.id}');
        for (final r in outbox()) {
          journal.records.deleteSync(r.id);
        }
        expect(
          apply.apply({
            'id': 'remote',
            'entity': entity,
            'generation': '1',
            'work_generation': '1',
            'read_generation': '1',
            'revision': '20',
            'lifecycle_revision': '20',
            'deleted': true,
            'fields': {},
          }, reading: false),
          true,
        );
        final saved = db.chapters.getSync(chapter.id!);
        expect(saved, isNotNull);
        expect(saved!.manga.value?.id, manga.id);
        expect(saved.lastPageRead, '8');
        saved.lastPageRead = '12';
        db.chapters.liveGlitch.putSync(saved);
        final mutations =
            codec.prepare(
                  outbox().singleWhere((r) => r.entity.startsWith('chapter/')),
                )['mutations']
                as List;
        expect(mutations.first['operation'], 'readd');
        expect(mutations.skip(1).every((m) => m['generation'] == '2'), true);
        expect(
          mutations.lastWhere(
            (m) => m['field'] == 'progress',
          )['value']['position'],
          12,
        );
      });
    },
  );

  test('duplicate works keep chapter parent IDs and links consistent', () {
    final manga = work(), duplicate = work();
    final apply = LiveSyncApplyGlitch(journal);
    final codec = LiveSyncCodecGlitch(journal);
    db.writeTxnSync(() {
      db.mangas.liveGlitch.putAllSync([manga, duplicate]);
      final chapter = Chapter(
        mangaId: manga.id,
        name: '1',
        url: '/chapter/1',
        lastPageRead: '8',
      )..manga.value = manga;
      db.chapters.liveGlitch.putSync(chapter);
      final entity = codec.identity('chapter/${chapter.id}');
      apply.map(codec.identity('work/${manga.id}'), 'work/${duplicate.id}');
      apply.map(entity, 'chapter/${chapter.id}');
      for (final r in outbox()) {
        journal.records.deleteSync(r.id);
      }
      apply.apply({
        'id': 'remote',
        'entity': entity,
        'fields': {
          'progress': {
            'value': {'kind': 'page', 'position': 12},
          },
        },
      }, reading: false);
      final saved = db.chapters.getSync(chapter.id!)!;
      expect(saved.mangaId, manga.id);
      expect(saved.manga.value?.id, manga.id);
      expect(db.mangas.getSync(manga.id!)!.chapters.single.id, chapter.id);
    });
  });

  test(
    'catalog repair remaps each scope and skips groups with pending writes',
    () {
      final manga = work();
      final other = LiveSyncJournalGlitch(db, 'other');
      final pairs = <(String, String)>[];
      db.writeTxnSync(() {
        db.mangas.putSync(manga);
        for (var i = 0; i < 3; i++) {
          final keep = Chapter(
            mangaId: manga.id,
            name: '$i',
            url: '/$i',
            updatedAt: 20,
          )..manga.value = manga;
          final drop = Chapter(
            mangaId: manga.id,
            name: '$i',
            url: '/$i',
            updatedAt: 10,
          );
          db.chapters.putAllSync([keep, drop]);
          keep.manga.saveSync();
          final from = 'chapter/${drop.id}', to = 'chapter/${keep.id}';
          pairs.add((from, to));
          for (final scope in [journal, other]) {
            scope.records.putAllSync([
              scope.row('mapping', 'id$i', from),
              scope.row('server', from, {'revision': '20'}),
              scope.row('server', to, {
                'revision': scope == journal ? '10' : '30',
              }),
            ]);
          }
          if (i == 2) other.records.putSync(other.row('outbox', from, {}));
        }
        repairLiveSyncCatalogGlitch(journal);
      });
      expect(db.chapters.countSync(), 4);
      for (final (i, (from, to)) in pairs.indexed) {
        for (final scope in [journal, other]) {
          expect(
            jsonDecode(scope.getSync('mapping', 'id$i')!.data),
            i == 2 ? from : to,
          );
          expect(
            jsonDecode(scope.getSync('server', to)!.data)['revision'],
            scope == other
                ? '30'
                : i == 2
                ? '10'
                : '20',
          );
        }
      }
      expect(other.getSync('outbox', pairs.last.$1), isNotNull);
    },
  );

  test(
    'catalog repair retains bookmark, reading state and stale cleanup counts',
    () {
      final manga = work();
      late Chapter linked, orphan;
      db.writeTxnSync(() {
        db.mangas.putSync(manga);
        linked = Chapter(
          mangaId: manga.id,
          name: '1',
          url: '/chapter/1',
          isRead: true,
          updatedAt: 20,
        )..manga.value = manga;
        orphan = Chapter(
          mangaId: manga.id,
          name: '1',
          url: '/chapter/1',
          isBookmarked: true,
          lastPageRead: '6',
          updatedAt: 10,
        );
        db.chapters.putAllSync([linked, orphan]);
        journal.records.putSync(
          journal.row('server', 'chapter/${orphan.id}', {
            'revision': '20',
            'deleted': true,
          }),
        );
        journal.records.putSync(
          journal.row('mapping', 'identity', 'chapter/${orphan.id}'),
        );
        journal.records.putSync(
          journal.row('excluded', 'old-event', {
            'local': 'chapter/${orphan.id}',
            'reason': 'stale_deleted',
          }),
        );
      });
      expect(liveSyncBrokenLinksGlitch(journal), hasLength(1));
      db.writeTxnSync(() => repairLiveSyncCatalogGlitch(journal));
      expect(liveSyncBrokenLinksGlitch(journal), isEmpty);
      final repaired = db.mangas.getSync(manga.id!)!.chapters.single;
      expect(repaired.isRead, true);
      expect(repaired.isBookmarked, true);
      expect(repaired.lastPageRead, '6');
      expect(
        jsonDecode(journal.getSync('mapping', 'identity')!.data),
        'chapter/${repaired.id}',
      );
      final cleaner = LiveSyncCleanupGlitch(journal),
          plan = LiveSyncCleanupGlitch(journal).preview();
      expect(plan.chapters, isEmpty);
      expect(plan.staleRecords, hasLength(1));
      db.writeTxnSync(() => cleaner.delete(plan));
      expect(db.chapters.countSync(), 1);
      expect(journal.getSync('server', 'chapter/${repaired.id}'), isNotNull);
      expect(cleaner.preview().staleRecords, isEmpty);
    },
  );

  test(
    'worker defers open-reader progress and notifies the UI after apply',
    () async {
      final manga = work();
      final chapter = Chapter(
        mangaId: 1,
        name: 'chapter',
        url: '/chapter/1',
        lastPageRead: '8',
      );
      final apply = LiveSyncApplyGlitch(journal);
      db.writeTxnSync(() {
        db.mangas.putSync(manga);
        chapter.mangaId = manga.id;
        chapter.manga.value = manga;
        db.chapters.putSync(chapter);
        chapter.manga.saveSync();
        journal.captureSync(db.sources.getSync(1)!);
        apply.remember(manga);
        apply.remember(chapter);
        final entity = LiveSyncCodecGlitch(journal)
            .identity('chapter/${chapter.id}');
        apply.map(entity, 'chapter/${chapter.id}');
        apply.map(
          LiveSyncCodecGlitch(journal).identity('work/${manga.id}'),
          'work/${manga.id}',
        );
        db.settings.putSync(
          Settings()
            ..chapterPageIndexList = [
              ChapterPageIndex(chapterId: chapter.id, index: 7),
            ],
        );
        journal.records.putSync(
          journal.row('apply', 'chapter/${chapter.id}', {
            'id': 'remote-chapter',
            'entity': entity,
            'fields': {
              'progress': {
                'value': {'kind': 'page', 'position': 12, 'total': 0},
              },
              'bookmark': {'value': true},
            },
          }),
        );
      });
      final worker = LiveSyncWorkerGlitch(journal);
      try {
        readingSessionActiveGlitch = true;
        await worker.apply();
        expect(db.chapters.getSync(chapter.id!)!.lastPageRead, '8');
        expect(journal.getSync('apply', 'chapter/${chapter.id}'), isNotNull);
        readingSessionActiveGlitch = false;
        final changed = db.chapters.watchObject(chapter.id!).first;
        await worker.apply();
        expect(
          (await changed.timeout(const Duration(seconds: 5)))!.lastPageRead,
          '12',
        );
        expect(
          db.settings.getSync(227)!.chapterPageIndexList!.single.index,
          11,
        );
        expect(journal.getSync('apply', 'chapter/${chapter.id}'), isNull);
        expect(db.chapters.getSync(chapter.id!)!.isBookmarked, true);
        expect(outbox(), isEmpty);
      } finally {
        readingSessionActiveGlitch = false;
        await worker.close();
      }
    },
  );

  test('re-putting an unchanged chapter still uploads a missing parent', () {
    final manga = work();
    late Chapter chapter;
    db.writeTxnSync(() {
      db.mangas.liveGlitch.putSync(manga);
      chapter = Chapter(mangaId: manga.id, name: '1', url: '/chapter/1');
      db.chapters.liveGlitch.putSync(chapter);
      for (final r in outbox()) {
        journal.records.deleteSync(r.id);
      }
    });
    db.writeTxnSync(() => db.chapters.liveGlitch.putSync(chapter));
    expect(outbox().map((r) => r.entity), ['work/${manga.id}']);
    expect(journal.getSync('local', 'chapter/${chapter.id}'), isNotNull);
  });

  test('received page progress updates the reader index without echoing', () {
    final manga = work();
    final chapter = Chapter(mangaId: 1, name: 'chapter', url: '/chapter/1');
    final apply = LiveSyncApplyGlitch(journal);
    final entity = {
      'kind': 'chapter',
      'source_key': 'source',
      'work_url': '/work/1',
      'url': '/chapter/1',
    };
    final state = <String, dynamic>{
      'id': 'remote-chapter',
      'entity': entity,
      'fields': {
        'progress': {
          'value': {'kind': 'page', 'position': 12, 'total': 0},
        },
      },
    };
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      journal.captureSync(db.sources.getSync(1)!);
      apply.remember(manga);
      entity['source_key'] =
          LiveSyncCodecGlitch(journal)
                  .identity('work/${manga.id}')['source_key']
              as String;
      chapter.mangaId = manga.id;
      db.chapters.putSync(chapter);
      db.settings.putSync(
        Settings()
          ..chapterPageIndexList = [
            ChapterPageIndex(chapterId: chapter.id, index: 7),
            ChapterPageIndex(chapterId: 9999, index: 2),
          ],
      );
      apply.map({
        'kind': 'work',
        'source_key': entity['source_key']!,
        'url': '/work/1',
      }, 'work/${manga.id}');
      apply.map(entity, 'chapter/${chapter.id}');
      expect(apply.apply(state, reading: true), false);
    });
    expect(db.settings.getSync(227)!.chapterPageIndexList!.first.index, 7);
    expect(
      () => db.writeTxnSync(
        () => apply.batch(() {
          apply.apply(state, reading: false);
          throw StateError('interrupted batch');
        }),
      ),
      throwsStateError,
    );
    expect(db.chapters.getSync(chapter.id!)!.lastPageRead, isNot('12'));
    expect(db.settings.getSync(227)!.chapterPageIndexList!.first.index, 7);
    db.writeTxnSync(
      () => apply.batch(() {
        apply.apply(state, reading: false);
        expect(db.settings.getSync(227)!.chapterPageIndexList!.first.index, 7);
      }),
    );
    expect(db.chapters.getSync(chapter.id!)!.lastPageRead, '12');
    expect(db.settings.getSync(227)!.chapterPageIndexList!.last.index, 11);
    expect(outbox(), isEmpty);
    for (final read in [true, false]) {
      state['fields'] = {
        'read_state': {
          'value': {'read': read},
        },
        'progress': {
          'value': {'kind': 'page', 'position': 1, 'total': 0},
        },
      };
      db.writeTxnSync(() => apply.apply(state, reading: false));
      expect(db.chapters.getSync(chapter.id!)!.isRead, read);
      expect(
        db.settings.getSync(227)!.chapterPageIndexList,
        hasLength(read ? 2 : 1),
      );
      expect(
        {
          for (final page in db.settings.getSync(227)!.chapterPageIndexList!)
            page.chapterId: page.index,
        },
        {9999: 2, if (read) chapter.id!: 11},
      );
      expect(outbox(), isEmpty);
    }
    state['deleted'] = true;
    db.writeTxnSync(() {
      liveSyncReaderPageIndexGlitch(db, chapter..lastPageRead = '8');
      apply.apply(state, reading: false);
    });
    expect(db.chapters.getSync(chapter.id!), isNotNull);
    expect(db.settings.getSync(227)!.chapterPageIndexList!.last.index, 7);
    expect(outbox(), isEmpty);
  });

  test(
    'local write and durable intent roll back and commit together',
    () async {
      final manga = work();
      expect(
        () => db.writeTxnSync(() {
          db.mangas.liveGlitch.putSync(manga);
          throw StateError('interrupted');
        }),
        throwsStateError,
      );
      expect(db.mangas.countSync(), 0);
      expect(db.liveSyncRecordGlitchs.countSync(), 0);
      db.writeTxnSync(() => db.mangas.liveGlitch.putSync(manga));
      expect(outbox(), hasLength(1));
      final bytes = outbox().single.data;
      LiveSyncJournalGlitch.active.remove(db);
      await db.close();
      db = await Isar.open(schemas, directory: directory.path, name: 'test');
      journal = LiveSyncJournalGlitch(db, scope);
      LiveSyncJournalGlitch.active[db] = journal;
      expect(outbox().single.data, bytes);
      expect(db.mangas.getSync(manga.id!)?.favorite, true);
    },
  );

  test(
    'async writes capture dependencies without crossing transaction modes',
    () async {
      final manga = work();
      await db.writeTxn(() async {
        await db.mangas.put(manga);
        await journal.records.put(
          journal.row('local', 'work/${manga.id}', {
            'value': LiveSyncJournalGlitch.value(manga),
            'deleted': false,
          }),
        );
        await db.chapters.liveGlitch.put(
          Chapter(
            mangaId: manga.id,
            name: 'chapter',
            url: '/chapter/1',
            lastPageRead: '7',
          ),
        );
      });
      expect(outbox(), hasLength(2));
      expect(journal.getSync('local', 'source/1'), isNotNull);
      final chapter = db.chapters.where().findFirstSync()!;
      await db.writeTxn(() => db.chapters.liveGlitch.delete(chapter.id!));
      expect(outbox().any((r) => jsonDecode(r.data)['deleted'] == true), false);
      expect(
        jsonDecode(
          journal.getSync('local', 'chapter/${chapter.id}')!.data,
        )['deleted'],
        true,
      );
      expect(journal.getSync('local', 'work/${manga.id}'), isNotNull);
    },
  );

  test('failed dependencies stay parked until their data changes', () async {
    final manga = work()..link = 'javascript:invalid';
    db.writeTxnSync(() => db.mangas.liveGlitch.putSync(manga));
    final sender = LiveSyncOutboxGlitch(journal, (_) async {
      fail('invalid identity must not reach the network');
    });
    await sender.push();
    final chapter = Chapter(
      name: 'chapter',
      mangaId: manga.id,
      url: '/chapter/1',
      lastPageRead: '7',
    );
    db.writeTxnSync(() => db.chapters.liveGlitch.putSync(chapter));
    expect(outbox(), hasLength(1));
    await sender.push();
    final history = History(
      itemType: ItemType.manga,
      mangaId: manga.id,
      chapterId: chapter.id,
      date: '123',
    );
    db.writeTxnSync(() => db.historys.liveGlitch.putSync(history));
    expect(outbox(), hasLength(1));
    await sender.push();
    for (final kind in ['conflict', 'excluded']) {
      db.writeTxnSync(() {
        for (final row
            in journal.records
                .where()
                .scopeKindEqualTo(scope, 'conflict')
                .findAllSync()) {
          row.kind = kind;
          row.key = journal.recordKey(kind, row.entity);
          journal.records.putSync(row);
        }
        journal.captureDependenciesSync(history);
      });
      await db.writeTxn(() => journal.capture(history));
      expect(outbox(), isEmpty);
    }
    manga.link = '/fixed';
    db.writeTxnSync(() => db.mangas.liveGlitch.putSync(manga));
    expect(outbox(), hasLength(1));
    expect(db.historys.countSync(), 1);
  });

  test(
    'unchanged metadata is skipped; read reset and later completion survive',
    () {
      final manga = work();
      final chapter = Chapter(mangaId: 1, name: 'chapter', url: '/chapter/1');
      db.writeTxnSync(() {
        db.mangas.liveGlitch.putSync(manga);
        chapter.mangaId = manga.id;
        db.chapters.liveGlitch.putSync(chapter);
      });
      final before = outbox().length;
      db.writeTxnSync(() {
        manga.updatedAt = 1234;
        db.mangas.liveGlitch.putSync(manga);
        chapter.updatedAt = 1234;
        db.chapters.liveGlitch.putSync(chapter);
      });
      expect(outbox(), hasLength(before));
      db.writeTxnSync(() {
        chapter.isRead = true;
        db.chapters.liveGlitch.putSync(chapter);
        chapter.isRead = false;
        db.chapters.liveGlitch.putSync(chapter);
        chapter.isRead = true;
        db.chapters.liveGlitch.putSync(chapter);
      });
      final events = outbox()
          .skip(before)
          .map((row) => jsonDecode(row.data))
          .toList();
      expect(events.map((e) => e['after']['isRead']), [true, false, true]);
      expect(events[1]['predecessor'], events[0]['id']);
      expect(events[2]['predecessor'], events[1]['id']);
    },
  );

  test(
    'remote apply has no echo, cursor rolls back, account queues stay separate',
    () {
      final manga = work();
      db.writeTxnSync(() => db.mangas.liveGlitch.putSync(manga));
      final before = outbox().single.data;
      journal.applying = true;
      try {
        expect(
          () => db.writeTxnSync(() {
            manga.favorite = false;
            db.mangas.liveGlitch.putSync(manga);
            journal.records.putSync(journal.row('control', 'cursor', 'new'));
            throw StateError('interrupted apply');
          }),
          throwsStateError,
        );
      } finally {
        journal.applying = false;
      }
      expect(db.mangas.getSync(manga.id!)?.favorite, true);
      expect(journal.getSync('control', 'cursor'), isNull);
      expect(outbox().single.data, before);
      final other = LiveSyncJournalGlitch(db, 'other-account');
      LiveSyncJournalGlitch.active[db] = other;
      db.writeTxnSync(() => db.mangas.liveGlitch.putSync(manga));
      expect(outbox().single.data, before);
      expect(other.getSync('local', 'work/${manga.id}'), isNotNull);
      final payloads = db.liveSyncRecordGlitchs
          .where()
          .findAllSync()
          .map((r) => r.data)
          .join();
      expect(payloads.contains('access_token'), false);
      expect(payloads.contains('sourceCode'), false);
    },
  );
  test('repeated visits coalesce without adding cumulative reading time twice', () {
    final manga = work();
    late Chapter chapter;
    late History history;
    db.writeTxnSync(() {
      db.mangas.liveGlitch.putSync(manga);
      chapter = Chapter(
        mangaId: manga.id,
        name: 'one',
        url: '/one',
        lastPageRead: '1',
      );
      db.chapters.liveGlitch.putSync(chapter);
      history = History(
        mangaId: manga.id,
        chapterId: chapter.id,
        date: '0',
        itemType: ItemType.manga,
        readingTimeSeconds: 0,
      );
      db.historys.liveGlitch.putSync(history);
      for (var i = 1; i <= 1000; i++) {
        manga.lastRead = i;
        db.mangas.liveGlitch.putSync(manga);
        history.date = '$i';
        history.readingTimeSeconds = i * 3;
        db.historys.liveGlitch.putSync(history);
        chapter.lastPageRead = '${i % 20}';
        db.chapters.liveGlitch.putSync(chapter);
      }
    });
    final rows = outbox();
    printOnFailure(
      '1000 visits: ${rows.length} queued rows, ${rows.fold<int>(0, (n, row) => n + utf8.encode(row.data).length)} payload bytes',
    );
    expect(rows, hasLength(3));
    final row = rows.singleWhere((r) => r.entity == 'history/${history.id}');
    final after = jsonDecode(row.data)['after'];
    expect(after['date'], '1000');
    expect(after['readingTimeSeconds'], 3000);
    expect(
      jsonDecode(
        rows.singleWhere((r) => r.entity == 'chapter/${chapter.id}').data,
      )['after']['lastPageRead'],
      '0',
    );
    db.writeTxnSync(() {
      row.sealed = true;
      db.liveSyncRecordGlitchs.putSync(row);
    });
    final sealed = row.data;
    db.writeTxnSync(() {
      history.date = '1001';
      history.readingTimeSeconds = 3003;
      db.historys.liveGlitch.putSync(history);
    });
    expect(outbox().where((r) => r.entity == row.entity), hasLength(2));
    expect(db.liveSyncRecordGlitchs.getSync(row.id)!.data, sealed);
    db.writeTxnSync(() {
      final second = Chapter(mangaId: manga.id, name: 'two', url: '/two');
      db.chapters.liveGlitch.putSync(second);
      history.chapterId = second.id;
      db.historys.liveGlitch.putSync(history);
    });
    expect(outbox().where((r) => r.entity == row.entity), hasLength(3));
    db.writeTxnSync(() {
      journal.captureSync(history, deleted: true);
      journal.captureSync(history);
    });
    expect(outbox().where((r) => r.entity == row.entity), hasLength(5));
  });

  test('unsent progress coalesces, sealed payload survives lost ACK and later edits', () async {
    final manga = work();
    final chapter = Chapter(
      mangaId: 1,
      name: 'chapter',
      url: '/chapter/1',
      lastPageRead: '2',
    );
    db.writeTxnSync(() {
      db.mangas.liveGlitch.putSync(manga);
      chapter.mangaId = manga.id;
      db.chapters.liveGlitch.putSync(chapter);
      chapter.lastPageRead = '3';
      db.chapters.liveGlitch.putSync(chapter);
    });
    expect(outbox(), hasLength(2));
    Map<String, dynamic>? first;
    final sender = LiveSyncOutboxGlitch(journal, (body) async {
      first ??= body;
      expect(jsonEncode(body), jsonEncode(first));
      throw const LiveSyncErrorGlitch('network_error');
    });
    await expectLater(sender.push(), throwsA(isA<LiveSyncErrorGlitch>()));
    expect(outbox().every((row) => row.sealed), true);
    final sealed = outbox().last.data;
    db.writeTxnSync(() {
      chapter.lastPageRead = '4';
      db.chapters.liveGlitch.putSync(chapter);
    });
    expect(outbox(), hasLength(3));
    expect(outbox()[1].data, sealed);
    await expectLater(sender.push(), throwsA(isA<LiveSyncErrorGlitch>()));
    expect(outbox()[1].data, sealed);
  });

  test(
    'current reading position precedes bulk initialization with parent order',
    () async {
      journal.seeding = true;
      db.writeTxnSync(() {
        for (var i = 0; i < 200; i++) {
          final manga = work()..link = '/bulk/$i';
          db.mangas.liveGlitch.putSync(manga);
        }
      });
      journal.seeding = false;
      final manga = work()..link = '/reading';
      db.writeTxnSync(() {
        db.mangas.liveGlitch.putSync(manga);
        db.chapters.liveGlitch.putSync(
          Chapter(
            mangaId: manga.id,
            name: 'reading',
            url: '/chapter/reading',
            lastPageRead: '9',
          ),
        );
      });
      var sent = false;
      final sender = LiveSyncOutboxGlitch(journal, (body) async {
        final changes = _mutations(body);
        expect(changes.length, inInclusiveRange(90, 1000));
        expect(utf8.encode(jsonEncode(body)).length, lessThan(960 * 1024));
        final parent = changes.indexWhere(
          (m) => m['entity']['url'] == '/reading',
        );
        final child = changes.indexWhere(
          (m) =>
              m['entity']['url'] == '/chapter/reading' &&
              m['field'] == 'progress',
        );
        expect(parent, greaterThanOrEqualTo(0));
        expect(child, greaterThan(parent));
        expect(changes[child]['value']['position'], 9);
        sent = true;
        throw const LiveSyncErrorGlitch('network_error');
      });
      await expectLater(sender.push(), throwsA(isA<LiveSyncErrorGlitch>()));
      expect(sent, true);
      expect(outbox(), hasLength(202));
    },
  );

  test(
    'cleanup protects downloads, pending, remote and recoverable chapters',
    () {
      final manga = work()..link = '0011051';
      final chapters = <Chapter>[];
      db.writeTxnSync(() {
        db.mangas.putSync(manga);
        for (var i = 0; i < 5; i++) {
          final c = Chapter(
            mangaId: i == 4 ? manga.id : -1,
            name: 'chapter $i',
            url: '/chapter/$i',
          );
          db.chapters.putSync(c);
          chapters.add(c);
          journal.records.putSync(
            journal.row('excluded', 'failed-$i', {
              'local': 'chapter/${c.id}',
              'reason': 'missing_local_identity',
            }),
          );
        }
        db.downloads.putSync(
          Download(
            id: chapters[1].id,
            succeeded: 1,
            failed: 0,
            total: 1,
            isDownload: true,
            isStartDownload: false,
          ),
        );
        journal.records.putSync(
          journal.row('outbox', 'chapter/${chapters[2].id}', {}),
        );
        journal.records.putSync(
          journal.row('server', 'chapter/${chapters[3].id}', {}),
        );
        db.historys.putSync(
          History(
            itemType: ItemType.manga,
            chapterId: chapters[0].id,
            mangaId: -1,
            date: '123',
          ),
        );
        final orphan = History(
          itemType: ItemType.manga,
          chapterId: 9999,
          mangaId: -1,
          date: '123',
        );
        db.historys.putSync(orphan);
        journal.records.putSync(
          journal.row('excluded', 'orphan-download', {
            'local': 'history/${orphan.id}',
            'reason': 'missing_local_identity',
          }),
        );
        db.downloads.putSync(
          Download(
            id: 9999,
            succeeded: 1,
            failed: 0,
            total: 1,
            isDownload: true,
            isStartDownload: false,
          ),
        );
      });
      final cleaner = LiveSyncCleanupGlitch(journal),
          plan = LiveSyncCleanupGlitch(journal).preview();
      expect(plan.chapters.map((c) => c.id), [chapters[0].id]);
      expect(plan.histories, hasLength(1));
      expect(plan.protectedDownloads, 2);
      db.writeTxnSync(() {
        chapters[0].lastPageRead = '9';
        db.chapters.putSync(chapters[0]);
      });
      expect(
        () => db.writeTxnSync(() => cleaner.delete(plan)),
        throwsA(isA<LiveSyncErrorGlitch>()),
      );
      expect(db.chapters.countSync(), 5);
      final current = cleaner.preview();
      db.writeTxnSync(() => cleaner.delete(current));
      expect(db.chapters.countSync(), 4);
      expect(db.historys.countSync(), 1);
      expect(db.mangas.countSync(), 1);
      expect(db.downloads.getSync(chapters[1].id!), isNotNull);
      expect(outbox(), hasLength(1));
    },
  );

  test('cleanup removes orphan histories with old session bindings only', () {
    final old = LiveSyncJournalGlitch(db, 'previous-session');
    final histories = <History>[];
    final manga = work();
    final chapter = Chapter(
      name: 'current chapter',
      mangaId: manga.id,
      url: '/chapter/current',
      isRead: true,
      isBookmarked: true,
      lastPageRead: '12',
    );
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      chapter.mangaId = manga.id;
      db.chapters.putSync(chapter);
      for (var i = 0; i < 7; i++) {
        final history = History(
          itemType: ItemType.manga,
          chapterId: i == 5 ? chapter.id : 9000 + i,
          mangaId: manga.id,
          date: '123',
        );
        db.historys.putSync(history);
        histories.add(history);
        journal.records.putSync(
          journal.row('excluded', 'failed-$i', {
            'local': 'history/${history.id}',
            'reason': 'missing_local_identity',
          }),
        );
        journal.records.putSync(old.row('remote', 'history/${history.id}', {}));
      }
      journal.records.putSync(old.row('server', 'chapter/9001', {}));
      journal.records.putSync(
        old.row('outbox', 'history/${histories[2].id}', {}),
      );
      journal.records.putSync(old.row('outbox', 'chapter/9003', {}));
      db.downloads.putSync(
        Download(
          id: 9004,
          succeeded: 1,
          failed: 0,
          total: 1,
          isDownload: true,
          isStartDownload: false,
        ),
      );
      histories[6].chapter.value = chapter;
      histories[6].chapter.saveSync();
    });
    final cleaner = LiveSyncCleanupGlitch(journal);
    final plan = cleaner.preview();
    expect(plan.chapters, isEmpty);
    expect(plan.histories.map((h) => h.id), histories.take(2).map((h) => h.id));
    expect(plan.protectedDownloads, 1);
    db.writeTxnSync(() {
      journal.records.putSync(old.row('outbox', 'chapter/9000', {}));
    });
    expect(
      () => db.writeTxnSync(() => cleaner.delete(plan)),
      throwsA(isA<LiveSyncErrorGlitch>()),
    );
    db.writeTxnSync(() {
      journal.records.deleteSync(old.getSync('outbox', 'chapter/9000')!.id);
      cleaner.delete(cleaner.preview());
    });
    expect(db.historys.countSync(), 5);
    expect(db.chapters.getSync(chapter.id!)!.toJson(), chapter.toJson());
    expect(db.mangas.countSync(), 1);
    expect(db.downloads.getSync(9004), isNotNull);
    expect(old.getSync('server', 'chapter/9001'), isNotNull);
    expect(old.getSync('outbox', 'chapter/9003'), isNotNull);
    expect(old.getSync('outbox', 'history/${histories[2].id}'), isNotNull);
    expect(journal.getSync('excluded', 'failed-0'), isNull);
    expect(journal.getSync('excluded', 'failed-1'), isNull);
    expect(journal.getSync('excluded', 'failed-5'), isNotNull);
    expect(cleaner.preview().histories, isEmpty);
  });

  test('identity preserves source query ordering and encoded path', () {
    expect(normalizeLiveSyncURLGlitch('0011051'), '0011051');
    expect(
      normalizeLiveSyncURLGlitch(
        'https://EXAMPLE.COM:443/A%2fb/?b=1&a=2&a=3#x',
      ),
      'https://example.com/A%2fb/?b=1&a=2&a=3',
    );
    expect(
      normalizeLiveSyncURLGlitch('/board/Comic/1?b=2&a=1#x'),
      '/board/Comic/1?b=2&a=1',
    );
    expect(
      () => normalizeLiveSyncURLGlitch('https://u:p@example.com/x'),
      throwsA(isA<LiveSyncErrorGlitch>()),
    );
  });

  test(
    'replayed ACK cannot overwrite a newer received server revision',
    () async {
      final manga = work();
      db.writeTxnSync(() => db.mangas.liveGlitch.putSync(manga));
      final key = 'work/${manga.id}';
      final newest = {'revision': '20', 'fields': <String, dynamic>{}};
      final sender = LiveSyncOutboxGlitch(journal, (body) async {
        db.writeTxnSync(() {
          journal.records.putSync(journal.row('server', key, newest));
          journal.records.putSync(journal.row('apply', key, newest));
        });
        return {
          'id': body['id'],
          'sequence': body['sequence'],
          'states': [],
          'acks': [
            for (final mutation in _mutations(body))
              {
                'id': mutation['id'],
                'status': 'accepted',
                'revision': '10',
                'state': {
                  'revision': '10',
                  'fields': {
                    mutation['field']: {
                      'revision': '10',
                      'value': mutation['value'],
                    },
                  },
                },
              },
          ],
        };
      });
      expect(await sender.push(), true);
      expect(outbox(), isEmpty);
      expect(
        jsonDecode(journal.getSync('server', key)!.data)['revision'],
        '20',
      );
      expect(jsonDecode(journal.getSync('apply', key)!.data)['revision'], '20');
    },
  );

  test(
    'a work re-added to the library after a server deletion is re-added',
    () {
      final manga = work();
      final apply = LiveSyncApplyGlitch(journal);
      final codec = LiveSyncCodecGlitch(journal);
      db.writeTxnSync(() {
        db.mangas.liveGlitch.putSync(manga);
        journal.captureSync(db.sources.getSync(1)!);
        final entity = codec.identity('work/${manga.id}');
        apply.map(entity, 'work/${manga.id}');
        for (final r in outbox()) {
          journal.records.deleteSync(r.id);
        }
        expect(
          apply.apply({
            'id': 'remote-work',
            'entity': entity,
            'generation': '1',
            'read_generation': '1',
            'revision': '20',
            'lifecycle_revision': '20',
            'deleted': true,
            'fields': {},
          }, reading: false),
          true,
        );
        expect(db.mangas.getSync(manga.id!)!.favorite, false);
        expect(outbox(), isEmpty);
        db.mangas.liveGlitch.putSync(
          db.mangas.getSync(manga.id!)!..name = 'renamed',
        );
        final edit = outbox().single;
        expect(jsonDecode(edit.data)['readd'], isNot(true));
        expect(
          () => codec.prepare(edit),
          throwsA(
            isA<LiveSyncErrorGlitch>().having(
              (e) => e.code,
              'code',
              'stale_deleted',
            ),
          ),
        );
        journal.records.deleteSync(edit.id);
        db.mangas.liveGlitch.putSync(
          db.mangas.getSync(manga.id!)!..favorite = true,
        );
        final event = jsonDecode(outbox().single.data) as Map<String, dynamic>;
        expect(event['readd'], true);
        final mutations = codec.prepare(outbox().single)['mutations'] as List;
        expect(mutations.first['operation'], 'readd');
        expect(mutations.first['field'], 'lifecycle');
        expect(mutations.skip(1).every((m) => m['generation'] == '2'), true);
      });
    },
  );

  test(
    'a replaced work whose new identity is deleted on the server re-adds',
    () {
      final manga = work();
      final codec = LiveSyncCodecGlitch(journal);
      db.writeTxnSync(() {
        db.mangas.liveGlitch.putSync(manga);
        journal.captureSync(db.sources.getSync(1)!);
        for (final r in outbox()) {
          journal.records.deleteSync(r.id);
        }
        final entity = codec.identity('work/${manga.id}');
        final deleted = {
          'id': 'remote-work',
          'entity': entity,
          'generation': '3',
          'read_generation': '1',
          'revision': '20',
          'lifecycle_revision': '20',
          'deleted': true,
          'fields': {},
        };
        journal.records.putSync(
          journal.row('remote', 'work/${manga.id}', deleted),
        );
        journal.records.putSync(
          journal.row('server', 'work/${manga.id}', deleted),
        );
        final retry = journal.row('outbox', 'work/${manga.id}', {
          'id': 'retry',
          'before': null,
          'after': LiveSyncJournalGlitch.value(manga),
          'deleted': false,
          'predecessor': null,
          'basis': deleted,
        });
        expect(
          () => codec.prepare(retry),
          throwsA(
            isA<LiveSyncErrorGlitch>().having(
              (e) => e.code,
              'code',
              'stale_deleted',
            ),
          ),
        );
        final readd = journal.row('outbox', 'work/${manga.id}', {
          ...jsonDecode(retry.data) as Map<String, dynamic>,
          'readd': true,
        });
        final mutations = codec.prepare(readd)['mutations'] as List;
        expect(mutations.first['operation'], 'readd');
        expect(mutations.first['generation'], '3');
        expect(mutations.skip(1).every((m) => m['generation'] == '4'), true);
      });
    },
  );

  test('cleanup treats excluded works as stale only when the work is gone', () {
    final manga = work();
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      journal.records.putSync(
        journal.row('excluded', 'live-work', {
          'local': 'work/${manga.id}',
          'reason': 'stale_deleted',
        }),
      );
      journal.records.putSync(
        journal.row('excluded', 'gone-work', {
          'local': 'work/999999',
          'reason': 'stale_deleted',
        }),
      );
    });
    final cleaner = LiveSyncCleanupGlitch(journal);
    final plan = cleaner.preview();
    expect(plan.chapters, isEmpty);
    expect(plan.histories, isEmpty);
    expect(plan.staleRecords.map((r) => r.entity), ['gone-work']);
    db.writeTxnSync(() => cleaner.delete(plan));
    expect(db.mangas.getSync(manga.id!), isNotNull);
    expect(journal.getSync('excluded', 'live-work'), isNotNull);
    expect(journal.getSync('excluded', 'gone-work'), isNull);
  });

  test('a received category reuses an unmapped local one with its name', () {
    final apply = LiveSyncApplyGlitch(journal);
    final local = Category(name: '읽는 중', forItemType: ItemType.manga);
    db.writeTxnSync(() {
      db.categorys.liveGlitch.putSync(local);
      final entity = {'kind': 'category', 'url': 'server-category-1'};
      expect(
        apply.apply({
          'id': 'cat-1',
          'entity': entity,
          'generation': '1',
          'work_generation': '1',
          'read_generation': '1',
          'revision': '5',
          'lifecycle_revision': '5',
          'deleted': false,
          'fields': {
            'metadata': {
              'value': {'name': '읽는 중', 'item_type': 'manga', 'position': 2},
            },
          },
        }, reading: false),
        true,
      );
      expect(db.categorys.where().findAllSync().length, 1);
      expect(apply.mapped(entity), 'category/${local.id}');
      expect(db.categorys.getSync(local.id!)!.pos, 2);
      expect(
        apply.apply({
          'id': 'cat-2',
          'entity': {'kind': 'category', 'url': 'server-category-2'},
          'generation': '1',
          'work_generation': '1',
          'read_generation': '1',
          'revision': '6',
          'lifecycle_revision': '6',
          'deleted': false,
          'fields': {
            'metadata': {
              'value': {'name': '읽는 중', 'item_type': 'manga'},
            },
          },
        }, reading: false),
        true,
      );
      expect(db.categorys.where().findAllSync().length, 2);
    });
  });
}
