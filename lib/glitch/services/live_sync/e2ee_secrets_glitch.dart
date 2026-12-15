import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/file_setting_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/secure_storage.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:pointycastle/export.dart';

const e2eeSecretPrefixGlitch = 'client.e2ee.';
const e2eeAssistantKeyGlitch = '${e2eeSecretPrefixGlitch}assistant';
const e2eeApiKeyPrefixGlitch = '${e2eeSecretPrefixGlitch}ai_api_key.';
const e2eePasswordMinLengthGlitch = 8;
const e2eeKdfTrialsGlitch = 4;
String e2eeApiKeyGlitch(String provider) => '$e2eeApiKeyPrefixGlitch$provider';

const e2eeMemoryGlitch = 65536, e2eePassesGlitch = 3, e2eeLanesGlitch = 1;

String? e2eeAccountGlitch(LiveSyncJournalGlitch? journal) {
  if (journal == null) return null;
  final scope = jsonDecode(journal.scope);
  return scope is List && scope.length > 1 && scope[1] is String
      ? scope[1] as String
      : null;
}

class E2eeKeyGlitch {
  const E2eeKeyGlitch(
    this.account,
    this.salt,
    this.key, {
    this.memory = e2eeMemoryGlitch,
    this.passes = e2eePassesGlitch,
    this.lanes = e2eeLanesGlitch,
  });
  final String account;
  final Uint8List salt, key;
  final int memory, passes, lanes;

  Map<String, dynamic> toJson() => {
    'a': account,
    'salt': base64Encode(salt),
    'key': base64Encode(key),
    'm': memory,
    't': passes,
    'p': lanes,
  };

  factory E2eeKeyGlitch.fromJson(Map<String, dynamic> json) => E2eeKeyGlitch(
    json['a'] as String,
    base64Decode(json['salt'] as String),
    base64Decode(json['key'] as String),
    memory: json['m'] as int,
    passes: json['t'] as int,
    lanes: json['p'] as int,
  );

  bool matches(Map envelope) =>
      envelope['salt'] == base64Encode(salt) &&
      envelope['m'] == memory &&
      envelope['t'] == passes &&
      envelope['p'] == lanes;
}

String _comboGlitch(Map envelope) =>
    '${envelope['salt']}:${envelope['m']}:${envelope['t']}:${envelope['p']}';

class E2eeUnreadableGlitch implements Exception {
  const E2eeUnreadableGlitch(this.code);
  final String code;
}

Uint8List e2eeRandomGlitch(int length) {
  final random = Random.secure();
  return Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));
}

Future<E2eeKeyGlitch> deriveE2eeKeyGlitch(
  String account,
  String password,
  Uint8List salt, {
  int memory = e2eeMemoryGlitch,
  int passes = e2eePassesGlitch,
  int lanes = e2eeLanesGlitch,
}) => compute(_deriveGlitch, (account, password, salt, memory, passes, lanes));

E2eeKeyGlitch _deriveGlitch((String, String, Uint8List, int, int, int) args) {
  final (account, password, salt, memory, passes, lanes) = args;
  final key = Uint8List(32);
  Argon2BytesGenerator()
    ..init(
      Argon2Parameters(
        Argon2Parameters.ARGON2_id,
        salt,
        desiredKeyLength: key.length,
        iterations: passes,
        memory: memory,
        lanes: lanes,
        version: Argon2Parameters.ARGON2_VERSION_13,
      ),
    )
    ..deriveKey(Uint8List.fromList(utf8.encode(password)), 0, key, 0);
  return E2eeKeyGlitch(
    account,
    salt,
    key,
    memory: memory,
    passes: passes,
    lanes: lanes,
  );
}

GCMBlockCipher _cipherGlitch(
  E2eeKeyGlitch key,
  bool forEncryption,
  Uint8List nonce,
  String setting,
) => GCMBlockCipher(AESEngine())
  ..init(
    forEncryption,
    AEADParameters(
      KeyParameter(key.key),
      128,
      nonce,
      Uint8List.fromList(utf8.encode('${key.account}\n$setting')),
    ),
  );

