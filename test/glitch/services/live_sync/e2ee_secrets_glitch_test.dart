import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_secrets_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_devices_glitch.dart';

import 'package:mangayomi/glitch/services/live_sync/e2ee_journal_glitch.dart';

import 'device_server_glitch.dart';

import 'package:mangayomi/glitch/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/setting_start_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';

const _channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
const _openai = 'client.e2ee.ai_api_key.openai';
const _account = 'account-a';
const _secretA = 'sk-live-openai-AAAA';
const _secretB = 'sk-live-claude-BBBB';
const _settingsEntity = '{"kind":"settings","url":"glitch"}';

class _Server {
  final states = <String, Map<String, dynamic>>{};
  var revision = 0;
  final sent = <Map<String, dynamic>>[];

  void set(String key, dynamic value) {
    final state = states.putIfAbsent(
      _settingsEntity,
      () => {
        'id': 'state-settings',
        'entity': jsonDecode(_settingsEntity),
        'generation': '1',
        'read_generation': '1',
        'lifecycle_revision': '1',
        'deleted': false,
        'fields': <String, dynamic>{},
      },
    );
    state['revision'] = '${++revision}';
    (state['fields'] as Map)['preference.$key'] = {
      'revision': '$revision',
      'value': {'value': value},
    };
  }

  Future<Map<String, dynamic>> call(Map<String, dynamic> body) async {
    final changes = [
      for (final group in body['groups'] as List)
        for (final change in group['changes'] as List)
          {...liveSyncMapGlitch(change), 'entity': group['entity']},
    ];
    sent.addAll(changes);
    final acks = <Map<String, dynamic>>[];
    for (final change in changes) {
      set(
        (change['field'] as String).substring('preference.'.length),
        liveSyncMapGlitch(change['value'])['value'],
      );
      acks.add({
        'id': change['id'],
        'status': 'accepted',
        'revision': '$revision',
        'state_id': 'state-settings',
      });
    }
    return jsonDecode(
      jsonEncode({
        'id': body['id'],
        'sequence': body['sequence'],
        'acks': acks,
        'states': states.values.toList(),
      }),
    ) as Map<String, dynamic>;
  }
}

class _Selection extends LiveSyncSettingsControllerGlitch {
  _Selection(this.selected);
  final Set<String> selected;
  @override
  Future<Set<String>> build() async => selected;
}

class _Device {
  _Device(this.name, this.root, this.server) {
    container = ProviderContainer(
      overrides: [
        liveSyncSettingsProviderGlitch.overrideWith(() => _Selection(selected)),
      ],
    );
  }
  final String name;
  final Directory root;
  final _Server server;
  final secure = <String, String>{};
  final selected = liveSyncSettingKeysGlitch.difference(
    liveSyncOptInKeysGlitch,
  );
  late final ProviderContainer container;
  late Isar db;
  late LiveSyncJournalGlitch journal;
  late LiveSyncOutboxGlitch outbox;
  var opened = false;

  E2eeVaultGlitch vault(
    DeviceServerGlitch remote, {
    String user = _account,
    String host = 'https://sync.example',
    bool Function()? current,
    Future<void> Function(Future<void> Function())? sessionWrite,
  }) => container.read(
    Provider(
      (ref) => E2eeVaultGlitch(
        remote.device(name, account: user, server: host),
        jsonEncode([host, user, 'device-$name']),
        ref,
        current ?? () => true,
        sessionWrite: sessionWrite,
      ),
    ),
  );

  String seed(E2eeVaultGlitch vault) =>
      jsonDecode(
            secure[E2eeSecretsGlitch.storageKey]!,
          )['profiles'][vault.scope]['seed']
          as String;

