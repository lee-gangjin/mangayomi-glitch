import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';

const double ttsMaxRateGlitch = 4;
const int ttsRateDivisionsGlitch = 39;

bool ttsEnginePlatformGlitch = Platform.isAndroid;

class TtsEngineGlitch {
  TtsEngineGlitch._();

  static const channel = MethodChannel(
    'com.kodjodevf.mangayomi.glitch/tts_engines',
  );

  static final store = FileSettingGlitch<String>('glitch_tts_engine', '', (
    text,
  ) {
    final value = jsonDecode(text);
    return value is String ? value : '';
  });

  static Future<Map<String, String>> engines() async =>
      await channel.invokeMapMethod<String, String>('list') ?? const {};
}

final ttsEnginesProviderGlitch =
    FutureProvider.autoDispose<Map<String, String>>(
      (ref) => TtsEngineGlitch.engines(),
    );

final ttsEngineProviderGlitch =
    AsyncNotifierProvider<TtsEngineNotifierGlitch, String>(
      TtsEngineNotifierGlitch.new,
    );

class TtsEngineNotifierGlitch extends AsyncNotifier<String>
    with SerialWritesGlitch<String> {
  @override
  Future<String> build() => TtsEngineGlitch.store.read();

  Future<void> set(String value) =>
      writeGlitch(() => TtsEngineGlitch.store.save(value));
}