Map<String, dynamic> sealE2eeGlitch(
  E2eeKeyGlitch key,
  String setting,
  String value,
  int at,
) {
  final nonce = e2eeRandomGlitch(12);
  return {
    'v': 1,
    'kdf': 'argon2id',
    'm': key.memory,
    't': key.passes,
    'p': key.lanes,
    'salt': base64Encode(key.salt),
    'n': base64Encode(nonce),
    'c': base64Encode(
      _cipherGlitch(key, true, nonce, setting).process(
        Uint8List.fromList(utf8.encode(jsonEncode({'v': value, 't': at}))),
      ),
    ),
  };
}

({String value, int at}) openE2eeGlitch(
  E2eeKeyGlitch key,
  String setting,
  Map envelope,
) {
  if (!validE2eeEnvelopeGlitch(envelope)) {
    throw const E2eeUnreadableGlitch('unreadable');
  }
  if (!key.matches(envelope)) throw const E2eeUnreadableGlitch('mismatch');
  try {
    final plain = jsonDecode(
      utf8.decode(
        _cipherGlitch(
          key,
          false,
          base64Decode(envelope['n'] as String),
          setting,
        ).process(base64Decode(envelope['c'] as String)),
      ),
    );
    if (plain case {'v': final String value, 't': final int at}) {
      return (value: value, at: at);
    }
  } catch (_) {}
  throw const E2eeUnreadableGlitch('unreadable');
}

bool _bytesGlitch(dynamic text, int min, int max) {
  if (text is! String) return false;
  try {
    final length = base64Decode(text).length;
    return length >= min && length <= max;
  } on FormatException {
    return false;
  }
}

bool validE2eeEnvelopeGlitch(dynamic value) =>
    value is Map &&
    value.length == 8 &&
    value['v'] == 1 &&
    value['kdf'] == 'argon2id' &&
    value['m'] is int &&
    value['m'] >= 8192 &&
    value['m'] <= 131072 &&
    value['t'] is int &&
    value['t'] >= 1 &&
    value['t'] <= 5 &&
    value['p'] is int &&
    value['p'] >= 1 &&
    value['p'] <= 4 &&
    _bytesGlitch(value['salt'], 16, 16) &&
    _bytesGlitch(value['n'], 12, 12) &&
    _bytesGlitch(value['c'], 16, 8192);

Map<String, dynamic> e2eeServerFieldsGlitch(LiveSyncJournalGlitch? journal) {
  final row =
      journal?.getSync('control', 'glitch_settings') ??
      journal?.getSync('remote', 'settings/glitch');
  return row == null
      ? const {}
      : liveSyncMapGlitch(liveSyncMapGlitch(jsonDecode(row.data))['fields']);
}

class E2eeSecretsGlitch {
  E2eeSecretsGlitch._();
  static const storageKey = 'glitch_e2ee_sync';
  static Future<String?> Function() readStore = () =>
      secureStorage.read(key: storageKey);
  static Future<void> Function(String? value) writeStore = (value) =>
      value == null
      ? secureStorage.delete(key: storageKey)
      : secureStorage.write(key: storageKey, value: value);
  static int Function() now = () => DateTime.now().millisecondsSinceEpoch;
  static bool Function(LiveSyncJournalGlitch? journal) synced = (journal) =>
      journal?.getSync('control', 'initialized') != null;

  static E2eeKeyGlitch? key;
  static bool get enabled => key != null;
  static bool enabledFor(String? account) =>
      account != null && key?.account == account;
  static final changed = ValueNotifier(0);
  static final notice = ValueNotifier<String?>(null);
  static final _foreign = <String>{}, _damaged = <String>{};
  static final noticed = FileSettingGlitch<List<dynamic>>(
    'glitch_e2ee_noticed.json',
    const [],
    (text) => switch (jsonDecode(text)) {
      final List list => list,
      _ => const [],
    },
  );
  static final envelopes = FileSettingGlitch<Map<String, dynamic>>(
    'glitch_e2ee_envelopes.json',
    const {},
    (text) => liveSyncMapGlitch(jsonDecode(text)),
  );
  static Future<void>? _loaded;
  static Future<void> _serial = Future.value();

