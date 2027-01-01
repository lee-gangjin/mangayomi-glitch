import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/widgets/dpad_scroll_glitch.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final pattern in ['b...........b', '.....b', 'b.b.b.b.b.b.b']) {
    testWidgets('the d-pad passes rows with nothing to focus: $pattern', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(960, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final last = pattern.lastIndexOf('b');
      await tester.pumpWidget(
        MaterialApp(
          home: DpadScrollGlitch(
            child: Scaffold(
              appBar: AppBar(
                actions: [
                  IconButton(
                    autofocus: true,
                    onPressed: () {},
                    icon: const Icon(Icons.search),
                  ),
                ],
              ),
              body: ListView.builder(
                itemCount: pattern.length,
                itemBuilder: (context, index) => SizedBox(
                  height: 200,
                  child: pattern[index] == 'b'
                      ? Center(
                          child: TextButton(
                            key: ValueKey(index),
                            onPressed: () {},
                            child: Text('$index'),
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      bool reached() =>
          find.byKey(ValueKey(last)).evaluate().isNotEmpty &&
          Focus.of(tester.element(find.text('$last'))).hasPrimaryFocus;
      for (var i = 0; i < 40 && !reached(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
      }
      expect(reached(), isTrue);
      for (var i = 0; i < 40; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
      }
      expect(
        Focus.of(tester.element(find.byIcon(Icons.search))).hasPrimaryFocus,
        isTrue,
      );
    });
  }
}
