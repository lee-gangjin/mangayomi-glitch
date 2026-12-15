import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/secure_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const native = MethodChannel('glitch/secure_storage');
  const original = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(native, null);
    messenger.setMockMethodCallHandler(original, null);
  });

  for (final platform in TargetPlatform.values) {
    test('$platform routes every operation through its storage', () async {
      debugDefaultTargetPlatformOverride = platform;
      final calls = <MethodCall>[];
      final mac = platform == TargetPlatform.macOS;
      messenger.setMockMethodCallHandler(mac ? original : native, (_) async {
        fail('used the other platform storage');
      });
      messenger.setMockMethodCallHandler(mac ? native : original, (call) async {
        calls.add(call);
        return call.method == 'read' ? 'fixture' : null;
      });
      if (platform == TargetPlatform.fuchsia) {
        expect(
          () => secureStorage.read(key: 'sync_identity'),
          throwsUnsupportedError,
        );
        expect(calls, isEmpty);
        return;
      }
      expect(await secureStorage.read(key: 'sync_identity'), 'fixture');
      await secureStorage.write(key: 'sync_identity', value: 'replacement');
      await secureStorage.delete(key: 'sync_identity');
      expect(calls.map((call) => call.method), [
        'read',
        'write',
        mac ? 'write' : 'delete',
      ]);
      for (final call in calls) {
        expect((call.arguments as Map)['key'], 'sync_identity');
      }
      if (mac) expect((calls.last.arguments as Map)['value'], isNull);
    });
  }

  test('native bundle preserves secrets with a fake keychain', () async {
    final directory = await Directory.systemTemp.createTemp(
      'glitch-secrets-test-',
    );
    try {
      final binary = '${directory.path}/check';
      final compile = await Process.run('swiftc', [
        'macos/Runner/KeychainSecretStoreGlitch.swift',
        'macos/Runner/SecretBundleGlitch.swift',
        'test/glitch/services/secure_storage_glitch_test.swift',
        '-o',
        binary,
      ]);
      expect(
        compile.exitCode,
        0,
        reason: '${compile.stdout}\n${compile.stderr}',
      );
      final check = await Process.run(binary, []);
      expect(check.exitCode, 0, reason: '${check.stdout}\n${check.stderr}');
      expect(check.stdout, contains('PASS: migration'));
    } finally {
      await directory.delete(recursive: true);
    }
  }, skip: !Platform.isMacOS);

  test('stored keychain helper matches its sources', () {
    final sources = [
      'macos/Runner/KeychainSecretStoreGlitch.swift',
      'macos/SecretsHelperGlitch/main.swift',
    ].expand((path) => File(path).readAsBytesSync()).toList();
    final script = File('tool/sign_macos_glitch.sh').readAsStringSync();
    expect(
      script,
      contains('helper_sources=${sha256.convert(sources)}\n'),
      reason: 'sh tool/build_macos_secrets_helper_glitch.sh',
    );
    expect(
      script,
      contains(
        'cp "\$root/macos/SecretsHelperGlitch/Mangayomi Glitch Secrets" "\$helper"',
      ),
    );
    expect(script, isNot(contains('swiftc')));
  });

  test('keychain helper refuses a parent that is not the signed app', () async {
    final directory = await Directory.systemTemp.createTemp(
      'glitch-secrets-helper-test-',
    );
    try {
      final binary = '${directory.path}/helper';
      final compile = await Process.run('swiftc', [
        'macos/Runner/KeychainSecretStoreGlitch.swift',
        'macos/SecretsHelperGlitch/main.swift',
        '-o',
        binary,
      ]);
      expect(
        compile.exitCode,
        0,
        reason: '${compile.stdout}\n${compile.stderr}',
      );
      final refused = await Process.run(binary, ['check']);
      expect(refused.exitCode, 1);
      expect(refused.stdout, '-25293');
      expect(
        File('tool/sign_macos_glitch.sh').readAsStringSync(),
        contains(
          RegExp(r'let leaf = "([0-9a-f]{40})"').firstMatch(
            File('macos/SecretsHelperGlitch/main.swift').readAsStringSync(),
          )![1]!,
        ),
      );
    } finally {
      await directory.delete(recursive: true);
    }
  }, skip: !Platform.isMacOS);
}
