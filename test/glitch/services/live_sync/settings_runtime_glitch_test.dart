import 'dart:async';

import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/source_preference_repository.dart';
import 'package:mangayomi/services/extension_preferences_service.dart';

import 'package:crypto/crypto.dart';
import 'package:mangayomi/eval/mihon/source_glitch.dart';
import 'package:mangayomi/services/live_sync/installed_extensions_glitch.dart';
import 'package:mangayomi/services/live_sync/extension_preferences_glitch.dart';
import 'package:mangayomi/services/extension_repositories_glitch.dart';
import 'package:mangayomi/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/services/upscale/upscale_glitch.dart';

import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_cookies_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_secrets_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_devices_glitch.dart';
import 'package:mangayomi/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/http/m_client.dart';

import '../../eval/mihon/native_library_glitch.dart';

const _settingsEntity = '{"kind":"settings","url":"glitch"}';
const _compatKey = 'client.e2ee.ai_api_key.openai_compatible';
const _secret = 'sk-compat-SECRET-1234';

class _Server {
  _Server({this.readerSettings = false, this.devices = false});
  final bool devices;
  bool stateKnown = false;
  final knownBodies = <Map<String, dynamic>>[];
  int unchangedStates = 0;
  bool offline = false;
  int encryptedRequests = 0;
  final vault = <String, dynamic>{
    'domain': e2eeVaultDomainGlitch,
    'generation': 0,
    'version': 0,
    'vault': '',
    'verify_key': '',
    'recovery': '',
    'requests': [],
    'approvals': [],
  };
  final bool readerSettings;
  final url = 'http://127.0.0.1:9';
  final states = <String, Map<String, dynamic>>{};
  bool allSettings = false;
  bool repositories = false;
  bool extensions = false;
  bool preferences = false;
  var revision = 0;
  final sent = <Map<String, dynamic>>[];

  Map<String, dynamic> get fields =>
      liveSyncMapGlitch(states[_settingsEntity]?['fields']);
  dynamic value(String key) => liveSyncMapGlitch(
    liveSyncMapGlitch(fields['preference.$key'])['value'],
  )['value'];

  void set(Map entity, String field, dynamic value) {
    final id = jsonEncode(entity);
    final state = states.putIfAbsent(
      id,
      () => {
        'id': 'state-${states.length}',
        'entity': entity,
        'generation': '1',
        'read_generation': '1',
        'lifecycle_revision': '1',
        'deleted': false,
        'fields': <String, dynamic>{},
      },
    );
    state['revision'] = '${++revision}';
    (state['fields'] as Map)[field] = {
      'revision': '$revision',
      'value': {'value': value},
    };
  }

  final requests = <String, int>{};
  int sentBytes = 0, receivedBytes = 0;
  Duration latency = Duration.zero;
  int requestMicros = 0;
  late final client = MockClient((request) async {
    final watch = Stopwatch()..start();
    final path = request.url.path.split('/').last;
    requests.update(path, (n) => n + 1, ifAbsent: () => 1);
    sentBytes += request.bodyBytes.length;
    if (latency != Duration.zero) await Future<void>.delayed(latency);
    final response = await _respond(request);
    receivedBytes += response.bodyBytes.length;
    requestMicros += watch.elapsedMicroseconds;
    return response;
  });

  void measure(String phase, Stopwatch watch) {
    debugPrintSynchronously(
      'SETTINGS_METRIC ${jsonEncode({'phase': phase, 'requests': requests, 'sent_bytes': sentBytes, 'received_bytes': receivedBytes, 'elapsed_ms': watch.elapsedMilliseconds, 'request_ms': requestMicros / 1000})}',
    );
    requests.clear();
    sentBytes = receivedBytes = requestMicros = 0;
    watch.reset();
  }

  Future<http.Response> _respond(http.Request request) async {
    final path = request.url.path.split('/').last;
    if (request.url.path.contains('/e2ee-fresh/')) encryptedRequests++;
    if (path == 'account') return http.Response('{}', 200);
    if (path == 'info') {
      return http.Response(
        jsonEncode({
          'protocol': 3,
          'sync_ready': true,
          'capabilities': [
            'sync_v3',
            'accounts',
            if (stateKnown) 'e2ee_state_known_v1',
            if (repositories || extensions || preferences) 'settings_groups',
            if (preferences) 'extension_preferences',
            if (extensions) ...['glitch_settings_2', 'extension_versions'],
            'client_settings',
            if (allSettings) ...[
              'settings_groups',
              'extended_settings',
              'glitch_settings_2',
            ],
            if (devices) ...[e2eeSasGlitch, e2eeVaultDomainGlitch],
            if (readerSettings) ...[
              'page_translate',
              'title_reader_settings',
              'library_update',
            ],
          ],
        }),
        200,
      );
    }
    if (devices && path == 'state') {
      if (offline) return http.Response('{}', 503);
      final body = Map<String, dynamic>.from(jsonDecode(request.body));
      knownBodies.add(body);
      if (stateKnown && body['known'] is Map && vault['generation'] != 0) {
        final known = body['known'] as Map;
        if (known['generation'] == vault['generation'] &&
            known['version'] == vault['version'] &&
            known['hash'] == E2eeSnapshotGlitch(vault).knownHash) {
          unchangedStates++;
          return http.Response(
            jsonEncode({
              for (final key in [
                'domain',
                'generation',
                'version',
                'requests',
                'approvals',
              ])
                key: vault[key],
              'unchanged': true,
            }),
            200,
          );
        }
      }
      return http.Response(
        jsonEncode({
          ...vault,
          'legacy': {
            for (final e in fields.entries)
              if (e.key.startsWith('preference.client.e2ee.')) e.key: e.value,
          },
        }),
        200,
      );
    }
    if (devices && path == 'commit') {
      final body = jsonDecode(request.body) as Map;
      for (final key in [
        'generation',
        'version',
        'vault',
        'verify_key',
        'recovery',
      ]) {
        vault[key] = body[key];
      }
      return http.Response('{}', 200);
    }
    if (path == 'snapshot') {
      return http.Response(
        jsonEncode({
          'items': states.values.toList(),
          'cursor': '$revision',
          'sequence': '0',
          'next_page': '',
        }),
        200,
      );
    }
    if (path == 'pull') {
      final cursor = int.parse(jsonDecode(request.body)['cursor'] as String);
      return http.Response(
        jsonEncode({
          'changes': [
            for (final state in states.values)
              if (int.parse(state['revision'] as String) > cursor) state,
          ],
          'next_cursor': '$revision',
          'has_more': false,
        }),
        200,
      );
    }
    expect(path, 'push');
    final body = jsonDecode(
      request.headers['Content-Encoding'] == 'gzip'
          ? utf8.decode(gzip.decode(request.bodyBytes))
          : request.body,
    );
    final acks = <Map<String, dynamic>>[];
    for (final group in body['groups'] as List) {
      for (final change in group['changes'] as List) {
        final mutation = <String, dynamic>{
          ...liveSyncMapGlitch(change),
          'entity': group['entity'],
        };
        sent.add(mutation);
        set(
          group['entity'] as Map,
          mutation['field'] as String,
          liveSyncMapGlitch(mutation['value'])['value'],
        );
        acks.add({
          'id': mutation['id'],
          'status': 'accepted',
          'revision': '$revision',
          'state_id': states[jsonEncode(group['entity'])]!['id'],
        });
      }
    }
    return http.Response(
      jsonEncode({
        'id': body['id'],
        'sequence': body['sequence'],
        'acks': acks,
        'states': [],
      }),
      200,
    );
  }
}

