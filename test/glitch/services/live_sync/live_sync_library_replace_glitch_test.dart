import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:http/http.dart' as http;
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/glitch/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart';

class _LostCommitClient extends http.BaseClient {
  final inner = IOClient(HttpClient());
  bool lost = false;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await inner.send(request);
    if (!lost &&
        request is http.Request &&
        request.url.path.endsWith('/replace-library') &&
        jsonDecode(request.body)['action'] == 'commit') {
      lost = true;
      await response.stream.drain<void>();
      throw const SocketException('simulated lost commit response');
    }
    return response;
  }

  @override
  void close() => inner.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const server = String.fromEnvironment('LIVE_SYNC_TEST_URL');
  test(
    'device replacement removes old data on an offline signed-in peer',
    () async {
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final root = Directory.systemTemp.createTempSync('live_replace');
      final client = _LostCommitClient();
      final api = LiveSyncApiGlitch(client);
      final databases = <Isar>[];
      final sessions = <LiveSyncSessionGlitch>[];
      ProviderContainer? container;
      const password = 'a sufficiently long test password';
      final email =
          'replace-${DateTime.now().microsecondsSinceEpoch}@example.com';
      addTearDown(() async {
        container?.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (sessions.isNotEmpty) {
          await api.request(
            server,
            'account',
            method: 'DELETE',
            token: sessions.first.accessToken,
            body: {'password': password},
          );
        }
        client.close();
        for (final db in databases) {
          await db.close(deleteFromDisk: true);
        }
        root.deleteSync(recursive: true);
        HttpOverrides.global = overrides;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null,
            );
      });
      await Isar.initializeIsarCore(download: true);
      await api.request(
        server,
        'register',
        body: {'email': email, 'password': password},
      );
      for (var i = 0; i < 2; i++) {
        sessions.add(
          LiveSyncSessionGlitch(
            server,
            await api.request(
              server,
              'login',
              body: {
                'email': email,
                'password': password,
                'device_name': 'replace-$i',
              },
            ),
          ),
        );
        final dir = Directory('${root.path}/$i')..createSync();
        final db = await Isar.open(
          [
            LiveSyncRecordGlitchSchema,
            MangaSchema,
            ChapterSchema,
            SourceSchema,
            SettingsSchema,
            CategorySchema,
            HistorySchema,
            DownloadSchema,
            UpdateSchema,
            SyncChapterAliasGlitchSchema,
          ],
          name: 'replace$i',
          directory: dir.path,
        );
        databases.add(db);
        db.writeTxnSync(() {
          db.settings.putSync(Settings());
          db.sources.putSync(
            Source(
              id: 1,
              name: 'source',
              lang: 'ko',
              isAdded: true,
              sourceCode: 'test',
              repo: Repo(jsonUrl: 'https://example.com/repo'),
            ),
          );
        });
      }
      Future<LiveSyncRuntimeGlitch> open(int device) async {
        container?.dispose();
        container = null;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        app.isar = databases[device];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              (_) async => '${root.path}/$device',
            );
        final session = sessions[device];
        container = ProviderContainer(
          overrides: [
            liveSyncStoreProviderGlitch.overrideWithValue(
              LiveSyncStoreGlitch(
                read: () async =>
                    jsonEncode({'server': server, 'session': session.data}),
                write: (_) async {},
                readMode: () async => false,
                writeMode: (_) async {},
              ),
            ),
            liveSyncApiProviderGlitch.overrideWithValue(api),
          ],
        );
        await container!.read(liveSyncAccountProviderGlitch.notifier).ready;
        return container!.read(liveSyncRuntimeProviderGlitch.notifier);
      }

      Future<void> settled(LiveSyncRuntimeGlitch runtime) async {
        final deadline = DateTime.now().add(const Duration(minutes: 2));
        while (DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          final state = container!.read(liveSyncRuntimeProviderGlitch);
          if (!state.busy && state.pending == 0 && runtime.initialized) {
            expect(state.error, isNull);
            return;
          }
        }
        fail(
          'sync did not settle: ${container!.read(liveSyncRuntimeProviderGlitch).error}',
        );
      }

      void addWork(Isar db, String name) {
        db.writeTxnSync(() {
          final work = Manga(
            source: 'source',
            sourceId: 1,
            lang: 'ko',
            name: name,
            link: '/$name',
            favorite: true,
            genre: [],
            author: '',
            artist: '',
            imageUrl: '',
            description: '',
            status: Status.ongoing,
          );
          db.mangas.putSync(work);
          db.chapters.putSync(
            Chapter(
              mangaId: work.id,
              name: name,
              url: '/$name/1',
              isRead: true,
              isBookmarked: true,
              lastPageRead: '12',
            ),
          );
        });
      }

      Set<String?> favorites(Isar db) => db.mangas
          .where()
          .findAllSync()
          .where((m) => m.favorite == true)
          .map((m) => m.name)
          .toSet();
      addWork(databases[0], 'old');
      var runtime = await open(0);
      await runtime.start(replace: false, preferLocal: false);
      await settled(runtime);
      final offlineJournal = runtime.journal!;
      addWork(databases[1], 'new');
      databases[1].writeTxnSync(() {
        final work = databases[1].mangas.where().findFirstSync()!;
        databases[1].mangas.putSync(work..categories = [99]);
        final chapter = databases[1].chapters.where().findFirstSync()!;
        for (var i = 1; i <= 2; i++) {
          databases[1].historys.putSync(
            History(
              itemType: ItemType.manga,
              chapterId: chapter.id,
              mangaId: chapter.mangaId,
              date: '${1700000000000 + i}',
              readingTimeSeconds: i * 10,
            ),
          );
        }
      });
      databases[1].writeTxnSync(() {
        final local = Manga(
          name: 'archive',
          source: 'local',
          sourceId: null,
          lang: '',
          link: '/archive',
          artist: '',
          author: '',
          description: '',
          genre: [],
          imageUrl: '',
          status: Status.unknown,
          favorite: true,
          isLocalArchive: true,
        );
        databases[1].mangas.putSync(local);
        final chapter = Chapter(
          mangaId: local.id,
          name: 'archive chapter',
          url: '/archive/1',
          isRead: true,
          archivePath: '/local/archive.cbz',
        );
        databases[1].chapters.putSync(chapter);
        databases[1].historys.putSync(
          History(
            itemType: ItemType.manga,
            chapterId: chapter.id,
            mangaId: local.id,
            date: '1700000000000',
          ),
        );
      });
      runtime = await open(1);
      await runtime.start(replace: false, preferLocal: true);
      await settled(runtime);
      expect(favorites(databases[1]), {'new', 'archive'});
      final epoch = runtime.journal!.getSync('control', 'library_epoch')!.data;
      expect(jsonDecode(epoch), isNotEmpty);
      expect(client.lost, true);
      final sourceJournal = runtime.journal!;
      databases[0].writeTxnSync(() {
        final old = databases[0].mangas.where().findFirstSync()!;
        old.name = 'offline edit';
        databases[0].mangas.putSync(old);
        offlineJournal.captureSync(old);
        databases[0].downloads.putSync(
          Download(
            id: 99,
            succeeded: 1,
            failed: 0,
            total: 1,
            isDownload: true,
            isStartDownload: false,
          ),
        );
      });
      expect(
        offlineJournal.records
            .where()
            .scopeKindEqualTo(offlineJournal.scope, 'outbox')
            .countSync(),
        greaterThan(0),
      );
      expect(
        File(container!.read(liveSyncRuntimeProviderGlitch).backup!)
            .existsSync(),
        true,
      );

      runtime = await open(0);
      await container!
          .read(liveSyncAccountProviderGlitch.notifier)
          .selectLive(true);
      runtime.wake(immediate: true);
      await settled(runtime);
      expect(favorites(databases[0]), {'new'});
      expect(
        databases[0].historys.where().findAllSync().single.readingTimeSeconds,
        20,
      );
      expect(databases[0].downloads.getSync(99)!.isDownload, true);
      expect(runtime.journal!.getSync('control', 'library_epoch')!.data, epoch);
      expect(
        runtime.journal!.getSync('control', 'library_replacement_pending'),
        isNull,
      );
      final chapters = databases[0].chapters.where().findAllSync();
      expect(chapters.singleWhere((c) => c.url == '/old/1').isRead, false);
      expect(
        chapters.singleWhere((c) => c.url == '/old/1').isBookmarked,
        false,
      );
      expect(chapters.singleWhere((c) => c.url == '/new/1').isRead, true);
      expect(
        File(container!.read(liveSyncRuntimeProviderGlitch).backup!)
            .existsSync(),
        true,
      );
      expect(container!.read(liveSyncAccountProviderGlitch).session, isNotNull);

      databases[0].writeTxnSync(() {
        final chapter = databases[0].chapters.where().findAllSync().singleWhere(
          (c) => c.url == '/new/1',
        );
        chapter.isRead = false;
        databases[0].chapters.putSync(chapter);
        runtime.journal!.captureSync(chapter);
      });
      runtime.wake(immediate: true);
      await settled(runtime);
      final snapshot = await api.request(
        server,
        'snapshot',
        protocol: 3,
        token: sessions[0].accessToken,
        body: {},
      );
      final remoteChapter = (snapshot['items'] as List).singleWhere(
        (e) => e['entity']['kind'] == 'chapter',
      );
      expect(remoteChapter['fields']['read_state']['value']['read'], false);

      databases[0].writeTxnSync(() {
        for (final work in databases[0].mangas.where().findAllSync()) {
          work.favorite = false;
          databases[0].mangas.putSync(work);
        }
      });
      await runtime.adoptLocal();
      await settled(runtime);
      expect(favorites(databases[0]), isEmpty);
      databases[1].writeTxnSync(() {
        sourceJournal.records.putSync(
          sourceJournal.row(
            'control',
            'library_replacement_pending',
            jsonDecode(sourceJournal.getSync('control', 'backup')!.data),
          ),
        );
      });
      runtime = await open(1);
      await container!
          .read(liveSyncAccountProviderGlitch.notifier)
          .selectLive(true);
      runtime.wake(immediate: true);
      await settled(runtime);
      expect(favorites(databases[1]), {'archive'});
      expect(
        databases[1].chapters
            .where()
            .findAllSync()
            .singleWhere((c) => c.url == '/archive/1')
            .isRead,
        true,
      );
      final archive = databases[1].mangas.where().findAllSync().singleWhere(
        (m) => m.isLocalArchive == true,
      );
      expect(
        databases[1].historys.where().mangaIdEqualTo(archive.id).countSync(),
        1,
      );

      databases[1].writeTxnSync(() {
        databases[1].mangas.putSync(
          Manga(
            name: 'Missing extension',
            artist: '',
            author: '',
            description: '',
            genre: [],
            imageUrl: '',
            status: Status.unknown,
            sourceId: 999,
            source: 'missing',
            lang: 'ko',
            link: '/missing',
            favorite: true,
          ),
        );
        databases[1].mangas.putSync(
          Manga(
            name: 'Valid work',
            artist: '',
            author: '',
            description: '',
            genre: [],
            imageUrl: '',
            status: Status.unknown,
            source: 'source',
            lang: 'ko',
            sourceId: 1,
            link: '/valid',
            favorite: true,
          ),
        );
        for (final id in [832, 833, 836]) {
          databases[1].historys.putSync(
            History(
              id: id,
              itemType: ItemType.manga,
              chapterId: 99999,
              mangaId: 99999,
              date: '2026-11-10',
            ),
          );
        }
      });
      await runtime.adoptLocal();
      final failure = runtime.replacementFailure!;
      expect(failure['count'], 4);
      expect(failure['skipped'], true);
      expect(container!.read(liveSyncRuntimeProviderGlitch).error, isNull);
      expect(
        File(container!.read(liveSyncRuntimeProviderGlitch).backup!)
            .existsSync(),
        true,
      );
      for (final id in [832, 833, 836]) {
        expect(failure['items'], contains(containsPair('name', 'history/$id')));
      }
      expect(
        failure['items'],
        contains(containsPair('name', 'Missing extension')),
      );
      expect(
        (failure['items'] as List).first['reason'],
        'missing_local_identity',
      );
      expect(
        (failure['items'] as List).first['missing_local_key'],
        'source/999',
      );
      final unchanged = await api.request(
        server,
        'snapshot',
        protocol: 3,
        token: sessions[1].accessToken,
        body: {},
      );
      expect(
        (unchanged['items'] as List)
            .where((e) => e['entity']['kind'] == 'work')
            .map((e) => e['entity']['url']),
        contains('/valid'),
      );
      expect(
        (unchanged['items'] as List)
            .where((e) => e['entity']['kind'] == 'work')
            .map((e) => e['entity']['url']),
        isNot(contains('/missing')),
      );
      runtime = await open(1);
      await container!
          .read(liveSyncAccountProviderGlitch.notifier)
          .selectLive(true);
      expect(runtime.replacementFailure, failure);
      await settled(runtime);
      databases[1].writeTxnSync(() {
        databases[1].mangas.putSync(
          Manga(
            name: 'Invalid URL',
            artist: '',
            author: '',
            description: '',
            genre: [],
            imageUrl: '',
            status: Status.unknown,
            source: 'source',
            lang: 'ko',
            sourceId: 1,
            link: '',
            favorite: true,
          ),
        );
      });
      await runtime.adoptLocal();
      expect(runtime.replacementFailure!['skipped'], false);
      final afterInvalid = await api.request(
        server,
        'snapshot',
        protocol: 3,
        token: sessions[1].accessToken,
        body: {},
      );
      expect(afterInvalid['library_epoch'], unchanged['library_epoch']);
      expect(afterInvalid['items'], unchanged['items']);
    },
    skip: server.isEmpty,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