  static Future<T> _run<T>(Future<T> Function() task) {
    final result = _serial.then((_) => task());
    _serial = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  static Future<void> load() => _loaded ??= _run(() async {
    final stored = await readStore();
    if (stored != null) {
      try {
        key = E2eeKeyGlitch.fromJson(liveSyncMapGlitch(jsonDecode(stored)));
      } catch (_) {
        recordError('e2ee_key_unreadable', source: 'live_sync e2ee');
      }
    }
    await envelopes.reload();
    await noticed.reload();
    await _refresh();
  });

  static void reset() {
    key = null;
    _loaded = null;
    _foreign.clear();
    _damaged.clear();
    notice.value = null;
    envelopes.current = const {};
    noticed.current = const [];
  }

  static Future<void> _forgetNotices() async {
    _foreign.clear();
    _damaged.clear();
    notice.value = null;
    if (noticed.current.isNotEmpty) await noticed.save(const []);
  }

  static Future<Map<String, String>> _plaintexts() async {
    final result = <String, String>{};
    for (final provider in aiApiProvidersGlitch) {
      final secret = await AiApiKeysGlitch.read(provider);
      if (secret.isNotEmpty) result[e2eeApiKeyGlitch(provider)] = secret;
    }
    final assistant = await RemoteUpscaleConfigStoreGlitch.read();
    final token = await RemoteUpscaleConfigStoreGlitch.token();
    if (assistant.url.isNotEmpty && token.isNotEmpty) {
      result[e2eeAssistantKeyGlitch] = jsonEncode({
        'url': assistant.url,
        'token': token,
      });
    }
    return result;
  }

  static Iterable<(String, dynamic)> _envelopesOf(
    Map<String, dynamic> fields,
  ) sync* {
    for (final field in fields.keys) {
      if (!field.startsWith('preference.$e2eeSecretPrefixGlitch')) continue;
      yield (
        field.substring('preference.'.length),
        liveSyncMapGlitch(liveSyncMapGlitch(fields[field])['value'])['value'],
      );
    }
  }

  static ({String value, int at})? _opens(
    E2eeKeyGlitch key,
    String setting,
    dynamic envelope,
  ) {
    try {
      return envelope is Map ? openE2eeGlitch(key, setting, envelope) : null;
    } on E2eeUnreadableGlitch {
      return null;
    }
  }

  static Map<String, dynamic> _seal(
    E2eeKeyGlitch key,
    String setting,
    String value,
    ({String value, int at})? held,
  ) => sealE2eeGlitch(key, setting, value, max(now(), (held?.at ?? 0) + 1));

  static Future<void> refresh() => _run(_refresh).catchError(
    (Object _, StackTrace stack) => recordError(
      'e2ee_refresh_failed',
      stack: stack,
      source: 'live_sync e2ee',
    ),
  );

  static Future<void> _refresh({
    bool reseal = false,
    Map<String, dynamic> server = const {},
    Ref? adopt,
    bool preferServer = false,
    Set<String> moved = const {},
    Set<String> stale = const {},
  }) async {
    final current = key;
    if (current == null) return;
    final held = <String, ({String value, int at})>{};
    final shared = adopt == null
        ? const <String>{}
        : await adopt.read(liveSyncSettingsProviderGlitch.future);
    final had = moved.isEmpty ? const <String, String>{} : await _plaintexts();
    for (final (setting, envelope) in _envelopesOf(server)) {
      final opened = _opens(current, setting, envelope);
      if (opened == null) continue;
      held[setting] = opened;
      if (adopt != null &&
          opened.value.isNotEmpty &&
          (preferServer ||
              moved.contains(setting) && !had.containsKey(setting)) &&
          shared.contains(liveSyncSettingGroupGlitch(setting))) {
        await _write(adopt, setting, opened.value);
      }
    }
    final plain = await _plaintexts();
    final next = {...envelopes.current};
    for (final (setting, envelope) in _envelopesOf(server)) {
      if (held[setting]?.value == (plain[setting] ?? '')) {
        next[setting] = envelope;
      }
    }
    for (final entry in plain.entries) {
      final base =
          _opens(current, entry.key, next[entry.key]) ?? held[entry.key];
      if (reseal || stale.contains(entry.key) || base?.value != entry.value) {
        next[entry.key] = _seal(current, entry.key, entry.value, base);
      }
    }
    for (final setting in stale) {
      if (plain.containsKey(setting)) continue;
      final own = _opens(current, setting, next[setting]);
      next[setting] = sealE2eeGlitch(
        current,
        setting,
        own?.value ?? '',
        own?.at ?? 0,
      );
    }
    if (reseal) {
      for (final setting in {
        ...next.keys,
        for (final (setting, _) in _envelopesOf(server)) setting,
      }) {
        if (plain.containsKey(setting)) continue;
        next[setting] = _seal(
          current,
          setting,
          '',
          _opens(current, setting, next[setting]),
        );
      }
    }
    await _store(next);
  }

  static Future<void> forget(String setting) => _run(() async {
    final current = key;
    if (current == null || !envelopes.current.containsKey(setting)) return;
    final held = _opens(current, setting, envelopes.current[setting]);
    if (held?.value == '') return;
    await _store({
      ...envelopes.current,
      setting: _seal(current, setting, '', held),
    });
  });

  static Future<void> _store(Map<String, dynamic> next) async {
    if (jsonEncode(next) == jsonEncode(envelopes.current)) return;
    await envelopes.save(next);
    changed.value++;
  }

  static Map<String, dynamic> remembered(
    Map<String, dynamic> values,
    Map<String, dynamic> fields,
    Map<String, dynamic> before,
  ) => {
    for (final entry in values.entries)
      if (!entry.key.startsWith(e2eeSecretPrefixGlitch) ||
          jsonEncode(entry.value) ==
              jsonEncode(
                liveSyncMapGlitch(
                  liveSyncMapGlitch(fields['preference.${entry.key}'])['value'],
                )['value'],
              ))
        entry.key: entry.value
      else if (before.containsKey(entry.key))
        entry.key: before[entry.key],
  };

  static Map<String, dynamic> captureValues(String? account) =>
      enabledFor(account) ? envelopes.current : const {};

  static Future<void> enable(
    String password,
    String account,
    Map<String, dynamic> fields, {
    bool reset = false,
    Ref? adopt,
    bool preferServer = false,
  }) => _run(() async {
    final samples = <({Map envelope, String setting, BigInt revision})>[];
    if (!reset) {
      for (final field in fields.keys) {
        if (!field.startsWith('preference.$e2eeSecretPrefixGlitch')) continue;
        final stored = liveSyncMapGlitch(fields[field]);
        final envelope = liveSyncMapGlitch(stored['value'])['value'];
        if (envelope is Map && validE2eeEnvelopeGlitch(envelope)) {
          samples.add((
            envelope: envelope,
            setting: field.substring('preference.'.length),
            revision: BigInt.tryParse('${stored['revision']}') ?? BigInt.zero,
          ));
        }
      }
    }
    samples.sort((a, b) => b.revision.compareTo(a.revision));
    final candidates = <String, E2eeKeyGlitch>{};
    final opened = <String, ({String value, int at})>{};
    E2eeKeyGlitch? derived;
    E2eeUnreadableGlitch? failure;
    BigInt? proven;
    for (final sample in samples) {
      final envelope = sample.envelope;
      final combo = _comboGlitch(envelope);
      if (!candidates.containsKey(combo) &&
          candidates.length == e2eeKdfTrialsGlitch) {
        continue;
      }
      final candidate = candidates[combo] ??= await deriveE2eeKeyGlitch(
        account,
        password,
        base64Decode(envelope['salt'] as String),
        memory: envelope['m'] as int,
        passes: envelope['t'] as int,
        lanes: envelope['p'] as int,
      );
      try {
        opened[sample.setting] = openE2eeGlitch(
          candidate,
          sample.setting,
          envelope,
        );
        derived ??= candidate;
        proven ??= sample.revision;
      } on E2eeUnreadableGlitch catch (error) {
        failure = error;
      }
    }
    if (derived == null && failure != null) throw failure;
    final server = {...fields};
    final moved = <String>{}, stale = <String>{};
    for (final sample in samples) {
      final plain = opened[sample.setting];
      if (plain == null) {
        if (candidates.containsKey(_comboGlitch(sample.envelope)) &&
            sample.revision < proven!) {
          stale.add(sample.setting);
        }
      } else if (!derived!.matches(sample.envelope)) {
        moved.add(sample.setting);
        server['preference.${sample.setting}'] = {
          'value': {
            'value': sealE2eeGlitch(
              derived,
              sample.setting,
              plain.value,
              plain.at,
            ),
          },
        };
      }
    }
    derived ??= await deriveE2eeKeyGlitch(
      account,
      password,
      e2eeRandomGlitch(16),
    );
    final previous = key;
    await writeStore(jsonEncode(derived.toJson()));
    key = derived;
    await _forgetNotices();
    try {
      await _refresh(
        reseal: reset,
        server: server,
        adopt: reset ? null : adopt,
        preferServer: preferServer,
        moved: moved,
        stale: stale,
      );
    } catch (_) {
      await writeStore(previous == null ? null : jsonEncode(previous.toJson()));
      key = previous;
      rethrow;
    }
    changed.value++;
  });

  static Future<void> disable() => _run(() async {
    await writeStore(null);
    key = null;
    await _forgetNotices();
    await envelopes.save(const {});
    changed.value++;
  });

  static Future<void> apply(
    Ref ref,
    String? account,
    Map<String, dynamic> fields,
    Map<String, dynamic> before,
    dynamic Function(String key) value,
    void Function() unreadable,
  ) => _run(() async {
    final current = key;
    if (current == null || !enabledFor(account)) return;
    final next = {...envelopes.current};
    for (final field in fields.keys) {
      if (!field.startsWith('preference.$e2eeSecretPrefixGlitch')) continue;
      final setting = field.substring('preference.'.length);
      final envelope = value(setting);
      if (envelope is! Map) continue;
      _foreign.remove(setting);
      if (jsonEncode(envelope) == jsonEncode(next[setting])) continue;
      try {
        final opened = openE2eeGlitch(current, setting, envelope);
        final held = _opens(current, setting, next[setting]);
        if (held != null && opened.at <= held.at) {
          if (opened.at < held.at) {
            next[setting] = sealE2eeGlitch(
              current,
              setting,
              held.value,
              held.at,
            );
          }
          continue;
        }
        if (opened.value.isEmpty && !before.containsKey(setting)) continue;
        try {
          await _write(
            ref,
            setting,
            opened.value.isEmpty ? null : opened.value,
          );
        } catch (error, stack) {
          recordError(
            'e2ee_write_failed',
            stack: stack,
            source: 'live_sync e2ee',
          );
          continue;
        }
        next[setting] = envelope;
      } on E2eeUnreadableGlitch catch (error) {
        if (error.code != 'mismatch') {
          if (_damaged.add(setting)) {
            recordError('e2ee_envelope_unreadable', source: 'live_sync e2ee');
          }
          continue;
        }
        _foreign.add(setting);
        final combo = _comboGlitch(envelope);
        if (!noticed.current.contains(combo)) {
          noticed.current = [...noticed.current, combo];
          unreadable();
          await noticed
              .save(noticed.current)
              .catchError((Object _) => noticed.current);
        }
      }
    }
    notice.value = _foreign.isEmpty ? null : 'mismatch';
    await _store(next);
  });

  static Future<void> _write(Ref ref, String setting, String? plain) async {
    if (setting == e2eeAssistantKeyGlitch) {
      Map<String, dynamic> pair;
      try {
        pair = plain == null
            ? const {'url': '', 'token': ''}
            : liveSyncMapGlitch(jsonDecode(plain));
      } on FormatException {
        return;
      }
      final url = pair['url'], token = pair['token'];
      if (url is! String || token is! String) return;
      final config = await RemoteUpscaleConfigStoreGlitch.read();
      if (config.url == url && config.token == token) return;
      final host = Uri.tryParse(url)?.host ?? '';
      if (config.url.isNotEmpty &&
          host.isNotEmpty &&
          host != Uri.tryParse(config.url)?.host) {
        botToast(
          ref.read(l10nLocaleStateProvider).languageCode == 'ko'
              ? '동기화로 어시스턴트 주소가 $host로 바뀌었습니다.'
              : 'Sync changed the assistant address to $host.',
          second: 6,
        );
      }
      await RemoteUpscaleConfigStoreGlitch.write(
        config.copyWith(url: url, token: token),
      );
      ref.invalidate(remoteUpscaleConfigProviderGlitch);
      return;
    }
    if (!setting.startsWith(e2eeApiKeyPrefixGlitch)) return;
    final provider = setting.substring(e2eeApiKeyPrefixGlitch.length);
    if (!aiApiProvidersGlitch.contains(provider)) return;
    if (await AiApiKeysGlitch.read(provider) == (plain ?? '')) return;
    await AiApiKeysGlitch.write(provider, plain ?? '');
  }
}
