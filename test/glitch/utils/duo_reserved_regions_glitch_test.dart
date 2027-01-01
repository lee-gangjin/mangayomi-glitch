import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/duo_glitch.dart';
import 'package:mangayomi/utils/duo_reserved_regions_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    DuoReservedRegionsGlitch.regions.value = const [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DuoReservedRegionsGlitch.channel, null);
  });

  test(
    'refresh reads the native regions and survives a missing channel',
    () async {
      await DuoReservedRegionsGlitch.refresh();
      expect(DuoReservedRegionsGlitch.regions.value, isEmpty);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(DuoReservedRegionsGlitch.channel, (
            call,
          ) async {
            expect(call.method, 'list');
            return [
              {'left': 390.0, 'top': 40.0, 'right': 440.0, 'bottom': 240.0},
            ];
          });
      await DuoReservedRegionsGlitch.refresh();
      expect(DuoReservedRegionsGlitch.regions.value, const [
        Rect.fromLTRB(390, 40, 440, 240),
      ]);
    },
  );
  test('the status block sticks per screen size and sizes the bar', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          DuoReservedRegionsGlitch.channel,
          (_) async => [
            {'left': 525.0, 'top': 0.0, 'right': 669.0, 'bottom': 82.0},
          ],
        );
    await DuoReservedRegionsGlitch.refresh();
    DuoGlitch.current = true;
    addTearDown(() => DuoGlitch.current = false);
    const size = Size(669, 951);
    expect(duoStatusGlitch(size), const Rect.fromLTRB(525, 0, 669, 82));
    expect(duoBarHeightGlitch(size), 94);
    DuoReservedRegionsGlitch.regions.value = const [];
    expect(duoStatusGlitch(size), const Rect.fromLTRB(525, 0, 669, 82));
    expect(duoStatusGlitch(const Size(951, 669)), isNull);
    expect(duoBarHeightGlitch(const Size(951, 669)), isNull);
    DuoReservedRegionsGlitch.regions.value = const [
      Rect.fromLTRB(867, 0, 951, 180),
    ];
    expect(duoBarHeightGlitch(const Size(951, 669)), isNull);
    expect(duoBarHeightGlitch(const Size(466, 678)), isNull);
    DuoReservedRegionsGlitch.regions.value = const [];
    expect(duoStatusGlitch(size), isNull);
  });
  test('native layout changes update regions without polling', () async {
    await DuoReservedRegionsGlitch.refresh();
    var changes = 0;
    void changed() => changes++;
    DuoReservedRegionsGlitch.regions.addListener(changed);
    addTearDown(() => DuoReservedRegionsGlitch.regions.removeListener(changed));
    Future<void> send(List<Map<String, double>> regions) async {
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            DuoReservedRegionsGlitch.channel.name,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall('changed', regions),
            ),
            (_) {},
          );
    }

    final region = {
      'left': 390.0,
      'top': 40.0,
      'right': 440.0,
      'bottom': 260.0,
    };
    await send([region]);
    expect(DuoReservedRegionsGlitch.regions.value, const [
      Rect.fromLTRB(390, 40, 440, 260),
    ]);
    await send([region]);
    expect(changes, 1);
    await send([]);
    expect(DuoReservedRegionsGlitch.regions.value, isEmpty);
    expect(changes, 2);
  });
  testWidgets('returning to the app reads the regions again', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          DuoReservedRegionsGlitch.channel,
          (call) async => [
            {'left': 477.0, 'top': 0.0, 'right': 669.0, 'bottom': 82.0},
          ],
        );
    await DuoReservedRegionsGlitch.refresh();
    DuoReservedRegionsGlitch.regions.value = const [];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(DuoReservedRegionsGlitch.regions.value, const [
      Rect.fromLTRB(477, 0, 669, 82),
    ]);
  });
}
