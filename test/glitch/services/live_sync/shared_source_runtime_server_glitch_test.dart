import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/eval/mihon/source_glitch.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/protocol_v3_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';

const _shared = '8341594492961776810';
final _key = 'mihon-$_shared'.hashCode;

class _CountingClient extends http.BaseClient {
  final inner = http.Client();
  var pushes = 0;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request.url.path.endsWith('/push')) pushes++;
    return inner.send(request);
  }

  @override
  void close() => inner.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const server = String.fromEnvironment('LIVE_SYNC_TEST_URL');
  const report = String.fromEnvironment('LIVE_SYNC_TEST_REPORT');
  const only = String.fromEnvironment('LIVE_SYNC_TEST_CASE');

  for (final (peer, local) in [
    ('other', false),
    ('other', true),
    ('same', true),
    ('unknown', false),
  ]) {
    for (final mine in [ItemType.anime, ItemType.manga]) {
      final theirs = peer == 'other'
          ? (mine == ItemType.manga ? ItemType.anime : ItemType.manga)
          : mine;
      final name =
          '$peer media on the server, ${mine.name} written offline, '
          '${local ? 'device' : 'server'} wins';
      test(
        name,
        () async {
          final overrides = HttpOverrides.current;
          HttpOverrides.global = null;
          final client = _CountingClient(), plain = http.Client();
          final api = LiveSyncApiGlitch(client),
              other = LiveSyncApiGlitch(plain);
          final email =
              'runtime-${DateTime.now().microsecondsSinceEpoch}@example.com';
          const password = 'a sufficiently long test password';
          final root = Directory.systemTemp.createTempSync('live_media_run');
          final databases = <Isar>[];
          final sessions = <LiveSyncSessionGlitch>[];
          final journals = <LiveSyncJournalGlitch>[];
          final log = <String, dynamic>{'case': name};
          ProviderContainer? container;
          var live = false;
          addTearDown(() async {
            container?.dispose();
            if (sessions.isNotEmpty) {
              await other.request(
                server,
                'account',
                method: 'DELETE',
                token: sessions.first.accessToken,
                body: {'password': password},
              );
              log['account_deleted'] = true;
            }
            if (report.isNotEmpty) {
              File('$report/${name.replaceAll(RegExp('[ ,]+'), '-')}.json')
                  .writeAsStringSync(
                    const JsonEncoder.withIndent(' ').convert(log),
                  );
            }
            for (final db in databases) {
              LiveSyncJournalGlitch.active.remove(db);
              await db.close(deleteFromDisk: true);
            }
            root.deleteSync(recursive: true);
            client.close();
            plain.close();
            HttpOverrides.global = overrides;
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(
                  const MethodChannel('plugins.flutter.io/path_provider'),
                  null,
                );
          });
          await Isar.initializeIsarCore(download: true);
          await other.request(
            server,
            'register',
            body: {'email': email, 'password': password},
          );
          for (var i = 0; i < 2; i++) {
            final session = LiveSyncSessionGlitch(
              server,
              await other.request(
                server,
                'login',
                body: {
                  'email': email,
                  'password': password,
                  'device_name': 'runtime-$i',
                },
              ),
            );
            sessions.add(session);
            final directory = Directory('${root.path}/$i')..createSync();
            final db = await Isar.open(
              [
                LiveSyncRecordGlitchSchema,
                MangaSchema,
                ChapterSchema,
                CategorySchema,
                HistorySchema,
                DownloadSchema,
                SettingsSchema,
                SourceSchema,
                UpdateSchema,
                SyncChapterAliasGlitchSchema,
              ],
              name: 'run$i',
              directory: directory.path,
            );
            databases.add(db);
            journals.add(LiveSyncJournalGlitch(db, session.scope));
            db.writeTxnSync(() => db.settings.putSync(Settings()));
          }
          final theirDb = databases[0], db = databases[1];
          final theirJournal = journals[0], journal = journals[1];
          LiveSyncJournalGlitch.active[theirDb] = theirJournal;
          final first = await other.request(
            server,
            'snapshot',
            token: sessions[0].accessToken,
          );
          theirDb.writeTxnSync(
            () => theirJournal.records.putAllSync([
              theirJournal.row('control', 'cursor', first['cursor']),
              theirJournal.row(
                'control',
                'library_epoch',
                first['library_epoch'],
              ),
              theirJournal.row('control', 'sync_protocol', 3),
            ]),
          );

          Source install(
            Isar db,
            LiveSyncJournalGlitch journal,
            ItemType type,
          ) {
            final listing =
                Source(
                    id: _key,
                    name: 'MyReadingManga',
                    lang: 'ko',
                    baseUrl: 'https://myreadingmanga.info',
                    itemType: type,
                    repo: Repo(jsonUrl: 'https://both.example/index.json'),
                    version: '1.0',
                  )
                  ..sourceCodeLanguage = SourceCodeLanguage.mihon
                  ..isAdded = true;
            preserveMihonIdGlitch(listing, _shared);
            final source = localMihonListingGlitch(listing, db.sources.getSync);
            db.writeTxnSync(() {
              db.sources.putSync(source);
              LiveSyncApplyGlitch(journal).remember(source);
            });
            return source;
          }

          void add(
            Isar db,
            Source source,
            String name,
            String link,
            Map<String, String> chapters,
          ) => db.writeTxnSync(() {
            final manga = Manga(
              source: source.name,
              author: '',
              artist: '',
              genre: [],
              imageUrl: '',
              lang: 'ko',
              link: link,
              name: name,
              status: Status.unknown,
              description: '',
              sourceId: source.id,
              itemType: source.itemType,
              favorite: true,
              dateAdded: 1766275200000,
            );
            db.mangas.liveGlitch.putSync(manga);
            for (final entry in chapters.entries) {
              db.chapters.liveGlitch.putSync(
                Chapter(
                  mangaId: manga.id,
                  name: '$name ${entry.key}',
                  url: '$link${entry.key}',
                  lastPageRead: entry.value,
                ),
              );
            }
          });

          Future<List<Map<String, dynamic>>> held() async {
            final snapshot = await other.request(
              server,
              'snapshot',
              token: sessions[0].accessToken,
            );
            expect(snapshot['next_page'], '');
            return [
              for (final item in snapshot['items'] as List)
                if (['work', 'chapter'].contains(item['entity']['kind']))
                  liveSyncMapGlitch(item),
            ];
          }

          Object? field(Map<String, dynamic> state, String name) =>
              state['fields'][name]?['value'];
          List<Map<String, dynamic>> rows(String kind) => [
            for (final row
                in journal.records
                    .where()
                    .scopeKindEqualTo(journal.scope, kind)
                    .findAllSync())
              liveSyncMapGlitch(jsonDecode(row.data)),
          ];
          Map<String, dynamic> library(Isar db) => {
            for (final work in db.mangas.where().findAllSync())
              '${work.itemType.name} ${work.link} ${work.name}': {
                'favorite': work.favorite,
                for (final chapter
                    in db.chapters
                        .filter()
                        .mangaIdEqualTo(work.id)
                        .findAllSync())
                  chapter.url!: chapter.lastPageRead,
              },
          };
          Future<Map<String, dynamic>> record(String step) async {
            final states = await held();
            return log[step] = {
              'pushes': client.pushes,
              'server': {
                for (final state in states)
                  if (state['deleted'] != true)
                    '${state['entity']['kind']} ${state['entity']['work_url'] ?? ''}${state['entity']['url']}':
                        state['entity']['kind'] == 'work'
                        ? '${(field(state, 'metadata') as Map?)?['item_type']} ${(field(state, 'metadata') as Map?)?['name']}'
                        : (field(state, 'progress') as Map?)?['position'],
              },
              'device': library(db),
              'waiting': rows('outbox').length,
              'not_synced': [
                for (final kind in ['conflict', 'excluded'])
                  for (final row in rows(kind))
                    '${row['local']} ${row['reason']}',
              ],
            };
          }

          app.isar = db;
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(
                const MethodChannel('plugins.flutter.io/path_provider'),
                (_) async => '${root.path}/1',
              );
          Future<LiveSyncRuntimeGlitch> launch() async {
            container = ProviderContainer(
              overrides: [
                liveSyncStoreProviderGlitch.overrideWithValue(
                  LiveSyncStoreGlitch(
                    read: () async => jsonEncode({
                      'server': server,
                      'session': sessions[1].data,
                    }),
                    write: (_) async {},
                    readMode: () async => live,
                    writeMode: (value) async => live = value,
                  ),
                ),
                liveSyncApiProviderGlitch.overrideWithValue(api),
              ],
            );
            await container!.read(liveSyncAccountProviderGlitch.notifier).ready;
            return container!.read(liveSyncRuntimeProviderGlitch.notifier);
          }

          Future<void> settle() async {
            var quiet = 0;
            for (var poll = 0; poll < 1500 && quiet < 25; poll++) {
              final state = container!.read(liveSyncRuntimeProviderGlitch);
              quiet = !state.busy && rows('outbox').isEmpty ? quiet + 1 : 0;
              await Future<void>.delayed(const Duration(milliseconds: 20));
            }
            expect(quiet, 25, reason: 'the runtime did not go quiet');
          }

          var runtime = await launch();
          await runtime.start(replace: false, preferLocal: false);
          expect(
            runtime.initialized,
            true,
            reason: container!.read(liveSyncRuntimeProviderGlitch).error,
          );
          await settle();
          if (local) {
            await runtime.chooseConflictPolicy(true);
            await settle();
          }
          expect(runtime.conflictPolicy, local ? 'local' : 'server');
          container!.dispose();
          container = null;
          LiveSyncJournalGlitch.active[db] = journal;

          final own = install(db, journal, mine);
          install(
            db,
            journal,
            mine == ItemType.manga ? ItemType.anime : ItemType.manga,
          );
          add(db, own, '내 작품', '/same/1/', {'c1': '5', 'c2': '1'});
          add(db, own, '다른 작품', '/normal/1/', {'c1': '2'});
          final before = library(db), waiting = rows('outbox').length;
          expect(waiting, greaterThan(0));

          final theirSource = install(theirDb, theirJournal, theirs);
          add(theirDb, theirSource, '서버 작품', '/same/1/', {'c1': '7'});
          Future<void> push() async {
            final sender = LiveSyncOutboxGlitch(
              theirJournal,
              (body) => other.request(
                server,
                'push',
                token: sessions[0].accessToken,
                body: body,
              ),
              protocol: 3,
            );
            for (var count = 0; count < 30; count++) {
              if (!await sender.push()) return;
            }
            fail('outbox did not drain');
          }

          await push();
          Future<void> rewrite(String? type) async {
            final work = (await held()).singleWhere(
              (state) =>
                  state['entity']['kind'] == 'work' &&
                  state['entity']['url'] == '/same/1/',
            );
            final sent = await other.request(
              server,
              'push',
              token: sessions[0].accessToken,
              body: theirDb.writeTxnSync(
                () => liveSyncBatchV3Glitch(theirJournal, [
                  {
                    'id': liveSyncIDGlitch(),
                    'entity': work['entity'],
                    'generation': work['generation'],
                    'field': 'metadata',
                    'base_revision': work['fields']['metadata']['revision'],
                    'operation': 'set',
                    'value':
                        {
                          ...field(work, 'metadata') as Map,
                          'name': '서버 작품',
                          'item_type': ?type,
                        }..removeWhere(
                          (key, _) => type == null && key == 'item_type',
                        ),
                  },
                ]),
              ),
            );
            log['write $type'] = '${sent['acks'][0]['status']}';
          }

          if (peer == 'unknown') await rewrite(null);
          final start = await record('1 written offline, before the restart');
          expect(start['waiting'], waiting);
          expect(start['device'], before);
          final serverBefore = Map<String, dynamic>.from(
            start['server'] as Map,
          );

          live = true;
          runtime = await launch();
          await settle();
          final after = await record('2 after the restart');
          final states = after['server'] as Map<String, dynamic>;
          expect(states['work /normal/1/'], '${mine.name} 다른 작품');
          expect(states['chapter /normal/1//normal/1/c1'], 2);
          final sent = client.pushes;
          for (var i = 0; i < 3; i++) {
            runtime.wake(immediate: true);
            await Future<void>.delayed(const Duration(milliseconds: 700));
          }
          await settle();
          expect(client.pushes, sent);
          container!.dispose();
          container = null;
          runtime = await launch();
          await settle();
          final again = await record('3 after a second restart');
          expect(client.pushes, sent);
          expect(again['server'], after['server']);
          expect(again['device'], after['device']);
          expect(again['waiting'], 0);
          container!.dispose();
          container = null;

          final mineKey = '${mine.name} /same/1/ 내 작품';
          final device = after['device'] as Map<String, dynamic>;
          if (peer == 'other') {
            expect(states, {
              ...serverBefore,
              'work /normal/1/': '${mine.name} 다른 작품',
              'chapter /normal/1//normal/1/c1': 2,
            });
            expect(device[mineKey], before[mineKey]);
            expect(device['${theirs.name} /same/1/ 서버 작품'], {
              'favorite': true,
              '/same/1/c1': '7',
            });
            expect(
              (after['not_synced'] as List).map(
                (row) => '$row'.split(' ').last,
              ),
              everyElement(anyOf('identity_conflict', 'media_mismatch')),
            );
          } else if (peer == 'same') {
            expect(states['work /same/1/'], '${mine.name} 내 작품');
            expect(states['chapter /same/1//same/1/c1'], 5);
            expect(states['chapter /same/1//same/1/c2'], 1);
            expect(device, before);
            expect(after['not_synced'], isEmpty);
          } else if ('${serverBefore['work /same/1/']}'.startsWith('null ')) {
            expect(states, {
              ...serverBefore,
              'work /normal/1/': '${mine.name} 다른 작품',
              'chapter /normal/1//normal/1/c1': 2,
            });
            expect(device.keys.where((key) => key.contains('/same/1/')), [
              '${mine.name} /same/1/ 서버 작품',
            ]);
            expect(device['${mine.name} /same/1/ 서버 작품']['/same/1/c2'], '1');
            expect(after['not_synced'], isNotEmpty);
            expect(
              (after['not_synced'] as List).map(
                (row) => '$row'.split(' ').last,
              ),
              everyElement('media_unknown'),
            );
            await rewrite(mine.name);
            runtime = await launch();
            await settle();
            final known = client.pushes;
            for (var i = 0; i < 3; i++) {
              runtime.wake(immediate: true);
              await Future<void>.delayed(const Duration(milliseconds: 700));
            }
            await settle();
            final last = await record('4 after the server names the kind');
            expect(client.pushes, known);
            expect((last['server'] as Map)['chapter /same/1//same/1/c2'], 1);
            expect(last['not_synced'], isEmpty);
            expect(last['waiting'], 0);
            expect(
              (last['device']
                  as Map)['${mine.name} /same/1/ 서버 작품']['/same/1/c2'],
              '1',
            );
            container!.dispose();
            container = null;
          }
        },
        skip: server.isEmpty || (only.isNotEmpty && !name.contains(only)),
        timeout: const Timeout(Duration(minutes: 3)),
      );
    }
  }
}
