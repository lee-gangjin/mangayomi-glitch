import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_secrets_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';

const _settingsEntity = '{"kind":"settings","url":"glitch"}';
const _compatKey = 'client.e2ee.ai_api_key.openai_compatible';
const _secret = 'sk-compat-SECRET-1234';
const _password = 'correct horse battery';

class _Server {
  _Server({this.readerSettings = false});
  final bool readerSettings;
  final url = 'http://127.0.0.1:9';
  final states = <String, Map<String, dynamic>>{};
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

  late final client = MockClient((request) async {
    final path = request.url.path.split('/').last;
    if (path == 'account') return http.Response('{}', 200);
    if (path == 'info') {
      return http.Response(
        jsonEncode({
          'protocol': 3,
          'sync_ready': true,
          'capabilities': [
            'sync_v3',
            'accounts',
            'client_settings',
            if (readerSettings) ...['page_translate', 'title_reader_settings'],
          ],
        }),
        200,
      );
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
    final body = jsonDecode(request.body);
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
  });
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

  Future<void> open() async {
    db = await Isar.open(
      [
        LiveSyncRecordGlitchSchema,
        MangaSchema,
        ChapterSchema,
        SourceSchema,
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
        translator: 'openai_compatible',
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
      await a.waitFor(
        () =>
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
      await a.waitFor(
        () =>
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
      final server = _Server();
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
      final account = e2eeAccountGlitch(a.journal)!;
      final setting = AiApiSettingGlitch(
        models: {'openai': 'gpt-6-luna', aiApiCompatibleGlitch: 'qwen3-local'},
        mangaInstructions: 'manga rules',
        novelInstructions: 'novel rules',
        compatibleUrl: aiApiCompatibleUrlGlitch(
          'http://10.0.0.5:8000/custom/path',
        )!.toString(),
        outputTokens: 4096,
      );
      await a.container!.read(aiApiProviderGlitch.notifier).set(setting);
      await a.waitFor(
        () =>
            jsonEncode(server.value('client.ai_api')) ==
            jsonEncode(setting.toJson()),
        'saving on the AI API screen must capture and push by itself',
      );
      await a.settle();

      await runtime.enableE2ee(_password, account);
      await AiApiKeysGlitch.write(aiApiCompatibleGlitch, _secret);
      await a.waitFor(
        () => server.value(_compatKey) is Map,
        'the compatible key must leave as an envelope',
      );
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
      final selected = await b.container!.read(
        liveSyncSettingsProviderGlitch.future,
      );
      expect(selected, isNot(contains('page_translate')));
      expect(selected, contains('ai_api'));
      final received = await b.container!.read(aiApiProviderGlitch.future);
      expect(jsonEncode(received.toJson()), jsonEncode(setting.toJson()));
      expect(
        received.endpoint(aiApiCompatibleGlitch),
        Uri.parse(setting.compatibleUrl),
      );
      expect(aiApiSettingGlitch.current.compatibleUrl, setting.compatibleUrl);
      expect(aiApiSettingGlitch.current.outputTokens, 4096);
      expect(
        jsonDecode(b.file('glitch_ai_api.json').readAsStringSync()),
        setting.toJson(),
      );
      expect(await AiApiKeysGlitch.read(aiApiCompatibleGlitch), '');

      await runtime.enableE2ee(_password, account, preferServer: true);
      expect(await AiApiKeysGlitch.read(aiApiCompatibleGlitch), _secret);
      expect(b.secure['glitch_ai_api_key_$aiApiCompatibleGlitch'], _secret);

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

      await a.use();
      await a.settle();
      final cleared = await a.container!.read(aiApiProviderGlitch.future);
      expect(cleared.compatibleUrl, '');
      expect(cleared.model(aiApiCompatibleGlitch), 'qwen3-local');
      expect(cleared.outputTokens, 4096);
      expect(await AiApiKeysGlitch.read(aiApiCompatibleGlitch), _secret);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
