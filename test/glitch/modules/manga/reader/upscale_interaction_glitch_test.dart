import 'package:mangayomi/services/upscale/remote_upscale_server_limit_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/upscale/upscale_engine_glitch.dart';
import 'package:mangayomi/modules/manga/reader/upscale_interaction_glitch.dart';

void main() {
  testWidgets('touch, ballistic scroll and lifecycle keep SR idle', (
    tester,
  ) async {
    final pauses = <bool>[];
    final engine = UpscaleEngineGlitch(
      modelDirectory: (_) async => "test-models",
      serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
      cancelNative: () => 1,
      pauseNative: pauses.add,
    );
    var notifications = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: NotificationListener<ScrollNotification>(
          onNotification: (_) {
            notifications++;
            return true;
          },
          child: UpscaleReaderSurfaceGlitch(
            engine: engine,
            child: ListView.builder(
              itemCount: 100,
              itemExtent: 100,
              itemBuilder: (_, index) => Text('$index'),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await engine.waitUntilIdle();

    final first = await tester.startGesture(const Offset(100, 200), pointer: 1);
    final second = await tester.startGesture(
      const Offset(200, 200),
      pointer: 2,
    );
    var resumed = false;
    engine.waitUntilIdle().then((_) => resumed = true);
    await tester.pump(const Duration(seconds: 1));
    expect(resumed, isFalse);
    await first.up();
    await tester.pump(const Duration(seconds: 1));
    expect(resumed, isFalse);
    await second.cancel();
    await tester.pump(const Duration(milliseconds: 599));
    expect(resumed, isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(resumed, isTrue);
    expect(pauses, [true, false, true, false]);

    await tester.fling(find.byType(ListView), const Offset(0, -500), 2000);
    resumed = false;
    engine.waitUntilIdle().then((_) => resumed = true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(resumed, isFalse);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    expect(resumed, isTrue);
    expect(notifications, greaterThan(0));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    resumed = false;
    engine.waitUntilIdle().then((_) => resumed = true);
    await tester.pump(const Duration(seconds: 2));
    expect(resumed, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 600));
    expect(resumed, isTrue);

    final held = await tester.startGesture(const Offset(100, 200));
    resumed = false;
    engine.waitUntilIdle().then((_) => resumed = true);
    await tester.pumpWidget(const SizedBox());
    expect(resumed, isTrue);
    await held.cancel();
  });
  testWidgets('background downloads release reader pause only while active', (
    tester,
  ) async {
    final downloads = ValueNotifier(false);
    final pauses = <bool>[];
    final engine = UpscaleEngineGlitch(
      modelDirectory: (_) async => "test-models",
      serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
      cancelNative: () => 1,
      pauseNative: pauses.add,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: UpscaleReaderSurfaceGlitch(
          engine: engine,
          backgroundDownloads: downloads,
          child: const SizedBox(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(milliseconds: 600));
    expect(pauses.last, true);
    downloads.value = true;
    expect(pauses.last, false);
    downloads.value = false;
    expect(pauses.last, true);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 600));
    expect(pauses.last, false);
    await tester.pumpWidget(const SizedBox());
    downloads.dispose();
  });
}
