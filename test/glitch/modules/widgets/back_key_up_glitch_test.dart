import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/widgets/back_key_up_glitch.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(WidgetTester tester, {required bool childHandlesDown}) =>
      tester.pumpWidget(
        MaterialApp(
          home: BackKeyUpGlitch(
            enabled: true,
            child: Focus(
              autofocus: true,
              onKeyEvent: (node, event) =>
                  childHandlesDown &&
                      event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.goBack
                  ? KeyEventResult.handled
                  : KeyEventResult.ignored,
              child: const SizedBox(),
            ),
          ),
        ),
      );

  testWidgets(
    'a back key-up is swallowed only when its key-down was consumed',
    (tester) async {
      await pump(tester, childHandlesDown: true);
      await tester.pump();
      expect(
        await tester.sendKeyDownEvent(
          LogicalKeyboardKey.goBack,
          physicalKey: PhysicalKeyboardKey.escape,
        ),
        isTrue,
      );
      expect(
        await tester.sendKeyRepeatEvent(
          LogicalKeyboardKey.goBack,
          physicalKey: PhysicalKeyboardKey.escape,
        ),
        isTrue,
      );
      expect(
        await tester.sendKeyUpEvent(
          LogicalKeyboardKey.goBack,
          physicalKey: PhysicalKeyboardKey.escape,
        ),
        isTrue,
      );
      await pump(tester, childHandlesDown: false);
      await tester.pump();
      expect(
        await tester.sendKeyDownEvent(
          LogicalKeyboardKey.goBack,
          physicalKey: PhysicalKeyboardKey.escape,
        ),
        isFalse,
      );
      expect(
        await tester.sendKeyUpEvent(
          LogicalKeyboardKey.goBack,
          physicalKey: PhysicalKeyboardKey.escape,
        ),
        isFalse,
      );
      expect(
        await tester.sendKeyUpEvent(
          LogicalKeyboardKey.arrowUp,
          physicalKey: PhysicalKeyboardKey.arrowUp,
        ),
        isFalse,
      );
    },
  );
}
