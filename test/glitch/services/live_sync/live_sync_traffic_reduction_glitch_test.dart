import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/services/reader/reading_session_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'isolated_settings_glitch.dart';

class LiveSyncTrafficHarnessGlitch {
  late Isar db;
  late Directory directory;
  late HttpServer listener;
  late LiveSyncJournalGlitch journal;
  late ProviderContainer container;
  late Manga work;
  late Chapter chapter;
  final sockets = <WebSocket>[];
  final closed = <WebSocket>{};
  final paths = <String>[];
  final userAgents = <String?>{};
  final sent = <Map<String, dynamic>>[];
  bool allowConnection = true;
  Duration? poll;
  bool liveData = false;
  bool fieldData = false;
  bool pendingEdit = false;
  String? upgrade;
  final pushHeaders = <String?>[];
  final pushBodies = <String>[];
  final pullHeaders = <String?>[];
  final pullCursors = <String>[];
  final pullPages = <Map<String, dynamic>>[];
  final pullWirePages = <String>[];
  final snapshotWirePages = <String>[];
  bool cursorExpired = false;
  Duration responseDelay = Duration.zero;
  Map<String, dynamic>? missingBase;
  String readyCursor = '';
  String? receiptCursor;
  int pushStatus = 200;
  String? pushRetryAfter;
  int pushes = 0, pulls = 0, revision = 0;
  Future<void> Function()? onPush;

  LiveSyncRuntimeGlitch get runtime =>
      container.read(liveSyncRuntimeProviderGlitch.notifier);
  LiveSyncStatusGlitch get status =>
      container.read(liveSyncRuntimeProviderGlitch);
  String get cursor => jsonDecode(journal.getSync('control', 'cursor')!.data);

