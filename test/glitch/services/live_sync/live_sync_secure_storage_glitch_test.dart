import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_secrets_glitch.dart';
import 'package:mangayomi/services/secure_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('glitch/secure_storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.macOS);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('LiveSync and the common storage share the macOS bundle', () async {
    String? saved;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      expect(args['key'], 'glitch_live_sync_v1');
      if (call.method == 'write') saved = args['value'] as String?;
      return call.method == 'read' ? saved : null;
    });
    final store = LiveSyncStoreGlitch();
    expect(await store.read(), isNull);
    await store.write('session');
    expect(await secureStorage.read(key: 'glitch_live_sync_v1'), 'session');
    expect(await LiveSyncStoreGlitch().read(), 'session');
    await secureStorage.delete(key: 'glitch_live_sync_v1');
    expect(await store.read(), isNull);
  });

  test(
    'the fresh macOS slot is allowed but optional in migrated bundles',
    () async {
      const fresh = E2eeSecretsGlitch.storageKey;
      final runner = Directory('macos/Runner');
      expect(
        File('${runner.path}/SecretStorageChannelGlitch.swift')
            .readAsStringSync(),
        contains('key == "$fresh"'),
      );
      expect(
        File('${runner.path}/SecretBundleGlitch.swift').readAsStringSync(),
        isNot(contains('"$fresh"')),
      );
      final slots = {'glitch_e2ee_sync': 'legacy'};
      messenger.setMockMethodCallHandler(channel, (call) async {
        final args = call.arguments as Map;
        final key = args['key'] as String;
        if (call.method == 'read') return slots[key];
        expect(key, fresh);
        slots[key] = args['value'] as String;
        return null;
      });
      expect(await E2eeSecretsGlitch.readStore(), 'legacy');
      await E2eeSecretsGlitch.writeStore('fresh');
      expect(await E2eeSecretsGlitch.readStore(), 'fresh');
      expect(slots['glitch_e2ee_sync'], 'legacy');
    },
  );

  test('locked or denied keychains remain errors', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'read');
      throw PlatformException(code: 'secure_storage', details: -25308);
    });
    await expectLater(
      LiveSyncStoreGlitch().read(),
      throwsA(isA<PlatformException>()),
    );
  });
}
