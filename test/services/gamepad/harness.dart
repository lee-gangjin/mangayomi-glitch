import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/gamepad/settings.dart';

import '../../glitch/modules/anime/fixtures/player_harness_glitch.dart';

Future<void> isolateGamepadHarness() async {
  isolatePlayerHarnessGlitch();
  final original = GamepadSettings.store.file;
  final directory = Directory.systemTemp.createTempSync('gamepad-harness-');
  GamepadSettings.store.file = () async =>
      File('${directory.path}/linux_gamepad');
  await GamepadSettings.store.reload();
  GamepadSettings.enabled.value = false;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('window_manager'),
        (call) async => call.method == 'isFocused' ? false : null,
      );
  addTearDown(() {
    GamepadSettings.enabled.value = false;
    GamepadSettings.store.file = original;
    directory.deleteSync(recursive: true);
  });
}
