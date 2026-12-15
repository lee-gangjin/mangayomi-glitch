import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_secrets_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/local_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/setting_entries_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/setting_start_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';

const _channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
const _openai = 'client.e2ee.ai_api_key.openai';
const _claude = 'client.e2ee.ai_api_key.claude';
const _assistant = 'client.e2ee.assistant';
const _account = 'account-a';
const _secretA = 'sk-live-openai-AAAA';
const _secretB = 'sk-live-claude-BBBB';
const _token = 'assistant-token-TTTT';
const _url = 'http://assistant.tailnet:8787';
const _password = 'correct horse battery';
const _settingsEntity = '{"kind":"settings","url":"glitch"}';

class _Server {
  final states = <String, Map<String, dynamic>>{};
  var revision = 0;
  final sent = <Map<String, dynamic>>[];

  Map<String, dynamic> get fields =>
      liveSyncMapGlitch(states[_settingsEntity]?['fields']);
  dynamic value(String key) => liveSyncMapGlitch(
    liveSyncMapGlitch(fields['preference.$key'])['value'],
  )['value'];
  Iterable<String> get keys => fields.keys
      .where((f) => f.contains('client.e2ee'))
      .map((f) => f.substring('preference.'.length));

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
  _Device(this.name, this.root, this.server, {this.account = _account}) {
    container = ProviderContainer(
      overrides: [
        liveSyncSettingsProviderGlitch.overrideWith(() => _Selection(selected)),
      ],
    );
  }
  final String name, account;
  final Directory root;
  final _Server server;
  final secure = <String, String>{};
  final selected = {...liveSyncSettingKeysGlitch};
  late final ProviderContainer container;
  late Isar db;
  late LiveSyncJournalGlitch journal;
  late LiveSyncOutboxGlitch outbox;
  var clock = 0;
  var opened = false;