  Future<void> start(String name, {Future<File>? selection}) async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    await Isar.initializeIsarCore(download: true);
    directory = Directory.systemTemp.createTempSync('live_traffic_$name');
    isolateSyncSettingsGlitch(directory, enabled: selection != null);
    db = await Isar.open(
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
      name: name,
    );
    app.isar = db;
    listener = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    listener.listen((request) async {
      userAgents.add(request.headers.value('user-agent'));
      if (!allowConnection) {
        request.response.statusCode = 503;
        await request.response.close();
        return;
      }
      upgrade = request.headers.value('x-live-sync-features');
      final socket = await WebSocketTransformer.upgrade(request);
      sockets.add(socket);
      socket.listen((_) {}, onDone: () => closed.add(socket));
      socket.add(jsonEncode({'type': 'ready', 'cursor': readyCursor}));
    });
    final server = 'http://127.0.0.1:${listener.port}';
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
    journal = LiveSyncJournalGlitch(
      db,
      LiveSyncSessionGlitch(server, data).scope,
    );
    work = Manga(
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
    chapter = Chapter(
      mangaId: 1,
      name: 'chapter',
      url: '/chapter',
      lastPageRead: '1',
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
      chapter.mangaId = work.id;
      db.chapters.putSync(chapter);
      journal.records.putAllSync([
        journal.row('control', 'initialized', true),
        journal.row('control', 'twin_rule', 1),
        journal.row('control', 'sync_protocol', 3),
        journal.row('control', 'cursor', '0'),
        journal.row('control', 'library_epoch', 'epoch'),
        journal.row('control', 'conflict_policy', 'server'),
        journal.row('control', 'catalog_repaired', 2),
        journal.row('control', 'ghost_chapters_repaired', true),
      ]);
    });
    if (pendingEdit) edit();
    final api = LiveSyncApiGlitch(
      MockClient((request) async {
        final path = request.url.path.split('/').last;
        paths.add(path);
        userAgents.add(request.headers['user-agent']);
        if (responseDelay != Duration.zero) {
          await Future<void>.delayed(responseDelay);
        }
        switch (path) {
          case 'account':
            return http.Response('{}', 200);
          case 'info':
            return http.Response(
              jsonEncode({
                'protocol': 3,
                'capabilities': [
                  'sync_v3',
                  'accounts',
                  if (fieldData) 'field_delta_v1',
                  if (liveData) ...[
                    'ws_changes_v1',
                    'progress_delta_v1',
                    'compact_receipt_v1',
                  ],
                ],
              }),
              200,
            );
          case 'snapshot':
            return http.Response(snapshotWirePages.removeAt(0), 200);
          case 'pull':
            pulls++;
            pullHeaders.add(request.headers['x-live-sync-features']);
            pullCursors.add(jsonDecode(request.body)['cursor']);
            if (pullPages.isNotEmpty) {
              return http.Response(jsonEncode(pullPages.removeAt(0)), 200);
            }
            if (cursorExpired) {
              cursorExpired = false;
              return http.Response('{"error":"cursor_expired"}', 400);
            }
            if (pullWirePages.isNotEmpty) {
              return http.Response(pullWirePages.removeAt(0), 200);
            }
            final delta = missingBase;
            missingBase = null;
            return http.Response(
              jsonEncode({
                'changes': [?delta],
                'next_cursor': '${++revision}',
                'has_more': false,
              }),
              200,
            );
        }
        expect(path, 'push');
        pushes++;
        pushHeaders.add(request.headers['x-live-sync-features']);
        pushBodies.add(request.body);
        final delta = missingBase;
        missingBase = null;
        final callback = onPush;
        onPush = null;
        await callback?.call();
        if (pushStatus != 200) {
          return http.Response(
            '{"error":"library_replaced"}',
            pushStatus,
            headers: {'retry-after': ?pushRetryAfter},
          );
        }
        final body = jsonDecode(request.body);
        final mutations = <Map<String, dynamic>>[
          for (final group in body['groups'])
            for (final change in group['changes'])
              {...Map<String, dynamic>.from(change), 'entity': group['entity']},
        ];
        sent.addAll(mutations);
        return http.Response(
          jsonEncode({
            'id': body['id'],
            'sequence': body['sequence'],
            'states': [?delta],
            'acks': [
              for (final m in mutations)
                {'id': m['id'], 'status': 'accepted', 'revision': '1'},
            ],
            'next_cursor': ?receiptCursor,
          }),
          200,
        );
      }),
    );
    container = ProviderContainer(
      overrides: [
        if (selection != null)
          liveSyncSettingsFileProviderGlitch.overrideWithValue(selection),
        liveSyncStoreProviderGlitch.overrideWithValue(
          LiveSyncStoreGlitch(
            read: () async => jsonEncode({'server': server, 'session': data}),
            write: (_) async {},
            readMode: () async => true,
            writeMode: (_) async {},
          ),
        ),
        liveSyncApiProviderGlitch.overrideWithValue(api),
        if (poll != null)
          liveSyncRuntimeProviderGlitch.overrideWith(
            () => LiveSyncRuntimeGlitch(poll: poll!),
          ),
      ],
    );
    addTearDown(() async {
      readingSessionActiveGlitch = false;
      container.dispose();
      for (final socket in sockets) {
        await socket.close();
      }
      await listener.close(force: true);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      LiveSyncJournalGlitch.active.remove(db);
      await db.close(deleteFromDisk: true);
      directory.deleteSync(recursive: true);
    });
    await container.read(liveSyncAccountProviderGlitch.notifier).ready;
    container.read(liveSyncRuntimeProviderGlitch);
    await waitFor(() => pulls > 0 && status.connected);
    await settle();
  }

  Future<void> waitFor(
    bool Function() done, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (!done() && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(
      done(),
      true,
      reason:
          'pushes=$pushes pulls=$pulls sockets=${sockets.length} error=${status.error}',
    );
  }

  Future<void> settle() async {
    await waitFor(() => !status.busy);
    await Future<void>.delayed(const Duration(milliseconds: 950));
    await waitFor(() => !status.busy);
  }

  Future<void> event(String cursor) async {
    sockets.last.add(jsonEncode({'type': 'changed', 'cursor': cursor}));
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }

  void edit() {
    work.favorite = !work.favorite!;
    db.writeTxnSync(() {
      db.mangas.putSync(work);
      journal.captureSync(work);
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PackageInfo.setMockInitialValues(
    appName: 'Mangayomi Glitch',
    packageName: 'me.espr.mangayomi',
    version: '1.2.3',
    buildNumber: '45',
    buildSignature: '',
  );

  test('multipage progress pull accepts full chapter on second page', () async {
    final h = LiveSyncTrafficHarnessGlitch()..liveData = true;
    await h.start('multipage_full');
    final entity = {
      'kind': 'chapter',
      'source_key': jsonEncode(['dart', 'https://example.com/repo', '1', 'ko']),
      'work_url': '/work',
      'url': '/chapter',
    };
    final local = 'chapter/${h.chapter.id}';
    final base = <String, dynamic>{
      'id': 'remote-chapter',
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
    h.db.writeTxnSync(() {
      final apply = LiveSyncApplyGlitch(h.journal);
      apply.map(entity, local);
      apply.remember(h.chapter);
      h.journal.records.putAllSync([
        h.journal.row('server', local, base),
        h.journal.row('remote', local, base),
        h.journal.row('control', 'cursor', '1'),
      ]);
    });
    final before = h.pullHeaders.length;
    h.pullPages.addAll([
      {'changes': [], 'next_cursor': '1100', 'has_more': true},
      {
        'changes': [
          {
            ...base,
            'revision': '1101',
            'fields': {
              'bookmark': {'revision': '2', 'value': true},
              'progress': {
                'revision': '1101',
                'value': {'kind': 'page', 'position': 17, 'total': 40},
              },
            },
          },
        ],
        'next_cursor': '1101',
        'has_more': false,
      },
    ]);
    h.revision = 1101;
    h.runtime.wake(immediate: true);
    await h.waitFor(() => h.pullPages.isEmpty);
    await h.settle();
    expect(h.pullCursors.skip(before).take(2), ['1', '1100']);
    expect(h.pullHeaders[before], contains('progress_delta_v1'));
    expect(h.pullHeaders[before + 1] ?? '', isNot(contains('delta_v1')));
    final saved = h.db.chapters.getSync(h.chapter.id!)!;
    expect(saved.isBookmarked, true);
    expect(saved.lastPageRead, '17');
    expect(h.cursor, '1101');
    final server = jsonDecode(h.journal.getSync('server', local)!.data);
    expect(server['fields']['bookmark']['value'], true);
    expect(server['fields']['progress']['value']['position'], 17);
  });

  test(
    'field delta activation drains all pages before push and survives rollback',
    () async {
      final h = LiveSyncTrafficHarnessGlitch()
        ..liveData = true
        ..fieldData = true
        ..pendingEdit = true;
      h.pullPages.addAll([
        for (var i = 1; i <= 12; i++)
          {'changes': [], 'next_cursor': '$i', 'has_more': i < 12},
      ]);
      h.revision = 12;
      await h.start('field_activation');
      await h.waitFor(() => h.pullPages.isEmpty);
      await h.settle();
      expect(h.pushes, greaterThan(0));
      expect(
        h.paths.where((path) => path == 'pull' || path == 'push').take(12),
        everyElement('pull'),
      );
      expect(
        h.pullHeaders
            .take(12)
            .every((header) => !(header ?? '').contains('delta_v1')),
        true,
      );
      expect(h.journal.getSync('control', 'field_delta_ready')?.data, 'true');
      expect(h.journal.getSync('control', 'delta_drain')?.data, 'false');
      h.runtime.wake(immediate: true);
      await h.settle();
      expect(h.pullHeaders.last, contains('field_delta_v1'));
      h.fieldData = false;
      await h.container
          .read(liveSyncAccountProviderGlitch.notifier)
          .negotiate(refresh: true);
      h.runtime.wake(immediate: true);
      await h.settle();
      expect(h.journal.getSync('control', 'field_delta_ready'), isNull);
      h.fieldData = true;
      await h.container
          .read(liveSyncAccountProviderGlitch.notifier)
          .negotiate(refresh: true);
      final before = h.pullHeaders.length;
      h.runtime.wake(immediate: true);
      await h.settle();
      expect(h.pullHeaders[before] ?? '', isNot(contains('delta_v1')));
      expect(h.journal.getSync('control', 'field_delta_ready')?.data, 'true');
    },
  );

  test(
    'persisted partial drain disables deltas after runtime restart',
    () async {
      final h = LiveSyncTrafficHarnessGlitch()
        ..liveData = true
        ..fieldData = true;
      await h.start('field_restart');
      h.db.writeTxnSync(() {
        h.journal.records.putAllSync([
          h.journal.row('control', 'field_delta_ready', false),
          h.journal.row('control', 'delta_drain', true),
        ]);
      });
      final before = h.pullHeaders.length;
      h.container.invalidate(liveSyncRuntimeProviderGlitch);
      h.container.read(liveSyncRuntimeProviderGlitch);
      await h.waitFor(() => h.pullHeaders.length > before);
      await h.settle();
      expect(h.pullHeaders[before] ?? '', isNot(contains('delta_v1')));
      expect(h.journal.getSync('control', 'field_delta_ready')?.data, 'true');
    },
  );

  test('legacy pulls finish before settings selection is ready', () async {
    final h = LiveSyncTrafficHarnessGlitch();
    final selection = Completer<File>();
    await h.start('legacy', selection: selection.future);
    expect(h.pushes, 0);
    selection.complete(
      File('${h.directory.path}/glitch_live_sync_settings.json'),
    );
    await h.container.read(liveSyncSettingsProviderGlitch.future);
    h.runtime.wake(immediate: true);
    await h.settle();
    expect(
      h.sent.map((change) => change['field']),
      unorderedEquals([
        'preference.sni_fragmentation',
        'preference.ignore_certificate_errors',
      ]),
    );
  });

  for (final fields in [false, true]) {
    test(
      'direct changes require continuity and recover with the unchanged cursor fields=$fields',
      () async {
        final h = LiveSyncTrafficHarnessGlitch()
          ..liveData = true
          ..fieldData = fields;
        await h.start('frames_$fields');
        h.runtime.wake(immediate: true);
        await h.settle();
        if (fields) expect(h.upgrade, contains('field_delta_v1'));
        expect(h.upgrade, contains('ws_changes_v1'));
        expect(h.pullHeaders.last, contains('progress_delta_v1'));
        final before = h.pulls;
        final state = {
          'id': 'category-peer',
          'entity': {'kind': 'category', 'url': 'peer-category'},
          'generation': '1',
          'read_generation': '1',
          'revision': '1',
          'lifecycle_revision': '1',
          'deleted': false,
          'fields': {
            'metadata': {
              'value': {'item_type': 'manga', 'name': 'direct'},
            },
          },
        };
        void frame(
          String from,
          String cursor, {
          String epoch = 'epoch',
          Object? item,
        }) {
          h.sockets.last.add(
            jsonEncode({
              'type': 'changed',
              'from_cursor': from,
              'cursor': cursor,
              'library_epoch': epoch,
              'changes': [item ?? state],
            }),
          );
        }

        final start = h.cursor;
        frame(start, 'direct');
        await h.waitFor(() => h.cursor == 'direct' && !h.status.busy);
        expect(h.db.categorys.where().findAllSync().single.name, 'direct');
        frame(start, 'direct');
        await h.settle();
        expect(h.pulls, before);
        if (fields) {
          frame(
            h.cursor,
            'field-direct',
            item: {
              ...state,
              'delta': true,
              'revision': '2',
              'read_generation': '2',
              'fields': {
                'metadata': {
                  'revision': '2',
                  'value': {'item_type': 'manga', 'name': 'field delta'},
                },
              },
            },
          );
          await h.waitFor(() => h.cursor == 'field-direct' && !h.status.busy);
          expect(
            h.db.categorys.where().findAllSync().single.name,
            'field delta',
          );
          expect(h.pulls, before);
        }
        final directCursor = h.cursor;
        frame(start, 'gap');
        await h.waitFor(() => h.pulls == before + 1 && !h.status.busy);
        expect(h.pullCursors.last, directCursor);
        frame(h.cursor, 'wrong-epoch', epoch: 'other');
        await h.waitFor(() => h.pulls == before + 2 && !h.status.busy);
        final saved = h.cursor;
        final wire = jsonDecode(
          File('test/glitch/services/live_sync/performance_vectors_glitch.json')
              .readAsStringSync(),
        )[0]['wire'];
        h.missingBase = wire;
        frame(saved, 'no-base', item: wire);
        await h.waitFor(() => h.pulls == before + 4 && !h.status.busy);
        expect(h.pullCursors.reversed.take(2), [saved, saved]);
        expect(h.pullHeaders.last, 'lenient_identity');
        expect(h.cursor, isNot('no-base'));

        h.missingBase = wire;
        h.receiptCursor = 'retry';
        h.edit();
        h.runtime.wake(immediate: true);
        await h.waitFor(() => h.pushes == 2 && !h.status.busy);
        expect(h.pushBodies.first, h.pushBodies.last);
        expect(h.pushHeaders.first, contains('compact_receipt_v1'));
        if (fields) expect(h.pushHeaders.first, contains('field_delta_v1'));
        expect(h.pushHeaders.last, 'lenient_identity');
        expect(h.cursor, 'retry');
      },
    );
  }

  test(
    'push receipts and event cursors decide whether a pull follows',
    () async {
      final h = LiveSyncTrafficHarnessGlitch();
      await h.start('cursor');
      expect(h.upgrade, isNull);
      expect(h.pullHeaders.last, 'lenient_identity');
      expect(h.paths, isNot(contains('account')));
      expect(
        h.userAgents.whereType<String>(),
        everyElement(startsWith('mangayomi/1.2.3+45 Dart/')),
      );
      expect(h.userAgents.whereType<String>(), isNotEmpty);

      var before = h.pulls;
      await h.event(h.cursor);
      await h.settle();
      expect(
        h.pulls,
        before,
        reason: 'an event at the saved cursor needs no pull',
      );

      await h.event('elsewhere');
      await h.settle();
      expect(h.pulls, before + 1, reason: 'another cursor must be pulled');

      before = h.pulls;
      await h.event('');
      await h.settle();
      expect(h.pulls, before + 1, reason: 'an empty cursor keeps the old pull');

      before = h.pulls;
      var pushed = h.pushes;
      h.edit();
      await h.event(h.cursor);
      await h.settle();
      expect(
        h.pushes,
        pushed + 1,
        reason: 'pending work is pushed on any event',
      );
      expect(
        h.pulls,
        before + 1,
        reason: 'a receipt without next_cursor pulls',
      );

      before = h.pulls;
      pushed = h.pushes;
      h.receiptCursor = 'receipt-1';
      h.edit();
      h.runtime.wake(immediate: true);
      await h.waitFor(() => h.pushes == pushed + 1);
      await h.settle();
      expect(
        h.pulls,
        before,
        reason: 'a receipt with next_cursor replaces the pull',
      );
      expect(h.cursor, 'receipt-1');

      before = h.pulls;
      pushed = h.pushes;
      h.receiptCursor = 'receipt-2';
      h.onPush = () => h.event('peer');
      h.edit();
      h.runtime.wake(immediate: true);
      await h.waitFor(() => h.pushes == pushed + 1);
      await h.settle();
      expect(
        h.pulls,
        before + 1,
        reason: 'an event during the push still pulls',
      );

      final socket = h.sockets.single;
      h.runtime.didChangeAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(
        h.closed,
        isEmpty,
        reason: 'the socket outlives a short background',
      );
      expect(h.status.connected, true);
      h.runtime.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await h.settle();
      expect(
        h.sockets.single,
        same(socket),
        reason: 'no reconnect after resume',
      );
      expect(h.paths, isNot(contains('account')));
    },
  );

  test(
    'polling pauses while the websocket is connected and resumes without it',
    () async {
      final h = LiveSyncTrafficHarnessGlitch()
        ..poll = const Duration(seconds: 1);
      await h.start('poll');
      final before = h.pulls;
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(h.pulls, before, reason: 'no poll while connected');
      h.allowConnection = false;
      await h.sockets.single.close();
      await h.waitFor(() => !h.status.connected);
      final dropped = h.pulls;
      await h.waitFor(
        () => h.pulls > dropped,
        timeout: const Duration(seconds: 3),
      );
    },
  );

  test('incognito holds local changes until it ends', () async {
    final h = LiveSyncTrafficHarnessGlitch();
    await h.start('incognito');
    void incognito(bool on) => h.db.writeTxnSync(
      () => h.db.settings.putSync(Settings()..incognitoMode = on),
    );
    incognito(true);
    final before = h.pushes;
    h.edit();
    h.runtime.wake(immediate: true);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    await h.settle();
    expect(h.pushes, before);
    incognito(false);
    await h.waitFor(() => h.pushes == before + 1);
  });

  test(
    'dismissing unsynced rows removes only stored failures of this account',
    () async {
      final h = LiveSyncTrafficHarnessGlitch();
      await h.start('dismiss');
      final j = h.journal;
      late int excluded, outbox;
      h.db.writeTxnSync(() {
        excluded = j.records.putSync(
          j.row('excluded', 'work/1', {'reason': 'invalid_field'}),
        );
        outbox = j.records.putSync(j.row('outbox', 'work/2', {'id': 'e'}));
        j.records.putSync(j.row('control', 'library_replace_failure', {}));
      });
      await h.runtime.dismissUnsynced({excluded, outbox}, false);
      expect(j.records.getSync(excluded), isNull);
      expect(j.records.getSync(outbox), isNotNull);
      expect(j.getSync('control', 'library_replace_failure'), isNotNull);
      await h.runtime.dismissUnsynced({}, true);
      expect(j.getSync('control', 'library_replace_failure'), isNull);
      h.db.writeTxnSync(() => j.records.deleteSync(outbox));
    },
  );

  test('library_replaced while reading backs off instead of looping', () async {
    final h = LiveSyncTrafficHarnessGlitch();
    await h.start('replaced');
    readingSessionActiveGlitch = true;
    h.pushStatus = 409;
    h.edit();
    h.runtime.wake(immediate: true);
    await h.waitFor(() => h.pushes == 1);
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    expect(h.pushes, lessThanOrEqualTo(2), reason: 'exponential backoff');
    expect(h.status.error, 'library_replaced');
    h.pushRetryAfter = '30';
    final seen = h.pushes;
    await h.waitFor(() => h.pushes > seen, timeout: const Duration(seconds: 6));
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(h.pushes, seen + 1, reason: 'Retry-After on 409 is honoured');
    readingSessionActiveGlitch = false;
    await h.waitFor(
      () => h.pushes == seen + 2,
      timeout: const Duration(seconds: 3),
    );
  });

  test(
    'gzip covers replace-library uploads and Retry-After any status',
    () async {
      String? encoding;
      int? length;
      final api = LiveSyncApiGlitch(
        MockClient((request) async {
          encoding = request.headers['content-encoding'];
          length = request.bodyBytes.length;
          return http.Response(
            '{"error":"library_replaced"}',
            409,
            headers: {'retry-after': '7'},
          );
        }),
      );
      final body = {'action': 'upload', 'data': 'x' * 8192};
      final error = await api
          .request('https://sync.example', 'replace-library', body: body)
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(encoding, 'gzip');
      expect(length, lessThan(8192));
      expect(error, isA<LiveSyncErrorGlitch>());
      expect(
        (error as LiveSyncErrorGlitch).retryAfter,
        const Duration(seconds: 7),
      );
    },
  );
}