class _Device {
  _Device(this.name, Directory root, this.server)
    : dir = Directory('${root.path}/$name')..createSync(recursive: true);
  final String name;
  final Directory dir;
  final _Server server;
  final secure = <String, String>{};
  late Isar db;
  late LiveSyncJournalGlitch journal;
  ProviderContainer? container;

  File file(String name) => File('${dir.path}/$name');

  Future<void> open({bool initialize = true}) async {
    db = await Isar.open(
      [
        LiveSyncRecordGlitchSchema,
        MangaSchema,
        ChapterSchema,
        SourceSchema,
        if (server.preferences) ...[
          SourcePreferenceSchema,
          SourcePreferenceStringValueSchema,
        ],
        SettingsSchema,
        CategorySchema,
        HistorySchema,
        DownloadSchema,
      ],
      directory: dir.path,
      name: name,
    );
    journal = LiveSyncJournalGlitch(
      db,
      LiveSyncSessionGlitch(server.url, _session).scope,
    );
    if (!initialize) return;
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
  }

  Map<String, dynamic> get _session {
    final now = DateTime.now();
    return {
      'account_id': 'A',
      'device_id': 'device-$name',
      'email': 'A@example.com',
      'access_token': 'access-$name',
      'refresh_token': 'refresh-$name',
      'access_expires': now.add(const Duration(days: 1)).toIso8601String(),
      'refresh_expires': now.add(const Duration(days: 90)).toIso8601String(),
    };
  }

