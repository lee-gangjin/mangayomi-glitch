import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/services/live_sync/unsynced_glitch.dart';
import 'package:mangayomi/services/live_sync/database_glitch.dart';
import 'package:mangayomi/services/live_sync/diagnostics_glitch.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';

import 'hitomi_url_glitch.dart';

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
    directory = Directory.systemTemp.createTempSync('live_sync_unsynced');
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

  Manga work(String link, String name) => Manga(
    source: 'source',
    author: '',
    artist: '',
    genre: [],
    imageUrl: '',
    lang: 'ko',
    link: link,
    name: name,
    status: Status.unknown,
    description: '',
    favorite: true,
    sourceId: 1,
  );

  Map<String, dynamic> state(String url, String revision, String name) => {
    'id': 'remote-$url',
    'entity': {
      'kind': 'work',
      'source_key': jsonEncode([
        'dart',
        'https://example.com/repo/index.json',
        '1',
        'ko',
      ]),
      'url': url,
    },
    'generation': '1',
    'read_generation': '1',
    'revision': revision,
    'lifecycle_revision': '1',
    'deleted': false,
    'fields': {
      'metadata': {
        'value': {
          'name': name,
          'source_id': 1,
          'source_name': 'source',
          'source_lang': 'ko',
        },
      },
      'favorite': {'value': true},
    },
  };

  void park(LiveSyncRecordGlitch row, String reason, {String? missing}) {
    journal.records.putSync(
      journal.row('conflict', row.key, {
        'local': row.entity,
        'event': jsonDecode(row.data),
        'reason': reason,
        'at': 1795000000000,
        'missing_local_key': ?missing,
      }),
    );
    journal.records.deleteSync(row.id);
  }

  List<LiveSyncRecordGlitch> outbox() => journal.records
      .where()
      .scopeKindEqualTo(journal.scope, 'outbox')
      .findAllSync();

  test(
    'batched apply resumes after interruption and preserves a local edit',
    () async {
      final manga = work('/resume', 'resume');
      final chapters = <Chapter>[];
      final changes = <Map<String, dynamic>>[];
      final apply = LiveSyncApplyGlitch(journal);
      final workEntity =
          state('/resume', '1', 'resume')['entity'] as Map<String, dynamic>;
      db.writeTxnSync(() {
        db.settings.putSync(Settings());
        db.mangas.putSync(manga);
        apply.map(workEntity, 'work/${manga.id}');
        apply.remember(manga);
        for (var i = 0; i < 130; i++) {
          final chapter = Chapter(
            mangaId: manga.id,
            name: '$i',
            url: '/resume/$i',
            lastPageRead: '1',
          );
          db.chapters.putSync(chapter);
          chapters.add(chapter);
          final entity = {
            'kind': 'chapter',
            'source_key': workEntity['source_key'],
            'work_url': '/resume',
            'url': chapter.url,
          };
          apply.map(entity, 'chapter/${chapter.id}');
          apply.remember(chapter);
          final base = {
            'id': 'resume-$i',
            'entity': entity,
            'generation': '1',
            'work_generation': '1',
            'read_generation': '1',
            'lifecycle_revision': '1',
            'revision': '1',
            'deleted': false,
            'fields': {
              'bookmark': {'revision': '1', 'value': false},
              'progress': {
                'revision': '1',
                'value': {'kind': 'page', 'position': 1, 'total': 40},
              },
            },
          };
          journal.records.putAllSync([
            journal.row('server', 'chapter/${chapter.id}', base),
            journal.row('remote', 'chapter/${chapter.id}', base),
          ]);
          changes.add({
            ...base,
            'revision': '2',
            'fields': {
              'bookmark': {'revision': '1', 'value': false},
              'progress': {
                'revision': '2',
                'value': {'kind': 'page', 'position': 17, 'total': 40},
              },
            },
          });
        }
      });
      final database = LiveSyncDatabaseGlitch(journal, dbWriteQueue.run);
      await database.stageChanges({
        'changes': changes,
        'next_cursor': 'complete',
      });
      var writes = 0;
      int? editedId;
      Future<T> interrupted<T>(FutureOr<T> Function() action) async {
        writes++;
        if (writes == 3) throw StateError('interrupted');
        if (writes == 2) {
          db.writeTxnSync(() {
            final remaining = chapters.firstWhere(
              (c) => db.chapters.getSync(c.id!)!.lastPageRead == '1',
            );
            editedId = remaining.id;
            final local = db.chapters.getSync(editedId!)!..isBookmarked = true;
            db.chapters.putSync(local);
            journal.captureSync(local);
          });
        }
        return dbWriteQueue.run(action);
      }

      await expectLater(
        LiveSyncDatabaseGlitch(journal, interrupted).apply(),
        throwsStateError,
      );
      expect(
        db.chapters
            .where()
            .findAllSync()
            .where((c) => c.lastPageRead == '1')
            .length,
        greaterThan(1),
      );
      expect(
        journal.getSync('control', 'cursor')!.data,
        jsonEncode('complete'),
      );
      await LiveSyncDatabaseGlitch(
        LiveSyncJournalGlitch(db, scope),
        dbWriteQueue.run,
      ).apply();
      for (var i = 0; i < chapters.length; i++) {
        final current = db.chapters.getSync(chapters[i].id!)!;
        expect(
          current.lastPageRead,
          current.id == editedId ? '1' : '17',
          reason: '$i',
        );
        if (current.id == editedId) expect(current.isBookmarked, true);
      }
      expect(outbox(), isNotEmpty);
      expect(outbox().any((row) => row.entity == 'chapter/$editedId'), true);
    },
  );

  test('received apply backlog is distinct from unsynced items and logs only reasons', () async {
    final logs = <String>[];
    final sink = LiveSyncDiagnosticsGlitch.sink;
    LiveSyncDiagnosticsGlitch.sink = logs.add;
    addTearDown(() => LiveSyncDiagnosticsGlitch.sink = sink);
    final incoming = state('/private/work', '1', 'private-title');
    incoming['fields']['metadata']['value']['item_type'] = 'novel';
    final orphan = {
      ...state('/private/chapter', '2', 'private-chapter'),
      'entity': {
        'kind': 'chapter',
        'source_key': incoming['entity']['source_key'],
        'work_url': '/private/absent',
        'url': '/private/chapter',
      },
    };
    final database = LiveSyncDatabaseGlitch(journal, dbWriteQueue.run);
    await database.stageChanges({
      'changes': [incoming, orphan],
      'next_cursor': 'private-cursor',
    });
    expect(
      journal.getSync('control', 'cursor')!.data,
      jsonEncode('private-cursor'),
    );
    await database.apply();
    expect(liveSyncUnsyncedItemsGlitch(journal), isEmpty);
    expect(outbox(), isEmpty);
    expect(logs.join('\n'), contains('missing_work_mapping=1'));
    expect(logs.join('\n'), contains('consumed=1'));
    expect(logs.join('\n'), isNot(contains('private')));
    final apply = LiveSyncApplyGlitch(journal);
    expect(apply.apply(orphan, reading: true), false);
    expect(apply.deferredReason, 'reading');

    expect(db.mangas.where().countSync(), 1);
    expect(
      journal.records.where().scopeKindEqualTo(scope, 'apply').countSync(),
      1,
    );

    final malformed = state('/bad', '3', 'private-bad')
      ..['fields'] = {
        'metadata': {
          'value': {'name': 42},
        },
      };
    await database.stageChanges({
      'changes': [malformed],
      'next_cursor': 'cursor-ahead',
    });
    await expectLater(database.apply(), throwsA(isA<TypeError>()));
    expect(
      journal.getSync('control', 'cursor')!.data,
      jsonEncode('cursor-ahead'),
    );
    expect(
      journal.records.where().scopeKindEqualTo(scope, 'apply').countSync(),
      2,
    );
    expect(liveSyncUnsyncedItemsGlitch(journal), isEmpty);

    await expectLater(
      database.stageChanges({
        'from_cursor': 'stale',
        'changes': [state('/valid', '4', 'private-valid')],
        'next_cursor': 'must-not-save',
      }),
      throwsA(isA<LiveSyncErrorGlitch>()),
    );
    await expectLater(
      database.stageChanges({
        'changes': [
          state('/valid', '4', 'private-valid'),
          {'id': 'bad'},
        ],
        'next_cursor': 'must-not-save',
      }),
      throwsA(isA<LiveSyncErrorGlitch>()),
    );
    expect(
      journal.getSync('control', 'cursor')!.data,
      jsonEncode('cursor-ahead'),
    );
    expect(logs.join('\n'), isNot(contains('private')));
  });

  for (final mappedToRaw in [false, true]) {
    test(
      'existing Hitomi pair keeps separate progress (mapped=$mappedToRaw)',
      () {
        final encoded = serverLiveSyncURLGlitch(hitomiProvidedGlitch)!;
        final rawWork = work(hitomiRawGlitch, 'Raw')..categories = [1];
        final encodedWork = work(hitomiProvidedGlitch, 'Encoded')
          ..categories = [2];
        late Chapter rawChapter;
        late Chapter encodedChapter;
        final apply = LiveSyncApplyGlitch(journal);
        db.writeTxnSync(() {
          db.mangas.putAllSync([rawWork, encodedWork]);
          rawChapter = Chapter(
            mangaId: rawWork.id,
            url: hitomiRawGlitch,
            name: '1',
            lastPageRead: '17',
          )..manga.value = rawWork;
          encodedChapter = Chapter(
            mangaId: encodedWork.id,
            url: hitomiProvidedGlitch,
            name: '1',
            lastPageRead: '3',
          )..manga.value = encodedWork;
          db.chapters.putAllSync([rawChapter, encodedChapter]);
          rawChapter.manga.saveSync();
          encodedChapter.manga.saveSync();
          apply.remember(db.sources.getSync(1)!);
          apply.remember(rawWork);
          apply.remember(encodedWork);
          final incoming = state(encoded, '1', 'Title');
          if (mappedToRaw) {
            apply.map(
              liveSyncMapGlitch(incoming['entity']),
              'work/${rawWork.id}',
            );
          }
          expect(apply.apply(incoming, reading: false), true);
          final progress = state(encoded, '2', '1');
          progress['entity'] = {
            ...incoming['entity'] as Map,
            'kind': 'chapter',
            'work_url': encoded,
          };
          progress['work_generation'] = '1';
          progress['fields'] = {
            'progress': {
              'value': {'kind': 'page', 'position': 21},
            },
          };
          expect(apply.apply(progress, reading: false), true);
          expect(
            apply.mapped(liveSyncMapGlitch(incoming['entity'])),
            'work/${mappedToRaw ? rawWork.id : encodedWork.id}',
          );
        });
        expect(db.mangas.countSync(), 2);
        expect(db.chapters.countSync(), 2);
        expect(
          db.chapters.getSync(rawChapter.id!)!.lastPageRead,
          mappedToRaw ? '21' : '17',
        );
        expect(
          db.chapters.getSync(encodedChapter.id!)!.lastPageRead,
          mappedToRaw ? '3' : '21',
        );
        expect(db.mangas.getSync(rawWork.id!)!.categories, [1]);
        expect(db.mangas.getSync(encodedWork.id!)!.categories, [2]);
        expect(liveSyncDuplicateWorksGlitch(db).single, hasLength(2));
      },
    );
  }

  test('rows are described and grouped by reason', () {
    final plain = work('/work/1', 'Plain');
    final chapter = Chapter(mangaId: 0, name: 'Chapter 1', url: '/c/1');
    final category = Category(name: 'Shelf', forItemType: ItemType.manga);
    db.writeTxnSync(() {
      db.mangas.putSync(plain);
      chapter.mangaId = plain.id;
      db.chapters.putSync(chapter);
      db.categorys.putSync(category);
      journal.captureSync(plain);
      journal.captureSync(chapter);
      journal.captureSync(category);
      final rows = {for (final row in outbox()) row.entity: row};
      park(rows['work/${plain.id}']!, 'local_change_too_large');
      park(
        rows['chapter/${chapter.id}']!,
        'missing_local_identity',
        missing: 'source/1',
      );
      final rejected = rows['category/${category.id}']!;
      journal.records.putSync(
        journal.row('conflict', rejected.key, {
          'local': rejected.entity,
          'event': jsonDecode(rejected.data),
          'conflicts': [
            {
              'ack': {'status': 'invalid', 'reason': 'invalid_field'},
            },
          ],
          'reason': 'invalid_field',
        }),
      );
      journal.records.deleteSync(rejected.id);
      journal.records.putSync(
        journal.row('control', 'library_replace_failure', {
          'count': 1,
          'skipped': false,
          'items': [
            {'name': 'Gone', 'reason': 'replacement_dependency_missing'},
          ],
        }),
      );
      final pending = work('/work/2', 'Pending');
      db.mangas.putSync(pending);
      journal.captureSync(pending);
    });
    expect(outbox().length, 1);
    final items = liveSyncUnsyncedItemsGlitch(journal);
    expect(items.any((item) => item.title == 'Pending'), false);
    final groups = liveSyncUnsyncedGroupsGlitch(items);
    expect(groups.keys.toSet(), {
      'local_change_too_large',
      'missing_local_source',
      'invalid_field',
      'replacement_dependency_missing',
    });
    final large = groups['local_change_too_large']!.single;
    expect(
      (large.kind, large.title, large.source),
      ('work', 'Plain', 'source'),
    );
    expect((large.at, large.mangaId), (1795000000000, plain.id));
    expect((large.retry, large.blocked), (true, 'none'));
    final missing = groups['missing_local_source']!.single;
    expect(
      (missing.kind, missing.title, missing.chapter, missing.mangaId),
      ('chapter', 'Plain', 'Chapter 1', plain.id),
    );
    expect(missing.retry, true);
    final rejected = groups['invalid_field']!.single;
    expect(
      (rejected.kind, rejected.title, rejected.retry, rejected.blocked),
      ('category', 'Shelf', false, 'manual'),
    );
    final report = groups['replacement_dependency_missing']!.single;
    expect(
      (report.title, report.rowId, report.retry, report.blocked),
      ('Gone', null, false, 'report'),
    );
  });

  test('two local works with one server identity are listed as duplicates', () {
    db.writeTxnSync(() {
      db.mangas.putAllSync([
        work('/title/a b', 'First'),
        work('/title/a%20b#top', 'Second'),
        work('/title/other', 'Other'),
        work('', 'Empty'),
        work('', 'Empty too'),
      ]);
    });
    final items = liveSyncUnsyncedItemsGlitch(journal);
    expect(items.map((item) => item.reason).toSet(), {'duplicate'});
    expect(
      {for (final item in items) item.title: item.other},
      {'First': 'Second (/title/a%20b#top)', 'Second': 'First (/title/a b)'},
    );
    expect(items.every((item) => !item.retry && item.mangaId != null), true);
    expect(db.mangas.countSync(), 5);
  });

  test(
    'server-escaped Hitomi URL reuses the local work without merging data',
    () {
      const raw = hitomiRawGlitch;
      final encoded = serverLiveSyncURLGlitch(raw)!;
      final manga = work(raw, 'Hitomi title')..categories = [42];
      late Chapter chapter;
      db.writeTxnSync(() {
        db.mangas.putSync(manga);
        chapter = Chapter(
          mangaId: manga.id,
          name: '1',
          url: raw,
          lastPageRead: '17',
        )..manga.value = manga;
        db.chapters.putSync(chapter);
        chapter.manga.saveSync();
        db.downloads.putSync(
          Download(
            id: chapter.id,
            succeeded: 1,
            failed: 0,
            total: 1,
            isDownload: true,
            isStartDownload: false,
          ),
        );
        final apply = LiveSyncApplyGlitch(journal);
        for (final revision in ['1', '2']) {
          expect(
            apply.apply(
              state(encoded, revision, 'Hitomi title'),
              reading: false,
            ),
            true,
          );
        }
        final incoming = state(encoded, '3', 'Chapter title');
        incoming['entity'] = {
          ...incoming['entity'] as Map,
          'kind': 'chapter',
          'work_url': encoded,
        };
        incoming['work_generation'] = '1';
        expect(apply.apply(incoming, reading: false), true);
        expect(
          apply.mapped(Map<String, dynamic>.from(incoming['entity'])),
          'chapter/${chapter.id}',
        );
      });
      expect(db.mangas.countSync(), 1);
      expect(db.chapters.countSync(), 1);
      expect(db.mangas.getSync(manga.id!)!.link, raw);
      expect(db.mangas.getSync(manga.id!)!.categories, [42]);
      expect(db.chapters.getSync(chapter.id!)!.lastPageRead, '17');
      expect(db.chapters.getSync(chapter.id!)!.url, raw);
      expect(db.downloads.getSync(chapter.id!)!.isDownload, true);
      expect(liveSyncDuplicateWorksGlitch(db), isEmpty);
    },
  );

  test('an escaped incoming work cannot overwrite an unpushed local edit', () {
    const raw = hitomiRawGlitch;
    final manga = work(raw, 'Local title');
    final apply = LiveSyncApplyGlitch(journal);
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      journal.captureSync(manga);
      expect(
        apply.apply(
          state(serverLiveSyncURLGlitch(raw)!, '1', 'Server title'),
          reading: false,
        ),
        false,
      );
    });
    expect(apply.deferredReason, 'pending_local');
    expect(db.mangas.countSync(), 1);
    expect(db.mangas.getSync(manga.id!)!.name, 'Local title');
    expect(outbox(), isNotEmpty);
  });

  test('an unmapped escaped chapter waits for local progress to be pushed', () {
    const raw = hitomiRawGlitch;
    final encoded = serverLiveSyncURLGlitch(raw)!;
    final manga = work(raw, 'Local title');
    final apply = LiveSyncApplyGlitch(journal);
    late Chapter chapter;
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      expect(
        apply.apply(state(encoded, '1', 'Local title'), reading: false),
        true,
      );
      chapter = Chapter(
        mangaId: manga.id,
        name: '1',
        url: raw,
        lastPageRead: '17',
      )..manga.value = manga;
      db.chapters.putSync(chapter);
      chapter.manga.saveSync();
      journal.captureSync(chapter);
      final incoming = state(encoded, '2', '1');
      incoming['entity'] = {
        ...incoming['entity'] as Map,
        'kind': 'chapter',
        'work_url': encoded,
      };
      incoming['work_generation'] = '1';
      incoming['fields'] = {
        'progress': {
          'value': {'kind': 'page', 'position': 1},
        },
      };
      expect(apply.apply(incoming, reading: false), false);
    });
    expect(apply.deferredReason, 'pending_local');
    expect(db.chapters.countSync(), 1);
    expect(db.chapters.getSync(chapter.id!)!.lastPageRead, '17');
    expect(outbox(), isNotEmpty);
  });

  test('four existing escaped pairs remain eight records without automatic merging', () {
    db.writeTxnSync(() {
      for (var i = 1; i <= 4; i++) {
        final raw = '/manga/title-|-사실은-네가-$i.html';
        db.mangas.putAllSync([
          work(raw, 'Raw $i'),
          work(serverLiveSyncURLGlitch(raw)!, 'Escaped $i'),
        ]);
      }
    });
    expect(
      liveSyncUnsyncedItemsGlitch(journal)
          .where((item) => item.reason == 'duplicate'),
      hasLength(8),
    );
    expect(db.mangas.countSync(), 8);
  });

  test(
    'a row parked for invalid_identity leaves the list once lenient is on',
    () {
      final odd = work('manga/odd%zz', 'Odd');
      db.writeTxnSync(() {
        db.mangas.putSync(odd);
        journal.captureSync(odd);
        final row = outbox().single;
        try {
          LiveSyncCodecGlitch(journal).prepare(row);
          fail('accepted without the capability');
        } on LiveSyncErrorGlitch catch (error) {
          park(row, error.code);
        }
      });
      var item = liveSyncUnsyncedItemsGlitch(journal).single;
      expect(
        (item.reason, item.retry, item.blocked),
        ('invalid_identity', false, 'server'),
      );
      db.writeTxnSync(() {
        liveSyncRetryRowGlitch(
          journal,
          journal.records.getSync(item.rowId!)!,
          {},
          (key) => db.mangas.getSync(int.parse(key.split('/').last)),
        );
      });
      item = liveSyncUnsyncedItemsGlitch(journal).single;
      expect((item.reason, item.retry), ('invalid_identity', false));
      expect(outbox(), isEmpty);
      db.writeTxnSync(() {
        journal.records.putSync(
          journal.row('control', 'lenient_identity', true),
        );
      });
      item = liveSyncUnsyncedItemsGlitch(journal).single;
      expect((item.retry, item.blocked), (true, 'none'));
      db.writeTxnSync(() {
        liveSyncRetryRowGlitch(
          journal,
          journal.records.getSync(item.rowId!)!,
          {},
          (key) => db.mangas.getSync(int.parse(key.split('/').last)),
        );
      });
      expect(liveSyncUnsyncedItemsGlitch(journal), isEmpty);
      final event = db.writeTxnSync(
        () => LiveSyncCodecGlitch(journal).prepare(outbox().single),
      );
      expect(
        (event['mutations'] as List).first['entity']['url'],
        'manga/odd%25zz',
      );
    },
  );

  for (final lenient in [true, false]) {
    test('an entity with a lenient address, support announced: $lenient', () {
      db.writeTxnSync(() {
        journal.records.putSync(
          journal.row('control', 'lenient_identity', lenient),
        );
        journal.captureSync(db.sources.getSync(1)!);
        final apply = LiveSyncApplyGlitch(journal);
        for (final (revision, name) in [
          ('10', 'a'),
          ('11', 'b'),
          ('12', 'c'),
        ]) {
          final incoming = state('manga/odd%25zz', revision, name);
          apply.stage(incoming);
          expect(apply.apply(incoming, reading: false), true);
        }
      });
      expect(
        db.mangas.where().findAllSync().map((m) => m.name),
        lenient ? ['c'] : ['a', 'b', 'c'],
      );
    });
  }

  test('a work app 0.9.445 uploaded is matched by the form it uploaded', () {
    final apply = LiveSyncApplyGlitch(journal);
    db.writeTxnSync(() {
      db.mangas.putSync(work('/title/[group] name (2024)', 'Local'));
      journal.captureSync(db.sources.getSync(1)!);
      final incoming = state('/title/[group]%20name%20(2024)', '10', 'Remote');
      expect(apply.apply(incoming, reading: false), true);
    });
    expect(db.mangas.where().findAllSync().map((m) => m.name), ['Remote']);
    expect(liveSyncUnsyncedItemsGlitch(journal), isEmpty);
  });
}
