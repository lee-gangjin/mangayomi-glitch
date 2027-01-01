import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/more/settings/general/widgets/tts_engine_tile_glitch.dart';
import 'package:mangayomi/providers/tts_engine_glitch.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('lists installed engines and falls back to system default', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('tts-engine-tile');
    addTearDown(() => root.deleteSync(recursive: true));
    TtsEngineGlitch.store.file = () async => File('${root.path}/engine');
    File('${root.path}/engine').writeAsStringSync('"gone.engine"');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      TtsEngineGlitch.channel,
      (call) async => {'a.b': 'Engine A'},
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        TtsEngineGlitch.channel,
        null,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        child: const MaterialApp(home: Scaffold(body: TtsEngineTileGlitch())),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Durations.short2));
    await tester.pumpAndSettle();
    expect(find.text('System default'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('glitch-tts-engine')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Engine A'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 200 && find.text('Engine A').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(Durations.short1));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Engine A'), findsOneWidget);
    expect(await tester.runAsync(TtsEngineGlitch.store.read), 'a.b');
  });
}
