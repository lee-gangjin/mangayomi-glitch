import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/reader_common/key_bindings.dart';
import 'package:mangayomi/modules/reader_common/mixins/reader_gestures.dart';
import 'package:mangayomi/utils/platform_utils.dart';

void main() {
  tearDown(() => debugIsTvOverride = null);

  testWidgets('body preserves RTL arrows and ShiftSpace', (tester) async {
    var next = 0;
    var previous = 0;
    await tester.pumpWidget(
      MaterialApp(
        home:
            ReaderKeyboardHandler(
              onNextPage: () => next++,
              onPreviousPage: () => previous++,
            ).wrapWithKeyboardListener(
              isReverseHorizontal: true,
              child: const SizedBox.expand(),
            ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(next, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(previous, 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(previous, 2);
    expect(next, 1);
  });

  for (final key in [
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.gameButtonA,
  ]) {
    testWidgets('TV body opens bars once for $key', (tester) async {
      debugIsTvOverride = true;
      var toggles = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: ReaderKeyboardHandler(onToggleUI: () => toggles++)
              .wrapWithKeyboardListener(child: const SizedBox.expand()),
        ),
      );
      await tester.pump();
      await tester.sendKeyDownEvent(key);
      await tester.sendKeyRepeatEvent(key);
      await tester.sendKeyUpEvent(key);
      expect(toggles, 1);
    });
  }

  testWidgets('focused child activation does not turn a page', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    var turns = 0;
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderKeyboardHandler(onNextPage: () => turns++)
            .wrapWithKeyboardListener(
              child: TextButton(
                focusNode: node,
                onPressed: () => taps++,
                child: const Text('mode'),
              ),
            ),
      ),
    );
    await tester.pump();
    node.requestFocus();
    await tester.pump();
    expect(node.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(taps, 1);
    expect(turns, 0);
  });

  testWidgets('Tab and ShiftTab traverse children without reader actions', (
    tester,
  ) async {
    final first = FocusNode();
    final second = FocusNode();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    var turns = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderKeyboardHandler(onNextPage: () => turns++)
            .wrapWithKeyboardListener(
              child: Column(
                children: [
                  TextButton(
                    focusNode: first,
                    onPressed: () {},
                    child: const Text('first'),
                  ),
                  TextButton(
                    focusNode: second,
                    onPressed: () {},
                    child: const Text('second'),
                  ),
                ],
              ),
            ),
      ),
    );
    await tester.pump();
    first.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(second.hasPrimaryFocus, isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(first.hasPrimaryFocus, isTrue);
    expect(turns, 0);
  });

  testWidgets('non-TV Enter keeps the existing behavior', (tester) async {
    debugIsTvOverride = false;
    var toggles = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderKeyboardHandler(onToggleUI: () => toggles++)
            .wrapWithKeyboardListener(child: const SizedBox.expand()),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(toggles, 0);
  });

  testWidgets('explicit TV select binding wins over the menu fallback', (
    tester,
  ) async {
    debugIsTvOverride = true;
    var turns = 0;
    var toggles = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderKeyboardHandler(
          onNextPage: () => turns++,
          onToggleUI: () => toggles++,
          bindings: {
            ...defaultKeyBindings,
            ReaderShortcut.nextPage: [
              const KeyCombo(LogicalKeyboardKey.select),
            ],
          },
        ).wrapWithKeyboardListener(child: const SizedBox.expand()),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(turns, 1);
    expect(toggles, 0);
  });
}
