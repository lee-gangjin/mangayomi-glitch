import 'dart:convert';
import 'dart:io';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const server = String.fromEnvironment('LIVE_SYNC_TEST_URL');
  const report = String.fromEnvironment('LIVE_SYNC_TEST_REPORT');

  for (final both in [false, true]) {
    for (final first in [ItemType.manga, ItemType.anime]) {
      final second = first == ItemType.manga ? ItemType.anime : ItemType.manga;
      test('one address on both media, ${both ? 'one key' : 'two keys'}, '
          '${first.name} first', () async {
        final overrides = HttpOverrides.current;
        HttpOverrides.global = null;
        final client = http.Client();
        final api = LiveSyncApiGlitch(client);
        final email =
            'media-${DateTime.now().microsecondsSinceEpoch}@example.com';
        const password = 'a sufficiently long test password';
        final directory = Directory.systemTemp.createTempSync('live_media');
        final databases = <Isar>[];
        final sessions = <LiveSyncSessionGlitch>[];
        final journals = <LiveSyncJournalGlitch>[];
        final log = <String, dynamic>{
          'case': '${both ? 'one-key' : 'two-keys'}-${first.name}-first',
        };
        addTearDown(() async {
          if (sessions.isNotEmpty) {
            await api.request(
              server,
              'account',
              method: 'DELETE',
              token: sessions.first.accessToken,
              body: {'password': password},
            );
            log['account_deleted'] = true;
          }
          if (report.isNotEmpty) {
            File(
              '$report/${log['case']}.json',
            ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(log));
          }
          for (final db in databases) {
            LiveSyncJournalGlitch.active.remove(db);
            await db.close(deleteFromDisk: true);
          }
          directory.deleteSync(recursive: true);
          client.close();
          HttpOverrides.global = overrides;
        });
        await Isar.initializeIsarCore(download: true);
        await api.request(
          server,
          'register',
          body: {'email': email, 'password': password},
        );
        for (var i = 0; i < 3; i++) {
          final session = LiveSyncSessionGlitch(
            server,
            await api.request(
              server,
              'login',
              body: {
                'email': email,
                'password': password,
                'device_name': 'media-$i',
              },
            ),
          );
          sessions.add(session);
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
            name: 'media$i',
            directory: directory.path,
          );
          databases.add(db);
          final journal = LiveSyncJournalGlitch(db, session.scope);
          journals.add(journal);
          LiveSyncJournalGlitch.active[db] = journal;
          final snapshot = await api.request(
            server,
            'snapshot',
            token: session.accessToken,
          );
          db.writeTxnSync(() {
            db.settings.putSync(Settings());
            journal.records.putAllSync([
              journal.row('control', 'cursor', snapshot['cursor']),
              journal.row(
                'control',
                'library_epoch',
                snapshot['library_epoch'],
              ),
              journal.row('control', 'sync_protocol', 3),
            ]);
          });
        }

        var requests = 0;
        Future<Map<String, dynamic>> send(int i, Map<String, dynamic> body) {
          requests++;
          return api.request(
            server,
            'push',
            token: sessions[i].accessToken,
            body: body,
          );
        }

        Future<void> push(int i) async {
          app.isar = databases[i];
          final sender = LiveSyncOutboxGlitch(
            journals[i],
            (body) => send(i, body),
            protocol: 3,
          );
          for (var count = 0; count < 30; count++) {
            if (!await sender.push()) return;
          }
          fail('outbox did not drain');
        }

        Future<void> pull(int i) async {
          final journal = journals[i], db = databases[i];
          app.isar = db;
          final apply = LiveSyncApplyGlitch(journal);
          var more = true;
          while (more) {
            final response = await api.request(
              server,
              'pull',
              body: {
                'cursor': jsonDecode(
                  journal.getSync('control', 'cursor')!.data,
                ),
                'library_epoch': jsonDecode(
                  journal.getSync('control', 'library_epoch')!.data,
                ),
              },
              token: sessions[i].accessToken,
            );
            db.writeTxnSync(() {
              for (final value in response['changes'] as List) {
                apply.stage(liveSyncMapGlitch(value));
              }
              journal.records.putSync(
                journal.row('control', 'cursor', response['next_cursor']),
              );
            });
            more = response['has_more'] == true;
          }
          for (final kind in ['work', 'chapter']) {
            db.writeTxnSync(() {
              for (final row
                  in journal.records
                      .where()
                      .scopeKindEqualTo(journal.scope, 'apply')
                      .findAllSync()) {
                final state = liveSyncMapGlitch(jsonDecode(row.data));
                if (state['entity']['kind'] == kind &&
                    apply.apply(state, reading: false)) {
                  journal.records.deleteSync(row.id);
                }
              }
            });
          }
        }

        Future<List<Map<String, dynamic>>> held(String kind) async {
          final snapshot = await api.request(
            server,
            'snapshot',
            token: sessions[0].accessToken,
          );
          expect(snapshot['next_page'], '');
          return [
            for (final item in snapshot['items'] as List)
              if (item['entity']['kind'] == kind) liveSyncMapGlitch(item),
          ];
        }

        Object? value(Map<String, dynamic> state, String field) =>
            state['fields'][field]?['value'];
        Future<void> record(String step) async {
          final works = await held('work'), chapters = await held('chapter');
          log[step] = {
            'requests': requests,
            'server': [
              for (final state in [...works, ...chapters])
                {
                  'entity': state['entity'],
                  'deleted': state['deleted'],
                  'generation': state['generation'],
                  'item_type': (value(state, 'metadata') as Map?)?['item_type'],
                  'name': (value(state, 'metadata') as Map?)?['name'],
                  'favorite': value(state, 'favorite'),
                  'progress': value(state, 'progress'),
                },
            ],
            'devices': [
              for (final db in databases)
                [
                  for (final work in db.mangas.where().findAllSync())
                    {
                      'name': work.name,
                      'media': work.itemType.name,
                      'source': work.sourceId,
                      'favorite': work.favorite,
                      'chapters': {
                        for (final chapter
                            in db.chapters
                                .filter()
                                .mangaIdEqualTo(work.id)
                                .findAllSync())
                          chapter.url: chapter.lastPageRead,
                      },
                    },
                ],
            ],
            'parked': [
              for (final journal in journals)
                journal.records
                    .where()
                    .scopeKindEqualTo(journal.scope, 'conflict')
                    .countSync(),
            ],
          };
        }

        Source install(int i, ItemType type) {
          final db = databases[i];
          final listing =
              Source(
                  id: _key,
                  name: 'MyReadingManga',
                  lang: 'ko',
                  baseUrl: 'https://myreadingmanga.info',
                  itemType: type,
                  repo: Repo(
                    jsonUrl:
                        'https://${both ? 'both' : type.name}.example/index.json',
                  ),
                  version: '1.0',
                )
                ..sourceCodeLanguage = SourceCodeLanguage.mihon
                ..isAdded = true;
          preserveMihonIdGlitch(listing, _shared);
          final source = localMihonListingGlitch(listing, db.sources.getSync);
          db.writeTxnSync(() {
            db.sources.putSync(source);
            LiveSyncApplyGlitch(journals[i]).remember(source);
          });
          return source;
        }

        void add(int i, Source source, String name, String page) =>
            databases[i].writeTxnSync(() {
              final manga = Manga(
                source: source.name,
                author: '',
                artist: '',
                genre: [],
                imageUrl: '',
                lang: 'ko',
                link: '/same/1/',
                name: name,
                status: Status.unknown,
                description: '',
                sourceId: source.id,
                itemType: source.itemType,
                favorite: true,
                dateAdded: 1766275200000,
              );
              databases[i].mangas.liveGlitch.putSync(manga);
              databases[i].chapters.liveGlitch.putSync(
                Chapter(
                  mangaId: manga.id,
                  name: '$name 1화',
                  url: '/same/1/c1',
                  lastPageRead: page,
                ),
              );
            });
        Manga work(int i, ItemType type) => databases[i].mangas
            .filter()
            .itemTypeEqualTo(type)
            .findAllSync()
            .single;
        Chapter chapter(int i, ItemType type, [String url = '/same/1/c1']) =>
            databases[i].chapters
                .filter()
                .mangaIdEqualTo(work(i, type).id)
                .urlEqualTo(url)
                .findAllSync()
                .single;
        void read(int i, ItemType type, String page) =>
            databases[i].writeTxnSync(
              () => databases[i].chapters.liveGlitch.putSync(
                chapter(i, type)..lastPageRead = page,
              ),
            );
        void local(int i, ItemType type, String page, {bool kept = true}) {
          expect(work(i, type).favorite, kept, reason: 'device $i $type');
          expect(chapter(i, type).lastPageRead, page, reason: 'device $i');
        }

        Future<void> idle() async {
          final before = requests;
          for (var round = 0; round < 3; round++) {
            for (var i = 0; i < 3; i++) {
              await push(i);
              await pull(i);
            }
          }
          expect(requests, before);
          for (final journal in journals) {
            expect(
              journal.records
                  .where()
                  .scopeKindEqualTo(journal.scope, 'outbox')
                  .countSync(),
              0,
            );
          }
        }

        final own = install(0, first), other = install(0, second);
        expect(own.id, _key);
        expect(other.id, isNot(_key));
        add(0, own, '먼저', '7');
        add(0, other, '나중', '3');
        await push(0);
        await pull(0);
        await record('1 one device, two works');
        var works = await held('work'), chapters = await held('chapter');
        for (final state in works) {
          expect(jsonDecode(state['entity']['source_key'])[2], '$_key');
        }
        local(0, first, '7');
        local(0, second, '3');
        expect(databases[0].mangas.countSync(), 2);
        expect(work(0, second).name, '나중');
        expect(work(0, second).sourceId, other.id);

        if (!both) {
          expect(works, hasLength(2));
          expect(chapters, hasLength(2));
          expect(
            works
                .map((s) => (value(s, 'metadata') as Map)['item_type'])
                .toSet(),
            {'manga', 'anime'},
          );
          install(1, second);
          install(1, first);
          await pull(1);
          await pull(2);
          for (final i in [1, 2]) {
            expect(databases[i].mangas.countSync(), 2);
            local(i, first, '7');
            local(i, second, '3');
          }
          await record('2 reverse install and bare device pulled');

          read(0, first, '9');
          read(1, second, '8');
          databases[1].writeTxnSync(
            () => databases[1].mangas.liveGlitch.putSync(
              work(1, second)..favorite = false,
            ),
          );
          for (final entry in {0: first, 1: second}.entries) {
            databases[entry.key].writeTxnSync(
              () => databases[entry.key].chapters.liveGlitch.putSync(
                Chapter(
                  mangaId: work(entry.key, entry.value).id,
                  name: '2화',
                  url: '/same/1/c2',
                  lastPageRead: '${entry.key + 1}',
                ),
              ),
            );
          }
          await push(0);
          await push(1);
          for (var i = 0; i < 3; i++) {
            await pull(i);
          }
          await record('3 both devices edited at once');
          expect(await held('work'), hasLength(2));
          expect(await held('chapter'), hasLength(4));
          for (var i = 0; i < 3; i++) {
            expect(databases[i].mangas.countSync(), 2);
            expect(databases[i].chapters.countSync(), 4);
            local(i, first, '9');
            local(i, second, '8', kept: false);
            expect(chapter(i, first, '/same/1/c2').lastPageRead, '1');
            expect(chapter(i, second, '/same/1/c2').lastPageRead, '2');
          }

          databases[1].writeTxnSync(
            () =>
                databases[1].mangas.liveGlitch.deleteSync(work(1, second).id!),
          );
          await push(1);
          for (var i = 0; i < 3; i++) {
            await pull(i);
          }
          await record('4 one media deleted on one device');
          works = await held('work');
          expect(
            works
                .where((s) => s['deleted'] != true)
                .map((s) => (value(s, 'metadata') as Map)['item_type']),
            [first.name],
          );
          expect(databases[1].mangas.countSync(), 1);
          for (var i = 0; i < 3; i++) {
            expect(chapter(i, first, '/same/1/c2').lastPageRead, '1');
            local(i, first, '9');
          }
          await idle();
          await record('5 three idle rounds');
          expect(
            journals.map(
              (j) => j.records
                  .where()
                  .scopeKindEqualTo(j.scope, 'conflict')
                  .countSync(),
            ),
            everyElement(0),
          );
          return;
        }

        Map<String, dynamic> only(List<Map<String, dynamic>> states) =>
            states.single;
        Future<void> server0(String media, int position) async {
          final state = only(await held('work'));
          expect((value(state, 'metadata') as Map)['item_type'], media);
          expect(
            (value(only(await held('chapter')), 'progress') as Map)['position'],
            position,
          );
        }

        await server0(first.name, 7);
        expect(
          journals[0].records
              .where()
              .scopeKindEqualTo(journals[0].scope, 'conflict')
              .findAllSync()
              .map((row) => jsonDecode(row.data)['reason'])
              .toSet(),
          {'identity_conflict'},
        );

        final reversed = install(1, second);
        install(1, first);
        expect(reversed.id, _key);
        add(1, reversed, '다른 기기', '5');
        await push(1);
        await record('2 other device wrote the other media before pulling');
        await server0(first.name, 7);
        final rejected = [
          for (final row
              in journals[1].records
                  .where()
                  .scopeKindEqualTo(journals[1].scope, 'conflict')
                  .findAllSync())
            for (final entry
                in liveSyncMapGlitch(jsonDecode(row.data))['conflicts']
                        as List? ??
                    [])
              {
                ...liveSyncMapGlitch(entry['mutation']),
                'base_revision':
                    entry['ack']['state']['fields'][entry['mutation']['field']]?['revision'] ??
                    '0',
              },
        ];
        expect(rejected, isNotEmpty);
        var sent = requests;
        databases[1].writeTxnSync(() {
          for (final row
              in journals[1].records
                  .where()
                  .scopeKindEqualTo(journals[1].scope, 'conflict')
                  .findAllSync()) {
            final data = liveSyncMapGlitch(jsonDecode(row.data));
            final conflicts = data['conflicts'] as List?;
            if (conflicts == null) continue;
            final id = liveSyncIDGlitch();
            final retry = journals[1].row('outbox', data['local'] as String, {
              ...liveSyncMapGlitch(data['event']),
              'id': id,
              'basis': conflicts.first['ack']['state'],
              'mutations': [
                for (var i = 0; i < conflicts.length; i++)
                  {
                    ...liveSyncMapGlitch(conflicts[i]['mutation']),
                    'id': '$id-$i',
                    'base_revision':
                        conflicts[i]['ack']['state']['fields'][conflicts[i]['mutation']['field']]?['revision'] ??
                        '0',
                  },
              ],
            })..key = journals[1].recordKey('outbox', id);
            retry.sealed = true;
            journals[1].records.putSync(retry);
            journals[1].records.deleteSync(row.id);
          }
        });
        await push(1);
        expect(requests, sent);
        await server0(first.name, 7);
        await pull(1);
        await record('3 rebased resend stayed on the device, then pulled');
        expect(databases[1].mangas.countSync(), 2);
        expect(work(1, first).name, '먼저');
        local(1, first, '7');
        expect(work(1, second).name, '다른 기기');
        local(1, second, '5');
        read(1, second, '6');
        sent = requests;
        await push(1);
        expect(requests, sent);
        await server0(first.name, 7);

        final old = await send(
          2,
          databases[2].writeTxnSync(
            () => liveSyncBatchV3Glitch(journals[2], [
              for (var i = 0; i < rejected.length; i++)
                {...rejected[i], 'id': '${liveSyncIDGlitch()}-$i'}
                  ..remove('device_seq'),
            ]),
          ),
        );
        log['old client acks'] = [
          for (final ack in old['acks'] as List)
            '${ack['status']} ${ack['reason'] ?? ''}',
        ];
        if ((old['acks'] as List).every(
          (ack) => ack['reason'] == 'media_mismatch',
        )) {
          expect(
            (old['acks'] as List).map((ack) => ack['status']),
            everyElement('conflict'),
          );
          await server0(first.name, 7);
          for (var i = 0; i < 3; i++) {
            await pull(i);
          }
          await record('4 the server refused the older client');
          expect(work(0, first).name, '먼저');
          local(0, first, '7');
          expect(work(0, second).name, '나중');
          local(0, second, '3');
          expect(work(1, first).name, '먼저');
          local(1, first, '7');
          expect(work(1, second).name, '다른 기기');
          local(1, second, '6');
          expect(databases[2].mangas.countSync(), 1);
          local(2, first, '7');
          await idle();
          await record('5 three idle rounds');
          await server0(first.name, 7);
          return;
        }
        expect(
          (old['acks'] as List).map((ack) => ack['status']),
          contains('accepted'),
        );
        await server0(second.name, 7);
        await pull(0);
        await pull(1);
        await record(
          '4 an older client overwrote the key with the other media',
        );
        expect(databases[0].mangas.countSync(), 2);
        expect(work(0, first).name, '먼저');
        local(0, first, '7');
        expect(work(0, second).name, '다른 기기');
        expect(work(1, first).name, '먼저');
        local(1, first, '7');
        read(0, first, '9');
        sent = requests;
        await push(0);
        expect(requests, sent);
        await server0(second.name, 7);

        final state = only(await held('work'));
        final unknown = await send(
          2,
          databases[2].writeTxnSync(
            () => liveSyncBatchV3Glitch(journals[2], [
              {
                'id': liveSyncIDGlitch(),
                'entity': state['entity'],
                'generation': state['generation'],
                'field': 'metadata',
                'base_revision': state['fields']['metadata']['revision'],
                'operation': 'set',
                'value': {'name': '이름만'},
              },
            ]),
          ),
        );
        expect(unknown['acks'][0]['status'], 'accepted', reason: '$unknown');
        await pull(0);
        await pull(2);
        await record('5 metadata without a media type');
        expect(databases[0].mangas.countSync(), 2);
        expect(work(0, second).name, '이름만');
        expect(work(0, first).name, '먼저');
        local(0, first, '9');
        expect(databases[2].mangas.countSync(), 1);
        await idle();
        await record('6 three idle rounds');
        expect(value(only(await held('work')), 'metadata'), {'name': '이름만'});
        expect(
          (value(only(await held('chapter')), 'progress') as Map)['position'],
          7,
        );
      }, skip: server.isEmpty);
    }
  }
}
