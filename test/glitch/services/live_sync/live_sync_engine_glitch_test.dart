import 'package:mangayomi/glitch/services/live_sync/local_settings_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_options_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/providers/video_enhance_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/modules/novel/novel_reader_controller_provider.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/cleanup_glitch.dart';
import 'package:http/http.dart' as http;
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/glitch/services/live_sync/extension_preferences_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/unsynced_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/protocol_v3_glitch.dart';
import 'package:mangayomi/modules/manga/reader/providers/reader_controller_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/glitch/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:mangayomi/glitch/repositories/browse_identity_glitch.dart';

class _ProtocolClientGlitch extends http.BaseClient {
  final inner = http.Client();
  bool old = false;
  bool failRepairPull = false;
  final sentSettingFields = <String>[];
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is http.Request && request.url.path.endsWith('/push')) {
      final bytes = request.headers['Content-Encoding'] == 'gzip'
          ? gzip.decode(request.bodyBytes)
          : request.bodyBytes;
      final body = jsonDecode(utf8.decode(bytes));
      for (final group in body['groups'] as List) {
        if (group['entity']['kind'] == 'settings') {
          sentSettingFields.addAll(
            (group['changes'] as List).map((m) => m['field'] as String),
          );
        }
      }
    }
    if (old) request.headers.remove('X-Live-Sync-Features');
    if (failRepairPull && request.url.path.endsWith('/pull')) {
      failRepairPull = false;
      return http.StreamedResponse(
        Stream.value(utf8.encode('{"error":"unavailable"}')),
        503,
        headers: {'content-type': 'application/json'},
      );
    }
    final response = await inner.send(request);
    if (request.url.path.endsWith('/info') &&
        const int.fromEnvironment('LIVE_SYNC_TEST_PROTOCOL', defaultValue: 3) ==
            2) {
      final body = jsonDecode(
        await response.stream.bytesToString(),
      ) as Map<String, dynamic>;
      (body['capabilities'] as List).remove('sync_v3');
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(body))),
        response.statusCode,
        headers: {...response.headers}..remove('content-length'),
      );
    }
    return response;
  }

  @override
  void close() => inner.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const server = String.fromEnvironment('LIVE_SYNC_TEST_URL');
  const protocol = int.fromEnvironment(
    'LIVE_SYNC_TEST_PROTOCOL',
    defaultValue: 3,
  );
  const bulk = bool.fromEnvironment('LIVE_SYNC_LOAD');
  test(
    'two Isar clients against PostgreSQL: retry, conflicts, isolation, deletion',
    () async {
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final client = _ProtocolClientGlitch();
      final api = LiveSyncApiGlitch(client);
      final email = 'test-${DateTime.now().microsecondsSinceEpoch}@example.com';
      const password = 'a sufficiently long test password';
      final directories = <Directory>[];
      final databases = <Isar>[];
      final sessions = <LiveSyncSessionGlitch>[];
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
        for (final dir in directories) {
          dir.deleteSync(recursive: true);
        }
        client.close();
        HttpOverrides.global = overrides;
      });
      await Isar.initializeIsarCore(download: true);
      await api.request(
        server,
        'register',
        body: {'email': email, 'password': password},
      );
      final journals = <LiveSyncJournalGlitch>[];
      const schemas = [
        LiveSyncRecordGlitchSchema,
        MangaSchema,
        ChapterSchema,
        CategorySchema,
        HistorySchema,
        DownloadSchema,
        SettingsSchema,
        SourceSchema,
        SourcePreferenceSchema,
        SourcePreferenceStringValueSchema,
        UpdateSchema,
        SyncChapterAliasGlitchSchema,
      ];
      for (var i = 0; i < 2; i++) {
        final session = LiveSyncSessionGlitch(
          server,
          await api.request(
            server,
            'login',
            body: {
              'email': email,
              'password': password,
              'device_name': 'test-$i',
            },
          ),
        );
        sessions.add(session);
        final directory = Directory.systemTemp.createTempSync(
          'live_sync_client',
        );
        directories.add(directory);
        final db = await Isar.open(
          schemas,
          name: 'client$i',
          directory: directory.path,
        );
        databases.add(db);
        final journal = LiveSyncJournalGlitch(db, session.scope);
        journals.add(journal);
        LiveSyncJournalGlitch.active[db] = journal;
        db.writeTxnSync(() => db.settings.putSync(Settings()));
        db.writeTxnSync(
          () => db.sources.putSync(
            Source(
              id: 1,
              name: 'source',
              lang: 'ko',
              isAdded: true,
              sourceCode: 'test',
              repo: Repo(jsonUrl: 'https://example.com/repo/index.json'),
            ),
          ),
        );
      }
      if (protocol == 3) {
        for (var i = 0; i < journals.length; i++) {
          final snapshot = await api.request(
            server,
            'snapshot',
            protocol: 3,
            token: sessions[i].accessToken,
          );
          databases[i].writeTxnSync(
            () => journals[i].records.putAllSync([
              journals[i].row('control', 'cursor', snapshot['cursor']),
              journals[i].row(
                'control',
                'library_epoch',
                snapshot['library_epoch'],
              ),
              journals[i].row('control', 'sync_protocol', 3),
            ]),
          );
        }
      }
      Future<Map<String, dynamic>> send(int i, Map<String, dynamic> body) =>
          api.request(
            server,
            protocol == 3 ? 'push' : 'sync',
            protocol: protocol,
            token: sessions[i].accessToken,
            body: body.containsKey('mutations')
                ? databases[i].writeTxnSync(
                    () => liveSyncBatchV3Glitch(
                      journals[i],
                      (body['mutations'] as List).cast<Map<String, dynamic>>(),
                    ),
                  )
                : body,
          );
      final senders = [
        for (var i = 0; i < 2; i++)
          LiveSyncOutboxGlitch(
            journals[i],
            (body) => send(i, body),
            protocol: protocol,
          ),
      ];
      Future<void> push(int i) async {
        for (var count = 0; count < 30; count++) {
          if (!await senders[i].push()) return;
        }
        fail('outbox did not drain');
      }

      Future<void> pull(int i, {bool reading = false}) async {
        final journal = journals[i];
        final db = databases[i];
        final apply = LiveSyncApplyGlitch(journal);
        var more = true;
        while (more) {
          final cursor = journal.getSync('control', 'cursor');
          final response = await api.request(
            server,
            protocol == 3 ? 'pull' : 'sync',
            protocol: protocol,
            body: {
              'cursor': cursor == null ? '' : jsonDecode(cursor.data),
              if (protocol == 3 &&
                  journal.getSync('control', 'library_epoch') != null)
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
        for (final kind in ['category', 'work', 'chapter', 'settings']) {
          final rows = journal.records
              .where()
              .scopeKindEqualTo(journal.scope, 'apply')
              .findAllSync();
          db.writeTxnSync(() {
            for (final row in rows) {
              final state = liveSyncMapGlitch(jsonDecode(row.data));
              if (state['entity']['kind'] == kind &&
                  apply.apply(state, reading: reading)) {
                journal.records.deleteSync(row.id);
              }
            }
          });
        }
      }

      final a = databases[0], b = databases[1];
      final work = Manga(
        source: 'source',
        author: '',
        artist: '',
        genre: [],
        imageUrl: '',
        lang: 'ko',
        link: '/work/1',
        name: 'work',
        status: Status.ongoing,
        description: '',
        sourceId: 1,
        favorite: true,
      );
      final chapter = Chapter(
        mangaId: 1,
        name: 'chapter',
        url: '/chapter/1',
        lastPageRead: '3',
      );
      a.writeTxnSync(() {
        a.mangas.liveGlitch.putSync(work);
        chapter.mangaId = work.id;
        a.chapters.liveGlitch.putSync(chapter);
        chapter.manga.value = work;
        chapter.manga.saveSync();
      });
      var lost = true;
      String? original;
      final unreliable = LiveSyncOutboxGlitch(journals[0], (body) async {
        original ??= jsonEncode(body);
        expect(jsonEncode(body), original);
        final result = await send(0, body);
        if (lost) {
          lost = false;
          throw const LiveSyncErrorGlitch('network_error');
        }
        return result;
      }, protocol: protocol);
      await expectLater(unreliable.push(), throwsA(isA<LiveSyncErrorGlitch>()));
      a.writeTxnSync(() {
        chapter.lastPageRead = '4';
        a.chapters.liveGlitch.putSync(chapter);
      });
      expect(await unreliable.push(), true);
      await push(0);
      await pull(0);
      await pull(1);
      expect(b.mangas.countSync(), 1);
      expect(b.chapters.countSync(), 1);
      expect(b.mangas.where().findFirstSync()!.favorite, true);
      expect(b.chapters.where().findFirstSync()!.lastPageRead, '4');
      expect(b.chapters.where().findFirstSync()!.thumbnailUrl, isNull);
      expect(b.chapters.where().findFirstSync()!.description, isNull);
      a.writeTxnSync(() {
        chapter.thumbnailUrl = 'https://example.com/chapter.jpg';
        chapter.description = 'Chapter preview';
        a.chapters.liveGlitch.putSync(chapter);
      });
      await push(0);
      await pull(0);
      await pull(1);
      expect(
        b.chapters.where().findFirstSync()!.thumbnailUrl,
        'https://example.com/chapter.jpg',
      );
      expect(
        b.chapters.where().findFirstSync()!.description,
        'Chapter preview',
      );
      a.writeTxnSync(() {
        chapter.thumbnailUrl = '';
        chapter.description = '';
        a.chapters.liveGlitch.putSync(chapter);
      });
      await push(0);
      await pull(0);
      await pull(1);
      expect(b.chapters.where().findFirstSync()!.thumbnailUrl, isNull);
      expect(b.chapters.where().findFirstSync()!.description, isNull);
      expect(senders[0].pending(), isEmpty);
      expect(senders[1].pending(), isEmpty);
      if (protocol == 3) {
        final odd = Manga(
          source: 'source',
          author: '',
          artist: '',
          genre: [],
          imageUrl: '',
          lang: 'ko',
          link: 'manga/odd title',
          name: 'odd',
          status: Status.ongoing,
          description: '',
          sourceId: 1,
          favorite: true,
        );
        final oddChapter = Chapter(mangaId: 1, name: 'odd 1', url: 'ch%zz');
        a.writeTxnSync(() {
          a.mangas.liveGlitch.putSync(odd);
          oddChapter.mangaId = odd.id;
          a.chapters.liveGlitch.putSync(oddChapter);
        });
        await push(0);
        expect(
          liveSyncUnsyncedItemsGlitch(journals[0])
              .map((item) => (item.reason, item.retry))
              .toSet(),
          {('invalid_identity', false)},
        );
        await pull(1);
        expect(b.mangas.countSync(), 1);
        final info = await api.request(server, 'info', method: 'GET');
        expect(info['capabilities'], contains('lenient_identity'));
        void announce(int i) => databases[i].writeTxnSync(
          () => journals[i].records.putSync(
            journals[i].row('control', 'lenient_identity', true),
          ),
        );
        announce(0);
        final parked = liveSyncUnsyncedItemsGlitch(journals[0]);
        expect(parked.every((item) => item.retry), true);
        a.writeTxnSync(() {
          final retried = <String>{};
          for (final row in a.liveSyncRecordGlitchs.getAllSync([
            for (final item in parked) item.rowId!,
          ])) {
            liveSyncRetryRowGlitch(
              journals[0],
              row!,
              retried,
              (key) => key.startsWith('work/')
                  ? a.mangas.getSync(int.parse(key.split('/').last))
                  : a.chapters.getSync(int.parse(key.split('/').last)),
            );
          }
        });
        await push(0);
        await pull(0);
        client.old = true;
        await pull(1);
        expect((b.mangas.countSync(), b.chapters.countSync()), (1, 1));
        expect(liveSyncUnsyncedItemsGlitch(journals[1]), isEmpty);
        expect(
          journals[1].getSync('control', 'cursor')!.data,
          journals[0].getSync('control', 'cursor')!.data,
        );
        final withheld = await api.request(
          server,
          'snapshot',
          token: sessions[1].accessToken,
        );
        expect(withheld['next_page'], '');
        expect(
          (withheld['items'] as List).map((item) => item['entity']['url']),
          isNot(contains(anyOf('manga/odd title', 'ch%25zz'))),
        );
        await pull(1);
        client.old = false;
        announce(1);
        await pull(1);
        expect(b.mangas.countSync(), 1);
        final refetched = await api.request(
          server,
          'snapshot',
          token: sessions[1].accessToken,
        );
        expect(refetched['next_page'], '');
        expect(
          (refetched['items'] as List).map((item) => item['entity']['url']),
          containsAll(['manga/odd title', 'ch%25zz']),
        );
        b.writeTxnSync(() {
          final apply = LiveSyncApplyGlitch(journals[1]);
          for (final item in refetched['items'] as List) {
            apply.stage(liveSyncMapGlitch(item));
          }
        });
        await pull(1);
        Set<String> library(Isar db) => {
          for (final manga in db.mangas.where().findAllSync())
            '${manga.name}|${manga.link}|${manga.favorite}',
          for (final chapter in db.chapters.where().findAllSync())
            '${chapter.name}|${chapter.url}|${db.mangas.getSync(chapter.mangaId!)!.name}',
        };
        expect(library(a), {
          'work|/work/1|true',
          'chapter|/chapter/1|work',
          'odd|manga/odd title|true',
          'odd 1|ch%zz|odd',
        });
        expect(library(b), {
          'work|/work/1|true',
          'chapter|/chapter/1|work',
          'odd|manga/odd title|true',
          'odd 1|ch%25zz|odd',
        });
        a.writeTxnSync(() {
          odd.name = 'odd renamed';
          a.mangas.liveGlitch.putSync(odd);
        });
        await push(0);
        await pull(0);
        await pull(1);
        final oddB = b.mangas
            .filter()
            .linkEqualTo('manga/odd title')
            .findAllSync();
        expect(oddB.map((manga) => manga.name), ['odd renamed']);
        b.writeTxnSync(() {
          final chapter =
              b.chapters.filter().urlEqualTo('ch%25zz').findFirstSync()!
                ..isBookmarked = true;
          b.chapters.liveGlitch.putSync(chapter);
        });
        await push(1);
        await pull(1);
        await pull(0);
        expect(a.chapters.getSync(oddChapter.id!)!.isBookmarked, true);
        expect(a.chapters.getSync(oddChapter.id!)!.url, 'ch%zz');
        expect((a.mangas.countSync(), b.mangas.countSync()), (2, 2));
        expect((a.chapters.countSync(), b.chapters.countSync()), (2, 2));
        for (final journal in journals) {
          expect(liveSyncUnsyncedItemsGlitch(journal), isEmpty);
          expect(
            journal.records
                .where()
                .scopeKindEqualTo(journal.scope, 'conflict')
                .countSync(),
            0,
          );
        }
        a.writeTxnSync(() {
          a.chapters.liveGlitch.deleteSync(oddChapter.id!);
          a.mangas.liveGlitch.deleteSync(odd.id!);
        });
        await push(0);
        await pull(0);
        await pull(1);
        expect(senders[0].pending(), isEmpty);
        for (var i = 0; i < 2; i++) {
          final db = databases[i];
          db.writeTxnSync(() {
            for (final left
                in db.mangas
                    .filter()
                    .linkEqualTo('manga/odd title')
                    .findAllSync()) {
              final chapters = db.chapters
                  .filter()
                  .mangaIdEqualTo(left.id)
                  .idProperty()
                  .findAllSync();
              for (final key in [
                'work/${left.id}',
                for (final id in chapters) 'chapter/$id',
              ]) {
                journals[i].records.where().entityEqualTo(key).deleteAllSync();
              }
              db.chapters.deleteAllSync(chapters);
              db.mangas.deleteSync(left.id!);
            }
          });
        }
        expect((a.mangas.countSync(), b.mangas.countSync()), (1, 1));
        expect((a.chapters.countSync(), b.chapters.countSync()), (1, 1));
      }
      final chapterB = b.chapters.where().findFirstSync()!;
      int readerIndex(int i) {
        app.isar = databases[i];
        final reader = ProviderContainer();
        try {
          return reader
              .read(
                readerControllerProvider(
                  chapter: databases[i].chapters.where().findFirstSync()!,
                ).notifier,
              )
              .getPageIndex();
        } finally {
          reader.dispose();
        }
      }

      b.writeTxnSync(
        () => b.settings.putSync(
          b.settings.getSync(227)!
            ..chapterPageIndexList = [
              ChapterPageIndex(chapterId: chapterB.id, index: 3),
              ChapterPageIndex(chapterId: 9999, index: 6),
            ],
        ),
      );
      for (final page in [8, 12]) {
        app.isar = a;
        final reader = ProviderContainer();
        reader
            .read(
              readerControllerProvider(
                chapter: a.chapters.getSync(chapter.id!)!,
              ).notifier,
            )
            .setPageIndex(page - 1, true, List.filled(30, 'page'));
        await dbWriteQueue.run(() {});
        reader.dispose();
        await push(0);
        await pull(0);
        final before = readerIndex(1);
        await pull(1, reading: true);
        expect(readerIndex(1), before);
        await pull(1);
        expect(b.chapters.getSync(chapterB.id!)!.lastPageRead, '$page');
        expect(readerIndex(1), page - 1);
        expect(
          b.settings
              .getSync(227)!
              .chapterPageIndexList!
              .singleWhere((entry) => entry.chapterId == 9999)
              .index,
          6,
        );
        expect(senders[1].pending(), isEmpty);
      }
      for (final i in [0, 1]) {
        final peer = 1 - i;
        app.isar = databases[i];
        for (final favorite in [false, true]) {
          final local = databases[i].mangas.where().findFirstSync()!
            ..favorite = favorite;
          await mangaRepository.save(local);
          await push(i);
          await pull(i);
          await pull(peer);
          expect(
            databases[peer].mangas.where().findFirstSync()!.favorite,
            favorite,
          );
        }
        for (final bookmarked in [true, false]) {
          final local = databases[i].chapters.where().findFirstSync()!
            ..isBookmarked = bookmarked;
          if (i == 0) {
            await chapterRepository.save(local);
          } else {
            await chapterRepository.putAll([local]);
          }
          await push(i);
          await pull(i);
          await pull(peer);
          expect(
            databases[peer].chapters.where().findFirstSync()!.isBookmarked,
            bookmarked,
          );
        }
        for (final read in [true, false]) {
          final savedPage = readerIndex(peer);
          app.isar = databases[i];
          final local = databases[i].chapters.where().findFirstSync()!
            ..isRead = read
            ..lastPageRead = '1';
          if (i == 0) {
            await chapterRepository.save(local);
          } else {
            await chapterRepository.putAllWithManga([
              local,
            ], databases[i].mangas.where().findFirstSync()!);
          }
          await push(i);
          await pull(i);
          await pull(peer);
          expect(
            databases[peer].chapters.where().findFirstSync()!.isRead,
            read,
          );
          expect(readerIndex(peer), read ? savedPage : 0);
          app.isar = databases[i];
        }
      }
      final readGeneration = BigInt.parse(
        liveSyncMapGlitch(
              jsonDecode(
                journals[0].getSync('remote', 'chapter/${chapter.id}')!.data,
              ),
            )['read_generation']
            as String,
      );
      a.writeTxnSync(() {
        chapter.lastPageRead = '12';
        a.chapters.liveGlitch.putSync(chapter);
      });
      b.writeTxnSync(() {
        chapterB.lastPageRead = '5';
        b.chapters.liveGlitch.putSync(chapterB);
      });
      await push(0);
      await push(1);
      final conflicts = journals[1].records
          .where()
          .scopeKindEqualTo(journals[1].scope, 'conflict')
          .findAllSync();
      expect(conflicts, hasLength(1));
      expect(
        liveSyncMapGlitch(jsonDecode(conflicts.single.data))['reason'],
        'base_revision',
      );
      expect(
        liveSyncMapGlitch(
          jsonDecode(conflicts.single.data),
        )['conflicts'][0]['mutation']['value']['position'],
        5,
      );
      await pull(1, reading: true);
      expect(b.chapters.getSync(chapterB.id!)!.lastPageRead, '5');
      await pull(1);
      expect(b.chapters.getSync(chapterB.id!)!.lastPageRead, '12');
      expect(b.chapters.countSync(), 1);
      a.writeTxnSync(() {
        work.link = '/work/renamed';
        a.mangas.liveGlitch.putSync(work);
        chapter.url = '/chapter/renamed';
        a.chapters.liveGlitch.putSync(chapter);
      });
      await push(0);
      await pull(0);
      await pull(1);
      expect(b.mangas.countSync(), 1);
      expect(b.chapters.countSync(), 1);
      expect(b.mangas.where().findFirstSync()!.link, '/work/renamed');
      expect(b.chapters.where().findFirstSync()!.url, '/chapter/1');
      expect(
        LiveSyncApplyGlitch(journals[1]).mapped({
          ...LiveSyncCodecGlitch(journals[0]).identity('chapter/${chapter.id}'),
        }),
        'chapter/${chapterB.id}',
      );
      a.writeTxnSync(() {
        chapter.isRead = true;
        a.chapters.liveGlitch.putSync(chapter);
        chapter.isRead = false;
        a.chapters.liveGlitch.putSync(chapter);
      });
      await push(0);
      await pull(0);
      await pull(1);
      expect(b.chapters.where().findFirstSync()!.isRead, false);
      expect(
        liveSyncMapGlitch(
          jsonDecode(
            journals[0].getSync('remote', 'chapter/${chapter.id}')!.data,
          ),
        )['read_generation'],
        '${readGeneration + BigInt.one}',
      );
      b.writeTxnSync(() {
        final local = b.mangas.where().findFirstSync()!;
        local.favorite = false;
        b.mangas.liveGlitch.putSync(local);
      });
      a.writeTxnSync(() => a.mangas.liveGlitch.deleteSync(work.id!));
      await push(0);
      await push(1);
      await pull(1);
      expect(b.mangas.where().findFirstSync()!.favorite, false);
      expect(
        journals[1].records
            .where()
            .scopeKindEqualTo(journals[1].scope, 'conflict')
            .countSync(),
        greaterThan(1),
      );
      expect(senders[1].pending(), isEmpty);

      final transitionWork = Manga.fromJson(work.toJson())
        ..id = Isar.autoIncrement
        ..link = '/transition'
        ..favorite = false;
      final transitionChapters = <Chapter>[];
      a.writeTxnSync(() {
        a.mangas.liveGlitch.putSync(transitionWork);
        for (var i = 1; i <= 2; i++) {
          final c = Chapter(
            mangaId: transitionWork.id,
            name: 'transition $i',
            url: '/transition/$i',
            lastPageRead: '3',
          )..manga.value = transitionWork;
          a.chapters.liveGlitch.putSync(c);
          transitionChapters.add(c);
        }
      });
      await push(0);
      await pull(0);
      await pull(1);
      app.isar = a;
      History? movingHistory;
      for (final c in [
        transitionChapters[0],
        transitionChapters[1],
        transitionChapters[0],
        transitionChapters[1],
      ]) {
        movingHistory ??= History(
          itemType: ItemType.manga,
          mangaId: transitionWork.id,
          chapterId: c.id,
          date: '100',
        );
        movingHistory.chapterId = c.id;
        movingHistory.chapter.value = c;
        movingHistory.date = '${int.parse(movingHistory.date!) + 1}';
        await historyRepository.save(movingHistory);
        await push(0);
        await pull(0);
        await pull(1);
        final peer = b.chapters
            .filter()
            .urlStartsWith('/transition/')
            .findAllSync();
        expect(peer, hasLength(2));
        expect(peer.map((c) => c.name).toSet(), {
          'transition 1',
          'transition 2',
        });
        for (final ch in transitionChapters) {
          final state = jsonDecode(
            journals[0].getSync('server', 'chapter/${ch.id}')!.data,
          );
          expect(state['aliases'] ?? [], isEmpty);
          expect(state['deleted'], false);
        }
        expect(
          journals[0].records
              .where()
              .scopeKindEqualTo(journals[0].scope, 'conflict')
              .countSync(),
          0,
        );
      }
      final target = transitionChapters.last;
      final state = jsonDecode(
        journals[0].getSync('server', 'chapter/${target.id}')!.data,
      );
      final deletion = await send(1, {
        'mutations': [
          {
            'id': 'legacy-catalog-delete',
            'device_seq': '1',
            'entity': state['entity'],
            'generation': state['generation'],
            'work_generation': state['work_generation'],
            'field': 'lifecycle',
            'base_revision': state['lifecycle_revision'],
            'operation': 'delete',
          },
        ],
      });
      expect(deletion['acks'][0]['status'], 'accepted');
      await pull(0);
      await pull(1);
      expect(a.chapters.getSync(target.id!), isNotNull);
      expect(b.chapters.filter().urlStartsWith('/transition/').countSync(), 2);
      await chapterRepository.save(
        a.chapters.getSync(target.id!)!..lastPageRead = '12',
      );
      await push(0);
      await pull(0);
      await pull(1);
      expect(
        jsonDecode(
          journals[0].getSync('server', 'chapter/${target.id}')!.data,
        )['deleted'],
        false,
      );
      expect(
        b.chapters
            .filter()
            .urlEqualTo(target.url)
            .findFirstSync()!
            .lastPageRead,
        '12',
      );
      expect(
        journals[0].records
            .where()
            .scopeKindEqualTo(journals[0].scope, 'conflict')
            .countSync(),
        0,
      );

      for (final (timing, completed) in [
        ('cached', false),
        ('empty', false),
        ('before', false),
        ('before', true),
      ]) {
        final duringFetch = timing != 'before';
        final path = '/first-open-$timing-$completed';
        final title = completed ? '$path (full title)' : path;
        final page = completed ? '9' : '5';
        final unreadWork = Manga.fromJson(transitionWork.toJson())
          ..id = Isar.autoIncrement
          ..link = path
          ..name = title
          ..lastRead = 1234567890000;
        late Chapter readChapter;
        a.writeTxnSync(() {
          a.mangas.liveGlitch.putSync(unreadWork);
          readChapter = Chapter(
            mangaId: unreadWork.id,
            name: 'chapter 1',
            url: '$path/1',
            lastPageRead: page,
            isRead: completed,
            isBookmarked: true,
          )..manga.value = unreadWork;
          a.chapters.liveGlitch.putSync(readChapter);
          readChapter.manga.saveSync();
          final h = History(
            itemType: ItemType.manga,
            chapterId: readChapter.id,
            mangaId: unreadWork.id,
            date: '1234567890000',
          )..chapter.value = readChapter;
          a.historys.liveGlitch.putSync(h);
          h.chapter.saveSync();
        });
        await push(0);
        await pull(0);
        if (!duringFetch) await pull(1);
        app.isar = b;
        var peer = b.mangas.filter().linkEqualTo(path).findFirstSync();
        if (completed) {
          final listing = Manga.fromJson(unreadWork.toJson())..name = path;
          expect((await browseIdentityGlitch(listing))?.id, peer!.id);
          expect(peer.favorite, false);
        }
        if (peer == null) {
          peer = Manga.fromJson(unreadWork.toJson())
            ..id = Isar.autoIncrement
            ..lastRead = 0;
          await mangaRepository.save(peer);
          await push(1);
        }
        if (timing == 'cached') {
          b.writeTxnSync(() {
            final c = Chapter(
              mangaId: peer!.id,
              name: 'chapter 1',
              url: '$path/1',
              lastPageRead: '1',
            )..manga.value = peer;
            b.chapters.putSync(c);
            c.manga.saveSync();
            LiveSyncApplyGlitch(journals[1]).remember(c);
          });
        }
        final started = Completer<void>();
        final response = Completer<MManga>();
        final detail = ProviderContainer(
          overrides: [
            getDetailProvider.overrideWith((ref, args) {
              started.complete();
              return response.future;
            }),
          ],
        );
        final loaded = detail.read(
          updateMangaDetailProvider(
            mangaId: peer.id,
            isInit: timing != 'cached',
            showToast: false,
          ).future,
        );
        await started.future;
        if (duringFetch) await pull(1);
        response.complete(
          MManga(
            name: title,
            link: path,
            chapters: [
              MChapter(name: 'chapter 1', url: '$path/1'),
              if (!completed) MChapter(name: 'chapter 2', url: '$path/2'),
            ],
          ),
        );
        await loaded;
        detail.dispose();
        expect(b.mangas.getSync(peer.id!)!.lastRead, 1234567890000);
        expect(
          b.chapters.filter().mangaIdEqualTo(peer.id).countSync(),
          completed ? 1 : 2,
        );
        final matches = b.chapters.filter().urlEqualTo('$path/1').findAllSync();
        await push(1);
        await pull(1);
        await pull(0);
        expect(
          a.chapters.getSync(readChapter.id!)!.lastPageRead,
          page,
          reason: 'A reset after B only loaded the list: $timing',
        );
        expect(a.chapters.getSync(readChapter.id!)!.isBookmarked, true);
        expect(a.chapters.getSync(readChapter.id!)!.isRead, completed);
        expect(
          a.historys.filter().chapterIdEqualTo(readChapter.id).countSync(),
          1,
        );
        expect(matches, hasLength(1), reason: 'duplicate chapter: $timing');
        expect(matches.single.lastPageRead, page);
        expect(matches.single.isRead, completed);
        expect(matches.single.isBookmarked, true);
        expect(
          b.historys.filter().chapterIdEqualTo(matches.single.id).countSync(),
          1,
        );
      }

      app.isar = a;
      final novel = Manga(
        source: 'source',
        author: '',
        artist: '',
        genre: [],
        imageUrl: '',
        lang: 'ko',
        link: '/novel-progress',
        name: 'Novel progress',
        status: Status.ongoing,
        description: '',
        sourceId: 1,
        itemType: ItemType.novel,
      );
      final novelChapter = Chapter(
        mangaId: null,
        name: 'Novel chapter',
        url: '/novel-progress/1',
      );
      a.writeTxnSync(() {
        a.mangas.liveGlitch.putSync(novel);
        novelChapter.mangaId = novel.id;
        a.chapters.liveGlitch.putSync(novelChapter);
        novelChapter.manga.value = novel;
        novelChapter.manga.saveSync();
      });
      final novelContainer = ProviderContainer();
      final novelProvider = novelReaderControllerProvider(
        chapter: novelChapter,
      );
      final novelSubscription = novelContainer.listen(novelProvider, (_, _) {});
      final novelReader = novelContainer.read(novelProvider.notifier);
      novelReader.setChapterOffset(735, 1000, true);
      await novelReader.setHistoryUpdate(elapsedSeconds: 7);
      novelSubscription.close();
      novelContainer.dispose();
      await dbWriteQueue.run(() {});
      await push(0);
      await pull(0);
      await pull(1);
      final peerNovel = b.mangas
          .filter()
          .linkEqualTo('/novel-progress')
          .findFirstSync()!;
      final peerChapter = b.chapters
          .filter()
          .mangaIdEqualTo(peerNovel.id)
          .findFirstSync()!;
      expect(peerNovel.itemType, ItemType.novel);
      expect(peerChapter.lastPageRead, '0.735');
      expect(
        b.historys
            .filter()
            .mangaIdEqualTo(peerNovel.id)
            .findFirstSync()!
            .chapterId,
        peerChapter.id,
      );
      a.writeTxnSync(() {
        for (final entry
            in a.historys.filter().mangaIdEqualTo(novel.id).findAllSync()) {
          a.historys.liveGlitch.deleteSync(entry.id!);
        }
        a.chapters.liveGlitch.deleteSync(novelChapter.id!);
        a.mangas.liveGlitch.deleteSync(novel.id!);
      });
      await push(0);
      await pull(0);
      await pull(1);
      var mode = false;
      var stored = jsonEncode({'server': server, 'session': sessions[0].data});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => directories.first.path,
          );
      final container = ProviderContainer(
        overrides: [
          liveSyncStoreProviderGlitch.overrideWithValue(
            LiveSyncStoreGlitch(
              read: () async => stored,
              write: (value) async => stored = value,
              readMode: () async => mode,
              writeMode: (value) async => mode = value,
            ),
          ),
          liveSyncApiProviderGlitch.overrideWithValue(api),
        ],
      );
      addTearDown(() {
        container.dispose();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null,
            );
      });
      final runtime = container.read(liveSyncRuntimeProviderGlitch.notifier);
      await container.read(liveSyncAccountProviderGlitch.notifier).ready;
      final preview = await runtime.preview();
      expect(preview, isNotNull);
      expect(preview!['remote_works'], 0);
      if (bulk) {
        a.writeTxnSync(() {
          for (var i = 0; i < 300; i++) {
            final item = Manga(
              source: 'source',
              author: '',
              artist: '',
              genre: [],
              imageUrl: '',
              lang: 'ko',
              link: '/bulk/$i',
              name: 'bulk $i',
              status: Status.ongoing,
              description: '',
              sourceId: 1,
              favorite: true,
            );
            a.mangas.putSync(item);
            for (var c = 0; c < 3; c++) {
              a.chapters.putSync(
                Chapter(
                  mangaId: item.id,
                  name: 'bulk chapter $c',
                  url: '/bulk/$i/$c',
                  isRead: true,
                  lastPageRead: '10',
                ),
              );
            }
          }
        });
      }
      final localChoices = {
        'client.video_enhance': {'overlay': false},
        'manga_upscale': 'off',
        'download_upscale': 'off',
        'extension_upscale': {
          'manga': {'42': 'off'},
          'video': {'43': 'off'},
        },
        'extension_upscale.manga.42': 'off',
        'video_enhance': {
          'interpolation': 'off',
          'upscale': 'off',
          'overlay': true,
        },
        'remote_upscale': {
          ...const RemoteUpscaleConfigGlitch().toJson(),
          'token': '',
        },
        'upscale_options': {
          'fit_resize': false,
          'prefetch': 0,
          'max_pixels': 250000,
          'neural_engine': false,
          'label': false,
          'downloadLabel': false,
          'queue': false,
        },
      };
      final legacyResponse = await send(1, {
        'mutations': [
          for (final entry in localChoices.entries)
            {
              'id': liveSyncIDGlitch(),
              'entity': {'kind': 'settings', 'url': 'glitch'},
              'generation': '1',
              'base_revision': '0',
              'field': 'preference.${entry.key}',
              'operation': 'set',
              'value': {'value': entry.value},
            },
        ],
      });
      expect(
        (legacyResponse['acks'] as List).every(
          (ack) => ack['status'] == 'accepted',
        ),
        true,
        reason: jsonEncode(legacyResponse),
      );
      await container
          .read(mangaUpscaleProviderGlitch.notifier)
          .set(MangaUpscaleModeGlitch.realcugan);
      await container
          .read(downloadUpscaleProviderGlitch.notifier)
          .set(MangaUpscaleModeGlitch.waifu2x);
      await container
          .read(videoInterpolationModeProviderGlitch.notifier)
          .set(VideoInterpolationModeGlitch.framerate);
      await container
          .read(extensionMangaUpscaleProviderGlitch.notifier)
          .replaceModes({42: MangaUpscaleModeGlitch.remote});
      await container
          .read(extensionVideoUpscaleProviderGlitch.notifier)
          .replaceModes({43: VideoUpscaleModeGlitch.metalFx});
      final localFiles = {
        'glitch_neural_engine': 'true',
        'glitch_fit_resize': 'true',
        'glitch_upscale_prefetch': '8',
        'glitch_upscale_limit.json': jsonEncode({'max_pixels': 12000000}),
        'glitch_remote_upscale.json': jsonEncode(
          const RemoteUpscaleConfigGlitch(
            enabled: true,
            url: 'https://device.example',
            token: 'device-token',
            concurrency: 3,
          ).toJson(),
        ),
      };
      for (final entry in localFiles.entries) {
        await File('${directories.first.path}/${entry.key}')
            .writeAsString(entry.value);
      }
      client.sentSettingFields.clear();
      final initialWatch = Stopwatch()..start();
      await runtime.start(replace: false, preferLocal: false);
      expect(container.read(liveSyncRuntimeProviderGlitch).error, isNull);
      expect(
        await container.read(mangaUpscaleProviderGlitch.future),
        MangaUpscaleModeGlitch.realcugan,
      );
      expect(
        await container.read(downloadUpscaleProviderGlitch.future),
        MangaUpscaleModeGlitch.waifu2x,
      );
      expect(
        await container.read(videoInterpolationModeProviderGlitch.future),
        VideoInterpolationModeGlitch.framerate,
      );
      expect(await container.read(extensionMangaUpscaleProviderGlitch.future), {
        42: MangaUpscaleModeGlitch.remote,
      });
      expect(await container.read(extensionVideoUpscaleProviderGlitch.future), {
        43: VideoUpscaleModeGlitch.metalFx,
      });
      expect(
        await container.read(
          videoEnhanceProviderGlitch(VideoEnhanceGlitch.overlay).future,
        ),
        true,
      );

      for (final entry in localFiles.entries) {
        expect(
          await File('${directories.first.path}/${entry.key}').readAsString(),
          entry.value,
        );
      }
      expect(
        runtime.initialized,
        true,
        reason: container.read(liveSyncRuntimeProviderGlitch).error,
      );
      expect(
        File(container.read(liveSyncRuntimeProviderGlitch).backup!)
            .existsSync(),
        true,
      );
      var phase = 0;
      Future<void> until(bool Function() condition) async {
        phase++;
        final deadline = DateTime.now().add(
          const Duration(minutes: bulk ? 5 : 2),
        );
        while (DateTime.now().isBefore(deadline)) {
          if (condition()) return;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        fail(
          'runtime phase $phase did not converge; connected=${container.read(liveSyncRuntimeProviderGlitch).connected}; pending=${runtime.journal?.records.where().scopeKindEqualTo(sessions[0].scope, 'outbox').countSync()}; status=${container.read(liveSyncRuntimeProviderGlitch).error}',
        );
      }

      await until(
        () => container.read(liveSyncRuntimeProviderGlitch).connected,
      );
      await until(
        () =>
            !container.read(liveSyncRuntimeProviderGlitch).busy &&
            runtime.journal!.records
                .where()
                .scopeKindEqualTo(sessions[0].scope, 'outbox')
                .isEmptySync(),
      );
      expect(
        client.sentSettingFields.where(
          (field) =>
              field == 'preference.video_enhance' ||
              (field.startsWith('preference.') &&
                  liveSyncLocalSettingGlitch(field.substring(11))),
        ),
        isEmpty,
      );
      expect(
        client.sentSettingFields,
        contains('preference.client.video_enhance'),
      );
      if (bulk) {
        await until(
          () =>
              !container.read(liveSyncRuntimeProviderGlitch).busy &&
              runtime.journal!.records
                  .where()
                  .scopeKindEqualTo(sessions[0].scope, 'outbox')
                  .isEmptySync(),
        );
        await pull(1);
        expect(b.mangas.filter().nameStartsWith('bulk ').countSync(), 300);
        expect(
          b.chapters.filter().nameStartsWith('bulk chapter ').countSync(),
          900,
        );
        // ignore: avoid_print
        print(
          'LIVE_SYNC_INITIAL 1200 entities ${initialWatch.elapsedMilliseconds} ms',
        );
      }
      final liveWork = Manga(
        source: 'source',
        author: '',
        artist: '',
        genre: [],
        imageUrl: '',
        lang: 'ko',
        link: '/work/runtime',
        name: 'runtime',
        status: Status.ongoing,
        description: '',
        sourceId: 1,
        favorite: true,
      );
      a.writeTxnSync(() => a.mangas.liveGlitch.putSync(liveWork));
      await until(
        () =>
            runtime.journal!.records
                .where()
                .scopeKindEqualTo(sessions[0].scope, 'outbox')
                .isEmptySync() &&
            !container.read(liveSyncRuntimeProviderGlitch).busy,
      );
      await pull(1);
      final peerWork = b.mangas
          .filter()
          .nameEqualTo('runtime')
          .findFirstSync()!;
      expect(peerWork.favorite, true);
      final liveChapter = Chapter(
        mangaId: peerWork.id,
        name: 'live chapter',
        url: '/chapter/runtime',
        lastPageRead: '8',
        isBookmarked: true,
      );
      b.writeTxnSync(() => b.chapters.liveGlitch.putSync(liveChapter));
      await push(1);
      await until(
        () =>
            !container.read(liveSyncRuntimeProviderGlitch).busy &&
            a.chapters
                    .filter()
                    .urlEqualTo('/chapter/runtime')
                    .findFirstSync()
                    ?.isBookmarked ==
                true,
      );
      expect(
        a.chapters
            .filter()
            .urlEqualTo('/chapter/runtime')
            .findFirstSync()!
            .lastPageRead,
        '8',
      );
      expect(
        runtime.journal!.records
            .where()
            .scopeKindEqualTo(sessions[0].scope, 'outbox')
            .countSync(),
        0,
      );
      runtime.didChangeAppLifecycleState(AppLifecycleState.inactive);
      final repairWork = Manga.fromJson(liveWork.toJson())
        ..id = Isar.autoIncrement
        ..link = '0011051'
        ..name = 'repair'
        ..favorite = false;
      final repairChapter = Chapter(
        mangaId: null,
        name: 'repair chapter',
        url: '/chapter/repair',
        lastPageRead: '6',
      );
      a.writeTxnSync(() {
        a.mangas.liveGlitch.putSync(repairWork);
        repairChapter.mangaId = repairWork.id;
        a.chapters.liveGlitch.putSync(repairChapter);
      });
      final repairKey = 'chapter/${repairChapter.id}';
      final repairJournal = runtime.journal!;
      final intent = repairJournal.records
          .where()
          .entityEqualTo(repairKey)
          .filter()
          .kindEqualTo('outbox')
          .findFirstSync()!;
      final event = a.writeTxnSync(
        () => LiveSyncCodecGlitch(repairJournal).prepare(intent),
      );
      final rejected = await send(0, {'mutations': event['mutations']});
      expect(
        (rejected['acks'] as List).every(
          (ack) => ack['reason'] == 'missing_work',
        ),
        true,
      );
      a.writeTxnSync(() {
        repairJournal.records
            .where()
            .entityEqualTo('work/${repairWork.id}')
            .filter()
            .kindEqualTo('outbox')
            .deleteAllSync();
        repairChapter.lastPageRead = '8';
        a.chapters.putSync(repairChapter);
        repairJournal.records.deleteSync(intent.id);
        repairJournal.records.putSync(
          repairJournal.row('conflict', intent.key, {
            'local': repairKey,
            'event': event,
            'reason': 'missing_work',
            'conflicts': [
              for (var i = 0; i < (event['mutations'] as List).length; i++)
                {'mutation': event['mutations'][i], 'ack': rejected['acks'][i]},
            ],
          }),
        );
      });
      client.failRepairPull = protocol == 3;
      runtime.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await until(
        () =>
            !container.read(liveSyncRuntimeProviderGlitch).busy &&
            repairJournal.records
                .where()
                .scopeKindEqualTo(sessions[0].scope, 'outbox')
                .isEmptySync() &&
            runtime.conflicts
                .where(
                  (row) => jsonDecode(row.data)['reason'] == 'missing_work',
                )
                .isEmpty,
      );
      expect(client.failRepairPull, isFalse);
      await pull(1);
      final repaired = b.chapters
          .filter()
          .urlEqualTo('/chapter/repair')
          .findFirstSync();
      expect(
        repaired,
        isNotNull,
        reason: jsonEncode({
          'sender': a.chapters.getSync(repairChapter.id!)?.toJson(),
          'busy': container.read(liveSyncRuntimeProviderGlitch).busy,
          'error': container.read(liveSyncRuntimeProviderGlitch).error,
          'conflicts': runtime.conflicts.map((row) => row.data).toList(),
          'pending': repairJournal.records
              .where()
              .scopeKindEqualTo(sessions[0].scope, 'outbox')
              .findAllSync()
              .map((row) => row.entity)
              .toList(),
        }),
      );
      expect(repaired!.lastPageRead, '8');
      expect(
        b.mangas.filter().linkEqualTo('0011051').findFirstSync()!.favorite,
        false,
      );
      expect(
        runtime.conflicts.where(
          (row) => jsonDecode(row.data)['reason'] == 'missing_work',
        ),
        isEmpty,
      );

      if (bulk) {
        final samples = <int>[];
        for (var sample = 0; sample < 30; sample++) {
          final watch = Stopwatch()..start();
          b.writeTxnSync(() {
            final item = b.chapters.getSync(liveChapter.id!)!;
            item.lastPageRead = '${20 + sample}';
            b.chapters.liveGlitch.putSync(item);
          });
          await push(1);
          await until(
            () =>
                a.chapters
                    .filter()
                    .urlEqualTo('/chapter/runtime')
                    .findFirstSync()
                    ?.lastPageRead ==
                '${20 + sample}',
          );
          samples.add(watch.elapsedMilliseconds);
          await pull(1);
        }
        samples.sort();
        // ignore: avoid_print
        print(
          'LIVE_SYNC_WS_APPLY loopback 30 samples P50=${samples[15]} ms P95=${samples[28]} ms',
        );
      }
      a.writeTxnSync(() {
        liveWork.name = 'change before restore';
        a.mangas.liveGlitch.putSync(liveWork);
      });
      expect(
        runtime.journal!.records
            .where()
            .scopeKindEqualTo(sessions[0].scope, 'outbox')
            .countSync(),
        1,
      );
      await runtime.pauseForRestore();
      expect(runtime.initialized, false);
      expect(runtime.journal, isNull);
      expect(mode, true);
      expect(
        journals[0].records
            .where()
            .scopeKindEqualTo(sessions[0].scope, 'outbox')
            .countSync(),
        0,
      );
      expect(
        journals[0].records
            .where()
            .scopeKindEqualTo(sessions[0].scope, 'parked')
            .countSync(),
        1,
      );
      final resumeJournal = journals[0];
      var snapshot = await api.request(
        server,
        'snapshot',
        protocol: protocol,
        token: sessions[0].accessToken,
      );
      final staged = [...snapshot['items'] as List];
      while (snapshot['next_page'] != '') {
        snapshot = await api.request(
          server,
          'snapshot',
          protocol: protocol,
          token: sessions[0].accessToken,
          body: {'page': snapshot['next_page']},
        );
        staged.addAll(snapshot['items'] as List);
      }
      expect(staged.length, greaterThan(1));
      final oldCursor = resumeJournal.getSync('control', 'cursor')?.data;
      a.writeTxnSync(() {
        for (final kind in ['server', 'apply']) {
          resumeJournal.records
              .where()
              .scopeKindEqualTo(resumeJournal.scope, kind)
              .deleteAllSync();
        }
        final apply = LiveSyncApplyGlitch(resumeJournal);
        for (var i = 0; i < staged.length; i++) {
          final state = liveSyncMapGlitch(staged[i]);
          if (i < staged.length ~/ 2) {
            apply.stage(state);
          } else {
            resumeJournal.records.putSync(
              resumeJournal.row('staging', state['id'] as String, state),
            );
          }
        }
        resumeJournal.records.putSync(
          resumeJournal.row('control', 'snapshot', {
            'id': liveSyncIDGlitch(),
            'protocol': protocol,
            if (protocol == 3) 'sequence': snapshot['sequence'],
            'page': 'completed-page-must-not-be-requested-again',
            'cursor': snapshot['cursor'],
            'downloaded': true,
            'promoting': true,
          }),
        );
      });
      expect(resumeJournal.getSync('control', 'cursor')?.data, oldCursor);
      await runtime.start(replace: false, preferLocal: false);
      expect(resumeJournal.getSync('control', 'snapshot'), isNull);
      expect(
        resumeJournal.records
            .where()
            .scopeKindEqualTo(resumeJournal.scope, 'staging')
            .isEmptySync(),
        true,
      );
      expect(
        runtime.initialized,
        true,
        reason: container.read(liveSyncRuntimeProviderGlitch).error,
      );
      await until(
        () =>
            !container.read(liveSyncRuntimeProviderGlitch).busy &&
            runtime.journal!.records
                .where()
                .scopeKindEqualTo(sessions[0].scope, 'outbox')
                .isEmptySync(),
      );
      await pull(1);
      expect(b.mangas.filter().nameEqualTo('runtime').countSync(), 1);
      expect(runtime.conflicts, isEmpty);
      expect(runtime.excludedCount, 1);
      expect(a.mangas.filter().nameEqualTo('runtime').countSync(), 1);
      expect(runtime.conflictPolicy, 'server');

      await runtime.chooseConflictPolicy(true);
      await until(() => !container.read(liveSyncRuntimeProviderGlitch).busy);
      expect(runtime.conflictPolicy, 'local');
      runtime.didChangeAppLifecycleState(AppLifecycleState.inactive);
      a.writeTxnSync(() {
        final row = a.mangas.filter().nameEqualTo('runtime').findFirstSync()!;
        row.name = 'local priority';
        a.mangas.liveGlitch.putSync(row);
      });
      b.writeTxnSync(() {
        final row = b.mangas.filter().nameEqualTo('runtime').findFirstSync()!;
        row.name = 'peer edit';
        b.mangas.liveGlitch.putSync(row);
      });
      await push(1);
      runtime.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await until(
        () =>
            !container.read(liveSyncRuntimeProviderGlitch).busy &&
            runtime.journal!.records
                .where()
                .scopeKindEqualTo(sessions[0].scope, 'outbox')
                .isEmptySync(),
      );
      await pull(1);
      expect(
        runtime.conflicts,
        isEmpty,
        reason: runtime.conflicts.map((row) => row.data).join('\n'),
      );
      expect(a.mangas.filter().nameEqualTo('local priority').countSync(), 1);
      expect(b.mangas.filter().nameEqualTo('local priority').countSync(), 1);

      runtime.didChangeAppLifecycleState(AppLifecycleState.inactive);
      a.writeTxnSync(() {
        final row = a.mangas
            .filter()
            .nameEqualTo('local priority')
            .findFirstSync()!;
        row.name = 'offline edit after removal';
        a.mangas.liveGlitch.putSync(row);
      });
      b.writeTxnSync(
        () => b.mangas.liveGlitch.deleteSync(
          b.mangas.filter().nameEqualTo('local priority').findFirstSync()!.id!,
        ),
      );
      await push(1);
      runtime.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await until(
        () =>
            !container.read(liveSyncRuntimeProviderGlitch).busy &&
            runtime.journal!.records
                .where()
                .scopeKindEqualTo(sessions[0].scope, 'outbox')
                .isEmptySync(),
      );
      await pull(1);
      expect(
        runtime.conflicts,
        isEmpty,
        reason: runtime.conflicts.map((row) => row.data).join('\n'),
      );
      expect(
        a.mangas
            .filter()
            .favoriteEqualTo(true)
            .nameEqualTo('offline edit after removal')
            .countSync(),
        0,
      );
      expect(
        b.mangas
            .filter()
            .favoriteEqualTo(true)
            .nameEqualTo('offline edit after removal')
            .countSync(),
        0,
      );
      final j = runtime.journal!;
      a.writeTxnSync(() {
        for (var i = 0; i < 125; i++) {
          final row = Chapter(
            mangaId: -1,
            url: '/orphan/$i',
            name: 'orphan $i',
          );
          a.chapters.putSync(row);
          j.records.putSync(
            j.row('conflict', 'orphan-$i', {
              'local': 'chapter/${row.id}',
              'reason': 'missing_local_identity',
              'event': {
                'id': 'orphan-$i',
                'after': LiveSyncJournalGlitch.value(row),
              },
            }),
          );
        }
      });
      final chapterCount = a.chapters.countSync();
      await runtime.resolveAll();
      await until(() => !container.read(liveSyncRuntimeProviderGlitch).busy);
      expect(runtime.conflicts, isEmpty);
      expect(runtime.excludedCount, 126);
      expect(a.chapters.countSync(), chapterCount);
      await runtime.resolveAll();
      await until(() => !container.read(liveSyncRuntimeProviderGlitch).busy);
      expect(runtime.excludedCount, 126);
      expect(
        j.records.where().scopeKindEqualTo(j.scope, 'outbox').countSync(),
        0,
      );
      final cleanupPlan = LiveSyncCleanupGlitch(j).preview();
      expect(cleanupPlan.chapters.length, greaterThanOrEqualTo(125));
      expect(await runtime.cleanup(cleanupPlan), true);
      await until(() => !container.read(liveSyncRuntimeProviderGlitch).busy);
      expect(
        a.chapters.countSync(),
        chapterCount - cleanupPlan.chapters.length,
      );
      final backupFile = File(runtime.cleanupBackup!);
      final backup = await Isar.open(
        schemas,
        name: backupFile.uri.pathSegments.last.split('.').first,
        directory: backupFile.parent.path,
      );
      try {
        expect(backup.chapters.countSync(), chapterCount);
        expect(
          backup.chapters.getSync(cleanupPlan.chapters.first.id!),
          isNotNull,
        );
      } finally {
        await backup.close();
      }
      expect(
        j.records.where().scopeKindEqualTo(j.scope, 'outbox').countSync(),
        0,
      );
      final retained = Manga(
        source: 'source',
        author: '',
        artist: '',
        genre: [],
        imageUrl: '',
        lang: 'ko',
        link: '/server-only',
        name: 'server-only',
        status: Status.ongoing,
        description: '',
        sourceId: 1,
        favorite: true,
      );
      final retainedChapter = Chapter(
        mangaId: 1,
        name: 'retained chapter',
        url: '/server-only/chapter',
        lastPageRead: '12',
        isRead: true,
        isBookmarked: true,
      );
      a.writeTxnSync(() {
        a.mangas.liveGlitch.putSync(retained);
        retainedChapter.mangaId = retained.id;
        a.chapters.liveGlitch.putSync(retainedChapter);
        retainedChapter.manga.value = retained;
        retainedChapter.manga.saveSync();
      });
      runtime.wake(immediate: true);
      await until(
        () =>
            !container.read(liveSyncRuntimeProviderGlitch).busy &&
            j.records.where().scopeKindEqualTo(j.scope, 'outbox').isEmptySync(),
      );
      await pull(1);
      final retainedPeer = b.chapters
          .filter()
          .urlEqualTo(retainedChapter.url)
          .findFirstSync()!;
      final identity = LiveSyncCodecGlitch(
        j,
      ).identity('work/${retained.id}', LiveSyncJournalGlitch.value(retained));
      final previousCursor = j.getSync('control', 'cursor')!.data;
      final removal = await api.request(
        server,
        'works',
        method: 'DELETE',
        token: sessions[0].accessToken,
        body: {'source_key': identity['source_key'], 'url': identity['url']},
      );
      expect(removal['removed'], 2);
      runtime.wake(immediate: true);
      await until(
        () =>
            !container.read(liveSyncRuntimeProviderGlitch).busy &&
            j.getSync('control', 'cursor')?.data != previousCursor,
      );
      expect(a.mangas.getSync(retained.id!)!.favorite, true);
      expect(a.chapters.getSync(retainedChapter.id!)!.lastPageRead, '12');
      expect(a.chapters.getSync(retainedChapter.id!)!.isRead, true);
      expect(a.chapters.getSync(retainedChapter.id!)!.isBookmarked, true);
      final peerSnapshot = await api.request(
        server,
        'snapshot',
        protocol: protocol,
        token: sessions[1].accessToken,
      );
      expect(
        (peerSnapshot['items'] as List).any(
          (value) =>
              value['entity']['url'] == identity['url'] ||
              value['entity']['work_url'] == identity['url'],
        ),
        false,
      );
      expect(b.chapters.getSync(retainedPeer.id!)!.lastPageRead, '12');
      expect(b.chapters.getSync(retainedPeer.id!)!.isRead, true);
      expect(b.chapters.getSync(retainedPeer.id!)!.isBookmarked, true);
      a.writeTxnSync(() {
        final changed = a.chapters.getSync(retainedChapter.id!)!;
        changed.lastPageRead = '13';
        a.chapters.liveGlitch.putSync(changed);
      });
      runtime.wake(immediate: true);
      await until(
        () =>
            !container.read(liveSyncRuntimeProviderGlitch).busy &&
            j.records.where().scopeKindEqualTo(j.scope, 'outbox').isEmptySync(),
      );
      final uploaded = await api.request(
        server,
        'snapshot',
        protocol: protocol,
        token: sessions[0].accessToken,
      );
      final restored = (uploaded['items'] as List)
          .where((value) => value['entity']['url'] == retainedChapter.url)
          .single;
      expect(restored['fields']['progress']['value']['position'], 13);
      expect(restored['fields']['read_state']['value']['read'], true);
      expect(restored['fields']['bookmark']['value'], true);

      final lateSource = Source(
        id: 404,
        isAdded: true,
        name: 'late',
        lang: 'ko',
        repo: Repo(jsonUrl: 'https://example.com/late'),
      );
      final preferenceIdentity = extensionPreferenceSourceGlitch(lateSource);
      final prefKey = extensionPreferenceKeyGlitch(
        preferenceIdentity,
        'quality',
      );
      final fresh = await api.request(
        server,
        'snapshot',
        protocol: protocol,
        token: sessions[1].accessToken,
      );
      b.writeTxnSync(
        () => journals[1].records.putSync(
          journals[1].row('control', 'cursor', fresh['cursor']),
        ),
      );
      b.writeTxnSync(
        () => journals[1].captureSync(
          LiveSyncSettingsGlitch({
            'extension_upscale': {
              'manga': {'42': 'remote'},
              'video': {'43': 'metalFx'},
            },
            'reader.readerNavigationLayout': 6,
            prefKey: {
              'source': preferenceIdentity,
              'key': 'quality',
              'type': 'list',
              'value': 'server value',
            },
          }),
        ),
      );
      await push(1);
      await until(() => !container.read(liveSyncRuntimeProviderGlitch).busy);
      await runtime.enableSetting('video_enhance', preferServer: true);
      expect(container.read(extensionMangaUpscaleProviderGlitch).requireValue, {
        42: MangaUpscaleModeGlitch.remote,
      });
      expect(container.read(extensionVideoUpscaleProviderGlitch).requireValue, {
        43: VideoUpscaleModeGlitch.metalFx,
      });
      await until(() => !container.read(liveSyncRuntimeProviderGlitch).busy);
      await runtime.enableSetting('reader_settings', preferServer: true);
      expect(a.settings.getSync(227)!.readerNavigationLayout, 6);
      await until(() => !container.read(liveSyncRuntimeProviderGlitch).busy);
      await runtime.enableSetting('extension_preferences', preferServer: true);
      expect(
        runtime.journal!.getSync('control', 'extension_preferences'),
        isNotNull,
      );
      final preference = SourcePreference(
        sourceId: 404,
        key: 'quality',
        switchPreferenceCompat: SwitchPreferenceCompat(value: false),
      );
      a.writeTxnSync(() => a.sourcePreferences.putSync(preference));
      await until(() => !container.read(liveSyncRuntimeProviderGlitch).busy);
      final beforeInstall = container
          .read(liveSyncRuntimeProviderGlitch)
          .lastSync;
      a.writeTxnSync(() => a.sources.putSync(lateSource));
      runtime.wake(immediate: true);
      await until(
        () =>
            container.read(liveSyncRuntimeProviderGlitch).lastSync !=
                beforeInstall &&
            !container.read(liveSyncRuntimeProviderGlitch).busy,
      );
      expect(
        runtime.journal!.getSync('control', 'extension_preferences'),
        isNotNull,
      );
      final unchanged = await api.request(
        server,
        'snapshot',
        protocol: protocol,
        token: sessions[0].accessToken,
      );
      final serverSettings = (unchanged['items'] as List).singleWhere(
        (s) =>
            s['entity']['kind'] == 'settings' && s['entity']['url'] == 'glitch',
      );
      expect(
        serverSettings['fields']['preference.$prefKey']['value']['value']['value'],
        'server value',
      );
      a.writeTxnSync(
        () => a.sourcePreferences.putSync(
          preference
            ..switchPreferenceCompat = null
            ..listPreference = ListPreference(
              entryValues: ['installation default', 'server value'],
              valueIndex: 0,
            ),
        ),
      );
      await until(
        () =>
            a.sourcePreferences
                .getSync(preference.id!)
                ?.listPreference
                ?.valueIndex ==
            1,
      );
      expect(
        runtime.journal!.getSync('control', 'extension_preferences'),
        isNull,
      );
      await until(() => !container.read(liveSyncRuntimeProviderGlitch).busy);
    },
    timeout: const Timeout(Duration(minutes: 10)),
    skip: server.isEmpty
        ? 'Set LIVE_SYNC_TEST_URL to an isolated PostgreSQL test server'
        : false,
  );
}