  Future<LiveSyncRuntimeGlitch> use() async {
    app.isar = db;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final args = call.arguments as Map;
        final key = args['key'] as String?;
        switch (call.method) {
          case 'read':
            return secure[key];
          case 'write':
            secure[key!] = args['value'] as String;
          case 'delete':
            secure.remove(key);
          case 'containsKey':
            return secure.containsKey(key);
        }
        return null;
      },
    );
    E2eeSecretsGlitch.reset();
    E2eeSecretsGlitch.readStore = () async =>
        secure[E2eeSecretsGlitch.storageKey];
    E2eeSecretsGlitch.writeStore = (value) async {
      if (value == null) {
        secure.remove(E2eeSecretsGlitch.storageKey);
      } else {
        secure[E2eeSecretsGlitch.storageKey] = value;
      }
    };
    aiApiPresetKeyGlitch(null);
    aiApiSettingGlitch.current = aiApiSettingGlitch.fallback;
    RemoteUpscaleConfigStoreGlitch.reset();
    container = ProviderContainer(
      overrides: [
        liveSyncStoreProviderGlitch.overrideWithValue(
          LiveSyncStoreGlitch(
            read: () async =>
                jsonEncode({'server': server.url, 'session': _session}),
            write: (_) async {},
            readMode: () async => true,
            writeMode: (_) async {},
          ),
        ),
        liveSyncApiProviderGlitch.overrideWithValue(
          LiveSyncApiGlitch(server.client),
        ),
      ],
    );
    await container!.read(liveSyncAccountProviderGlitch.notifier).ready;
    return container!.read(liveSyncRuntimeProviderGlitch.notifier);
  }

  Future<void> waitFor(bool Function() done, String reason) async {
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (!done() && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(
      done(),
      isTrue,
      reason:
          '$reason (error=${container!.read(liveSyncRuntimeProviderGlitch).error})',
    );
  }

  Future<void> settle() async {
    bool idle() {
      final state = container!.read(liveSyncRuntimeProviderGlitch);
      return !state.busy && state.pending == 0;
    }

    await waitFor(idle, 'sync did not settle');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await waitFor(idle, 'sync did not settle');
    expect(
      container!.read(liveSyncRuntimeProviderGlitch).error,
      anyOf(isNull, 'events_unavailable'),
    );
  }

  Future<void> close() async {
    container?.dispose();
    container = null;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    LiveSyncJournalGlitch.active.remove(db);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('settings startup, incremental, unchanged, reconnect and queued adoption metrics', () async {
    await Isar.initializeIsarCore(download: true);
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    final root = Directory.systemTemp.createTempSync('live_menu_metrics');
    final server = _Server()
      ..repositories = true
      ..latency = const Duration(milliseconds: 20);
    final a = _Device('metrics', root, server);
    await a.open();
    addTearDown(() async {
      await a.close();
      await a.db.close(deleteFromDisk: true);
      E2eeSecretsGlitch.reset();
      root.deleteSync(recursive: true);
      for (final channel in [
        'plugins.flutter.io/path_provider',
        'plugins.it_nomads.com/flutter_secure_storage',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(channel), null);
      }
    });
    final watch = Stopwatch()..start();
    var runtime = await a.use();
    await a.waitFor(() => server.sent.isNotEmpty, 'initial settings push');
    await a.settle();
    server.measure('initial', watch);
    await a.container!
        .read(libraryUpdateConfigGlitchProvider.notifier)
        .updateValues(hideToast: true);
    runtime.wake(immediate: true);
    await a.waitFor(
      () => server.value('client.library_update_hide_toast') == true,
      'incremental push',
    );
    await a.settle();
    server.measure('incremental', watch);
    runtime.wake(immediate: true);
    await a.settle();
    expect(server.requests['push'] ?? 0, 0);
    server.measure('unchanged', watch);
    await a.close();
    runtime = await a.use();
    await a.settle();
    expect(server.requests['push'] ?? 0, 0);
    server.measure('reconnect', watch);
    await a.close();
    a
        .file('glitch_live_sync_settings.json')
        .writeAsStringSync(
          jsonEncode({
            'version': 2,
            'disabled': [
              'sni_fragmentation',
              'ignore_certificate_errors',
              'library_update',
              'reader_keys',
            ],
          }),
        );
    a.db.writeTxnSync(() {
      a.journal.records.putSync(
        a.journal.row('control', 'setting_starts', {
          'sni_fragmentation': true,
          'ignore_certificate_errors': true,
          'library_update': true,
          'reader_keys': true,
        }),
      );
    });
    runtime = await a.use();
    await a.waitFor(
      () => runtime.settingStartsGlitch.value.isEmpty,
      'queued settings enabled',
    );
    await a.settle();
    server.measure('queued_adoption', watch);
  });

  for (final legacy in [true, false]) {
    test(
      'pending parent adoption respects selection format legacy=$legacy',
      () async {
        final overrides = HttpOverrides.current;
        HttpOverrides.global = null;
        await Isar.initializeIsarCore(download: true);
        final root = Directory.systemTemp.createTempSync('live_menu_upgrade');
        final server = _Server()..allSettings = true;
        final a = _Device('upgrade', root, server);
        await a.open();
        addTearDown(() async {
          await a.close();
          await a.db.close(deleteFromDisk: true);
          E2eeSecretsGlitch.reset();
          root.deleteSync(recursive: true);
          HttpOverrides.global = overrides;
          for (final channel in [
            'plugins.flutter.io/path_provider',
            'plugins.it_nomads.com/flutter_secure_storage',
          ]) {
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(MethodChannel(channel), null);
          }
        });
        a
            .file('glitch_live_sync_settings.json')
            .writeAsStringSync(
              jsonEncode({
                if (!legacy) 'version': 2,
                'disabled': ['general_settings', 'network_settings'],
              }),
            );
        a.db.writeTxnSync(
          () => a.journal.records.putSync(
            a.journal.row('control', 'setting_starts', {
              'general_settings': false,
            }),
          ),
        );
        final runtime = await a.use();
        await a.waitFor(
          () => runtime.settingStartsGlitch.value.isEmpty,
          'pending parent',
        );
        await a.settle();
        final selected = await a.container!.read(
          liveSyncSettingsProviderGlitch.future,
        );
        expect(selected, contains('general_settings'));
        expect(selected.contains('network_settings'), legacy);
        await a.close();
        await a.use();
        await a.settle();
        expect(
          (await a.container!.read(liveSyncSettingsProviderGlitch.future))
              .contains('network_settings'),
          legacy,
        );
      },
    );
  }

  test('split switches gate sending and receiving independently', () async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    await Isar.initializeIsarCore(download: true);
    final root = Directory.systemTemp.createTempSync('live_menu_selection');
    final server = _Server()..allSettings = true;
    final a = _Device('selection', root, server);
    await a.open();
    final incoming = <String, dynamic>{
      'general.userAgent': 'peer-agent',
      'general.autoLibraryUpdateInterval': 24,
      'appearance.useFloatingNavigationBar': true,
      'library.showUpdatesBadge': false,
      'general.hideNotificationContent': true,
      'general.clearChapterCacheOnAppLaunch': true,
      'general.checkForAppUpdates': false,
      'general.updateProgressAfterReading': false,
    };
    final groups = incoming.keys.map(liveSyncSettingGroupGlitch).toSet();
    a
        .file('glitch_live_sync_settings.json')
        .writeAsStringSync(
          jsonEncode({'version': 2, 'disabled': groups.toList()}),
        );
    for (final entry in incoming.entries) {
      server.set(
        {'kind': 'settings', 'url': 'glitch'},
        'preference.${entry.key}',
        entry.value,
      );
    }
    addTearDown(() async {
      await a.close();
      await a.db.close(deleteFromDisk: true);
      E2eeSecretsGlitch.reset();
      root.deleteSync(recursive: true);
      HttpOverrides.global = overrides;
      for (final channel in [
        'plugins.flutter.io/path_provider',
        'plugins.it_nomads.com/flutter_secure_storage',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(channel), null);
      }
    });
    final defaults = liveSyncAppSettingsGlitch(a.db.settings.getSync(227)!);
    final runtime = await a.use();
    await a.settle();
    for (final key in incoming.keys) {
      expect(
        liveSyncAppSettingsGlitch(a.db.settings.getSync(227)!)[key],
        defaults[key],
        reason: key,
      );
    }
    expect(
      server.sent.where(
        (m) => incoming.containsKey(
          (m['field'] as String).substring('preference.'.length),
        ),
      ),
      isEmpty,
    );
    for (final entry in incoming.entries) {
      final group = liveSyncSettingGroupGlitch(entry.key);
      await runtime.enableSetting(group, preferServer: true);
      await a.settle();
      expect(
        liveSyncAppSettingsGlitch(a.db.settings.getSync(227)!)[entry.key],
        entry.value,
        reason: entry.key,
      );
      groups.remove(group);
      final selection = a.container!
          .read(liveSyncSettingsProviderGlitch)
          .requireValue;
      expect(selection.intersection(groups), isEmpty);
      a.db.writeTxnSync(() {
        final settings = a.db.settings.getSync(227)!;
        applyLiveSyncAppSettingsGlitch(settings, {
          entry.key: defaults[entry.key],
        });
        settingsRepository.putSyncIn(a.db, settings);
      });
      runtime.wake(immediate: true);
      await a.waitFor(
        () => server.value(entry.key) == defaults[entry.key],
        'selected change ${entry.key}',
      );
      await a.settle();
    }
  });

  test(
    'installed extensions survive a missing repository and a restart',
    () async {
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      await Isar.initializeIsarCore(download: false);
      final root = Directory.systemTemp.createTempSync('live_extensions');
      final site = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final server = _Server()..extensions = true;
      final a = _Device('a', root, server), b = _Device('b', root, server);
      await a.open();
      await b.open();
      addTearDown(() async {
        await site.close(force: true);
        for (final d in [a, b]) {
          await d.close();
          await d.db.close(deleteFromDisk: true);
        }
        E2eeSecretsGlitch.reset();
        root.deleteSync(recursive: true);
        HttpOverrides.global = overrides;
        for (final channel in [
          'plugins.flutter.io/path_provider',
          'plugins.it_nomads.com/flutter_secure_storage',
        ]) {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(MethodChannel(channel), null);
        }
      });
      final repo = Repo(
        jsonUrl: 'http://127.0.0.1:${site.port}/index.min.json',
      );
      const id = '1538249443376436084';
      final source = Source(
        id: 'mihon-$id'.hashCode,
        name: 'xkcd',
        lang: 'en',
        baseUrl: 'https://xkcd.com',
        repo: repo,
        version: '1.6.2',
        isAdded: true,
      )..sourceCodeLanguage = SourceCodeLanguage.mihon;
      preserveMihonIdGlitch(source, id);
      final key = extensionPreferenceSourceGlitch(source);
      final other = Source(
        id: 12,
        lang: 'ko',
        repo: repo,
        version: '1.0-beta',
        isAdded: true,
      );
      final second = extensionPreferenceSourceGlitch(other);
      final apk = Platform.environment['SYNC_XKCD_APK'];
      if (apk != null) {
        expect(
          sha256.convert(File(apk).readAsBytesSync()).toString(),
          '5f2a425b6ed0801758fa3ad0117e9bee5c4604093d333b0802a1630df4678082',
        );
        loadNativeLibraryGlitch(Platform.environment['MIHON_TEST_LIBRARY']!);
      }
      int downloads = 0;
      int catalogs = 0;
      site.listen((request) async {
        if (request.uri.path == '/repo.json') {
          request.response.statusCode = 404;
        } else if (request.uri.path == '/index.min.json') {
          catalogs++;
          request.response.write(
            jsonEncode([
              {
                'name': 'xkcd',
                'pkg': 'eu.kanade.tachiyomi.extension.all.xkcd',
                'version': '1.6.2',
                'code': 2,
                'nsfw': 0,
                'lang': 'all',
                'apk': 'test.apk',
                'sources': [
                  {
                    'name': 'xkcd',
                    'lang': 'en',
                    'id': id,
                    'baseUrl': 'https://xkcd.com',
                  },
                ],
              },
            ]),
          );
        } else {
          expect(request.uri.path, '/apk/test.apk');
          downloads++;
          if (downloads == 1 || apk == null) {
            request.response.statusCode = 503;
          } else {
            request.response.add(File(apk).readAsBytesSync());
          }
        }
        await request.response.close();
      });
      a.db.writeTxnSync(
        () => a.db.sources.putAllSync([
          source,
          other,
          Source(
            id: 13,
            isAdded: true,
            repo: Repo(jsonUrl: 'https://example.org/index.json?private=1'),
          ),
          Source(id: 14, isAdded: true, isLocal: true, repo: repo),
        ]),
      );
      await a.use();
      await a.waitFor(
        () => server.value('installed_extensions')?.length == 2,
        'installed list',
      );
      await a.settle();
      expect(
        server.value('installed_extensions'),
        unorderedEquals([key, second]),
      );
      expect(server.value('installed_extension_versions'), {key: '1.6.2'});
      await a.close();
      final bOnly = Source(
        id: 27,
        lang: 'en',
        repo: repo,
        version: '3',
        isAdded: true,
      );
      b.db.writeTxnSync(() => b.db.sources.putSync(bOnly));
      await b.use();
      await b.waitFor(
        () => pendingInstallsGlitch(b.journal).containsKey(key),
        'queued before registration',
      );
      await b.settle();
      await b.waitFor(
        () => server.value('installed_extensions')?.length == 3,
        'union after joining',
      );
      expect(
        server.value('installed_extensions'),
        unorderedEquals([key, second, extensionPreferenceSourceGlitch(bOnly)]),
      );
      expect(catalogs, 0);
      expect(pendingInstallsGlitch(b.journal), {key: '1.6.2', second: ''});
      await b.close();
      final quiet = server.revision;
      await a.use();
      await a.settle();
      await a.close();
      await b.use();
      await b.settle();
      expect(server.revision, quiet);
      await b.close();
      b.db.writeTxnSync(
        () => b.db.settings.putSync(
          b.db.settings.getSync(227)!..mangaExtensionsRepo = [repo],
        ),
      );
      await b.use();
      await b.waitFor(() => downloads == 1, 'retry after restart');
      await b.settle();
      expect(pendingInstallsGlitch(b.journal).keys, contains(key));
      expect(b.db.sources.getSync(source.id!), isNull);
      expect(server.value('installed_extensions'), contains(key));
      await b.close();
      await b.use();
      await b.waitFor(() => downloads >= 2, 'retry failed download');
      if (apk != null) {
        await b.waitFor(
          () => !pendingInstallsGlitch(b.journal).containsKey(key),
          'installed original APK',
        );
        final installed = b.db.sources.getSync(source.id!)!;
        expect(mihonIdGlitch(installed), id);
        expect(installed.version, '1.6.2');
        expect(installed.sourceCode, base64Encode(File(apk).readAsBytesSync()));
        expect(pendingInstallsGlitch(b.journal), {second: ''});
        final saved = Source.fromJson(installed.toJson())
          ..version = '1.5'
          ..isPinned = true;
        b.db.writeTxnSync(() {
          b.db.sources.putSync(saved);
          stageExtensionInstallsGlitch(b.journal, [key], {key: '1.6.2'});
        });
        expect(pendingInstallsGlitch(b.journal), {key: '1.6.2'});
        final before = downloads;
        await installLiveSyncExtensionsGlitch(b.db, [
          key,
        ], () => downloads == before);
        expect(downloads, before + 1);
        expect(b.db.sources.getSync(source.id!)!.version, '1.5');
        await installLiveSyncExtensionsGlitch(b.db, [key], () => true);
        expect(b.db.sources.getSync(source.id!)!.version, '1.6.2');
        expect(b.db.sources.getSync(source.id!)!.isPinned, true);
      }
      await b.settle();
      await b.close();
      b.db.writeTxnSync(() {
        stageExtensionInstallsGlitch(b.journal, [second], {second: '3'});
        expect(pendingInstallsGlitch(b.journal), {second: '3'});
        stageExtensionInstallsGlitch(b.journal, [], {});
      });
      expect(pendingInstallsGlitch(b.journal), isEmpty);
      expect(b.db.sources.getSync(bOnly.id!)!.isAdded, true);
      final count = downloads;
      b.db.writeTxnSync(
        () => b.db.sources.putSync(
          Source(
            id: source.id,
            isAdded: true,
            lang: 'en',
            repo: Repo(jsonUrl: 'https://other.invalid/index.json'),
            version: '1.0',
          )..sourceCodeLanguage = SourceCodeLanguage.mihon,
        ),
      );
      await installLiveSyncExtensionsGlitch(b.db, [key], () => true);
      expect(downloads, count);
      expect(b.db.sources.getSync(source.id!)!.version, '1.0');
      if (apk != null) {
        final prefix = base64Encode(File(apk).readAsBytesSync())
            .substring(0, 128);
        expect(jsonEncode(server.sent), isNot(contains(prefix)));
      }
    },
  );

  test(
    'queued defaults cannot restore cleared local text while choices sync',
    () async {
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = overrides);
      await Isar.initializeIsarCore(download: false);
      final root = Directory.systemTemp.createTempSync('live_source_prefs');
      final server = _Server()..preferences = true;
      final a = _Device('a', root, server), b = _Device('b', root, server);
      await a.open();
      await b.open();
      addTearDown(() async {
        for (final d in [a, b]) {
          await d.close();
          await d.db.close(deleteFromDisk: true);
        }
        E2eeSecretsGlitch.reset();
        root.deleteSync(recursive: true);
        for (final channel in [
          'plugins.flutter.io/path_provider',
          'plugins.it_nomads.com/flutter_secure_storage',
        ]) {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(MethodChannel(channel), null);
        }
      });

      final source = Source(
        id: 81,
        isAdded: true,
        lang: 'ko',
        name: 'Test',
        repo: Repo(jsonUrl: 'https://repo.invalid/ko'),
      )..sourceCodeLanguage = SourceCodeLanguage.javascript;
      SourcePreference address(String value, [int id = 81]) => SourcePreference(
        sourceId: id,
        key: 'base_url',
        editTextPreference: EditTextPreference(value: value),
      );
      SourcePreference flag(bool value) => SourcePreference(
        sourceId: 81,
        key: 'show',
        checkBoxPreference: CheckBoxPreference(value: value),
      );
      final key = extensionPreferenceKeyGlitch(
        extensionPreferenceSourceGlitch(source),
        'show',
      );
      for (final d in [a, b]) {
        d.db.writeTxnSync(() {
          d.db.sources.putSync(source);
          d.db.sourcePreferences.putSync(flag(d == a));
          if (d == a) d.db.sourcePreferences.putSync(flag(false));
          if (d == b) d.db.sourcePreferences.putSync(address('local-only'));
          d.db.sourcePreferences.putSync(address('other', 82));
        });
      }
      app.isar = a.db;
      expect(sourcePreferenceRepository.findByKey(81, 'base_url'), isNull);
      final gate = Completer<void>();
      final waiting = dbWriteQueue.run(() => gate.future);
      setPreferenceSetting(address('default'), source, onlyIfAbsent: true);
      setPreferenceSetting(address('default'), source, onlyIfAbsent: true);
      setPreferenceSetting(address(''), source);
      setPreferenceSetting(address('late'), source, onlyIfAbsent: true);
      gate.complete();
      await waiting;
      Future<void> settle() => dbWriteQueue.run(() async {});
      await settle();
      List<SourcePreference> rows() => a.db.sourcePreferences
          .filter()
          .sourceIdEqualTo(81)
          .keyEqualTo('base_url')
          .findAllSync();
      expect(rows().single.editTextPreference!.value, '');
      a.db.writeTxnSync(
        () => a.db.sourcePreferences.putSync(address('obsolete')),
      );
      expect(getPreferenceValue(81, 'base_url'), '');
      await settle();
      expect(rows().single.editTextPreference!.value, '');
      expect(getPreferenceValue(82, 'base_url'), 'other');
      expect(liveSyncExtensionPreferencesGlitch(a.db)[key]['value'], true);
      await a.use();
      await a.waitFor(
        () => server.value(key)?['value'] == true,
        'choice upload',
      );
      await a.settle();
      await a.close();
      await a.db.close();
      await b.use();
      await b.waitFor(
        () => getPreferenceValue(81, 'show') == true,
        'choice download',
      );
      expect(getPreferenceValue(81, 'base_url'), 'local-only');
      final settings = b.container!.read(
        liveSyncSettingsProviderGlitch.notifier,
      );
      await settings.select('extension_preferences', false);
      setPreferenceSetting(flag(false), source);
      await settle();
      await b.settle();
      expect(server.value(key)['value'], true);
      await settings.select('extension_preferences', true);
      await b.settle();
      setPreferenceSetting(flag(false), source);
      await settle();
      await b.waitFor(
        () => server.value(key)?['value'] == false,
        'choice return',
      );
      await b.close();
      await a.open(initialize: false);
      await a.use();
      await a.waitFor(
        () => getPreferenceValue(81, 'show') == false,
        'choice returned',
      );
      expect(getPreferenceValue(81, 'base_url'), '');
      expect(jsonEncode(server.sent), isNot(contains('base_url')));
      expect(jsonEncode(server.sent), isNot(contains('local-only')));
      expect(jsonEncode(server.sent), isNot(contains('obsolete')));
    },
  );

  test('repository migration, old client edit and deletion converge across two journals', () async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    await Isar.initializeIsarCore(download: false);
    final root = Directory.systemTemp.createTempSync('live_repositories');
    final server = _Server()..repositories = true;
    final a = _Device('a', root, server), b = _Device('b', root, server);
    await a.open();
    await b.open();
    addTearDown(() async {
      for (final d in [a, b]) {
        await d.close();
        await d.db.close(deleteFromDisk: true);
      }
      E2eeSecretsGlitch.reset();
      root.deleteSync(recursive: true);
      for (final channel in [
        'plugins.flutter.io/path_provider',
        'plugins.it_nomads.com/flutter_secure_storage',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(channel), null);
      }
    });
    const key = 'browse.mangaExtensionsRepo';
    const tail = 'client.repositories.manga.1';
    Repo repo(String n) => Repo(jsonUrl: 'https://repo.invalid/$n');
    void save(_Device d, List<Repo> repos) {
      d.db.writeTxnSync(
        () => d.db.settings.putSync(
          d.db.settings.getSync(227)!..mangaExtensionsRepo = repos,
        ),
      );
    }

    List<Repo> read(_Device d) =>
        repositoriesGlitch(d.db.settings.getSync(227)!);
    server.set(jsonDecode(_settingsEntity), 'preference.browse.showNSFW', true);
    save(a, List.generate(100, (i) => repo('a$i')));
    save(b, [repo('b'), repo('private?secret=SECRET')]);
    await a.use();
    await a.waitFor(() => server.value(key)?.length == 100, 'first list');
    await a.settle();
    await a.close();
    await b.use();
    await b.waitFor(
      () => server.value(tail)?.length == 1,
      'legacy device must merge local rows',
    );
    await b.settle();
    expect(read(b).length, 102);
    expect(jsonEncode(server.sent), isNot(contains('SECRET')));
    await b.close();
    await a.use();
    await a.waitFor(
      () => read(a).length == 101,
      'other device sees merged rows',
    );
    await a.settle();
    final stale = (server.value(key) as List).toList();
    final old = stale.toList()..removeAt(0);
    server.set(jsonDecode(_settingsEntity), 'preference.$key', old);
    a.container!
        .read(liveSyncRuntimeProviderGlitch.notifier)
        .wake(immediate: true);
    await a.waitFor(
      () => server.value(tail)?.isEmpty == true && read(a).length == 100,
      'old edit and page shrink',
    );
    await a.settle();
    expect(read(a).last.jsonUrl, repo('b').jsonUrl);
    expect(server.value('client.repositories.removed'), hasLength(1));
    server.set(jsonDecode(_settingsEntity), 'preference.$key', stale);
    a.container!
        .read(liveSyncRuntimeProviderGlitch.notifier)
        .wake(immediate: true);
    await a.waitFor(
      () => (server.value(key) as List).last['jsonUrl'] == repo('b').jsonUrl,
      'a stale first page cannot bring back a deleted row',
    );
    await a.settle();
    expect(read(a).first.jsonUrl, repo('a1').jsonUrl);
    expect(read(a), hasLength(100));
    save(a, []);
    await a.waitFor(() => server.value(key)?.isEmpty == true, 'delete');
    await a.settle();
    await a.close();
    await b.use();
    await b.waitFor(() => read(b).length == 1, 'peer applies delete');
    await b.settle();
    expect(read(b).single.jsonUrl, contains('SECRET'));
    final count = server.sent.length;
    b.container!
        .read(liveSyncRuntimeProviderGlitch.notifier)
        .wake(immediate: true);
    await b.settle();
    expect(server.sent.length, count);
  });

  test(
    'two devices round-trip translation options and canonical title overrides',
    () async {
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      await Isar.initializeIsarCore(download: true);
      final root = Directory.systemTemp.createTempSync('live_translation');
      final server = _Server(readerSettings: true);
      final a = _Device('a', root, server), b = _Device('b', root, server);
      await a.open();
      await b.open();
      addTearDown(() async {
        await a.close();
        await b.close();
        E2eeSecretsGlitch.reset();
        for (final d in [a, b]) {
          await d.db.close(deleteFromDisk: true);
        }
        root.deleteSync(recursive: true);
        HttpOverrides.global = overrides;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        for (final channel in [
          'plugins.flutter.io/path_provider',
          'plugins.it_nomads.com/flutter_secure_storage',
        ]) {
          messenger.setMockMethodCallHandler(MethodChannel(channel), null);
        }
      });
      for (final d in [a, b]) {
        d.db.writeTxnSync(() {
          for (var i = 0; i < 2; i++) {
            d.db.mangas.putSync(
              Manga.fromJson({
                'id': (d == a ? 10 : 90) + i,
                'sourceId': 1,
                'source': 'source',
                'link': '/book$i',
                'name': 'book$i',
                'status': 0,
                'favorite': false,
                'lang': 'ko',
                'itemType': i == 0 ? 0 : 2,
              }),
            );
          }
        });
      }
      const setting = PageTranslateSettingGlitch(
        enabled: true,
        source: 'ja',
        target: 'ko',
        ocr: 'device:nova',
        translator: 'gemini',
        compatible: true,
        consistencySummary: true,
      );
      await a.use();
      await a.settle();
      await a.container!
          .read(pageTranslateProviderGlitch.notifier)
          .set(setting);
      for (final id in [10, 11]) {
        await a.container!
            .read(pageTranslateOverrideProviderGlitch(id).notifier)
            .set(setting);
        await a.container!
            .read(mangaUpscaleOverrideProviderGlitch(id).notifier)
            .set(MangaUpscaleModeGlitch.remote);
      }
      await a.container!
          .read(libraryUpdateConfigGlitchProvider.notifier)
          .updateValues(concurrency: 5, refreshOnOpen: true);
      await a.waitFor(
        () =>
            server.value('client.library_update_refresh_on_open') == true &&
            server.value(
                  'client.page_translate_options',
                )?['consistencySummary'] ==
                true &&
            server.fields.keys
                    .where(
                      (k) => k.startsWith('preference.client.title_translate.'),
                    )
                    .length ==
                2,
        'new options must export without a manual sync',
      );
      await a.settle();
      await a.close();
      expect(server.value('client.page_translate_translator'), 'platform');
      expect(server.value('client.page_translate_gemini'), true);
      for (final field in server.fields.keys.where(
        (k) => k.startsWith('preference.client.title_translate.'),
      )) {
        expect(
          server.value(field.substring(11))['value']['translator'],
          'platform',
        );
        expect(
          server.value(
            field.substring(11).replaceFirst('title_translate', 'title_gemini'),
          ),
          true,
        );
      }
      expect(server.value('client.page_translate_options'), {
        'compatible': true,
        'consistencySummary': true,
      });
      b.db.writeTxnSync(
        () => b.journal.records.deleteSync(
          b.journal.getSync('control', 'initialized')!.id,
        ),
      );
      final initial = await b.use();
      await initial.start(replace: false, preferLocal: false);
      await b.settle();
      expect(
        b.container!.read(libraryUpdateConfigGlitchProvider),
        const LibraryUpdateConfigGlitch(concurrency: 5, refreshOnOpen: true),
      );
      expect(
        b.container!
            .read(pageTranslateProviderGlitch)
            .requireValue
            .effectiveConsistencySummary,
        false,
      );
      expect(
        b.container!
            .read(pageTranslateProviderGlitch)
            .requireValue
            .consistencySummary,
        isTrue,
      );
      for (final id in [90, 91]) {
        expect(
          (await b.container!.read(
            pageTranslateOverrideProviderGlitch(id).future,
          ))!.effectiveConsistencySummary,
          false,
        );
        expect(
          (await b.container!.read(
            pageTranslateOverrideProviderGlitch(id).future,
          ))!.toFileJson(),
          setting.toFileJson(),
        );
        expect(
          await b.container!.read(
            mangaUpscaleOverrideProviderGlitch(id).future,
          ),
          MangaUpscaleModeGlitch.remote,
        );
        expect(
          b.container!
              .read(effectivePageTranslateProviderGlitch(id))
              .requireValue
              .toFileJson(),
          setting.toFileJson(),
        );
      }
      final sent = server.sent.length;
      await b.settle();
      expect(server.sent.length, sent);
      final off = setting.copyWith(
        translator: 'platform',
        enabled: false,
        compatible: false,
        consistencySummary: false,
      );
      await b.container!.read(pageTranslateProviderGlitch.notifier).set(off);
      await b.container!
          .read(pageTranslateOverrideProviderGlitch(90).notifier)
          .set(off);
      await b.container!
          .read(mangaUpscaleOverrideProviderGlitch(90).notifier)
          .set(MangaUpscaleModeGlitch.off);
      await b.container!
          .read(pageTranslateOverrideProviderGlitch(91).notifier)
          .set(null);
      await b.container!
          .read(mangaUpscaleOverrideProviderGlitch(91).notifier)
          .set(null);
      await b.waitFor(
        () =>
            server.value('client.page_translate_options')?['compatible'] ==
            false,
        'explicit false must export',
      );
      await b.settle();
      await b.close();
      await a.use();
      await a.settle();
      expect(
        a.container!
            .read(pageTranslateProviderGlitch)
            .requireValue
            .consistencySummary,
        isFalse,
      );
      expect(
        (await a.container!.read(
          pageTranslateOverrideProviderGlitch(10).future,
        ))!.toFileJson(),
        off.toFileJson(),
      );
      expect(
        await a.container!.read(mangaUpscaleOverrideProviderGlitch(10).future),
        MangaUpscaleModeGlitch.off,
      );
      expect(
        await a.container!.read(pageTranslateOverrideProviderGlitch(11).future),
        isNull,
      );
      expect(
        await a.container!.read(mangaUpscaleOverrideProviderGlitch(11).future),
        isNull,
      );
      await a.container!
          .read(pageTranslateProviderGlitch.notifier)
          .set(setting);
      await a.container!
          .read(libraryUpdateConfigGlitchProvider.notifier)
          .updateValues(concurrency: 4);
      await a.waitFor(
        () =>
            server.value('library_update')?['concurrency'] == 4 &&
            server.value('client.page_translate_options')?['compatible'] ==
                true,
        'A changed global',
      );
      await a.settle();
      await a.close();
      b
          .file('glitch_live_sync_settings.json')
          .writeAsStringSync(
            jsonEncode({
              'disabled': ['page_translate', 'title_ocr', 'title_upscale'],
            }),
          );
      await b.use();
      await b.settle();
      expect(
        b.container!.read(libraryUpdateConfigGlitchProvider),
        const LibraryUpdateConfigGlitch(concurrency: 4, refreshOnOpen: true),
      );
      expect(
        b.container!
            .read(pageTranslateProviderGlitch)
            .requireValue
            .consistencySummary,
        isFalse,
      );
      expect(
        server.value('client.page_translate_options')['consistencySummary'],
        isTrue,
      );
      expect(jsonEncode(server.states), isNot(contains('context_snapshot')));
    },
  );

  test(
    'AI API settings saved on one device reach the other through the runtime',
    () async {
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      await Isar.initializeIsarCore(download: true);
      final root = Directory.systemTemp.createTempSync('live_ai_api');
      final server = _Server(devices: true)..stateKnown = true;
      final a = _Device('a', root, server), b = _Device('b', root, server);
      addTearDown(() async {
        await a.close();
        await b.close();
        E2eeSecretsGlitch.reset();
        aiApiPresetKeyGlitch(null);
        aiApiSettingGlitch.current = aiApiSettingGlitch.fallback;
        for (final device in [a, b]) {
          await device.db.close(deleteFromDisk: true);
        }
        root.deleteSync(recursive: true);
        HttpOverrides.global = overrides;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        for (final channel in [
          'plugins.flutter.io/path_provider',
          'plugins.it_nomads.com/flutter_secure_storage',
        ]) {
          messenger.setMockMethodCallHandler(MethodChannel(channel), null);
        }
      });
      await a.open();
      await b.open();

      var runtime = await a.use();
      await a.settle();
      final legacy = AiApiSettingGlitch(
        models: {'openai': 'gpt-6-luna', aiApiCompatibleGlitch: 'qwen3-local'},
        mangaInstructions: 'manga rules',
        novelInstructions: 'novel rules',
        compatibleUrl: aiApiCompatibleUrlGlitch(
          'http://10.0.0.5:8000/custom/path',
        )!.toString(),
        outputTokens: 4096,
      );
      final setting = legacy.copyWith(
        models: {...legacy.models, 'gemini': 'gemini-custom'},
        animeInstructions: 'anime rules',
      );
      await a.container!.read(aiApiProviderGlitch.notifier).set(setting);
      await a.waitFor(
        () =>
            jsonEncode(server.value('client.ai_api')) ==
                jsonEncode(legacy.copyWith(compatibleUrl: '').toJson()) &&
            server.value('client.gemini_model') == 'gemini-custom' &&
            server.value('client.anime_instructions') == 'anime rules',
        'saving on the AI API screen must capture and push by itself',
      );
      await a.settle();

      await AiApiKeysGlitch.write(aiApiCompatibleGlitch, _secret);
      expect(server.value(_compatKey), isNull);
      await a.settle();
      expect(jsonEncode(server.states), isNot(contains(_secret)));
      expect(jsonEncode(server.sent), isNot(contains(_secret)));
      await a.close();

      b
          .file('glitch_ai_api.json')
          .writeAsStringSync(
            jsonEncode({
              'models': {aiApiCompatibleGlitch: 'old-model'},
              'manga_instructions': 'old manga',
              'novel_instructions': 'old novel',
              'compatible_url': 'https://old.example/v1/',
            }),
          );
      b
          .file('glitch_live_sync_settings.json')
          .writeAsStringSync(
            jsonEncode({
              'disabled': [
                'page_translate',
                'title_ocr',
                'reader_keys',
                'novel_defaults',
                'extension_reading',
              ],
            }),
          );
      runtime = await b.use();
      await b.settle();
      await b.waitFor(
        () =>
            b.container!.read(aiApiProviderGlitch).value?.outputTokens == 4096,
        'initial ordinary settings',
      );
      final selected = await b.container!.read(
        liveSyncSettingsProviderGlitch.future,
      );
      expect(selected, isNot(contains('page_translate')));
      expect(selected, contains('ai_api'));
      final received = await b.container!.read(aiApiProviderGlitch.future);
      final kept = setting.copyWith(compatibleUrl: 'https://old.example/v1/');
      expect(received.toJson(), kept.toJson());
      expect(aiApiSettingGlitch.current.compatibleUrl, kept.compatibleUrl);
      expect(aiApiSettingGlitch.current.outputTokens, 4096);
      expect(aiApiSettingGlitch.current.animeInstructions, 'anime rules');
      expect(
        jsonDecode(b.file('glitch_ai_api.json').readAsStringSync()),
        kept.toJson(),
      );
      expect(await AiApiKeysGlitch.read(aiApiCompatibleGlitch), '');

      expect(await AiApiKeysGlitch.read(aiApiCompatibleGlitch), '');
      await b.settle();
      server.set(
        jsonDecode(_settingsEntity) as Map,
        'preference.client.ai_api',
        legacy
            .copyWith(
              compatibleUrl: 'https://untrusted.example/v1/',
              outputTokens: 8192,
            )
            .toJson(),
      );
      runtime.wake(immediate: true);
      await b.waitFor(
        () =>
            b.container!.read(aiApiProviderGlitch).value?.outputTokens == 8192,
        'ordinary options still update',
      );
      expect(
        b.container!.read(aiApiProviderGlitch).requireValue.animeInstructions,
        'anime rules',
      );
      expect(
        b.container!.read(aiApiProviderGlitch).requireValue.compatibleUrl,
        kept.compatibleUrl,
      );
      await b.settle();

      await b.container!
          .read(aiApiProviderGlitch.notifier)
          .set(received.copyWith(compatibleUrl: ''));
      await b.waitFor(
        () =>
            server.value('client.ai_api') is Map &&
            !(server.value('client.ai_api') as Map).containsKey(
              'compatible_url',
            ),
        'clearing the address must propagate',
      );
      await b.settle();
      await b.close();

      runtime = await a.use();
      await a.settle();
      final cleared = await a.container!.read(aiApiProviderGlitch.future);
      expect(cleared.compatibleUrl, setting.compatibleUrl);
      expect(cleared.model('gemini'), 'gemini-custom');
      expect(cleared.model(aiApiCompatibleGlitch), 'qwen3-local');
      expect(cleared.outputTokens, 4096);
      expect(cleared.animeInstructions, 'anime rules');
      expect(await AiApiKeysGlitch.read(aiApiCompatibleGlitch), _secret);
      final archive = E2eeJournalGlitch(a.journal);
      final previous = LiveSyncJournalGlitch(
        a.db,
        jsonEncode(['e2ee', server.url, 'A']),
      );
      a.db.writeTxnSync(
        () =>
            previous.records.putSync(previous.row('control', 'migrated', true)),
      );
      expect(archive.migrated, isFalse);
      final vault = runtime.e2eeVault(runtime.journal!);
      await vault.sync(snapshot: await vault.device.state());
      expect(server.value(_compatKey), isNull);
      expect(jsonEncode(server.vault), isNot(contains(_secret)));
      expect(archive.migrated, isTrue);
      expect(previous.getSync('control', 'migrated'), isNotNull);
      final unchangedBefore = server.unchangedStates;
      await vault.sync();
      expect(server.unchangedStates, greaterThan(unchangedBefore));
      expect(
        server.knownBodies.last['known']['hash'],
        E2eeSnapshotGlitch(server.vault).knownHash,
      );
      expect(jsonEncode(server.knownBodies), isNot(contains(_secret)));

      await a.settle();
      await a.container!
          .read(liveSyncSettingsProviderGlitch.notifier)
          .select('ai_api', false);
      await AiApiKeysGlitch.write(aiApiCompatibleGlitch, 'local-only');
      server.offline = true;
      await runtime.enableSetting('ai_api', preferServer: true);
      await a.settle();
      expect(runtime.settingStartsGlitch.value['ai_api'], true);
      expect(server.vault['version'], 1);
      await a.close();
      runtime = await a.use();
      await a.settle();
      expect(runtime.settingStartsGlitch.value['ai_api'], true);
      expect(await AiApiKeysGlitch.read(aiApiCompatibleGlitch), 'local-only');
      server.offline = false;
      runtime.wake(immediate: true);
      await a.waitFor(
        () => runtime.settingStartsGlitch.value.isEmpty,
        'retry chose server',
      );
      expect(await AiApiKeysGlitch.read(aiApiCompatibleGlitch), _secret);
      expect(server.vault['version'], 1);
      final beforePause = runtime.e2eeVault(runtime.journal!);
      await beforePause.disable(() => true);
      await a.settle();
      final requests = server.encryptedRequests;
      expect(requests, greaterThan(0));
      await a.close();
      runtime = await a.use();
      await a.settle();
      await AiApiKeysGlitch.write(aiApiCompatibleGlitch, 'paused-local');
      await RemoteUpscaleConfigStoreGlitch.write(
        const RemoteUpscaleConfigGlitch(
          url: 'https://assistant.example',
          token: 'paused-token',
        ),
      );
      await a.container!
          .read(aiApiProviderGlitch.notifier)
          .set(cleared.copyWith(outputTokens: 2048));
      runtime.wake(immediate: true);
      await a.waitFor(
        () => server.value('client.ai_api')?['output_tokens'] == 2048,
        'ordinary setting while paused',
      );
      await a.settle();
      expect(server.encryptedRequests, requests);
      expect(jsonEncode(server.sent), isNot(contains('paused-local')));
      expect(jsonEncode(server.sent), isNot(contains('paused-token')));
      final active = runtime.e2eeVault(runtime.journal!);
      await active.sync(
        snapshot: await active.device.state(),
        preferServer: true,
      );
      expect(await AiApiKeysGlitch.read(aiApiCompatibleGlitch), _secret);
      final profile = a.secure[E2eeSecretsGlitch.storageKey];
      server.vault.addAll(_Server(devices: true).vault);
      final rollback = throwsA(
        isA<E2eeFailureGlitch>().having((e) => e.code, 'code', 'rollback'),
      );
      await expectLater(active.device.state(), rollback);
      expect(a.secure[E2eeSecretsGlitch.storageKey], profile);
      await active.disable(() => true);
      await expectLater(active.device.state(), rollback);
      expect(await AiApiKeysGlitch.read(aiApiCompatibleGlitch), _secret);
      expect(server.vault['generation'], 0);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('a login and a cleared site leave through the runtime', () async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    await Isar.initializeIsarCore(download: true);
    final root = Directory.systemTemp.createTempSync('live_cookies');
    final server = _Server(devices: true)..preferences = true;
    final a = _Device('cookies', root, server);
    addTearDown(() async {
      await a.close();
      E2eeSecretsGlitch.reset();
      await a.db.close(deleteFromDisk: true);
      root.deleteSync(recursive: true);
      HttpOverrides.global = overrides;
      for (final channel in [
        'plugins.flutter.io/path_provider',
        'plugins.it_nomads.com/flutter_secure_storage',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(channel), null);
      }
    });
    await a.open();
    final runtime = await a.use();
    await a.settle();
    const url = 'https://manga.example/login';
    final sameSite = E2eeCookiesGlitch.sameSite;
    E2eeCookiesGlitch.sameSite = (a, b) => a == b;
    addTearDown(() => E2eeCookiesGlitch.sameSite = sameSite);
    a.db.writeTxnSync(
      () => a.db.sources.putSync(
        Source(
          id: 9,
          name: 'Manga',
          baseUrl: 'https://manga.example',
          isAdded: true,
          isActive: true,
        ),
      ),
    );
    await MClient.setCookie(url, '', null, cookie: 'session=login-value');
    await runtime.enableSetting('extension_cookies', preferServer: false);
    await a.settle();
    expect(server.encryptedRequests, 0);
    final vault = runtime.e2eeVault(runtime.journal!);
    await vault.sync(
      snapshot: await vault.device.state(),
      confirmLocal: (_) async => true,
    );
    Future<Map<String, dynamic>> sent() async {
      final profiles =
          jsonDecode(a.secure[E2eeSecretsGlitch.storageKey]!)['profiles']
              as Map;
      final values = await vault.device.read(
        await vault.device.state(),
        profiles[vault.scope]['seed'] as String,
      );
      return jsonDecode(values[e2eeCookiesKeyGlitch]!) as Map<String, dynamic>;
    }

    expect((await sent())['manga.example'][1], 'session=login-value');
    var version = server.vault['version'] as int;
    await MClient.setCookie(
      url,
      '',
      null,
      cookie: 'session=login-value; auth=1',
    );
    await a.waitFor(() => server.vault['version'] as int > version, 'login');
    await a.settle();
    version = server.vault['version'] as int;
    await MClient.deleteAllCookies(url);
    await a.waitFor(() => server.vault['version'] as int > version, 'cleared');
    await a.settle();
    expect((await sent())['manga.example'][1], '');
    expect(a.db.settings.getSync(227)!.cookiesList, isEmpty);
    final traffic = jsonEncode([server.vault, server.sent, server.states]);
    expect(traffic, isNot(contains('login-value')));
    expect(traffic, isNot(contains('manga.example')));
  });
}
