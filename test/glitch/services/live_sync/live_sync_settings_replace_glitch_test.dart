import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/extension_reading_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/protocol_v3_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/glitch/services/reader/reading_session_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';

class _ClientGlitch extends http.BaseClient {
  final inner = IOClient(HttpClient());
  final pushes = <({int status, int changes, int settings})>[];
  bool Function()? readWhen;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path.endsWith('/snapshot') && (readWhen?.call() ?? false)) {
      readWhen = null;
      readingSessionActiveGlitch = true;
    }
    final response = await inner.send(request);
    if (request is http.Request && request.url.path.endsWith('/push')) {
      final body = jsonDecode(
        utf8.decode(
          request.headers['Content-Encoding'] == 'gzip'
              ? gzip.decode(request.bodyBytes)
              : request.bodyBytes,
        ),
      );
      var changes = 0, settings = 0;
      for (final group in body['groups'] as List) {
        final count = (group['changes'] as List).length;
        changes += count;
        if (group['entity']['kind'] == 'settings') settings += count;
      }
      pushes.add((
        status: response.statusCode,
        changes: changes,
        settings: settings,
      ));
    }
    return response;
  }

  @override
  void close() => inner.close();
}

class _DevicesGlitch {
  _DevicesGlitch(this.server) {
    HttpOverrides.global = null;
  }
  final String server;
  late final client = _ClientGlitch();
  late final api = LiveSyncApiGlitch(client);
  final root = Directory.systemTemp.createTempSync('live_settings_replace');
  final databases = <Isar>[];
  final sessions = <LiveSyncSessionGlitch>[];
  final overrides = HttpOverrides.current;
  ProviderContainer? container;
  static const password = 'a sufficiently long test password';

