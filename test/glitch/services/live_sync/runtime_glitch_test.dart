import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/services/live_sync/diagnostics_glitch.dart';
import 'package:mangayomi/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/services/live_sync/unsynced_glitch.dart';
import 'package:mangayomi/main.dart' as app;

import 'offline_http_glitch.dart';
import 'isolated_settings_glitch.dart';

import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('a server gaining lenient_identity refetches hidden entities and retries parked rows', () async {
    final logs = <String>[];
    final sink = LiveSyncDiagnosticsGlitch.sink;
    LiveSyncDiagnosticsGlitch.sink = logs.add;
    addTearDown(() => LiveSyncDiagnosticsGlitch.sink = sink);
    final directory = Directory.systemTemp.createTempSync('live_lenient');
    isolateSyncSettingsGlitch(directory);
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
    final db = await Isar.open(
      [
        LiveSyncRecordGlitchSchema,
        MangaSchema,
        ChapterSchema,
        SourceSchema,
        SettingsSchema,
        CategorySchema,
        HistorySchema,
      ],
      directory: directory.path,
      name: 'lenient',
    );
    useOfflineHttpGlitch();
    app.isar = db;
    const server = 'https://sync.example';
    final now = DateTime.now();
    final data = {
      'account_id': 'A',
      'device_id': 'device-A',
      'email': 'A@example.com',
      'access_token': 'access-A',
      'refresh_token': 'refresh-A',
      'access_expires': now.add(const Duration(days: 1)).toIso8601String(),
      'refresh_expires': now.add(const Duration(days: 90)).toIso8601String(),
    };
    final journal = LiveSyncJournalGlitch(
      db,
      LiveSyncSessionGlitch(server, data).scope,
    );
    Manga work(String link, String name) => Manga(
      author: '',
      artist: '',
      genre: [],
      imageUrl: '',
      description: '',
      status: Status.unknown,
      sourceId: 1,
      source: 'source',
      lang: 'ko',
      name: name,
      link: link,
      favorite: true,
    );
    final odd = work('manga/odd', 'Odd');
    db.writeTxnSync(() {
      db.settings.putSync(Settings());
      db.sources.putSync(
        Source(
          id: 1,
          name: 'source',
          lang: 'ko',
          repo: Repo(jsonUrl: 'https://example.com/repo'),
        ),
      );
      db.mangas.putSync(odd);
      journal.records.putAllSync([
        journal.row('control', 'initialized', true),
        journal.row('control', 'twin_rule', 1),
        journal.row('control', 'sync_protocol', 3),
        journal.row('control', 'cursor', 'cursor'),
        journal.row('control', 'conflict_policy', 'server'),
        journal.row('control', 'catalog_repaired', 2),
        journal.row('control', 'ghost_chapters_repaired', true),
      ]);
      journal.captureSync(odd);
    });
    final capabilities = ['sync_v3', 'accounts'];
    final paths = <String>[];
    final snapshotRequests = <Map<String, dynamic>>[];
    final features = <String?>{};
    final sent = <Map<String, dynamic>>[];
    var poison = 0;
    var refuse = false;
    final api = LiveSyncApiGlitch(
      MockClient((request) async {
        final path = request.url.path.split('/').last;
        paths.add(path);
        features.add(request.headers['X-Live-Sync-Features']);
        switch (path) {
          case 'account':
            return http.Response('{"error":"unavailable"}', 503);
          case 'info':
            return http.Response(
              jsonEncode({'protocol': 3, 'capabilities': capabilities}),
              200,
            );
          case 'pull':
            if (poison == 1 || poison == 2) {
              final invalid = poison++ == 1;
              return http.Response(
                jsonEncode({
                  'next_cursor': invalid ? 'cursor-bad' : 'cursor-recovered',
                  'has_more': false,
                  'changes': [
                    {
                      'id': 'category-private',
                      'entity': {'kind': 'category', 'url': 'private-category'},
                      'generation': '1',
                      'read_generation': '1',
                      'revision': invalid ? '10' : '11',
                      'deleted': false,
                      'fields': {
                        'metadata': {
                          'value': {
                            'item_type': 'manga',
                            'name': invalid ? 42 : 'private-title',
                          },
                        },
                      },
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response(
              '{"changes":[],"next_cursor":"cursor","has_more":false}',
              200,
            );
          case 'snapshot':
            snapshotRequests.add(
              jsonDecode(request.body) as Map<String, dynamic>,
            );
            return http.Response(
              jsonEncode({
                'cursor': 'cursor',
                'next_page': '',
                'sequence': '0',
                'library_epoch': '',
                'items': [
                  {
                    'id': 'remote-hidden',
                    'entity': {
                      'kind': 'work',
                      'source_key': jsonEncode([
                        'dart',
                        'https://example.com/repo',
                        '1',
                        'ko',
                      ]),
                      'url': 'manga/hidden',
                    },
                    'generation': '1',
                    'read_generation': '1',
                    'revision': '5',
                    'lifecycle_revision': '1',
                    'deleted': false,
                    'fields': {
                      'metadata': {
                        'value': {
                          'name': 'Hidden',
                          'source_id': 1,
                          'source_name': 'source',
                          'source_lang': 'ko',
                        },
                      },
                      'favorite': {'value': true},
                    },
                  },
                ],
              }),
              200,
            );
          case 'push':
            final body = jsonDecode(request.body);
            final mutations = <Map<String, dynamic>>[
              for (final group in body['groups'])
                for (final change in group['changes'])
                  {
                    ...Map<String, dynamic>.from(change),
                    'entity': group['entity'],
                  },
            ];
            sent.addAll(mutations);
            return http.Response(
              jsonEncode({
                'id': body['id'],
                'sequence': body['sequence'],
                'states': [],
                'acks': [
                  for (final m in mutations)
                    refuse
                        ? {
                            'id': m['id'],
                            'status': 'invalid',
                            'reason': 'invalid_field',
                            'revision': '0',
                          }
                        : {
                            'id': m['id'],
                            'status': 'accepted',
                            'revision': '6',
                          },
                ],
              }),
              200,
            );
        }
        return http.Response('{"error":"not_found"}', 404);
      }),
    );
    ProviderContainer create() => ProviderContainer(
      overrides: [
        liveSyncStoreProviderGlitch.overrideWithValue(
          LiveSyncStoreGlitch(
            read: () async => jsonEncode({'server': server, 'session': data}),
            write: (_) async {},
            readMode: () async => true,
            writeMode: (_) async {},
          ),
        ),
        liveSyncApiProviderGlitch.overrideWithValue(api),
      ],
    );
    var container = create();
    addTearDown(() async {
      container.dispose();
      LiveSyncJournalGlitch.active.remove(db);
      await db.close(deleteFromDisk: true);
      directory.deleteSync(recursive: true);
    });
    Future<void> run(bool Function() done) async {
      await container.read(liveSyncAccountProviderGlitch.notifier).ready;
      container.read(liveSyncRuntimeProviderGlitch);
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      while (DateTime.now().isBefore(deadline)) {
        container
            .read(liveSyncRuntimeProviderGlitch.notifier)
            .wake(immediate: true);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (!container.read(liveSyncRuntimeProviderGlitch).busy && done()) {
          return;
        }
      }
      fail('not settled: $paths');
    }

    List<String> reasons() => [
      for (final item in liveSyncUnsyncedItemsGlitch(journal)) item.reason,
    ];
    await run(() => paths.contains('pull') && reasons().isNotEmpty);
    expect(reasons(), ['invalid_identity']);
    expect(liveSyncUnsyncedItemsGlitch(journal).single.retry, false);
    expect(paths, isNot(contains('snapshot')));
    expect(sent, isEmpty);
    expect(journal.lenientIdentities, false);
    expect(features, {'lenient_identity'});

    container.dispose();
    capabilities.add('lenient_identity');
    container = create();
    await run(
      () =>
          sent.isNotEmpty &&
          journal.getSync('control', 'lenient_identity_pending') == null,
    );
    expect(journal.lenientIdentities, true);
    expect(paths.where((path) => path == 'snapshot').length, 1);
    expect({for (final m in sent) m['entity']['url']}, {'manga/odd'});
    expect(reasons(), isEmpty);
    expect(db.mangas.where().findAllSync().map((m) => m.link).toSet(), {
      'manga/odd',
      'manga/hidden',
    });
    final diagnostic = logs.join('\n');
    for (final event in [
      'pump.start',
      'worker.changes.start',
      'cursor.saved',
      'pull.staged',
      'apply.summary',
      'pump.released',
      'snapshot.promoted',
    ]) {
      expect(diagnostic, contains('LiveSync $event '));
    }
    for (final secret in [
      'access-A',
      'refresh-A',
      'A@example.com',
      'manga/hidden',
      'manga/odd',
      'sync.example',
    ]) {
      expect(diagnostic, isNot(contains(secret)));
    }
    poison = 1;
    await run(() => poison == 3 && db.categorys.where().countSync() == 1);
    expect(logs.join('\n'), contains('LiveSync worker.apply.failed '));
    expect(logs.join('\n'), contains('LiveSync pump.apply.failed '));
    expect(logs.join('\n'), contains('reason=retry'));
    expect(logs.join('\n'), isNot(contains('private-category')));
    expect(logs.join('\n'), isNot(contains('private-title')));
    expect(container.read(liveSyncRuntimeProviderGlitch).pending, 0);
    expect(container.read(liveSyncRuntimeProviderGlitch).error, isNull);
    refuse = true;
    int handshakes() => paths.where((path) => path == 'info').length;
    final before = handshakes();
    void add(String link) => db.writeTxnSync(() {
      final added = work(link, link);
      db.mangas.putSync(added);
      journal.captureSync(added);
    });
    add('manga/refused');
    await run(() => reasons().isNotEmpty && handshakes() > before);
    expect(reasons(), ['invalid_field']);
    expect(handshakes(), before + 1);
    refuse = false;
    add('manga/later');
    await run(() => sent.any((m) => m['entity']['url'] == 'manga/later'));
    expect(handshakes(), before + 1);
    expect(reasons(), ['invalid_field']);

    // A replacement server may accept the cursor that triggered a snapshot.
    // The saved snapshot must still finish before normal sync continues.
    container.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    db.writeTxnSync(
      () => journal.records.putSync(
        journal.row('control', 'snapshot', {
          'id': 'interrupted',
          'protocol': 3,
          'page': 'saved-page',
        }),
      ),
    );
    paths.clear();
    snapshotRequests.clear();
    container = create();
    await run(() => paths.contains('pull'));
    expect(snapshotRequests, [
      {'page': 'saved-page'},
    ]);
    expect(journal.getSync('control', 'snapshot'), isNull);
    expect(paths.indexOf('snapshot'), lessThan(paths.indexOf('pull')));
  });

  test('restore pause drops the unacknowledged batch with its rows', () async {
    final directory = Directory.systemTemp.createTempSync('live_restore');
    isolateSyncSettingsGlitch(directory);
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
    final db = await Isar.open(
      [
        LiveSyncRecordGlitchSchema,
        MangaSchema,
        ChapterSchema,
        SourceSchema,
        SettingsSchema,
        CategorySchema,
        HistorySchema,
      ],
      directory: directory.path,
      name: 'restore',
    );
    useOfflineHttpGlitch();
    app.isar = db;
    const server = 'https://sync.example';
    final now = DateTime.now();
    final data = {
      'account_id': 'A',
      'device_id': 'device-A',
      'email': 'A@example.com',
      'access_token': 'access-A',
      'refresh_token': 'refresh-A',
      'access_expires': now.add(const Duration(days: 1)).toIso8601String(),
      'refresh_expires': now.add(const Duration(days: 90)).toIso8601String(),
    };
    final journal = LiveSyncJournalGlitch(
      db,
      LiveSyncSessionGlitch(server, data).scope,
    );
    final work = Manga(
      author: '',
      artist: '',
      genre: [],
      imageUrl: '',
      description: '',
      status: Status.unknown,
      sourceId: 1,
      source: 'source',
      lang: 'ko',
      name: 'work',
      link: '/work',
      favorite: true,
    );
    db.writeTxnSync(() {
      db.settings.putSync(Settings());
      db.sources.putSync(
        Source(
          id: 1,
          name: 'source',
          lang: 'ko',
          repo: Repo(jsonUrl: 'https://example.com/repo'),
        ),
      );
      db.mangas.putSync(work);
      journal.records.putAllSync([
        journal.row('control', 'initialized', true),
        journal.row('control', 'twin_rule', 1),
        journal.row('control', 'sync_protocol', 3),
        journal.row('control', 'cursor', 'cursor'),
        journal.row('control', 'conflict_policy', 'server'),
        journal.row('control', 'catalog_repaired', 2),
        journal.row('control', 'ghost_chapters_repaired', true),
      ]);
      journal.captureSync(work);
    });
    var pushes = 0;
    final container = ProviderContainer(
      overrides: [
        liveSyncStoreProviderGlitch.overrideWithValue(
          LiveSyncStoreGlitch(
            read: () async => jsonEncode({'server': server, 'session': data}),
            write: (_) async {},
            readMode: () async => true,
            writeMode: (_) async {},
          ),
        ),
        liveSyncApiProviderGlitch.overrideWithValue(
          LiveSyncApiGlitch(
            MockClient((request) async {
              switch (request.url.path.split('/').last) {
                case 'info':
                  return http.Response(
                    '{"protocol":3,"capabilities":["sync_v3","accounts"]}',
                    200,
                  );
                case 'pull':
                  return http.Response(
                    '{"changes":[],"next_cursor":"cursor","has_more":false}',
                    200,
                  );
                case 'push':
                  pushes++;
              }
              return http.Response('{"error":"unavailable"}', 503);
            }),
          ),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      LiveSyncJournalGlitch.active.remove(db);
      await db.close(deleteFromDisk: true);
      directory.deleteSync(recursive: true);
    });
    await container.read(liveSyncAccountProviderGlitch.notifier).ready;
    final runtime = container.read(liveSyncRuntimeProviderGlitch.notifier);
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    while (pushes == 0 || container.read(liveSyncRuntimeProviderGlitch).busy) {
      if (DateTime.now().isAfter(deadline)) fail('no push attempt');
      runtime.wake(immediate: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(journal.getSync('control', 'batch_v3'), isNotNull);
    db.writeTxnSync(
      () => journal.records.putSync(
        journal.row('control', 'receipt_snapshot_v3', 'request'),
      ),
    );

    await runtime.pauseForRestore();

    expect(journal.getSync('control', 'batch_v3'), isNull);
    expect(journal.getSync('control', 'receipt_snapshot_v3'), isNull);
    db.writeTxnSync(() => journal.captureSync(work..name = 'after restore'));
    await expectLater(
      LiveSyncOutboxGlitch(
        journal,
        (body) async => {
          'id': body['id'],
          'sequence': body['sequence'],
          'states': [],
          'acks': [
            for (final group in body['groups'] as List)
              for (final change in group['changes'] as List)
                {'id': change['id'], 'status': 'accepted', 'revision': '1'},
          ],
        },
      ).push(),
      completes,
    );
  });
}
