import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';

class GamepadSettings {
  static final store = FileSettingGlitch<bool>(
    'linux_gamepad',
    false,
    decodeBoolFileGlitch,
  );
  static final enabled = ValueNotifier(false);
  static bool get supported => Platform.isLinux;

  static Future<void> load() async {
    if (!supported) return;
    await store.load();
    enabled.value = store.current;
  }

  static Future<void> save(bool value) async {
    await store.save(value);
    enabled.value = value;
  }
}
