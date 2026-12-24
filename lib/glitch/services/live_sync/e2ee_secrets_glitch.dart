import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/secure_storage.dart';
import 'package:mangayomi/utils/error_toast.dart';

import 'e2ee_cookies_glitch.dart';
import 'e2ee_devices_glitch.dart';

part 'e2ee_vault_glitch.dart';

const e2eeSecretPrefixGlitch = 'client.e2ee.';
const e2eeAssistantKeyGlitch = '${e2eeSecretPrefixGlitch}assistant';
const e2eeApiKeyPrefixGlitch = '${e2eeSecretPrefixGlitch}ai_api_key.';
String e2eeApiKeyGlitch(String provider) => '$e2eeApiKeyPrefixGlitch$provider';

class E2eeSecretsGlitch {
  E2eeSecretsGlitch._();
  static const storageKey = 'glitch_e2ee_fresh_v1';
  static Future<String?> Function() readStore = () async =>
      await secureStorage.read(key: storageKey) ??
      await secureStorage.read(key: 'glitch_e2ee_sync');
  static Future<void> Function(String? value) writeStore = (value) =>
      value == null
      ? secureStorage.delete(key: storageKey)
      : secureStorage.write(key: storageKey, value: value);
  static bool Function(LiveSyncJournalGlitch? journal) synced = (journal) =>
      journal?.getSync('control', 'initialized') != null;

  static Map<String, dynamic>? _retained;
  static String? get _owner => _retained?['owner'] as String?;
  static final changed = ValueNotifier(0);
  static final notice = ValueNotifier<String?>(null);
  static Future<void>? _loaded;
  static Future<void> _serial = Future.value();

  static Future<T> _run<T>(Future<T> Function() task) {
    final result = _serial.then((_) => task());
    _serial = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  static Future<void> load() => _loaded ??= _run(() async {
    try {
      await _load();
    } catch (_) {
      _loaded = null;
      rethrow;
    }
  });

  static Future<void> _load() async {
    final stored = await readStore();
    if (stored != null) {
      try {
        final data = liveSyncMapGlitch(jsonDecode(stored));
        if (data.containsKey(e2eeVaultDomainGlitch)) {
          E2eeVaultGlitch.restore(data);
        } else {
          final oldVault = data['e2ee_devices_v1'] == 1;
          final old = oldVault ? data['unmigrated'] as Map? : data;
          if (!oldVault && old?['a'] is! String) {
            throw const E2eeFailureGlitch('storage');
          }
          _retained = old == null
              ? null
              : {'a': old['a'] as String, 'owner': ?old['owner'] as String?};
          final owners = Map<String, String>.from(data['owners'] as Map? ?? {});
          if (oldVault && data['profiles'] == null && data['scope'] is String) {
            final parts = jsonDecode(data['scope'] as String) as List;
            for (final name in (data['marks'] as Map).keys.cast<String>()) {
              owners.putIfAbsent(
                name,
                () => jsonEncode(parts.take(2).toList()),
              );
            }
          }
          E2eeVaultGlitch._owners = owners;
        }
      } catch (_) {
        recordError('e2ee_key_unreadable', source: 'live_sync e2ee');
        throw const E2eeFailureGlitch('storage');
      }
    }
  }

  static void reset() {
    E2eeVaultGlitch.clear();
    _retained = null;
    _loaded = null;
    _serial = Future.value();
    notice.value = null;
  }

  static Future<Map<String, String>> _plaintexts() async {
    final result = <String, String>{};
    for (final provider in aiApiProvidersGlitch) {
      final secret = await AiApiKeysGlitch.read(provider);
      if (secret.isNotEmpty) result[e2eeApiKeyGlitch(provider)] = secret;
    }
    final assistant = await RemoteUpscaleConfigStoreGlitch.read();
    final token = assistant.token;
    if (assistant.url.isNotEmpty && token.isNotEmpty) {
      result[e2eeAssistantKeyGlitch] = jsonEncode({
        'url': assistant.url,
        'token': token,
      });
    }
    return result;
  }

  static Future<void> refresh() async {
    if (E2eeVaultGlitch.active) changed.value++;
  }

  static Future<void> forget(String setting) => _run(() async {
    await E2eeVaultGlitch.forget(setting);
  });

  static Future<void> clearCookies(
    String host,
    Future<void> Function() delete,
  ) async {
    E2eeCookiesGlitch.cleared.add(host);
    final webview = E2eeCookiesGlitch.clearWebview(host);
    await delete();
    unawaited(webview);
    unawaited(
      _run(E2eeVaultGlitch.clearCookies)
          .then((_) => refresh())
          .catchError(
            (Object _) => recordError(
              'e2ee_cookies_clear_failed',
              source: 'live_sync e2ee',
            ),
          ),
    );
  }

  static Future<void> disable({String? scope}) => _run(() async {
    if (scope != null && scope != E2eeVaultGlitch._bound) {
      throw const E2eeFailureGlitch('session');
    }
    await E2eeVaultGlitch.pause(scope);
    notice.value = null;
  });

  static Future<void> _write(
    Ref ref,
    String setting,
    String? plain, {
    void Function()? check,
  }) async {
    if (setting == e2eeAssistantKeyGlitch) {
      Map<String, dynamic> pair;
      try {
        pair = plain == null
            ? const {'url': '', 'token': ''}
            : liveSyncMapGlitch(jsonDecode(plain));
      } on FormatException {
        throw const E2eeFailureGlitch('invalid');
      }
      final url = pair['url'], token = pair['token'];
      if (url is! String ||
          token is! String ||
          plain != null && (url.isEmpty || token.isEmpty)) {
        throw const E2eeFailureGlitch('invalid');
      }
      final config = await RemoteUpscaleConfigStoreGlitch.read();
      check?.call();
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
    if (provider == aiApiCompatibleGlitch && plain != null) {
      final config = await ref.read(aiApiProviderGlitch.future);
      check?.call();
      if (config.compatibleUrl.isNotEmpty) {
        await ref
            .read(aiApiProviderGlitch.notifier)
            .set(config.copyWith(compatibleUrl: ''));
      }
    }
    check?.call();
    await AiApiKeysGlitch.write(provider, plain ?? '', fromSync: true);
  }
}
