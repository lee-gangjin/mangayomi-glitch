import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_limit_glitch.dart';

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('upscale-limit-');
  });
  tearDown(() => dir.delete(recursive: true));

  test('defaults to 2,000,000 and round-trips through the file', () async {
    final store = UpscaleLimitStoreGlitch(() async => dir);
    expect(await store.load(), upscaleMaxPixelsDefaultGlitch);
    await store.save(4000000);
    expect(await store.load(), 4000000);
    expect(
      await File('${dir.path}/glitch_upscale_limit.json').readAsString(),
      '{"max_pixels":4000000}',
    );
  });

  test('damaged or out-of-range files fall back safely', () async {
    final store = UpscaleLimitStoreGlitch(() async => dir);
    final file = File('${dir.path}/glitch_upscale_limit.json');
    await file.writeAsString('not json');
    expect(await store.load(), upscaleMaxPixelsDefaultGlitch);
    await file.writeAsString('{"max_pixels":"big"}');
    expect(await store.load(), upscaleMaxPixelsDefaultGlitch);
    await file.writeAsString('{"max_pixels":1}');
    expect(await store.load(), upscaleMaxPixelsMinGlitch);
    await file.writeAsString('{"max_pixels":999999999999}');
    expect(await store.load(), upscaleMaxPixelsMaxGlitch);
  });

  testWidgets('a typed limit is saved after the dialog has fully closed', (
    tester,
  ) async {
    final store = UpscaleLimitStoreGlitch(() async => dir);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          upscaleLimitGlitchProvider.overrideWith(
            () => UpscaleLimitNotifierGlitch(store),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: UpscaleMaxPixelsTileGlitch()),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    await tester.tap(find.byType(UpscaleMaxPixelsTileGlitch));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '3,000,000');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (await tester.runAsync(store.load) != 3000000 &&
        DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(await tester.runAsync(store.load), 3000000);
  });
}
