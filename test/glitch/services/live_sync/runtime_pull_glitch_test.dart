import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';

import 'isolated_settings_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('push acknowledgements coalesce without losing concurrent work', () async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    await Isar.initializeIsarCore(download: true);
    final directory = Directory.systemTemp.createTempSync('live_pull');
    isolateSyncSettingsGlitch(directory);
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
      name: 'pull',
    );
    app.isar = db;
    final listener = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final sockets = <WebSocket>[];
    var allowConnection = true;
    listener.listen((request) async {
      if (!allowConnection) {
        request.response.statusCode = 503;
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      sockets.add(socket);
      socket.listen((_) {});
      socket.add('{"type":"ready","cursor":""}');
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
        journal.row('control', 'cursor', '0'),
        journal.row('control', 'conflict_policy', 'server'),
        journal.row('control', 'catalog_repaired', 2),
        journal.row('control', 'ghost_chapters_repaired', true),
      ]);
    });
    var pushes = 0, pulls = 0, revision = 0, pages = 0;
    var remoteName = '';
    final cursors = <String>[];
    Future<void> Function()? onPush, onPull;
    final api = LiveSyncApiGlitch(
      MockClient((request) async {
        final path = request.url.path.split('/').last;
        if (path == 'account') {
          return http.Response('{}', 200);
        }
        if (path == 'info') {
          return http.Response(
            '{"protocol":3,"capabilities":["sync_v3","accounts"]}',
            200,
          );
        }
        if (path == 'pull') {
          pulls++;
          cursors.add(jsonDecode(request.body)['cursor'] as String);
          final next = (++revision).toString();
          final changes = [
            if (remoteName.isNotEmpty)
              {
                'id': 'category-peer',
                'entity': {'kind': 'category', 'url': 'peer-category'},
                'generation': '1',
                'read_generation': '1',
                'revision': next,
                'deleted': false,
                'fields': {
                  'metadata': {
                    'value': {'item_type': 'manga', 'name': remoteName},
                  },
                },
              },
          ];
          final callback = onPull;
          onPull = null;
          await callback?.call();
          return http.Response(
            jsonEncode({
              'changes': changes,
              'next_cursor': next,
              'has_more': pages-- > 0,
            }),
            200,
          );
        }
        expect(path, 'push');
        pushes++;
        final callback = onPush;
        onPush = null;
        await callback?.call();
        final body = jsonDecode(request.body);
        return http.Response(
          jsonEncode({
            'id': body['id'],
            'sequence': body['sequence'],
            'states': [],
            'acks': [
              for (final group in body['groups'])
                for (final change in group['changes'])
                  {'id': change['id'], 'status': 'accepted', 'revision': '1'},
            ],
          }),
          200,
        );
      }),
    );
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
        liveSyncApiProviderGlitch.overrideWithValue(api),
      ],
    );
    addTearDown(() async {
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
    Future<void> waitFor(bool Function() done) async {
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (!done() && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(
        done(),
        true,
        reason:
            'pushes=$pushes pulls=$pulls sockets=${sockets.length} error=${container.read(liveSyncRuntimeProviderGlitch).error}',
      );
    }

    Future<void> settle() async {
      await waitFor(() => !container.read(liveSyncRuntimeProviderGlitch).busy);
      await Future<void>.delayed(const Duration(milliseconds: 950));
      await waitFor(() => !container.read(liveSyncRuntimeProviderGlitch).busy);
    }

    Future<void> event() async {
      sockets.last.add('{"type":"changed","cursor":""}');
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }

    void edit() {
      work.favorite = !work.favorite!;
      db.writeTxnSync(() {
        db.mangas.putSync(work);
        journal.captureSync(work);
      });
    }

    await container.read(liveSyncAccountProviderGlitch.notifier).ready;
    final runtime = container.read(liveSyncRuntimeProviderGlitch.notifier);
    await waitFor(
      () =>
          pulls > 0 && container.read(liveSyncRuntimeProviderGlitch).connected,
    );
    await settle();
    var before = pulls;
    edit();
    runtime.wake(immediate: true);
    await waitFor(() => pushes == 1);
    await settle();
    expect(
      pulls - before,
      1,
      reason: 'ack deletion must not schedule an empty pull',
    );

    before = pulls;
    onPush = event;
    edit();
    runtime.wake(immediate: true);
    await waitFor(() => pushes == 2);
    await settle();
    expect(
      pulls - before,
      1,
      reason: 'event before push response is covered by the following pull',
    );

    before = pulls;
    onPull = () async {
      remoteName = 'changed during pull';
      await event();
      await event();
    };
    runtime.wake(immediate: true);
    await settle();
    expect(
      pulls - before,
      2,
      reason: 'an event during pull may follow its database snapshot',
    );
    expect(db.categorys.where().findAllSync().single.name, remoteName);
    before = pulls;
    remoteName = 'changed after pull';
    await event();
    await settle();
    expect(
      pulls - before,
      1,
      reason: 'a late event must still fetch other-device changes',
    );
    expect(db.categorys.where().findAllSync().single.name, remoteName);

    before = pulls;
    pages = 11;
    runtime.wake(immediate: true);
    await settle();
    expect(
      pulls - before,
      12,
      reason: 'has_more survives the ten-page pump limit',
    );
    expect(cursors, [for (var i = 0; i < cursors.length; i++) '$i']);
    expect(jsonDecode(journal.getSync('control', 'cursor')!.data), '$revision');

    before = pushes;
    onPull = () async {
      edit();
      await Future<void>.delayed(Duration.zero);
    };
    runtime.wake(immediate: true);
    await settle();
    expect(
      pushes - before,
      1,
      reason: 'local edits during pull remain pending and are pushed',
    );
    expect(
      journal.records
          .where()
          .scopeKindEqualTo(journal.scope, 'outbox')
          .countSync(),
      0,
    );

    allowConnection = false;
    await sockets.last.close();
    await waitFor(
      () => !container.read(liveSyncRuntimeProviderGlitch).connected,
    );
    before = pulls;
    edit();
    runtime.wake(immediate: true);
    await settle();
    expect(pulls, greaterThan(before), reason: 'disconnected push still pulls');
    allowConnection = true;
    await waitFor(
      () => container.read(liveSyncRuntimeProviderGlitch).connected,
    );
    await settle();
    before = pulls;
    runtime.wake(immediate: true);
    await settle();
    expect(
      pulls - before,
      1,
      reason: 'manual sync still pulls with a connected socket',
    );
  });
}
