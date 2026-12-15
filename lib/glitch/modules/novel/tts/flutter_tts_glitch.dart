import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:mangayomi/glitch/providers/tts_engine_glitch.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';

double ttsEngineRateGlitch(double rate, {String? platform}) {
  platform ??= Platform.operatingSystem;
  if (rate <= 1) return rate;
  if (platform == 'ios' || platform == 'macos') return 1;
  if (platform == 'windows') return math.min(6, 2 * rate) - .5;
  return math.min(rate, ttsMaxRateGlitch);
}

class FlutterTtsGlitch extends FlutterTts {
  @override
  Future<dynamic> setSpeechRate(double rate) =>
      super.setSpeechRate(ttsEngineRateGlitch(rate));

  bool _spokeGlitch = false;

  @override
  Future<dynamic> speak(String text, {bool focus = false}) async {
    _spokeGlitch = true;
    await backgroundSessionGlitch();
    return super.speak(text, focus: focus);
  }

  static bool _backgroundGlitch = false;

  Future<void> backgroundSessionGlitch({
    bool force = false,
    String? platform,
  }) async {
    if ((platform ?? Platform.operatingSystem) != 'ios') return;
    final on = NovelDefaultsGlitch.current.ttsBackground;
    if (on == _backgroundGlitch && !(force && on)) return;
    _backgroundGlitch = on;
    await setIosAudioCategory(
      on
          ? IosTextToSpeechAudioCategory.playback
          : IosTextToSpeechAudioCategory.ambientSolo,
      const [],
    );
    if (on) await setSharedInstance(true);
  }

  @override
  Future<dynamic> stop() async => _spokeGlitch ? await super.stop() : 1;

  static String appliedEngineGlitch = '';
  static Future<void> _engineQueueGlitch = Future.value();

  Future<void> useEngineGlitch() =>
      _engineQueueGlitch = _engineQueueGlitch.then((_) async {
        if (!ttsEnginePlatformGlitch) return;
        final wanted = await TtsEngineGlitch.store.read();
        if (wanted == appliedEngineGlitch) return;
        try {
          final engine = wanted.isEmpty ? await getDefaultEngine : wanted;
          if (engine is! String || engine.isEmpty) return;
          await setEngine(engine).timeout(const Duration(seconds: 10));
          appliedEngineGlitch = wanted;
        } on PlatformException {
          return;
        } on TimeoutException {
          return;
        }
      });
}
