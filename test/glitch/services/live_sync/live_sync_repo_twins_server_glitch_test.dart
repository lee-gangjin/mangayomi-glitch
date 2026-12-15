import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/protocol_v3_glitch.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const server = String.fromEnvironment('LIVE_SYNC_TEST_URL');
  const repos = [
    'https://p.example/index.json',
    'https://t.example/index.json',
  ];

  for (final old in [
    'https://a.example/index.json',
    'https://z.example/index.json',
  ]) {
    test(
      'devices of two repositories share one work beside a twin of $old',
      () async {
        final overrides = HttpOverrides.current;
        HttpOverrides.global = null;
        final client = http.Client();
        final api = LiveSyncApiGlitch(client);
        final email =
            'twins-${DateTime.now().microsecondsSinceEpoch}@example.com';
        const password = 'a sufficiently long test password';
        final directory = Directory.systemTemp.createTempSync('live_twins');
        final databases = <Isar>[];
        final sessions = <LiveSyncSessionGlitch>[];
        final journals = <LiveSyncJournalGlitch>[];
        addTearDown(() async {
          if (sessions.isNotEmpty) {
            await api.request(
              server,
              'account',
              method: 'DELETE',
              token: sessions.first.accessToken,
              body: {'password': password},
            );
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
                'device_name': 'twins-$i',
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
            name: 'twins$i',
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
            final source = Source(
              id: 1,
              name: 'source',
              lang: 'ko',
              repo: Repo(jsonUrl: i < 2 ? repos[i] : old),
            );
            db.sources.putSync(source);
            LiveSyncApplyGlitch(journal).remember(source);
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
        Future<Map<String, dynamic>> send(int i, Map<String, dynamic> body) =>
            api.request(
              server,
              'push',
              token: sessions[i].accessToken,
              body: body,
            );
        Future<void> push(int i) async {
          final sender = LiveSyncOutboxGlitch(
            journals[i],
            (body) => send(i, body),
            protocol: 3,
          );
          for (var count = 0; count < 30; count++) {
            if (!await sender.push()) {
              expect(
                journals[i].records
                    .where()
                    .scopeKindEqualTo(journals[i].scope, 'conflict')
                    .countSync(),
                0,
              );
              return;
            }
          }
          fail('outbox did not drain');
        }

        Future<void> pull(int i) async {
          final journal = journals[i], db = databases[i];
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

        Future<List<Map<String, dynamic>>> works() async {
          final snapshot = await api.request(
            server,
            'snapshot',
            token: sessions[0].accessToken,
          );
          expect(snapshot['next_page'], '');
          return [
            for (final item in snapshot['items'] as List)
              if (item['entity']['kind'] == 'work') liveSyncMapGlitch(item),
          ];
        }

        Manga work(int i) => databases[i].mangas.where().findAllSync().single;
        Chapter chapter(int i) =>
            databases[i].chapters.where().findAllSync().single;
        void add(int i, {required bool favorite}) =>
            databases[i].writeTxnSync(() {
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
              databases[i].mangas.liveGlitch.putSync(manga);
              databases[i].chapters.liveGlitch.putSync(
                Chapter(
                  mangaId: manga.id,
                  name: 'chapter',
                  url: '/chapter/1',
                  isRead: favorite,
                ),
              );
            });
        void favorite(int i, bool value) => databases[i].writeTxnSync(
          () =>
              databases[i].mangas.liveGlitch.putSync(work(i)..favorite = value),
        );

        add(0, favorite: true);
        await push(0);
        await pull(1);
        expect(work(1).favorite, true);
        expect(chapter(1).isRead, true);
        favorite(1, false);
        databases[1].writeTxnSync(
          () => databases[1].chapters.liveGlitch.putSync(
            chapter(1)..isBookmarked = true,
          ),
        );
        await push(1);
        await pull(0);
        expect(work(0).favorite, false);
        expect(chapter(0).isBookmarked, true);
        expect(await works(), hasLength(1));

        add(2, favorite: true);
        await push(2);
        expect(await works(), hasLength(2));
        await pull(0);
        await pull(1);
        final wins = old.compareTo(repos[0]) < 0;
        expect(work(0).favorite, wins);
        expect(work(1).favorite, wins);
        expect(databases[0].mangas.countSync(), 1);

        favorite(0, true);
        await push(0);
        await pull(1);
        favorite(1, false);
        await push(1);
        await pull(0);
        expect(work(0).favorite, false);
        final source = jsonEncode(['dart', wins ? old : repos[0], '1', 'ko']);
        final other = jsonEncode(['dart', wins ? repos[0] : old, '1', 'ko']);
        var states = await works();
        expect(
          states.singleWhere(
            (s) => s['entity']['source_key'] == source,
          )['fields']['favorite']['value'],
          false,
        );
        final twin = states.singleWhere(
          (s) => s['entity']['source_key'] == other,
        );
        final revived = await send(
          2,
          databases[2].writeTxnSync(
            () => liveSyncBatchV3Glitch(journals[2], [
              {
                'id': liveSyncIDGlitch(),
                'entity': twin['entity'],
                'generation': twin['generation'],
                'field': 'favorite',
                'base_revision': twin['fields']['favorite']['revision'],
                'operation': 'set',
                'value': true,
              },
            ]),
          ),
        );
        expect(revived['acks'][0]['status'], 'accepted', reason: '$revived');
        await pull(0);
        await pull(1);
        expect(work(0).favorite, false);
        expect(work(1).favorite, false);
        expect(databases[1].mangas.countSync(), 1);
        states = await works();
        expect(states, hasLength(2));
      },
      skip: server.isEmpty,
    );
  }
}