  Future<void> use() async {
    if (!opened) {
      db = await Isar.open(
        [LiveSyncRecordGlitchSchema],
        directory: root.path,
        name: name,
      );
      journal = LiveSyncJournalGlitch(
        db,
        jsonEncode(['https://sync.example', _account, 'device-$name']),
      );
      outbox = LiveSyncOutboxGlitch(journal, server.call);
      opened = true;
    }
    E2eeSecretsGlitch.reset();
    aiApiPresetKeyGlitch(null);
    RemoteUpscaleConfigStoreGlitch.reset();
    RemoteUpscaleConfigStoreGlitch.fileProvider = () async =>
        File('${root.path}/$name-remote.json');
    aiApiSettingGlitch.file = () async => File('${root.path}/$name-ai.json');
    E2eeSecretsGlitch.readStore = () async =>
        secure[E2eeSecretsGlitch.storageKey] ?? secure['glitch_e2ee_sync'];
    E2eeSecretsGlitch.writeStore = (value) async {
      if (value == null) {
        secure.remove(E2eeSecretsGlitch.storageKey);
      } else {
        secure[E2eeSecretsGlitch.storageKey] = value;
      }
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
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
        });
    await E2eeSecretsGlitch.load();
  }

  void select(String group, bool enabled) {
    enabled ? selected.add(group) : selected.remove(group);
    container.invalidate(liveSyncSettingsProviderGlitch);
    if (enabled) {
      db.writeTxnSync(() => prepareLiveSyncSettingStartGlitch(journal, group));
    }
  }

  Future<void> close() async {
    if (opened) await db.close();
    container.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('glitch-e2ee-');
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
  });
  tearDownAll(() => root.deleteSync(recursive: true));
  tearDown(() {
    E2eeSecretsGlitch.reset();
    aiApiPresetKeyGlitch(null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  for (final finalAddress in [false, true]) {
    test(
      'compatible pair resumes only the staged value after ${finalAddress ? 'address' : 'key'} failure',
      () async {
        final a = _Device('pair$finalAddress', root, _Server());
        addTearDown(a.close);
        await a.use();
        final v = a.vault(DeviceServerGlitch());
        E2eeVaultGlitch.bind(v.scope);
        final seed = newE2eeCodeGlitch(),
            name = e2eeApiKeyGlitch(aiApiCompatibleGlitch);
        const oldUrl = 'https://one.example/v1/',
            newUrl = 'https://two.example/v1/';
        final state = await v.device.commit(await v.device.state(), seed, {
          name: jsonEncode([oldUrl, _secretA]),
        });
        await v.sync(snapshot: state, joining: seed, preferServer: true);
        final newer = await v.device.commit(state, seed, {
          name: jsonEncode([newUrl, _secretB]),
        });
        final file = aiApiSettingGlitch.file;
        const slot = 'glitch_ai_api_key_$aiApiCompatibleGlitch';
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(_channel, (call) async {
              final args = call.arguments as Map;
              if (call.method == 'write' && args['key'] == slot) {
                expect((await aiApiSettingGlitch.read()).compatibleUrl, '');
                if (!finalAddress) throw PlatformException(code: 'locked');
                a.secure[slot] = args['value'] as String;
                aiApiSettingGlitch.file = () async =>
                    throw const FileSystemException('injected');
                return null;
              }
              return a.secure[args['key']];
            });
        await expectLater(
          v.sync(snapshot: newer),
          throwsA(
            finalAddress
                ? isA<FileSystemException>()
                : isA<PlatformException>(),
          ),
        );
        aiApiSettingGlitch.file = file;
        expect((await aiApiSettingGlitch.read()).compatibleUrl, '');
        final staged = finalAddress ? _secretB : _secretA;
        expect(a.secure[slot], staged);
        final mismatch = throwsA(
          isA<E2eeFailureGlitch>().having((e) => e.code, 'code', 'conflict'),
        );
        Future<void> restart() async {
          await a.use();
          E2eeVaultGlitch.bind(v.scope);
          a.container.invalidate(aiApiProviderGlitch);
        }

        a.secure[slot] = 'external';
        await restart();
        await expectLater(
          v.sync(snapshot: newer, preferServer: true),
          mismatch,
        );
        expect(a.secure[slot], 'external');
        a.secure[slot] = staged;
        final cleared = await aiApiSettingGlitch.read();
        await aiApiSettingGlitch.save(
          cleared.copyWith(compatibleUrl: 'https://other.example/v1/'),
        );
        await restart();
        await expectLater(v.sync(snapshot: newer), mismatch);
        expect(a.secure[slot], staged);
        await aiApiSettingGlitch.save(cleared);
        await restart();
        await v.sync(snapshot: newer, preferServer: true);
        expect((await aiApiSettingGlitch.read()).compatibleUrl, newUrl);
        expect(a.secure[slot], _secretB);
        await expectLater(
          a.container
              .read(aiApiProviderGlitch.notifier)
              .set(
                cleared.copyWith(compatibleUrl: oldUrl),
                expectedUrl: oldUrl,
              ),
          mismatch,
        );
        expect((await aiApiSettingGlitch.read()).compatibleUrl, newUrl);
        await v.sync(rotate: true);
      },
    );
  }

  test(
    'account and server ownership survive restart, absence and tombstones',
    () async {
      final a = _Device('owners', root, _Server());
      addTearDown(a.close);
      await a.use();
      E2eeVaultGlitch.bind(a.journal.scope);
      await AiApiKeysGlitch.write('openai', _secretA);
      final first = a.vault(DeviceServerGlitch());
      await first.sync(
        snapshot: await first.device.state(),
        preferServer: false,
      );
      for (final (user, host) in [
        ('account-b', 'https://sync.example'),
        (_account, 'https://other.example'),
      ]) {
        await a.use();
        final next = a.vault(DeviceServerGlitch(), user: user, host: host);
        await next.sync(
          snapshot: await next.device.state(),
          preferServer: true,
        );
        await next.sync(preferServer: false);
        await next.sync();
        final state = await next.device.state();
        expect(await next.device.read(state, a.seed(next)), isEmpty);
        expect(await AiApiKeysGlitch.read('openai'), _secretA);
        expect(E2eeVaultGlitch.enabledFor(first.scope), isTrue);
      }
      await a.use();
      await first.sync();
      expect((await first.device.state()).version, 1);
      final remote = DeviceServerGlitch();
      final b = _Device('tombstone', root, _Server());
      addTearDown(b.close);
      await b.use();
      E2eeVaultGlitch.bind(b.journal.scope);
      final v = b.vault(remote), seed = newE2eeCodeGlitch();
      final state = await v.device.commit(await v.device.state(), seed, {
        _openai: '',
      });
      await AiApiKeysGlitch.write('openai', _secretB);
      await v.sync(snapshot: state, joining: seed, preferServer: true);
      await v.sync();
      expect((await v.device.state()).version, 1);
      expect(await AiApiKeysGlitch.read('openai'), _secretB);
      final added = await v.device.commit(state, seed, {_openai: _secretA});
      await v.sync();
      expect(await AiApiKeysGlitch.read('openai'), _secretA);
      final absent = await v.device.commit(added, seed, {});
      await v.sync();
      expect(await AiApiKeysGlitch.read('openai'), _secretA);
      final again = await v.device.commit(absent, seed, {_openai: _secretA});
      await v.sync();
      await v.device.commit(again, seed, {_openai: ''});
      await v.sync();
      expect(await AiApiKeysGlitch.read('openai'), '');
    },
  );

  test(
    'editing a shared local key under B cannot export it on return to A',
    () async {
      final a = _Device('switchwrite', root, _Server());
      addTearDown(a.close);
      await a.use();
      final first = a.vault(DeviceServerGlitch());
      final second = a.vault(DeviceServerGlitch(), user: 'account-b');
      E2eeVaultGlitch.bind(first.scope);
      await AiApiKeysGlitch.write('openai', _secretA);
      await first.sync(
        snapshot: await first.device.state(),
        preferServer: false,
      );
      E2eeVaultGlitch.bind(second.scope);
      await AiApiKeysGlitch.write('openai', _secretB);
      await a.use();
      E2eeVaultGlitch.bind(first.scope);
      await first.sync();
      final state = await first.device.state();
      expect(state.version, 1);
      expect(
        (await first.device.read(state, a.seed(first)))[_openai],
        _secretA,
      );
      expect(await AiApiKeysGlitch.read('openai'), _secretB);
    },
  );

  test(
    'session change at guarded apply cannot write a previous account key',
    () async {
      final a = _Device('switch', root, _Server());
      addTearDown(a.close);
      await a.use();
      var live = true;
      final v = a.vault(
        DeviceServerGlitch(),
        current: () => live,
        sessionWrite: (write) async {
          live = false;
          await write();
        },
      );
      final seed = newE2eeCodeGlitch();
      final state = await v.device.commit(await v.device.state(), seed, {
        _openai: _secretA,
      });
      await expectLater(
        v.sync(snapshot: state, joining: seed, preferServer: true),
        throwsA(isA<E2eeFailureGlitch>()),
      );
      expect(await AiApiKeysGlitch.read('openai'), '');
    },
  );

  test('pin before applying prevents rollback on final storage failure and resumes pending group', () async {
    final a = _Device('pin', root, _Server());
    addTearDown(a.close);
    await a.use();
    final v = a.vault(DeviceServerGlitch());
    final seed = newE2eeCodeGlitch();
    final start = await v.device.commit(await v.device.state(), seed, {
      _openai: _secretA,
    });
    await v.sync(snapshot: start, joining: seed, preferServer: true);
    final mid = await v.device.commit(start, seed, {_openai: 'middle'});
    final end = await v.device.commit(mid, seed, {_openai: _secretB});
    final save = E2eeSecretsGlitch.writeStore;
    var writes = 0;
    E2eeSecretsGlitch.writeStore = (value) async {
      if (++writes == 2) throw StateError('interrupted');
      await save(value);
    };
    await expectLater(v.sync(snapshot: end), throwsStateError);
    expect(await AiApiKeysGlitch.read('openai'), _secretB);
    await a.use();
    await expectLater(
      v.sync(snapshot: mid, preferServer: true),
      throwsA(isA<E2eeFailureGlitch>()),
    );
    await v.sync(snapshot: end);
    await AiApiKeysGlitch.write('openai', _secretA);
    await v.sync(skip: {'ai_api'});
    expect((await v.device.state()).version, end.version);
    await v.sync(only: 'ai_api', preferServer: true);
    expect(await AiApiKeysGlitch.read('openai'), _secretB);
  });

  test('lost initial and rotation responses survive restart', () async {
    final a = _Device('lost', root, _Server());
    addTearDown(a.close);
    await a.use();
    final remote = DeviceServerGlitch()..loseCommit = true;
    final v = a.vault(remote);
    for (final rotate in [false, true]) {
      await expectLater(
        v.sync(snapshot: await v.device.state(), rotate: rotate),
        throwsStateError,
      );
      await a.use();
      final state = await v.device.state();
      await v.sync(snapshot: state, preferServer: true);
      await v.sync();
      expect(state.generation, rotate ? 2 : 1);
    }
  });

  test('archived changes stay local on an old server, ordinary settings still leave', () async {
    final server = _Server(), a = _Device('archive', root, server);
    addTearDown(a.close);
    await a.use();
    a.db.writeTxnSync(
      () => a.journal.captureSync(
        LiveSyncSettingsGlitch({
          'sni_fragmentation': false,
          _openai: {'ciphertext': 'opaque'},
        }),
      ),
    );
    await a.outbox.push();
    expect(server.sent.map((e) => e['field']), [
      'preference.sni_fragmentation',
    ]);
    expect(
      E2eeJournalGlitch(a.journal).pending.single.data,
      contains('opaque'),
    );
  });

  test('recapture archives unsealed ciphertext atomically without marking a vault migrated', () async {
    final a = _Device('recapture', root, _Server());
    addTearDown(a.close);
    await a.use();
    final archive = E2eeJournalGlitch(a.journal);
    a.db.writeTxnSync(
      () => a.journal.captureSync(
        const LiveSyncSettingsGlitch({
          'sni_fragmentation': false,
          _openai: {'ciphertext': 'old-cipher'},
        }),
      ),
    );
    const settings = LiveSyncSettingsGlitch({'sni_fragmentation': true});
    expect(
      () => a.db.writeTxnSync(() {
        a.journal.captureSync(settings);
        throw StateError('abort');
      }),
      throwsStateError,
    );
    expect(archive.pending, isEmpty);
    expect(a.outbox.pending(1).single.data, contains('old-cipher'));
    await a.db.writeTxn(() => a.journal.capture(settings));
    expect(archive.pending.single.data, contains('old-cipher'));
    expect(archive.migrated, isFalse);
    await a.outbox.push();
    expect(a.server.sent.map((e) => e['field']), [
      'preference.sni_fragmentation',
    ]);
  });

  test('interrupted pre-upgrade batch archives ciphertext and sends only ordinary changes', () async {
    final server = _Server(), a = _Device('interrupted', root, server);
    addTearDown(a.close);
    await a.use();
    a.db.writeTxnSync(
      () => a.journal.captureSync(
        LiveSyncSettingsGlitch({'sni_fragmentation': false}),
      ),
    );
    final interrupted = LiveSyncOutboxGlitch(
      a.journal,
      (_) async => throw StateError('interrupted'),
    );
    await expectLater(interrupted.push(), throwsStateError);
    a.db.writeTxnSync(() {
      final batch = a.journal.getSync('control', 'batch_v3')!;
      final saved = jsonDecode(batch.data) as Map;
      final row = a.journal.records.getSync(saved['rows'].single as int)!;
      final event = jsonDecode(row.data) as Map;
      for (final entries in [
        saved['request']['groups'].single['changes'],
        event['mutations'],
      ]) {
        entries.add({
          ...entries.first as Map,
          'id': 'archived',
          'field': 'preference.$_openai',
          'value': {
            'value': {'ciphertext': 'opaque'},
          },
        });
      }
      row.data = jsonEncode(event);
      batch.data = jsonEncode(saved);
      a.journal.records.putAllSync([batch, row]);
    });
    await a.outbox.push();
    expect(server.sent.map((e) => e['field']), [
      'preference.sni_fragmentation',
    ]);
    expect(
      E2eeJournalGlitch(a.journal).pending.single.data,
      contains('opaque'),
    );
    expect(a.journal.getSync('control', 'batch_v3'), isNull);
    expect(await a.outbox.push(), false);
  });

  for (final version in [606, 608]) {
    test(
      '0.9.$version bootstraps all selected local values on an empty server and reconnects an approved peer',
      () async {
        final a = _Device('initial$version', root, _Server()),
            b = _Device('peer$version', root, _Server());
        addTearDown(a.close);
        addTearDown(b.close);
        const assistant = 'https://assistant.example';
        const token = 'synthetic-assistant';
        const compatible = 'https://compatible.example/v1/';
        final owner = jsonEncode(['https://sync.example', _account]);
        final scope = jsonEncode([
          'https://sync.example',
          _account,
          'device-${a.name}',
        ]);
        final old = jsonEncode(
          version == 606
              ? {
                  'a': _account,
                  'key': base64Encode(List.filled(32, 1)),
                  'salt': base64Encode(List.filled(16, 2)),
                  'm': 65536,
                  't': 3,
                  'p': 1,
                }
              : {
                  'e2ee_devices_v1': 1,
                  'last': scope,
                  'profiles': {
                    scope: {
                      'e2ee_devices_v1': 1,
                      'scope': scope,
                      'generation': 3,
                      'version': 4,
                      'seed': 'previous-master',
                      'marks': {},
                      'deleted': [],
                    },
                  },
                  'owners': {
                    for (final key in [
                      ...aiApiProvidersGlitch.map(e2eeApiKeyGlitch),
                      e2eeAssistantKeyGlitch,
                    ])
                      key: owner,
                  },
                },
        );
        a.secure.addAll({
          'glitch_e2ee_sync': old,
          'glitch_ai_api_key_openai': _secretA,
          'glitch_ai_api_key_claude': _secretB,
          'glitch_ai_api_key_gemini': 'gemini-fixture',
          'glitch_ai_api_key_openai_compatible': 'compatible-test',
          RemoteUpscaleConfigStoreGlitch.tokenKey:
              'pair-v1:${jsonEncode([assistant, token])}',
          'unrelated': 'device-only',
        });
        await a.use();
        await a.container
            .read(aiApiProviderGlitch.notifier)
            .set(const AiApiSettingGlitch(compatibleUrl: compatible));
        final remote = DeviceServerGlitch();
        final v = a.vault(remote), w = b.vault(remote);
        E2eeVaultGlitch.bind(v.scope);
        final empty = await v.device.state();
        await v.sync(
          snapshot: empty,
          confirmLocal: (names) async {
            expect(version, 606);
            expect(names, {
              ...aiApiProvidersGlitch.map(e2eeApiKeyGlitch),
              e2eeAssistantKeyGlitch,
            });
            return true;
          },
        );
        final state = await v.device.state();
        final seed = a.seed(v);
        final expected = {
          _openai: _secretA,
          e2eeApiKeyGlitch('claude'): _secretB,
          e2eeApiKeyGlitch('gemini'): 'gemini-fixture',
          e2eeApiKeyGlitch(aiApiCompatibleGlitch): jsonEncode([
            compatible,
            'compatible-test',
          ]),
          e2eeAssistantKeyGlitch: jsonEncode({
            'url': assistant,
            'token': token,
          }),
        };
        expect(await v.device.read(state, seed), expected);
        expect(a.secure['glitch_e2ee_sync'], old);
        expect(
          a.secure[E2eeSecretsGlitch.storageKey],
          isNot(contains('previous-master')),
        );
        await a.use();
        E2eeVaultGlitch.bind(v.scope);
        await v.sync();
        expect((await v.device.state()).version, state.version);
        expect(remote.calls.join(), isNot(contains('gemini-fixture')));
        expect(remote.calls.join(), isNot(contains(token)));
        await expectLater(
          v.sync(snapshot: empty),
          throwsA(isA<E2eeFailureGlitch>()),
        );
        expect((await v.device.state()).version, state.version);
        final invite = await w.device.request(state);
        final pending = await v.device.state();
        final pair = await v.challenge(pending, pending.requests.single);
        await w.device.advance(await w.device.state(), invite);
        await v.device.advance(await v.device.state(), pair);
        await w.device.advance(await w.device.state(), invite);
        await v.device.advance(await v.device.state(), pair);
        expect(pair.digits, isNotNull);
        expect(invite.digits, pair.digits);
        await v.decide(pair, matches: true);
        await b.use();
        E2eeVaultGlitch.bind(w.scope);
        final approved = await w.device.state();
        await w.sync(
          snapshot: approved,
          joining: await w.device.accept(approved, invite),
          preferServer: true,
        );
        expect(await AiApiKeysGlitch.read('openai'), _secretA);
        expect(await AiApiKeysGlitch.read('gemini'), 'gemini-fixture');
        expect(await AiApiKeysGlitch.read('claude'), _secretB);
        expect(
          await AiApiKeysGlitch.read(aiApiCompatibleGlitch),
          'compatible-test',
        );
        expect(
          (await b.container.read(aiApiProviderGlitch.future)).compatibleUrl,
          compatible,
        );
        expect((await RemoteUpscaleConfigStoreGlitch.read()).token, token);
        expect((await RemoteUpscaleConfigStoreGlitch.read()).url, assistant);
        await b.use();
        E2eeVaultGlitch.bind(w.scope);
        await w.sync();
        expect(await AiApiKeysGlitch.read('openai'), _secretA);
        expect((await w.device.state()).version, state.version);
      },
    );
  }

  test(
    'an unbound account ID alone cannot claim secrets on another server',
    () async {
      final a = _Device('unassigned', root, _Server());
      addTearDown(a.close);
      a.secure['glitch_e2ee_sync'] = jsonEncode({'a': _account, 'key': 'old'});
      a.secure['glitch_ai_api_key_openai'] = _secretA;
      await a.use();
      E2eeVaultGlitch.bind(a.journal.scope);
      final v = a.vault(DeviceServerGlitch(), host: 'https://other.example');
      E2eeVaultGlitch.bind(v.scope);
      final initial = await v.device.state();
      await v.sync(snapshot: initial, confirmLocal: (_) async => null);
      expect((await v.device.state()).generation, 0);
      await v.sync(snapshot: initial);
      await v.sync(preferServer: false);
      await v.sync(preferServer: false, confirmLocal: (_) async => false);
      final state = await v.device.state();
      expect(await v.device.read(state, a.seed(v)), isEmpty);
      expect(await AiApiKeysGlitch.read('openai'), _secretA);
    },
  );

  test('bootstrap excludes disabled groups and known foreign owners even with local consent', () async {
    final a = _Device('filtered', root, _Server());
    addTearDown(a.close);
    a.secure.addAll({
      'glitch_e2ee_sync': jsonEncode({
        'e2ee_devices_v1': 1,
        'profiles': {},
        'owners': {
          _openai: jsonEncode(['https://other.example', _account]),
          e2eeAssistantKeyGlitch: jsonEncode([
            'https://sync.example',
            _account,
          ]),
        },
      }),
      'glitch_ai_api_key_openai': _secretA,
      'glitch_ai_api_key_claude': _secretB,
      RemoteUpscaleConfigStoreGlitch.tokenKey:
          'pair-v1:["https://assistant.example","unshared"]',
    });
    await a.use();
    a.select('assistant', false);
    final v = a.vault(DeviceServerGlitch());
    E2eeVaultGlitch.bind(v.scope);
    await v.sync(
      snapshot: await v.device.state(),
      confirmLocal: (names) async {
        expect(names, {e2eeApiKeyGlitch('claude')});
        return true;
      },
    );
    final state = await v.device.state();
    expect(await v.device.read(state, a.seed(v)), {
      e2eeApiKeyGlitch('claude'): _secretB,
    });
    expect(await AiApiKeysGlitch.read('openai'), _secretA);
    expect((await RemoteUpscaleConfigStoreGlitch.read()).token, 'unshared');
  });

  test('first registration preserves local values and never exports another legacy account', () async {
    final a = _Device('legacy-owner', root, _Server());
    addTearDown(a.close);
    final original = {'a': 'prior-account', 'key': 'previous-cipher-key'};
    a.secure['glitch_e2ee_sync'] = jsonEncode(original);
    a.secure['glitch_ai_api_key_openai'] = _secretA;
    await a.use();
    final remote = DeviceServerGlitch(), v = a.vault(remote);
    E2eeVaultGlitch.bind(v.scope);
    await v.sync(snapshot: await v.device.state());
    await a.use();
    E2eeVaultGlitch.bind(v.scope);
    await v.sync(preferServer: false);
    final state = await v.device.state();
    expect(await v.device.read(state, a.seed(v)), isEmpty);
    expect(await AiApiKeysGlitch.read('openai'), _secretA);
    expect(jsonDecode(a.secure['glitch_e2ee_sync']!), original);
    expect(remote.calls.join(), isNot(contains(_secretA)));
  });

  test(
    '610 metadata survives same-generation edits, pause and restart',
    () async {
      final a = _Device('prior', root, _Server());
      addTearDown(a.close);
      await a.use();
      final remote = DeviceServerGlitch();
      final v = a.vault(remote);
      await v.sync(snapshot: await v.device.state());
      final initial = await v.device.state();
      const store = E2eeSecretsGlitch.storageKey;
      final data = jsonDecode(a.secure[store]!);
      expect(data['profiles'][v.scope].containsKey('localRecovery'), false);
      data['profiles'][v.scope]['localRecovery'] = 'opaque-610';
      a.secure[store] = jsonEncode(data);
      await a.use();
      E2eeVaultGlitch.bind(v.scope);
      await AiApiKeysGlitch.write('openai', _secretA);
      await v.sync();
      await v.disable(() => true);
      expect(
        jsonDecode(a.secure[store]!)['profiles'].containsKey(v.scope),
        false,
      );
      await a.use();
      await v.sync(snapshot: await v.device.state(), preferServer: true);
      expect(
        jsonDecode(a.secure[store]!)['profiles'][v.scope]['localRecovery'],
        'opaque-610',
      );
      final updated = await v.device.state();
      expect(updated.version, initial.version + 1);
      expect(updated.recovery, initial.recovery);
      expect((await v.device.read(updated, a.seed(v)))[_openai], _secretA);
      await v.sync(rotate: true);
      expect((await v.device.state()).recovery, isNot(initial.recovery));
      expect(a.secure[store], isNot(contains('opaque-610')));
    },
  );

  for (final share in [false, true]) {
    test(
      'reset: consent, isolated owners and a lost response (share=$share)',
      () async {
        final a = _Device('reset$share', root, _Server());
        addTearDown(a.close);
        final remote = DeviceServerGlitch();
        final old = remote.device('old');
        final initial = await old.commit(
          await old.state(),
          newE2eeCodeGlitch(),
          {_openai: 'old-value'},
        );
        await a.use();
        final v = a.vault(remote);
        final other = a.vault(DeviceServerGlitch(), user: 'other');
        E2eeVaultGlitch.bind(other.scope);
        await AiApiKeysGlitch.write('claude', _secretB);
        await other.sync(snapshot: await other.device.state());
        final otherSeed = a.seed(other);
        E2eeVaultGlitch.bind(v.scope);
        await AiApiKeysGlitch.write('openai', _secretA);
        a.select('assistant', false);
        a.secure[RemoteUpscaleConfigStoreGlitch.tokenKey] =
            'pair-v1:["https://assistant.example","private-token"]';
        RemoteUpscaleConfigStoreGlitch.reset();
        const store = E2eeSecretsGlitch.storageKey;
        final before = a.secure[store];
        await expectLater(
          v.sync(
            snapshot: initial,
            reset: E2eeResetGlitch(
              proof: 'P' * 43,
              token: 'test-token',
              expires: remote.now + 20,
            ),
            confirmLocal: (names) async {
              expect(names, {_openai});
              remote.now += 20;
              return share;
            },
          ),
          throwsA(
            isA<E2eeFailureGlitch>().having(
              (e) => e.code,
              'code',
              'reset_expired',
            ),
          ),
        );
        expect(a.secure[store], before);
        expect((await old.state()).vault, initial.vault);
        final auth = E2eeResetGlitch(
          password: share ? null : 'test-password',
          proof: share ? 'P' * 43 : null,
          token: 'test-token',
          expires: remote.now + 270,
        );
        Future<void> reset(bool? choice) => v.sync(
          snapshot: initial,
          reset: auth,
          confirmLocal: (names) async {
            expect(names, {_openai});
            return choice;
          },
        );
        await reset(null);
        expect(a.secure[store], before);
        expect((await old.state()).vault, initial.vault);
        final write = E2eeSecretsGlitch.writeStore;
        E2eeSecretsGlitch.writeStore = (_) async {};
        await expectLater(
          reset(true),
          throwsA(
            isA<E2eeFailureGlitch>().having((e) => e.code, 'code', 'storage'),
          ),
        );
        E2eeSecretsGlitch.writeStore = write;
        expect((await old.state()).vault, initial.vault);
        remote.loseCommit = true;
        await expectLater(reset(share), throwsStateError);
        final fresh = await old.state();
        expect(fresh.generation, 2);
        expect(E2eeVaultGlitch.enabledFor(v.scope), false);
        await a.use();
        E2eeVaultGlitch.bind(v.scope);
        expect(v.hasLocalTrust, true);
        await v.sync(snapshot: fresh, preferServer: false);
        await v.sync();
        expect(a.seed(other), otherSeed);
        expect((await old.state()).version, 2);
        expect(
          await v.device.read(fresh, a.seed(v)),
          share ? {_openai: _secretA} : isEmpty,
        );
        expect(await AiApiKeysGlitch.read('openai'), _secretA);
        expect(await AiApiKeysGlitch.read('claude'), _secretB);
        expect(
          (await RemoteUpscaleConfigStoreGlitch.read()).token,
          'private-token',
        );
        for (final secret in [
          _secretA,
          _secretB,
          'private-token',
          'test-token',
          a.seed(v),
        ]) {
          expect(remote.calls.join(), isNot(contains(secret)));
        }
        expect(a.secure[store], isNot(contains('test-password')));
        await expectLater(reset(true), throwsA(isA<E2eeFailureGlitch>()));
      },
    );
  }

  for (final mode in ['device', 'server', 'missing', 'other', 'disabled']) {
    test('paused key after restart and peer sync: $mode', () async {
      final a = _Device('pauseA$mode', root, _Server());
      final b = _Device('pauseB$mode', root, _Server());
      addTearDown(a.close);
      addTearDown(b.close);
      final remote = DeviceServerGlitch();
      final v = a.vault(remote), peer = b.vault(remote);
      await a.use();
      E2eeVaultGlitch.bind(v.scope);
      await AiApiKeysGlitch.write('openai', _secretA);
      await v.sync(snapshot: await v.device.state());
      final seed = a.seed(v);
      await b.use();
      E2eeVaultGlitch.bind(peer.scope);
      await peer.sync(
        snapshot: await peer.device.state(),
        joining: seed,
        preferServer: true,
      );
      expect(await AiApiKeysGlitch.read('openai'), _secretA);
      await a.use();
      E2eeVaultGlitch.bind(v.scope);
      await v.disable(() => true);
      if (mode == 'other') {
        E2eeVaultGlitch.bind(
          a.vault(DeviceServerGlitch(), user: 'other').scope,
        );
      }
      if (mode == 'missing') {
        a.secure.remove('glitch_ai_api_key_openai');
      } else {
        await AiApiKeysGlitch.write('openai', '');
        await E2eeSecretsGlitch.forget(_openai);
      }
      await a.use();
      E2eeVaultGlitch.bind(v.scope);
      expect(await AiApiKeysGlitch.read('openai'), isEmpty);
      if (mode == 'disabled') a.select('ai_api', false);
      await v.sync(
        snapshot: await v.device.state(),
        preferServer: mode == 'server',
      );
      await v.sync();
      final state = await v.device.state();
      final expected = mode == 'device' ? '' : _secretA;
      expect((await v.device.read(state, seed))[_openai], expected);
      expect(state.version, mode == 'device' ? 2 : 1);
      expect(
        await AiApiKeysGlitch.read('openai'),
        mode == 'disabled' ? '' : expected,
      );
      await b.use();
      E2eeVaultGlitch.bind(peer.scope);
      await peer.sync();
      expect(await AiApiKeysGlitch.read('openai'), expected);
      await peer.sync();
      expect((await peer.device.state()).version, state.version);
    });
  }

  for (final mode in ['share', 'edit', 'switch', 'failed']) {
    test('second reset consent after interruption: $mode', () async {
      final a = _Device('twice$mode', root, _Server());
      addTearDown(a.close);
      final remote = DeviceServerGlitch();
      await a.use();
      final v = a.vault(remote);
      E2eeVaultGlitch.bind(v.scope);
      final old = remote.device('old');
      await old.commit(await old.state(), newE2eeCodeGlitch(), {
        _openai: 'prior',
      });
      await AiApiKeysGlitch.write('openai', _secretA);
      Future<void> reset(bool share) async => v.sync(
        snapshot: await v.device.state(),
        reset: E2eeResetGlitch(
          password: share && mode == 'failed' ? 'wrong' : 'test-password',
          token: 'test-token',
          expires: remote.now + 270,
        ),
        confirmLocal: (names) async {
          expect(names, {_openai});
          return share;
        },
      );
      await reset(false);
      final state = await old.state();
      expect(await old.read(state, a.seed(v)), isEmpty);
      final revoked = await old.commit(
        state,
        a.seed(v),
        {},
        newSeed: newE2eeCodeGlitch(),
      );
      remote.loseCommit = true;
      await expectLater(reset(true), throwsStateError);
      remote.loseCommit = false;
      if (mode == 'switch') {
        E2eeVaultGlitch.bind(
          a.vault(DeviceServerGlitch(), user: 'other').scope,
        );
      }
      if (mode == 'switch' || mode == 'edit') {
        await AiApiKeysGlitch.write('openai', 'later');
      }
      await a.use();
      E2eeVaultGlitch.bind(v.scope);
      if (mode == 'failed') {
        expect((await old.state()).vault, revoked.vault);
        await expectLater(
          v.sync(snapshot: revoked, preferServer: true),
          throwsA(isA<E2eeFailureGlitch>()),
        );
        expect(
          jsonDecode(
            a.secure[E2eeSecretsGlitch.storageKey]!,
          )['owners'][_openai],
          startsWith('local:'),
        );
        return;
      }
      await v.sync(snapshot: await v.device.state(), preferServer: true);
      final seed = a.seed(v);
      expect((await old.read(await old.state(), seed))[_openai], _secretA);
      if (mode != 'share') {
        expect(await AiApiKeysGlitch.read('openai'), 'later');
        return;
      }
      final invite = await old.request(await old.state());
      final pending = await old.state();
      final pair = await v.challenge(pending, pending.requests.single);
      for (var i = 0; i < 2; i++) {
        await old.advance(await old.state(), invite);
        await v.device.advance(await v.device.state(), pair);
      }
      expect(pair.digits, invite.digits);
      await v.decide(pair, matches: true);
      final granted = await old.state();
      final peerKey = await old.accept(granted, invite);
      await old.commit(granted, peerKey, {_openai: _secretB});
      await v.sync();
      expect(await AiApiKeysGlitch.read('openai'), _secretB);
      await AiApiKeysGlitch.write('openai', 'later');
      await v.sync();
      expect((await old.read(await old.state(), peerKey))[_openai], 'later');
    });
  }

  test('pausing the last device preserves trust across restart and blocks approval', () async {
    final a = _Device('paused', root, _Server());
    addTearDown(a.close);
    await a.use();
    final remote = DeviceServerGlitch();
    final v = a.vault(remote);
    await v.sync(snapshot: await v.device.state());
    final seed = a.seed(v);
    final initial = await v.device.state();
    await v.disable(() => true);
    await a.use();
    expect(E2eeVaultGlitch.enabledFor(v.scope), isFalse);
    final n = remote.calls.length;
    await v.sync();
    expect(remote.calls, hasLength(n));
    final other = remote.device('other');
    final invite = await other.request(initial);
    final state = await other.state();
    await expectLater(
      v.challenge(state, state.requests.single),
      throwsA(isA<E2eeFailureGlitch>()),
    );
    await other.cancel(invite);
    await v.sync(snapshot: await v.device.state(), preferServer: true);
    expect(E2eeVaultGlitch.enabledFor(v.scope), isTrue);
    expect(a.seed(v), seed);
    expect((await v.device.state()).vault, initial.vault);
    await v.disable(() => true);
    await other.commit(initial, seed, {
      _openai: _secretB,
    }, newSeed: newE2eeCodeGlitch());
    await a.use();
    await expectLater(
      v.sync(snapshot: await v.device.state(), preferServer: true),
      throwsA(
        isA<E2eeFailureGlitch>().having((e) => e.code, 'code', 'revoked'),
      ),
    );
    expect(E2eeVaultGlitch.enabledFor(v.scope), isFalse);
    expect(await AiApiKeysGlitch.read('openai'), isEmpty);
  });

  test('vault migrates with stored key, reloads, gates groups and rejects rollback and revoked peers', () async {
    final server = _Server(), remote = DeviceServerGlitch();
    final a = _Device('va', root, server), b = _Device('vb', root, server);
    addTearDown(a.close);
    addTearDown(b.close);
    await a.use();
    await AiApiKeysGlitch.write('openai', _secretA);
    final old = {'a': _account, 'key': 'opaque-old-key'};
    a.secure['glitch_e2ee_sync'] = jsonEncode(old);
    await a.use();
    final first = a.vault(remote);
    final initial = await first.device.state();
    await first.sync(
      snapshot: initial,
      confirmLocal: (names) async {
        expect(names, {_openai});
        return true;
      },
      preferServer: true,
    );
    expect(jsonDecode(a.secure['glitch_e2ee_sync']!), old);
    expect(remote.calls.join(), isNot(contains('opaque-old-key')));
    await a.use();
    expect(E2eeVaultGlitch.enabledFor(a.journal.scope), true);
    final stored = await first.device.state();
    await b.use();
    final second = b.vault(remote);
    await second.sync();
    expect(E2eeVaultGlitch.active, false);
    expect(await AiApiKeysGlitch.read('openai'), '');
    final seed = a.seed(first);
    await second.sync(snapshot: stored, joining: seed, preferServer: true);
    expect(await AiApiKeysGlitch.read('openai'), _secretA);
    await b.use();
    b.select('ai_api', false);
    await AiApiKeysGlitch.write('openai', _secretB);
    await second.sync();
    expect(remote.state['version'], 1);
    b.select('ai_api', true);
    await second.sync(preferServer: false);
    expect(remote.state['version'], 2);
    await expectLater(
      second.sync(snapshot: stored),
      throwsA(isA<E2eeFailureGlitch>()),
    );
    await a.use();
    await first.sync();
    expect(await AiApiKeysGlitch.read('openai'), _secretB);
    await first.sync(rotate: true);
    await b.use();
    await expectLater(second.sync(), throwsA(isA<E2eeFailureGlitch>()));
    expect(await AiApiKeysGlitch.read('openai'), _secretB);
    await E2eeSecretsGlitch.disable();
    final n = remote.calls.length;
    await AiApiKeysGlitch.write('openai', _secretA);
    await second.sync();
    expect(remote.calls.length, n);
  });

  test('secure storage failure stops registration before commit', () async {
    final a = _Device('failure', root, _Server());
    addTearDown(a.close);
    await a.use();
    final vault = a.vault(DeviceServerGlitch());
    final first = await vault.device.state();
    final write = E2eeSecretsGlitch.writeStore;
    E2eeSecretsGlitch.writeStore = (_) async => throw StateError('unavailable');
    await expectLater(vault.sync(snapshot: first), throwsStateError);
    E2eeSecretsGlitch.writeStore = write;
    expect(E2eeVaultGlitch.active, false);
    final state = await vault.device.state();
    expect(state.generation, 0);
    await vault.sync(snapshot: state);
    E2eeSecretsGlitch.reset();
    final read = E2eeSecretsGlitch.readStore;
    E2eeSecretsGlitch.readStore = () async => throw StateError('locked');
    await expectLater(E2eeSecretsGlitch.load(), throwsStateError);
    E2eeSecretsGlitch.readStore = read;
    await E2eeSecretsGlitch.load();
    expect(E2eeVaultGlitch.active, true);
  });

  test(
    'compatible key and destination move as one authenticated value',
    () async {
      final server = _Server(), remote = DeviceServerGlitch();
      final a = _Device('url1', root, server),
          b = _Device('url2', root, server);
      addTearDown(a.close);
      addTearDown(b.close);
      await a.use();
      E2eeVaultGlitch.bind(a.journal.scope);
      await a.container
          .read(aiApiProviderGlitch.notifier)
          .set(
            const AiApiSettingGlitch(
              compatibleUrl: 'https://trusted.example/v1/',
            ),
          );
      await AiApiKeysGlitch.write(aiApiCompatibleGlitch, _secretA);
      final first = a.vault(remote);
      await first.sync(
        snapshot: await first.device.state(),
        preferServer: false,
      );
      await b.use();
      await b.container
          .read(aiApiProviderGlitch.notifier)
          .set(
            const AiApiSettingGlitch(
              compatibleUrl: 'https://untrusted.example/v1/',
            ),
          );
      final second = b.vault(remote), state = await first.device.state();
      await second.sync(
        snapshot: state,
        joining: a.seed(first),
        preferServer: true,
      );
      expect(
        (await b.container.read(aiApiProviderGlitch.future)).compatibleUrl,
        'https://trusted.example/v1/',
      );
      expect(await AiApiKeysGlitch.read(aiApiCompatibleGlitch), _secretA);
      expect(remote.calls.any((c) => c.contains(_secretA)), false);
    },
  );
}