  Future<void> use() async {
    if (!opened) {
      db = await Isar.open(
        [LiveSyncRecordGlitchSchema],
        directory: root.path,
        name: name,
      );
      journal = LiveSyncJournalGlitch(
        db,
        jsonEncode(['https://sync.example', account, 'device-$name']),
      );
      outbox = LiveSyncOutboxGlitch(journal, server.call);
      opened = true;
    }
    E2eeSecretsGlitch.reset();
    aiApiPresetKeyGlitch(null);
    RemoteUpscaleConfigStoreGlitch.reset();
    RemoteUpscaleConfigStoreGlitch.fileProvider = () async =>
        File('${root.path}/$name-remote.json');
    E2eeSecretsGlitch.envelopes.file = () async =>
        File('${root.path}/$name-envelopes.json');
    E2eeSecretsGlitch.noticed.file = () async =>
        File('${root.path}/$name-noticed.json');
    E2eeSecretsGlitch.readStore = () async =>
        secure[E2eeSecretsGlitch.storageKey];
    E2eeSecretsGlitch.writeStore = (value) async {
      if (value == null) {
        secure.remove(E2eeSecretsGlitch.storageKey);
      } else {
        secure[E2eeSecretsGlitch.storageKey] = value;
      }
    };
    E2eeSecretsGlitch.now = () => DateTime.now().millisecondsSinceEpoch + clock;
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

  bool shared(String key) => selected.contains(liveSyncSettingGroupGlitch(key));

  void select(String group, bool enabled) {
    enabled ? selected.add(group) : selected.remove(group);
    container.invalidate(liveSyncSettingsProviderGlitch);
    if (enabled) {
      db.writeTxnSync(() => prepareLiveSyncSettingStartGlitch(journal, group));
    }
  }

  Map<String, dynamic> values() => {
    'sni_fragmentation': false,
    for (final entry in E2eeSecretsGlitch.captureValues(account).entries)
      if (shared(entry.key)) entry.key: entry.value,
  };

  Map<String, dynamic> capture() => E2eeSecretsGlitch.captureValues(account);

  Future<void> enable(
    String password, {
    bool reset = false,
    bool adopt = false,
  }) => container.read(
    Provider(
      (ref) => E2eeSecretsGlitch.enable(
        password,
        account,
        server.fields,
        reset: reset,
        adopt: ref,
        preferServer: adopt,
      ),
    ),
  );

  Future<int> push() async {
    await E2eeSecretsGlitch.refresh();
    final before = server.sent.length;
    db.writeTxnSync(
      () => journal.captureSync(LiveSyncSettingsGlitch(values())),
    );
    await outbox.push();
    return server.sent.length - before;
  }

  Future<void> pull({void Function()? unreadable}) async {
    final fields = server.fields;
    await container.read(
      Provider(
        (ref) => E2eeSecretsGlitch.apply(
          ref,
          account,
          fields,
          settingEntriesBeforeGlitch(journal),
          (key) =>
              shared(key) && validLiveSyncSettingGlitch(key, server.value(key))
              ? server.value(key)
              : null,
          unreadable ?? () {},
        ),
      ),
    );
    db.writeTxnSync(() {
      final state = server.states[_settingsEntity];
      if (state != null) {
        journal.records.putSync(
          journal.row('remote', 'settings/glitch', state),
        );
      }
      LiveSyncApplyGlitch(journal).remember(
        LiveSyncSettingsGlitch(
          E2eeSecretsGlitch.remembered(
            values(),
            fields,
            settingEntriesBeforeGlitch(journal),
          ),
        ),
      );
    });
  }

  Future<void> close() async {
    if (opened) await db.close();
    container.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late E2eeKeyGlitch keyA, keyB, keyOther;
  final salt = e2eeRandomGlitch(16);

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('glitch-e2ee-');
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
    final clock = Stopwatch()..start();
    keyA = await deriveE2eeKeyGlitch(_account, _password, salt);
    // ignore: avoid_print
    print('argon2id m=64MiB t=3 p=1: ${clock.elapsedMilliseconds} ms');
    keyB = await deriveE2eeKeyGlitch(_account, 'wrong horse battery', salt);
    keyOther = await deriveE2eeKeyGlitch('account-b', _password, salt);
  });
  tearDownAll(() => root.deleteSync(recursive: true));
  tearDown(() {
    E2eeSecretsGlitch.reset();
    E2eeSecretsGlitch.now = () => DateTime.now().millisecondsSinceEpoch;
    aiApiPresetKeyGlitch(null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test('seal and open round trip, fresh nonce every time', () {
    final one = sealE2eeGlitch(keyA, _openai, _secretA, 1000);
    final two = sealE2eeGlitch(keyA, _openai, _secretA, 1000);
    expect(openE2eeGlitch(keyA, _openai, one), (value: _secretA, at: 1000));
    expect(openE2eeGlitch(keyA, _openai, two).value, _secretA);
    expect(one['n'], isNot(two['n']));
    expect(one['c'], isNot(two['c']));
    expect(validLiveSyncSettingGlitch(_openai, one), isTrue);
    expect(jsonEncode(one), isNot(contains(_secretA)));
    expect(jsonEncode(one), isNot(contains(base64Encode(keyA.key))));
    expect(
      one.keys,
      unorderedEquals(['v', 'kdf', 'm', 't', 'p', 'salt', 'n', 'c']),
    );
    expect(jsonEncode(keyA.toJson()), isNot(contains(_password)));
  });

  test(
    'wrong password, other account, tampering and swapped items are refused',
    () {
      final sealed = sealE2eeGlitch(keyA, _openai, _secretA, 1);
      final unreadable = throwsA(
        isA<E2eeUnreadableGlitch>().having((e) => e.code, 'code', 'unreadable'),
      );
      expect(() => openE2eeGlitch(keyB, _openai, sealed), unreadable);
      expect(() => openE2eeGlitch(keyOther, _openai, sealed), unreadable);
      expect(() => openE2eeGlitch(keyA, _claude, sealed), unreadable);
      final bytes = base64Decode(sealed['c'] as String);
      bytes[0] ^= 1;
      expect(
        () => openE2eeGlitch(keyA, _openai, {
          ...sealed,
          'c': base64Encode(bytes),
        }),
        unreadable,
      );
      expect(
        () => openE2eeGlitch(keyA, _openai, {
          ...sealed,
          'salt': base64Encode(e2eeRandomGlitch(16)),
        }),
        throwsA(
          isA<E2eeUnreadableGlitch>().having((e) => e.code, 'code', 'mismatch'),
        ),
      );
      expect(
        () => openE2eeGlitch(keyA, _openai, {...sealed, 'v': 2}),
        unreadable,
      );
    },
  );

  test('envelope validation bounds the shape and the kdf parameters', () {
    final sealed = sealE2eeGlitch(keyA, _openai, _secretA, 1);
    expect(validE2eeEnvelopeGlitch(null), isFalse);
    expect(validE2eeEnvelopeGlitch(sealed), isTrue);
    for (final bad in [
      {},
      {...sealed, 'v': 2},
      {...sealed, 'kdf': 'pbkdf2'},
      {...sealed, 'm': 1 << 30},
      {...sealed, 'm': 1024},
      {...sealed, 't': 0},
      {...sealed, 't': 6},
      {...sealed, 'p': 64},
      {...sealed, 'salt': base64Encode(List.filled(8, 0))},
      {...sealed, 'n': base64Encode(List.filled(16, 0))},
      {...sealed, 'c': 'not base64!'},
      {...sealed, 'c': base64Encode(List.filled(8, 0))},
      {...sealed, 'extra': true},
      {...sealed}..remove('salt'),
      'plain text',
    ]) {
      expect(validE2eeEnvelopeGlitch(bad), isFalse, reason: '$bad');
    }
    expect(liveSyncSettingGroupGlitch(_openai), 'ai_api');
    expect(liveSyncSettingGroupGlitch('client.ai_api'), 'ai_api');
    expect(liveSyncSettingGroupGlitch(_assistant), 'assistant');
    expect(liveSyncLocalSettingGlitch(_openai), isFalse);
    expect(e2eeApiKeyGlitch('openai'), _openai);
  });

  test('two devices share secrets through the journal, deletions are explicit and replays are ignored', () async {
    final server = _Server();
    final a = _Device('a', root, server), b = _Device('b', root, server);
    final c = _Device('c', root, server);
    addTearDown(() async {
      await a.close();
      await b.close();
      await c.close();
    });

    await a.use();
    await AiApiKeysGlitch.write('openai', _secretA);
    await RemoteUpscaleConfigStoreGlitch.write(
      const RemoteUpscaleConfigGlitch(enabled: true, url: _url, token: _token),
    );
    expect(a.capture(), isEmpty, reason: 'off: nothing leaves the device');
    expect(await a.push(), 1, reason: 'only sni_fragmentation');
    expect(server.keys, isEmpty);
    await a.enable(_password);
    expect(E2eeSecretsGlitch.enabledFor(_account), isTrue);
    expect(E2eeSecretsGlitch.enabledFor('account-b'), isFalse);
    expect(E2eeSecretsGlitch.captureValues('account-b'), isEmpty);
    expect(a.secure[E2eeSecretsGlitch.storageKey], isNot(contains('horse')));
    expect(await a.push(), 2);
    expect(server.keys, unorderedEquals([_openai, _assistant]));
    final wire = jsonEncode(server.sent);
    for (final secret in [_secretA, _token, 'tailnet', _password]) {
      expect(wire, isNot(contains(secret)));
    }
    expect(wire, isNot(contains(base64Encode(E2eeSecretsGlitch.key!.key))));

    await b.use();
    await AiApiKeysGlitch.write('claude', _secretB);
    await expectLater(
      b.enable('wrong horse battery'),
      throwsA(isA<E2eeUnreadableGlitch>()),
    );
    expect(E2eeSecretsGlitch.enabled, isFalse);
    expect(b.secure.containsKey(E2eeSecretsGlitch.storageKey), isFalse);
    await b.enable(_password);
    expect(
      base64Encode(E2eeSecretsGlitch.key!.salt),
      server.value(_openai)['salt'],
      reason: 'salt taken from the server',
    );
    await b.pull();
    expect(await AiApiKeysGlitch.read('openai'), _secretA);
    expect(await AiApiKeysGlitch.read('claude'), _secretB);
    final remote = await RemoteUpscaleConfigStoreGlitch.read();
    expect((remote.url, remote.token, remote.enabled), (_url, _token, false));
    expect(
      await b.push(),
      1,
      reason: 'only claude, received items are not re-sent',
    );
    expect(server.keys, unorderedEquals([_openai, _claude, _assistant]));

    await a.use();
    await a.pull();
    expect(await AiApiKeysGlitch.read('claude'), _secretB);
    expect(await a.push(), 0, reason: 'A re-uploads nothing');

    await b.use();
    await AiApiKeysGlitch.write('openai', '');
    await E2eeSecretsGlitch.forget(_openai);
    final deletion = b.capture()[_openai] as Map;
    expect(openE2eeGlitch(E2eeSecretsGlitch.key!, _openai, deletion).value, '');
    expect(await b.push(), 1);
    final old = {...server.fields['preference.$_openai'] as Map};
    await a.use();
    final oldEnvelope = {...a.capture()[_openai] as Map};
    await a.pull();
    expect(await AiApiKeysGlitch.read('openai'), '');
    expect(
      jsonEncode(E2eeSecretsGlitch.envelopes.current[_openai]),
      jsonEncode(deletion),
      reason: 'A keeps the received deletion instead of resealing its own',
    );
    expect(await a.push(), 0);

    server.set(_openai, oldEnvelope);
    await a.pull();
    expect(await AiApiKeysGlitch.read('openai'), '');
    await AiApiKeysGlitch.write('openai', 'sk-live-openai-NEW');
    expect(await a.push(), 1);
    server.set(_openai, old['value']['value']);
    await a.pull();
    expect(await AiApiKeysGlitch.read('openai'), 'sk-live-openai-NEW');
    expect(await a.push(), 1, reason: 'A re-asserts its newer envelope');

    server.set(_claude, null);
    await a.pull();
    expect(await AiApiKeysGlitch.read('claude'), _secretB);
    server.set(_claude, a.capture()[_claude]);

    aiApiPresetKeyGlitch('claude', '');
    await E2eeSecretsGlitch.refresh();
    expect(
      openE2eeGlitch(
        E2eeSecretsGlitch.key!,
        _claude,
        a.capture()[_claude] as Map,
      ).value,
      _secretB,
    );
    aiApiPresetKeyGlitch(null);

    await b.use();
    await AiApiKeysGlitch.write('claude', '');
    await E2eeSecretsGlitch.forget(_claude);
    expect(await b.push(), 1);
    await c.use();
    await AiApiKeysGlitch.write('claude', 'sk-local-only');
    await c.enable(_password);
    await c.pull();
    expect(await AiApiKeysGlitch.read('claude'), 'sk-local-only');
    expect(await c.push(), 1);
    expect(
      openE2eeGlitch(
        E2eeSecretsGlitch.key!,
        _claude,
        server.value(_claude) as Map,
      ).value,
      'sk-local-only',
    );

    await E2eeSecretsGlitch.disable();
    expect(c.capture(), isEmpty);
    expect(c.secure.containsKey(E2eeSecretsGlitch.storageKey), isFalse);
    expect(E2eeSecretsGlitch.envelopes.current, isEmpty);
    c.db.writeTxnSync(
      () => c.journal.captureSync(
        LiveSyncSettingsGlitch({...c.values(), 'sni_fragmentation': true}),
      ),
    );
    final before = server.sent.length;
    await c.outbox.push();
    expect(server.sent.skip(before).map((m) => m['field']), [
      'preference.sni_fragmentation',
    ]);
    expect(server.value(_claude), isNotNull);
  });

  test('enabling prefers the server or this device; a server deletion never erases a local value', () async {
    final server = _Server();
    final a = _Device('ea', root, server), b = _Device('eb', root, server);
    final c = _Device('ec', root, server), d = _Device('ed', root, server);
    addTearDown(() async {
      for (final device in [a, b, c, d]) {
        await device.close();
      }
    });
    await a.use();
    a.clock = 3600000;
    await AiApiKeysGlitch.write('openai', 'sk-A');
    await RemoteUpscaleConfigStoreGlitch.write(
      const RemoteUpscaleConfigGlitch(url: _url, token: _token),
    );
    await a.enable(_password);
    await a.push();
    expect(server.keys, unorderedEquals([_openai, _assistant]));

    await b.use();
    await AiApiKeysGlitch.write('openai', 'sk-B');
    await AiApiKeysGlitch.write('claude', 'sk-Bc');
    await RemoteUpscaleConfigStoreGlitch.write(
      const RemoteUpscaleConfigGlitch(url: _url, token: 'token-B'),
    );
    await b.enable(_password, adopt: true);
    expect(await AiApiKeysGlitch.read('openai'), 'sk-A');
    expect(await AiApiKeysGlitch.read('claude'), 'sk-Bc');
    expect((await RemoteUpscaleConfigStoreGlitch.read()).token, _token);
    expect(b.secure[RemoteUpscaleConfigStoreGlitch.tokenKey], _token);
    await b.pull();
    expect(await AiApiKeysGlitch.read('openai'), 'sk-A');
    expect(await b.push(), 1, reason: 'only claude');
    expect(
      openE2eeGlitch(
        E2eeSecretsGlitch.key!,
        _openai,
        server.value(_openai) as Map,
      ).value,
      'sk-A',
    );

    await c.use();
    await AiApiKeysGlitch.write('openai', 'sk-C');
    await c.enable(_password);
    await c.pull();
    expect(await AiApiKeysGlitch.read('openai'), 'sk-C');
    expect(await c.push(), 1);
    await a.use();
    await a.pull();
    expect(await AiApiKeysGlitch.read('openai'), 'sk-C');
    expect(await a.push(), 0);
    await b.use();
    await b.pull();
    expect(await AiApiKeysGlitch.read('openai'), 'sk-C');

    await a.use();
    await AiApiKeysGlitch.write('claude', '');
    await E2eeSecretsGlitch.forget(_claude);
    await a.push();
    await d.use();
    await AiApiKeysGlitch.write('claude', 'sk-D');
    await d.enable(_password, adopt: true);
    await d.pull();
    expect(await AiApiKeysGlitch.read('claude'), 'sk-D');
    expect(await d.push(), 1);
    expect(
      openE2eeGlitch(
        E2eeSecretsGlitch.key!,
        _claude,
        server.value(_claude) as Map,
      ).value,
      'sk-D',
    );
  });

  test(
    'a failed or empty token read leaves the assistant envelope alone',
    () async {
      final server = _Server();
      final a = _Device('ta', root, server);
      addTearDown(a.close);
      final readToken = RemoteUpscaleConfigStoreGlitch.readToken;
      addTearDown(() => RemoteUpscaleConfigStoreGlitch.readToken = readToken);
      await a.use();
      await RemoteUpscaleConfigStoreGlitch.write(
        const RemoteUpscaleConfigGlitch(url: _url, token: _token),
      );
      await a.push();
      await a.enable(_password);
      expect(await a.push(), 1);
      final sealed = jsonEncode(a.capture()[_assistant]);
      for (final broken in [
        () async => throw PlatformException(code: 'locked'),
        () async => null,
      ]) {
        RemoteUpscaleConfigStoreGlitch.reset();
        RemoteUpscaleConfigStoreGlitch.readToken = broken;
        await E2eeSecretsGlitch.refresh();
        expect(jsonEncode(a.capture()[_assistant]), sealed);
        expect(await a.push(), 0);
      }
      RemoteUpscaleConfigStoreGlitch.reset();
      RemoteUpscaleConfigStoreGlitch.readToken = readToken;
      expect((await RemoteUpscaleConfigStoreGlitch.read()).token, _token);
      expect(await a.push(), 0);
    },
  );

  test('a slow clock still wins after it saw the latest envelope', () async {
    final server = _Server();
    final a = _Device('ca', root, server), b = _Device('cb', root, server);
    addTearDown(() async {
      await a.close();
      await b.close();
    });
    await a.use();
    await AiApiKeysGlitch.write('openai', 'sk-live-A1');
    await a.enable(_password);
    await a.push();
    await b.use();
    b.clock = -3600000;
    await b.enable(_password);
    await b.pull();
    expect(await AiApiKeysGlitch.read('openai'), 'sk-live-A1');
    await AiApiKeysGlitch.write('openai', 'sk-live-B2');
    await b.push();
    await a.use();
    await a.pull();
    expect(await AiApiKeysGlitch.read('openai'), 'sk-live-B2');

    await AiApiKeysGlitch.write('openai', 'sk-live-A3');
    await b.use();
    await AiApiKeysGlitch.write('openai', 'sk-live-B3');
    await b.push();
    await a.use();
    await a.push();
    await b.use();
    await b.pull();
    expect(await AiApiKeysGlitch.read('openai'), 'sk-live-A3');
    await a.use();
    server.set(_openai, server.value(_openai));
    await a.pull();
    expect(await AiApiKeysGlitch.read('openai'), 'sk-live-A3');
  });

  test(
    'a password change re-seals; late old-password writes do not block joining',
    () async {
      final server = _Server();
      final a = _Device('pa', root, server), b = _Device('pb', root, server);
      final d = _Device('pd', root, server);
      addTearDown(() async {
        await a.close();
        await b.close();
        await d.close();
      });
      await a.use();
      await AiApiKeysGlitch.write('openai', _secretA);
      await a.enable(_password);
      await a.push();
      await b.use();
      await b.enable(_password);
      await b.pull();
      expect(await AiApiKeysGlitch.read('openai'), _secretA);

      await a.use();
      final oldSalt = server.value(_openai)['salt'];
      await a.enable('new horse battery', reset: true);
      await a.push();
      expect(server.value(_openai)['salt'], isNot(oldSalt));
      await b.use();
      var notices = 0;
      await b.pull(unreadable: () => notices++);
      await b.pull(unreadable: () => notices++);
      expect(notices, 1);
      expect(E2eeSecretsGlitch.notice.value, 'mismatch');
      expect(
        await AiApiKeysGlitch.read('openai'),
        _secretA,
        reason: 'storage untouched',
      );
      await AiApiKeysGlitch.write('claude', _secretB);
      await b.push();
      expect(server.value(_claude)['salt'], oldSalt);

      await d.use();
      await d.enable('new horse battery');
      expect(base64Encode(E2eeSecretsGlitch.key!.salt), isNot(oldSalt));
      await d.pull(unreadable: () {});
      expect(await AiApiKeysGlitch.read('openai'), _secretA);
      expect(
        await AiApiKeysGlitch.read('claude'),
        '',
        reason: 'old-salt item waits',
      );

      await b.use();
      await expectLater(
        b.enable('typo horse battery'),
        throwsA(isA<E2eeUnreadableGlitch>()),
      );
      await b.enable('new horse battery');
      expect(E2eeSecretsGlitch.notice.value, isNull);
      await b.pull();
      expect(
        jsonEncode(b.capture()[_openai]),
        jsonEncode(server.value(_openai)),
      );
    },
  );

  test('joining tries at most four kdf combinations', () async {
    final server = _Server();
    final a = _Device('ka', root, server);
    addTearDown(a.close);
    await a.use();
    await AiApiKeysGlitch.write('openai', _secretA);
    await a.enable(_password);
    await a.push();
    for (var i = 0; i < e2eeKdfTrialsGlitch; i++) {
      final decoy = await deriveE2eeKeyGlitch(
        _account,
        'decoy $i',
        e2eeRandomGlitch(16),
        memory: 8192,
        passes: 1,
      );
      server.set(
        'client.e2ee.decoy_$i',
        sealE2eeGlitch(decoy, 'client.e2ee.decoy_$i', 'x', 1),
      );
    }
    final b = _Device('kb', root, server);
    addTearDown(b.close);
    await b.use();
    await expectLater(
      b.enable(_password),
      throwsA(isA<E2eeUnreadableGlitch>()),
    );
    server.set(_openai, server.value(_openai));
    await b.enable(_password);
    expect(E2eeSecretsGlitch.enabled, isTrue);
  });

  test(
    'a new password replaces every server envelope, held here or not',
    () async {
      final server = _Server();
      final a = _Device('na', root, server), b = _Device('nb', root, server);
      addTearDown(() async {
        await a.close();
        await b.close();
      });
      await a.use();
      await AiApiKeysGlitch.write('openai', _secretA);
      await AiApiKeysGlitch.write('claude', _secretB);
      await a.enable(_password);
      await a.push();
      await AiApiKeysGlitch.write('claude', '');
      await E2eeSecretsGlitch.forget(_claude);
      await a.push();

      await b.use();
      await b.enable('new horse battery', reset: true);
      await b.push();
      for (final setting in [_openai, _claude]) {
        expect(
          openE2eeGlitch(
            E2eeSecretsGlitch.key!,
            setting,
            server.value(setting) as Map,
          ).value,
          '',
        );
      }
      var notices = 0;
      await b.pull(unreadable: () => notices++);
      expect(notices, 0);
      await E2eeSecretsGlitch.disable();
      await b.enable('new horse battery');
      await expectLater(
        b.enable(_password),
        throwsA(isA<E2eeUnreadableGlitch>()),
      );

      await a.use();
      await a.pull(unreadable: () => notices++);
      expect(notices, 1, reason: 'one notice for two items of one key');
      expect(await AiApiKeysGlitch.read('openai'), _secretA);
      await a.enable('new horse battery');
      await a.pull();
      expect(await AiApiKeysGlitch.read('openai'), _secretA);
      await a.push();
      await b.use();
      await b.enable('new horse battery');
      await b.pull();
      expect(await AiApiKeysGlitch.read('openai'), _secretA);
      expect(await AiApiKeysGlitch.read('claude'), '');
    },
  );

  test(
    'a bundle switch gates its envelopes both ways and never deletes',
    () async {
      final server = _Server();
      final a = _Device('ga', root, server), b = _Device('gb', root, server);
      addTearDown(() async {
        await a.close();
        await b.close();
      });
      await a.use();
      await AiApiKeysGlitch.write('openai', _secretA);
      await RemoteUpscaleConfigStoreGlitch.write(
        const RemoteUpscaleConfigGlitch(url: _url, token: _token),
      );
      expect(await a.push(), 1, reason: 'only sni_fragmentation');
      expect(server.keys, isEmpty);
      for (final secret in [_secretA, _token, 'tailnet']) {
        expect(jsonEncode(server.states), isNot(contains(secret)));
      }
      await a.enable(_password);
      expect(await a.push(), 2);
      expect(server.keys, unorderedEquals([_openai, _assistant]));

      await b.use();
      b.select('assistant', false);
      await AiApiKeysGlitch.write('claude', _secretB);
      await RemoteUpscaleConfigStoreGlitch.write(
        const RemoteUpscaleConfigGlitch(url: _url, token: 'token-B'),
      );
      await b.enable(_password, adopt: true);
      expect(await AiApiKeysGlitch.read('openai'), _secretA);
      expect((await RemoteUpscaleConfigStoreGlitch.read()).token, 'token-B');
      await b.pull();
      expect((await RemoteUpscaleConfigStoreGlitch.read()).token, 'token-B');
      expect(b.values().keys, isNot(contains(_assistant)));
      expect(await b.push(), 1, reason: 'only claude');
      expect(
        openE2eeGlitch(
          E2eeSecretsGlitch.key!,
          _assistant,
          server.value(_assistant) as Map,
        ).value,
        contains(_token),
        reason: 'the server pair is still A’s',
      );

      await a.use();
      a.select('ai_api', false);
      expect(await a.push(), 0);
      await a.pull();
      expect(await AiApiKeysGlitch.read('claude'), '');
      expect(await a.push(), 0);
      expect(server.keys, unorderedEquals([_openai, _claude, _assistant]));
      a.select('ai_api', true);
      await a.pull();
      expect(await AiApiKeysGlitch.read('claude'), _secretB);
      await a.push();
      expect(server.keys, unorderedEquals([_openai, _claude, _assistant]));
      expect(
        openE2eeGlitch(
          E2eeSecretsGlitch.key!,
          _openai,
          server.value(_openai) as Map,
        ).value,
        _secretA,
      );
    },
  );

  test(
    'an unreadable token store fails enabling fast and defers an applied pair',
    () async {
      final server = _Server();
      final a = _Device('ra', root, server), b = _Device('rb', root, server);
      final readToken = RemoteUpscaleConfigStoreGlitch.readToken;
      addTearDown(() async {
        RemoteUpscaleConfigStoreGlitch.readToken = readToken;
        await a.close();
        await b.close();
      });
      await a.use();
      await RemoteUpscaleConfigStoreGlitch.write(
        const RemoteUpscaleConfigGlitch(url: _url, token: _token),
      );
      await a.enable(_password);
      await a.push();

      await b.use();
      RemoteUpscaleConfigStoreGlitch.readToken = () async =>
          throw PlatformException(code: 'locked');
      RemoteUpscaleConfigStoreGlitch.reset();
      await expectLater(
        b.enable(_password, adopt: true).timeout(const Duration(seconds: 20)),
        throwsA(isA<PlatformException>()),
      );
      expect(E2eeSecretsGlitch.enabled, isFalse);
      expect(b.secure.containsKey(E2eeSecretsGlitch.storageKey), isFalse);
      expect(b.capture(), isEmpty);

      RemoteUpscaleConfigStoreGlitch.readToken = readToken;
      RemoteUpscaleConfigStoreGlitch.reset();
      await b.enable(_password);
      RemoteUpscaleConfigStoreGlitch.readToken = () async =>
          throw PlatformException(code: 'locked');
      RemoteUpscaleConfigStoreGlitch.reset();
      await b.pull().timeout(const Duration(seconds: 20));
      expect(
        b.secure.containsKey(RemoteUpscaleConfigStoreGlitch.tokenKey),
        isFalse,
      );
      expect(b.capture(), isNot(contains(_assistant)));
      RemoteUpscaleConfigStoreGlitch.readToken = readToken;
      RemoteUpscaleConfigStoreGlitch.reset();
      await b.pull();
      expect(b.secure[RemoteUpscaleConfigStoreGlitch.tokenKey], _token);
      expect(E2eeSecretsGlitch.enabled, isTrue);
    },
  );

  test(
    'another account with the same password cannot inject its envelopes',
    () async {
      final server = _Server();
      final a = _Device('xa', root, server);
      final other = _Device('xb', root, _Server(), account: 'account-b');
      addTearDown(() async {
        await a.close();
        await other.close();
      });
      await other.use();
      await AiApiKeysGlitch.write('openai', 'sk-live-other');
      await other.enable(_password);
      final foreign = other.capture()[_openai];

      await a.use();
      await AiApiKeysGlitch.write('openai', _secretA);
      await a.enable(_password);
      await a.push();
      server.set(_openai, foreign);
      var notices = 0;
      await a.pull(unreadable: () => notices++);
      expect(notices, 1);
      expect(await AiApiKeysGlitch.read('openai'), _secretA);

      expect(E2eeSecretsGlitch.enabledFor('account-b'), isFalse);
      expect(E2eeSecretsGlitch.captureValues('account-b'), isEmpty);
      expect(E2eeSecretsGlitch.enabledFor(_account), isTrue);
    },
  );

  test('entering the password again adopts what the same password sealed under another salt', () async {
    final server = _Server();
    final a = _Device('sa', root, server), b = _Device('sb', root, server);
    addTearDown(() async {
      await a.close();
      await b.close();
    });
    await a.use();
    await AiApiKeysGlitch.write('openai', _secretA);
    await a.enable(_password);
    await a.push();
    await b.use();
    await AiApiKeysGlitch.write('claude', _secretB);
    await E2eeSecretsGlitch.enable(_password, _account, const {});
    await b.push();
    expect(server.value(_claude)['salt'], isNot(server.value(_openai)['salt']));
    var notices = 0;
    await b.pull(unreadable: () => notices++);
    expect(notices, 1);

    await b.enable(_password);
    expect(await AiApiKeysGlitch.read('openai'), _secretA);
    await b.push();
    await b.pull(unreadable: () => notices++);
    expect(notices, 1);
    expect(E2eeSecretsGlitch.notice.value, isNull);
    expect(server.value(_openai)['salt'], server.value(_claude)['salt']);

    await a.use();
    await a.enable(_password);
    await a.pull(unreadable: () => notices++);
    expect(notices, 1);
    expect(await AiApiKeysGlitch.read('claude'), _secretB);
    expect(await a.push(), 0);
  });

  test('entering the password again replaces older items no device can open; newer ones stay', () async {
    final server = _Server();
    final b = _Device('ob', root, server);
    addTearDown(b.close);
    server.set(_claude, sealE2eeGlitch(keyB, _claude, '', 5));
    server.set(_assistant, sealE2eeGlitch(keyB, _assistant, 'x', 5));
    server.set(_openai, sealE2eeGlitch(keyA, _openai, _secretA, 5));
    await b.use();
    await RemoteUpscaleConfigStoreGlitch.write(
      const RemoteUpscaleConfigGlitch(url: _url, token: _token),
    );
    await b.enable(_password, adopt: true);
    expect(await AiApiKeysGlitch.read('openai'), _secretA);
    await b.push();
    expect(
      openE2eeGlitch(
        E2eeSecretsGlitch.key!,
        _assistant,
        server.value(_assistant),
      ).value,
      contains(_token),
    );
    expect(
      openE2eeGlitch(E2eeSecretsGlitch.key!, _claude, server.value(_claude)).at,
      0,
    );
    var notices = 0;
    await b.pull(unreadable: () => notices++);
    expect(notices, 0);
    expect(E2eeSecretsGlitch.notice.value, isNull);

    final late = sealE2eeGlitch(
      await deriveE2eeKeyGlitch(_account, 'other', e2eeRandomGlitch(16)),
      _assistant,
      'x',
      9,
    );
    server.set(_assistant, late);
    await b.pull(unreadable: () => notices++);
    await b.use();
    await b.pull(unreadable: () => notices++);
    expect(notices, 1, reason: 'once, also after a restart');
    expect(E2eeSecretsGlitch.notice.value, 'mismatch');
    await b.enable(_password);
    await b.push();
    expect(jsonEncode(server.value(_assistant)), jsonEncode(late));
  });

  test('a damaged envelope is not reported as another password', () async {
    final server = _Server();
    final a = _Device('da', root, server);
    addTearDown(a.close);
    await a.use();
    await AiApiKeysGlitch.write('openai', _secretA);
    await a.enable(_password);
    await a.push();
    server.set(_openai, {
      ...server.value(_openai) as Map,
      'n': base64Encode(e2eeRandomGlitch(12)),
    });
    var notices = 0;
    await a.pull(unreadable: () => notices++);
    expect(notices, 0);
    expect(E2eeSecretsGlitch.notice.value, isNull);
    expect(await AiApiKeysGlitch.read('openai'), _secretA);
  });
}
