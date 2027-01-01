import 'package:mangayomi/modules/mass_migration/services/migration_glitch.dart';
import 'package:mangayomi/models/track.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:http/http.dart' as http;
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const server = String.fromEnvironment('LIVE_SYNC_TEST_URL');
  test(
    'source migration removes the old favorite on both clients, including offline migration',
    () async {
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final client = http.Client();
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
        TrackSchema,
        ChapterSchema,
        CategorySchema,
        HistorySchema,
        DownloadSchema,
        SettingsSchema,
        SourceSchema,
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
      for (var i = 0; i < sessions.length; i++) {
        final snapshot = await api.request(
          server,
          'snapshot',
          token: sessions[i].accessToken,
        );
        databases[i].writeTxnSync(() {
          journals[i].records.putAllSync([
            journals[i].row('control', 'cursor', snapshot['cursor']),
            journals[i].row(
              'control',
              'library_epoch',
              snapshot['library_epoch'],
            ),
            journals[i].row('control', 'sync_protocol', 3),
          ]);
        });
      }
      Future<Map<String, dynamic>> send(int i, Map<String, dynamic> body) =>
          api.request(
            server,
            'push',
            protocol: 3,
            token: sessions[i].accessToken,
            body: body,
          );
      final senders = [
        for (var i = 0; i < 2; i++)
          LiveSyncOutboxGlitch(
            journals[i],
            (body) => send(i, body),
            protocol: 3,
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
            'pull',
            protocol: 3,
            body: {'cursor': cursor == null ? '' : jsonDecode(cursor.data)},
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

      final a = databases[0];
      final destination = Source(
        id: 2,
        name: 'destination',
        lang: 'ko',
        isAdded: true,
        sourceCode: 'test',
        repo: Repo(jsonUrl: 'https://example.com/destination'),
      );
      for (final db in databases) {
        db.writeTxnSync(() => db.sources.putSync(destination));
      }
      app.isar = a;
      for (final synced in [true, false]) {
        final old = Manga(
          source: 'source',
          author: '',
          artist: '',
          genre: [],
          imageUrl: '',
          lang: 'ko',
          link: '/migration/$synced',
          name: 'migration $synced',
          status: Status.ongoing,
          description: '',
          sourceId: 1,
          favorite: true,
        );
        late Chapter chapter;
        a.writeTxnSync(() {
          a.mangas.liveGlitch.putSync(old);
          chapter = Chapter(
            mangaId: old.id,
            name: 'Chapter 1',
            url: '/old/$synced/1',
            isRead: true,
            isBookmarked: true,
            lastPageRead: '12',
          )..manga.value = old;
          a.chapters.liveGlitch.putSync(chapter);
          chapter.manga.saveSync();
          final history = History(
            mangaId: old.id,
            chapterId: chapter.id,
            itemType: old.itemType,
            date: '1700000000000',
          )..chapter.value = chapter;
          a.historys.liveGlitch.putSync(history);
          history.chapter.saveSync();
        });
        if (synced) {
          await push(0);
          await pull(0);
          await pull(1);
        }
        final preview = MManga(
          name: old.name,
          link: '/migrated/$synced',
          chapters: [MChapter(name: 'Chapter 1', url: '/new/$synced/1')],
        );
        await migrateLibraryItemGlitch(old, preview, preview, destination);
        await push(0);
        await pull(0);
        await pull(1);
        final snapshot = await api.request(
          server,
          'snapshot',
          protocol: 3,
          token: sessions[0].accessToken,
        );
        a.writeTxnSync(() {
          for (final raw in snapshot['items'] as List) {
            LiveSyncApplyGlitch(journals[0])
                .apply(liveSyncMapGlitch(raw), reading: false);
          }
        });
        for (final db in databases) {
          final favorites = db.mangas
              .filter()
              .nameEqualTo(old.name)
              .favoriteEqualTo(true)
              .findAllSync();
          expect(favorites, hasLength(1));
          expect(favorites.single.sourceId, 2);
          final previous = db.mangas
              .filter()
              .sourceIdEqualTo(1)
              .linkEqualTo(old.link)
              .findAllSync()
              .single;
          expect(previous.favorite, false);
          final nextChapter = db.chapters
              .filter()
              .mangaIdEqualTo(favorites.single.id)
              .findAllSync()
              .single;
          expect(nextChapter.isRead, true);
          expect(nextChapter.isBookmarked, true);
          expect(nextChapter.lastPageRead, '12');
          expect(
            db.chapters
                .filter()
                .mangaIdEqualTo(previous.id)
                .findAllSync()
                .single
                .isRead,
            true,
          );
          expect(
            db.historys.filter().chapterIdEqualTo(nextChapter.id).countSync(),
            1,
          );
        }
        expect(
          journals[0].records
              .where()
              .scopeKindEqualTo(journals[0].scope, 'conflict')
              .countSync(),
          0,
        );
        expect(
          journals[0].records
              .where()
              .scopeKindEqualTo(journals[0].scope, 'parked')
              .countSync(),
          0,
        );
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
    skip: server.isEmpty
        ? 'Set LIVE_SYNC_TEST_URL to an isolated PostgreSQL test server'
        : false,
  );
}
