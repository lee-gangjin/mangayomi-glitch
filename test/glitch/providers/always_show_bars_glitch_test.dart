import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/providers/always_show_bars_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('glitch-bars');
    AlwaysShowBarsGlitch.file = () async => File('${dir.path}/bars.json');
    AlwaysShowBarsGlitch.current = await AlwaysShowBarsGlitch.read();
  });
  tearDown(() => dir.delete(recursive: true));

  test('values round-trip through the file and default to off', () async {
    expect(
      AlwaysShowBarsGlitch.alwaysShow(SystemBarsSurfaceGlitch.manga),
      isFalse,
    );
    await AlwaysShowBarsGlitch.save({
      ...AlwaysShowBarsGlitch.current,
      SystemBarsSurfaceGlitch.player: true,
    });
    final read = await AlwaysShowBarsGlitch.read();
    expect(read[SystemBarsSurfaceGlitch.player], isTrue);
    expect(read[SystemBarsSurfaceGlitch.manga], isFalse);
    await File('${dir.path}/bars.json').writeAsString('nope');
    expect((await AlwaysShowBarsGlitch.read()).values.any((v) => v), isFalse);
  });

  test('a surface set to always show keeps the system bars', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          calls.add(call.method);
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    hideSystemBarsGlitch(SystemBarsSurfaceGlitch.novel);
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['SystemChrome.setEnabledSystemUIMode']);
    AlwaysShowBarsGlitch.current = {
      ...AlwaysShowBarsGlitch.current,
      SystemBarsSurfaceGlitch.novel: true,
    };
    hideSystemBarsGlitch(SystemBarsSurfaceGlitch.novel);
    await Future<void>.delayed(Duration.zero);
    expect(calls.length, 1);
  });
}
