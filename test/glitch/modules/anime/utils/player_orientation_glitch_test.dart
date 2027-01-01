import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/anime/utils/player_orientation_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MethodCall> calls;
  setUp(() {
    calls = [];
    PlayerOrientationGlitch.handoff = false;
    PlayerOrientationGlitch.desktop = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          calls.add(call);
          return null;
        });
  });
  tearDown(() {
    PlayerOrientationGlitch.desktop = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('a plain exit allows every orientation again', () async {
    PlayerOrientationGlitch.release();
    await Future<void>.delayed(Duration.zero);
    expect(calls.map((c) => c.method), [
      'SystemChrome.setPreferredOrientations',
    ]);
    expect((calls.single.arguments as List).length, 4);
  });

  test('an episode handoff keeps the orientation once', () async {
    PlayerOrientationGlitch.handoff = true;
    PlayerOrientationGlitch.release();
    await Future<void>.delayed(Duration.zero);
    expect(calls, isEmpty);
    expect(PlayerOrientationGlitch.handoff, isFalse);
    PlayerOrientationGlitch.release();
    await Future<void>.delayed(Duration.zero);
    expect(calls.length, 1);
  });

  test('desktop never touches the orientation', () async {
    PlayerOrientationGlitch.desktop = true;
    PlayerOrientationGlitch.release();
    await Future<void>.delayed(Duration.zero);
    expect(calls, isEmpty);
  });
}
