import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/manga/reader/translate_status_glitch.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => translateQueueStatusGlitch.value = const []);

  testWidgets('each stage lights its own colour and the ahead dots follow '
      'the queue', (tester) async {
    for (final stage in TranslateStageGlitch.values) {
      translateQueueStatusGlitch.value = [
        TranslateStageGlitch.waiting,
        TranslateStageGlitch.recognizing,
        TranslateStageGlitch.ready,
      ];
      await tester.pumpWidget(
        MaterialApp(home: TranslateStatusGlitch(current: stage)),
      );
      final dots = tester
          .widgetList<ShioriStatusDot>(find.byType(ShioriStatusDot))
          .map((dot) => dot.color)
          .toList();
      expect(dots, [
        translateStageColorGlitch(stage),
        Colors.amber,
        Colors.lightBlueAccent,
        Colors.greenAccent,
      ]);
      expect(
        tester
            .widget<ShioriStatusDot>(
              find.byKey(const ValueKey('translate-current-stage')),
            )
            .color,
        translateStageColorGlitch(stage),
      );
      expect(
        find.bySemanticsLabel(
          RegExp(
            'Translation ${translateStageLabelGlitch(stage, false)}, '
            '1 of 3 ahead done',
          ),
        ),
        findsOneWidget,
      );
    }
    translateQueueStatusGlitch.value = const [];
    await tester.pump();
    expect(find.byType(ShioriStatusDot), findsOneWidget);
    expect(find.byType(ShioriStatusDots), findsNothing);
  });

  test('stage names map to recognizing except translate', () {
    expect(
      translateStageFromGlitch('translate'),
      TranslateStageGlitch.translating,
    );
    for (final name in ['recognize', 'assistant', 'other']) {
      expect(translateStageFromGlitch(name), TranslateStageGlitch.recognizing);
    }
  });
}