  Future<void> create(int sources) async {
    final email =
        'settings-${DateTime.now().microsecondsSinceEpoch}@example.com';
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
              'device_name': 'settings-$i',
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
        name: 'settings$i',
        directory: dir.path,
      );
      databases.add(db);
      db.writeTxnSync(() {
        db.settings.putSync(Settings());
        final work = Manga(
          source: 'source1',
          sourceId: 1,
          lang: 'ko',
          name: 'work$i',
          link: '/work$i',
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
            name: 'chapter',
            url: '/work$i/1',
            isRead: true,
            lastPageRead: '3',
          ),
        );
        for (var s = 1; s <= sources; s++) {
          db.sources.putSync(
            Source(
              id: s,
              name: 'source$s',
              lang: 'ko',
              isAdded: true,
              isPinned: (s + i) % 3 == 0,
              sourceCode: 'test',
              repo: Repo(jsonUrl: 'https://example.com/repo'),
            ),
          );
        }
      });
      await File('${dir.path}/${ExtensionReadingStoreGlitch.fileName}')
          .writeAsString(
            jsonEncode({
              for (var s = 1 + i * 20; s <= sources + i * 20; s++)
                '$s': i == 0 ? 'rtl' : 'webtoon',
            }),
          );
    }
  }

  Future<void> close() async {
    readingSessionActiveGlitch = false;
    container?.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 200));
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
  }

  Future<LiveSyncRuntimeGlitch> open(int device, {bool live = true}) async {
    container?.dispose();
    container = null;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    app.isar = databases[device];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => '${root.path}/$device',
        );
    await ExtensionReadingGlitch.load();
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
    final runtime = container!.read(liveSyncRuntimeProviderGlitch.notifier);
    if (live) {
      await container!
          .read(liveSyncAccountProviderGlitch.notifier)
          .selectLive(true);
      runtime.wake(immediate: true);
    }
    return runtime;
  }

  Future<void> settled(LiveSyncRuntimeGlitch runtime) async {
    final deadline = DateTime.now().add(const Duration(minutes: 2));
    var quiet = 0;
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final state = container!.read(liveSyncRuntimeProviderGlitch);
      quiet = !state.busy && state.pending == 0 && runtime.initialized
          ? quiet + 1
          : 0;
      if (quiet == 100) {
        expect(state.error, isNull);
        expect(state.conflicts, 0);
        return;
      }
    }
    fail(
      'sync did not settle: ${container!.read(liveSyncRuntimeProviderGlitch).error}',
    );
  }

  Future<void> setMode(int source, ReaderMode? mode) => container!
      .read(extensionReadingGlitchProvider.notifier)
      .setMode(source, mode);

  Future<Map<String, dynamic>> serverSettings() async {
    final snapshot = await api.request(
      server,
      'snapshot',
      token: container!
          .read(liveSyncAccountProviderGlitch)
          .session!
          .accessToken,
      body: {},
    );
    final state = (snapshot['items'] as List).firstWhere(
      (item) =>
          item['entity']['kind'] == 'settings' &&
          item['entity']['url'] == 'glitch',
    );
    return {
      for (final entry in (state['fields'] as Map).entries)
        (entry.key as String).substring('preference.'.length):
            entry.value['value']['value'],
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const server = String.fromEnvironment('LIVE_SYNC_TEST_URL');

  test(
    'a peer that starts reading while it receives a replacement applies the server settings before sending its own',
    () async {
      final devices = _DevicesGlitch(server);
      addTearDown(devices.close);
      await devices.create(60);
      var runtime = await devices.open(0, live: false);
      await runtime.start(replace: false, preferLocal: false);
      await devices.settled(runtime);
      runtime = await devices.open(1, live: false);
      await runtime.start(replace: false, preferLocal: false);
      await devices.settled(runtime);

      runtime = await devices.open(0);
      await devices.settled(runtime);
      await devices.setMode(5, null);
      await devices.setMode(500, ReaderMode.ltr);
      await devices.settled(runtime);
      await runtime.start(replace: false, preferLocal: true);
      await devices.settled(runtime);
      final replaced = await devices.serverSettings();
      expect(replaced['extension_reading.5'], isNull);
      expect(replaced['extension_reading.500'], 'ltr');

      devices.client.pushes.clear();
      devices.client.readWhen = () =>
          devices.container
              ?.read(liveSyncRuntimeProviderGlitch.notifier)
              .journal
              ?.getSync('control', 'library_replacement_pending') !=
          null;
      runtime = await devices.open(1);
      await devices.settled(runtime);
      expect(readingSessionActiveGlitch, isTrue);
      expect(runtime.journal!.getSync('local', 'settings/glitch'), isNull);
      expect(ExtensionReadingGlitch.current.containsKey(5), isTrue);
      expect(devices.client.pushes.where((push) => push.settings > 0), isEmpty);

      readingSessionActiveGlitch = false;
      runtime.wake(immediate: true);
      await devices.settled(runtime);
      expect(devices.client.pushes.where((push) => push.settings > 0), isEmpty);
      expect(ExtensionReadingGlitch.current.containsKey(5), isFalse);
      expect(ExtensionReadingGlitch.current[500], ReaderMode.ltr);
      expect(await devices.serverSettings(), replaced);

      await devices.setMode(7, null);
      await devices.setMode(700, ReaderMode.ltr);
      runtime.wake(immediate: true);
      await devices.settled(runtime);
      expect(
        devices.client.pushes.fold(0, (total, push) => total + push.settings),
        2,
      );
      final edited = await devices.serverSettings();
      expect(edited['extension_reading.7'], isNull);
      expect(edited['extension_reading.700'], 'ltr');
      expect(edited['extension_reading.5'], isNull);

      runtime = await devices.open(0);
      await devices.settled(runtime);
      expect(ExtensionReadingGlitch.current.containsKey(7), isFalse);
      expect(ExtensionReadingGlitch.current[700], ReaderMode.ltr);
      expect(ExtensionReadingGlitch.current.containsKey(5), isFalse);
    },
    skip: server.isEmpty,
    timeout: const Timeout(Duration(minutes: 10)),
  );

  test(
    'an unsent whole-map change from before the upgrade keeps its removal',
    () async {
      final devices = _DevicesGlitch(server);
      addTearDown(devices.close);
      await devices.create(30);
      final runtime = await devices.open(0, live: false);
      await runtime.start(replace: false, preferLocal: false);
      await devices.settled(runtime);
      final j = runtime.journal!;
      devices.client.pushes.clear();
      j.db.writeTxnSync(() {
        final row = j.getSync('local', 'settings/glitch')!;
        final data = liveSyncMapGlitch(jsonDecode(row.data));
        final value = liveSyncMapGlitch(data['value']);
        final whole = <String, dynamic>{};
        for (final key in value.keys.toList()) {
          if (key.startsWith('extension_reading.')) {
            whole[key.substring(18)] = value.remove(key);
          }
        }
        value['extension_reading'] = whole;
        data['value'] = value;
        row.data = jsonEncode(data);
        j.records.putSync(row);
        j.captureSync(
          LiveSyncSettingsGlitch({
            ...value,
            'extension_reading': {...whole, '777': 'ltr'}..remove('3'),
          }),
        );
      });
      await devices.container!
          .read(extensionReadingGlitchProvider.notifier)
          .replaceModes(
            {...ExtensionReadingGlitch.current, 777: ReaderMode.ltr}..remove(3),
          );
      runtime.wake(immediate: true);
      await devices.settled(runtime);
      expect(
        devices.client.pushes.fold(0, (total, push) => total + push.settings),
        anyOf(1, 2),
      );
      final settings = await devices.serverSettings();
      expect(settings['extension_reading.3'], isNull);
      expect(settings.containsKey('extension_reading.3'), isTrue);
      expect(settings['extension_reading.777'], 'ltr');
      expect((settings['extension_reading'] as Map).containsKey('3'), isFalse);
    },
    skip: server.isEmpty,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'settings beyond the batch limit upload in parts, and the whole batch an older app saved still gets through',
    () async {
      final devices = _DevicesGlitch(server);
      addTearDown(devices.close);
      await devices.create(800);
      var runtime = await devices.open(0, live: false);
      await runtime.start(replace: false, preferLocal: false);
      await devices.settled(runtime);
      final sent = devices.client.pushes.toList();
      expect(sent.every((push) => push.status == 200), isTrue);
      expect(sent.every((push) => push.changes <= 1000), isTrue);
      final total = sent.fold(0, (sum, push) => sum + push.settings);
      expect(total, greaterThan(1000));
      final uploaded = await devices.serverSettings();
      expect(
        uploaded.keys.where((key) => key.startsWith('extension_reading.')),
        hasLength(800),
      );

      final j = runtime.journal!;
      devices.container!.dispose();
      devices.container = null;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      late int saved;
      j.db.writeTxnSync(() {
        final local = j.getSync('local', 'settings/glitch')!;
        final value = liveSyncMapGlitch(jsonDecode(local.data)['value']);
        j.records.deleteSync(local.id);
        j.records.deleteByKeySync(j.recordKey('remote', 'settings/glitch'));
        j.captureSync(LiveSyncSettingsGlitch(value));
        final row = j.records
            .where()
            .scopeKindEqualTo(j.scope, 'outbox')
            .findAllSync()
            .single;
        final event = LiveSyncCodecGlitch(j).prepare(row);
        final mutations = (event['mutations'] as List)
            .cast<Map<String, dynamic>>();
        saved = mutations.length;
        row
          ..data = jsonEncode(event)
          ..sealed = true;
        j.records.putSync(row);
        j.records.putSync(
          j.row('control', 'batch_v3', {
            'request': liveSyncBatchV3Glitch(j, mutations),
            'rows': [row.id],
          }),
        );
      });
      expect(saved, greaterThan(1000));
      devices.client.pushes.clear();
      runtime = await devices.open(0);
      await devices.settled(runtime);
      final resent = devices.client.pushes;
      expect(resent.first.changes, saved);
      expect(
        resent
            .where((push) => push.status == 200)
            .fold(0, (sum, push) => sum + push.settings),
        saved,
      );
      expect(
        resent
            .skip(1)
            .every((push) => push.status == 200 && push.changes <= 1000),
        isTrue,
      );
      expect(await devices.serverSettings(), uploaded);
      expect(
        jsonDecode(
          runtime.journal!.getSync('remote', 'settings/glitch')!.data,
        )['fields'],
        hasLength(greaterThanOrEqualTo(saved)),
      );
    },
    skip: server.isEmpty,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
