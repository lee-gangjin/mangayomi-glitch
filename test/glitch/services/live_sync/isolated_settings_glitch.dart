import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';

void isolateSyncSettingsGlitch(Directory dir, {bool enabled = false}) {
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  FlutterSecureStorage.setMockInitialValues({});
  if (!enabled) {
    File('${dir.path}/glitch_live_sync_settings.json').writeAsStringSync(
      jsonEncode({'disabled': liveSyncSettingKeysGlitch.toList()}),
    );
  }
}
