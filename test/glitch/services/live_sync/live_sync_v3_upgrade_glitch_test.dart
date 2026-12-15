import 'package:mangayomi/glitch/providers/browse_layout_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';

import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';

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
import 'package:mangayomi/glitch/services/live_sync/title_settings_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';

import 'package:mangayomi/glitch/services/live_sync/outbox_glitch.dart';

class _UpgradeClientGlitch extends http.BaseClient {
  final inner = IOClient(HttpClient());
  bool v3 = true, interrupt = false, legacy = false;
  int snapshots = 0;
  bool receiptSnapshot = false;
  final receiptRequests = <String>[];
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await inner.send(request);
    if (request.url.path.endsWith('/info')) {
      final body = jsonDecode(
        await response.stream.bytesToString(),
      ) as Map<String, dynamic>;
      if (!v3) (body['capabilities'] as List).remove('sync_v3');
      if (!legacy) (body['capabilities'] as List).remove('sync_v2');
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(body))),
        response.statusCode,
        headers: {...response.headers}..remove('content-length'),
      );
    }
    if (receiptSnapshot &&
        request.url.path.endsWith('/v3/push') &&
        response.statusCode == 200) {
      receiptRequests.add((request as http.Request).body);
      final body = jsonDecode(
        await response.stream.bytesToString(),
      ) as Map<String, dynamic>;
      body['states'] = [];
      body['resnapshot'] = true;
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(body))),
        response.statusCode,
        headers: {...response.headers}..remove('content-length'),
      );
    }
    if (request.url.path.endsWith('/v3/snapshot')) {
      snapshots++;
      if (interrupt) {
        await response.stream.drain<void>();
        throw const SocketException('interrupted initial v3 snapshot');
      }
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
    'v2 pending retry survives interrupted v3 migration and restart',
    () async {
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final root = Directory.systemTemp.createTempSync('live_replace');
      final client = _UpgradeClientGlitch();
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
                readMode: () async => client.v3,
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

      addWork(databases[0], 'old');
      var runtime = await open(0);
      await runtime.start(replace: false, preferLocal: false);
      await settled(runtime);
      final journal = runtime.journal!;
      container!.dispose();
      container = null;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final db = databases[0];
      var work = db.mangas.where().findFirstSync()!;
      db.writeTxnSync(() {
        work.name = 'pending acknowledged';
        db.mangas.putSync(work);
        journal.captureSync(work);
      });
      final sender = LiveSyncOutboxGlitch(journal, (body) async {
        await api.request(
          server,
          'push',
          protocol: 3,
          token: sessions[0].accessToken,
          body: body,
        );
        throw const LiveSyncErrorGlitch('network_error');
      }, protocol: 3);
      await expectLater(sender.push(), throwsA(isA<LiveSyncErrorGlitch>()));
      expect(journal.getSync('control', 'batch_v3'), isNotNull);
      void legacyBatch() {
        db.writeTxnSync(() {
          final saved = journal.getSync('control', 'batch_v3')!;
          journal.records.putSync(
            journal.row('control', 'batch_v2', jsonDecode(saved.data)),
          );
          journal.records.deleteSync(saved.id);
        });
      }

      legacyBatch();
      db.writeTxnSync(() {
        work = db.mangas.getSync(work.id!)!;
        work.name = 'pending descendant';
        db.mangas.putSync(work);
        journal.captureSync(work);
      });
      expect(
        journal.records
            .where()
            .scopeKindEqualTo(journal.scope, 'outbox')
            .countSync(),
        greaterThanOrEqualTo(2),
      );
      db.writeTxnSync(() {
        journal.records.deleteByKeySync(
          journal.recordKey('control', 'sync_protocol'),
        );
        journal.records.deleteByKeySync(
          journal.recordKey('control', 'v3_migration_backup'),
        );
      });
      final beforeInterruptedSnapshot = client.snapshots;
      client.interrupt = true;
      runtime = await open(0);
      final interrupted = DateTime.now().add(const Duration(minutes: 2));
      while (DateTime.now().isBefore(interrupted)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final state = container!.read(liveSyncRuntimeProviderGlitch);
        if (!state.busy && state.error == 'network_error') break;
      }
      expect(
        container!.read(liveSyncRuntimeProviderGlitch).error,
        'network_error',
      );
      expect(client.snapshots, beforeInterruptedSnapshot + 3);
      expect(journal.getSync('control', 'sync_protocol'), isNull);
      expect(journal.getSync('control', 'batch_v2'), isNull);
      final backup = journal.getSync('control', 'v3_migration_backup')!;
      expect(File(jsonDecode(backup.data) as String).existsSync(), true);
      client.interrupt = false;
      runtime = await open(0);
      await settled(runtime);
      expect(journal.getSync('control', 'sync_protocol')!.data, '3');
      expect(db.mangas.getSync(work.id!)!.name, 'pending descendant');
      expect(
        journal.records
            .where()
            .scopeKindEqualTo(journal.scope, 'conflict')
            .countSync(),
        1,
      );
      final snapshots = client.snapshots;
      runtime = await open(0);
      await settled(runtime);
      expect(client.snapshots, snapshots);
      final snapshot = await api.request(
        server,
        'snapshot',
        protocol: 3,
        token: sessions[0].accessToken,
      );
      expect(
        (snapshot['items'] as List)
            .where((s) => s['entity']['kind'] == 'work')
            .single['fields']['metadata']['value']['name'],
        'pending acknowledged',
      );
      const translation = PageTranslateSettingGlitch(
        enabled: true,
        source: 'ja',
        target: 'ko',
        ocr: 'assistant:nova',
      );
      runtime.wake(immediate: true);
      expect(container!.read(liveSyncRuntimeProviderGlitch).busy, true);
      await runtime.enableSetting('page_translate', preferServer: false);
      await container!
          .read(pageTranslateProviderGlitch.notifier)
          .set(translation);
      await container!
          .read(pageTranslateOverrideProviderGlitch(work.id!).notifier)
          .set(translation);
      final titleKey = (await readTitleSettingsGlitch(journal)).keys
          .singleWhere((key) => key.startsWith('title_ocr.'));
      Future<void> expectServerTranslation(String key, Object? expected) async {
        runtime.wake(immediate: true);
        Object? actual;
        final deadline = DateTime.now().add(const Duration(minutes: 2));
        while (DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          Map<String, dynamic> response;
          try {
            response = await api.request(
              server,
              'snapshot',
              protocol: 3,
              token: sessions[0].accessToken,
            );
          } on LiveSyncErrorGlitch catch (error) {
            if (error.code != 'unavailable') rethrow;
            continue;
          }
          final settings = (response['items'] as List)
              .where(
                (s) =>
                    s['entity']['kind'] == 'settings' &&
                    s['entity']['url'] == 'glitch',
              )
              .firstOrNull;
          final field = settings?['fields']['preference.$key'];
          actual = field?['value']?['value'];
          if (field != null &&
              const DeepCollectionEquality().equals(actual, expected)) {
            return;
          }
        }
        expect(actual, expected);
      }

      await expectServerTranslation('page_translate', translation.toJson());
      await expectServerTranslation(
        titleKey,
        (await readTitleSettingsGlitch(journal))[titleKey],
      );
      await settled(runtime);
      await PageTranslateOverrideGlitch.resetAll();
      await expectServerTranslation(
        titleKey,
        (await readTitleSettingsGlitch(journal))[titleKey],
      );
      await settled(runtime);
      expect(
        (await container!.read(pageTranslateProviderGlitch.future)).toJson(),
        translation.toJson(),
      );
      await runtime.enableSetting('browse_settings', preferServer: false);
      final browse = container!.read(browseLayoutProviderGlitch.notifier);
      await browse.setHidden(true);
      await browse.setOrder(ItemType.novel, ['b' * 64, 'a' * 64]);
      await browse.setSwapPopularLatest(true);
      final layout = await container!.read(browseLayoutProviderGlitch.future);
      await expectServerTranslation(
        'browse.layout',
        liveSyncBrowseLayoutGlitch(layout),
      );
      await expectServerTranslation('client.browse_swap_popular_latest', true);
      await settled(runtime);
      await container!
          .read(liveSyncSettingsProviderGlitch.notifier)
          .select('browse_settings', false);
      await browse.apply(defaultBrowseLayoutGlitch);
      await settled(runtime);
      await runtime.enableSetting('browse_settings', preferServer: true);
      expect(await container!.read(browseLayoutProviderGlitch.future), layout);
      await settled(runtime);
      final beforeReceiptSnapshot = client.snapshots;
      client.receiptSnapshot = true;
      db.writeTxnSync(() {
        work = db.mangas.getSync(work.id!)!..name = 'receipt snapshot';
        db.mangas.putSync(work);
        journal.captureSync(work);
      });
      await settled(runtime);
      expect(client.snapshots, beforeReceiptSnapshot + 1);
      expect(client.receiptRequests.length, greaterThanOrEqualTo(2));
      expect(client.receiptRequests.toSet(), hasLength(1));
      expect(db.mangas.getSync(work.id!)!.name, 'receipt snapshot');
      expect(journal.getSync('control', 'batch_v3'), isNull);
      client.receiptSnapshot = false;
      container!.dispose();
      container = null;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      db.writeTxnSync(() {
        work = db.mangas.getSync(work.id!)!..name = 'offline after retirement';
        db.mangas.putSync(work);
        journal.captureSync(work);
        journal.records.deleteByKeySync(
          journal.recordKey('control', 'sync_protocol'),
        );
      });
      final unresolved = LiveSyncOutboxGlitch(journal, (_) async {
        throw const LiveSyncErrorGlitch('network_error');
      }, protocol: 3);
      await expectLater(unresolved.push(), throwsA(isA<LiveSyncErrorGlitch>()));
      legacyBatch();
      client.legacy = false;
      runtime = await open(0);
      await settled(runtime);
      expect(journal.getSync('control', 'sync_protocol')!.data, '3');
      expect(db.mangas.getSync(work.id!)!.name, 'offline after retirement');
      final conflicts = journal.records
          .where()
          .scopeKindEqualTo(journal.scope, 'conflict')
          .findAllSync();
      expect(conflicts, hasLength(2));
      expect(
        jsonDecode(conflicts.last.data)['reason'],
        'protocol_migration_review',
      );
      expect(
        jsonDecode(conflicts.last.data)['event']['after']['name'],
        'offline after retirement',
      );
    },
    skip: server.isEmpty,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
