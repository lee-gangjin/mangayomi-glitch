import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/novel/tts/flutter_tts_glitch.dart';
import 'package:mangayomi/glitch/providers/tts_engine_glitch.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  late List<String> calls;

  setUp(() {
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(
            call.method == 'setEngine'
                ? 'setEngine ${call.arguments}'
                : call.method,
          );
          return call.method == 'getDefaultEngine' ? 'sys' : 1;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('the rate stays inside what each engine takes', () {
    for (final platform in ['ios', 'macos', 'windows', 'android']) {
      for (final rate in [0.1, 0.5, 1.0]) {
        expect(ttsEngineRateGlitch(rate, platform: platform), rate);
      }
    }
    expect(ttsEngineRateGlitch(4, platform: 'ios'), 1);
    expect(ttsEngineRateGlitch(4, platform: 'macos'), 1);
    expect(ttsEngineRateGlitch(1.5, platform: 'windows'), 2.5);
    expect(ttsEngineRateGlitch(4, platform: 'windows'), 5.5);
    expect(ttsEngineRateGlitch(4, platform: 'android'), 4);
    expect(ttsEngineRateGlitch(9, platform: 'android'), 4);
  });

  test('stop before any speak never reaches the platform', () async {
    final tts = FlutterTtsGlitch();
    await tts.awaitSpeakCompletion(true);
    expect(await tts.stop(), 1);
    expect(calls, ['awaitSpeakCompletion']);
  });

  test('stop after a speak is forwarded', () async {
    final tts = FlutterTtsGlitch();
    await tts.speak('a');
    await tts.stop();
    expect(calls, ['speak', 'stop']);
  });

  test('the background session is taken once per change while on', () async {
    addTearDown(
      () => NovelDefaultsGlitch.current = NovelDefaultsConfigGlitch.defaults,
    );
    final tts = FlutterTtsGlitch();
    await tts.backgroundSessionGlitch(platform: 'ios');
    await tts.backgroundSessionGlitch(force: true, platform: 'ios');
    expect(calls, isEmpty);
    NovelDefaultsGlitch.current = const NovelDefaultsConfigGlitch(
      ttsBackground: true,
    );
    await tts.backgroundSessionGlitch(platform: 'android');
    expect(calls, isEmpty);
    await tts.backgroundSessionGlitch(platform: 'ios');
    await tts.backgroundSessionGlitch(platform: 'ios');
    expect(calls, ['setSharedInstance']);
    await tts.backgroundSessionGlitch(force: true, platform: 'ios');
    expect(calls, ['setSharedInstance', 'setSharedInstance']);
    NovelDefaultsGlitch.current = NovelDefaultsConfigGlitch.defaults;
    await tts.backgroundSessionGlitch(platform: 'ios');
    await tts.backgroundSessionGlitch(force: true, platform: 'ios');
    expect(calls, hasLength(2));
  });

  group('engine', () {
    late Directory root;

    setUp(() {
      root = Directory.systemTemp.createTempSync('tts-engine');
      TtsEngineGlitch.store.file = () async => File('${root.path}/engine');
      ttsEnginePlatformGlitch = true;
      FlutterTtsGlitch.appliedEngineGlitch = '';
    });

    tearDown(() {
      ttsEnginePlatformGlitch = false;
      root.deleteSync(recursive: true);
    });

    test('system default leaves the plugin engine alone', () async {
      await FlutterTtsGlitch().useEngineGlitch();
      expect(calls, isEmpty);
    });

    test('a saved engine is requested once', () async {
      await TtsEngineGlitch.store.save('a.b');
      await Future.wait([
        FlutterTtsGlitch().useEngineGlitch(),
        FlutterTtsGlitch().useEngineGlitch(),
      ]);
      expect(calls, ['setEngine a.b']);
    });

    test('back to system default asks for the default engine', () async {
      FlutterTtsGlitch.appliedEngineGlitch = 'a.b';
      await FlutterTtsGlitch().useEngineGlitch();
      expect(calls, ['getDefaultEngine', 'setEngine sys']);
    });

    test('other platforms never touch the engine', () async {
      ttsEnginePlatformGlitch = false;
      await TtsEngineGlitch.store.save('a.b');
      await FlutterTtsGlitch().useEngineGlitch();
      expect(calls, isEmpty);
    });
  });
}
