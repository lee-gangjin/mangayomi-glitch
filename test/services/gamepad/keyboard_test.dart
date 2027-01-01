import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/widgets/gamepad_input.dart';
import 'package:mangayomi/services/gamepad/evdev.dart';
import 'package:mangayomi/services/gamepad/keyboard.dart';

import 'harness.dart';

void main() {
  setUp(isolateGamepadHarness);

  testWidgets('directions repeat at 400 then 100 ms; buttons never repeat', (
    tester,
  ) async {
    final events = <KeyEvent>[];
    final keyboard = PadKeyboard(
      dispatch: (event, {bool focus = true}) {
        events.add(event);
        return true;
      },
    );
    keyboard.update(PadControl.values.toSet());
    expect(events.whereType<KeyDownEvent>(), hasLength(7));
    await tester.pump(const Duration(milliseconds: 399));
    expect(events.whereType<KeyRepeatEvent>(), isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(events.whereType<KeyRepeatEvent>(), hasLength(4));
    await tester.pump(const Duration(milliseconds: 100));
    expect(events.whereType<KeyRepeatEvent>(), hasLength(8));
    keyboard.release();
    expect(events.whereType<KeyUpEvent>(), hasLength(7));
    await tester.pump(const Duration(seconds: 1));
    expect(events.whereType<KeyRepeatEvent>(), hasLength(8));
    if (const bool.fromEnvironment('GAMEPAD_DIAGNOSTICS')) {
      for (final control in PadControl.values) {
        final selected = events.where(
          (e) => e.physicalKey == padPhysicalKey(control),
        );
        stdout.writeln(
          'PAD_FIXTURE ${control.name} down=${selected.whereType<KeyDownEvent>().length} repeat=${selected.whereType<KeyRepeatEvent>().length} up=${selected.whereType<KeyUpEvent>().length} held_ms=500',
        );
      }
    }
    keyboard.dispose();
  });

  testWidgets('cancel during dispatch cannot leave a pressed key or timer', (
    tester,
  ) async {
    late PadKeyboard keyboard;
    final events = <KeyEvent>[];
    keyboard = PadKeyboard(
      dispatch: (event, {bool focus = true}) {
        events.add(event);
        if (event is KeyDownEvent) keyboard.release();
        return true;
      },
    );
    keyboard.update({PadControl.left, PadControl.confirm});
    await tester.pump(const Duration(seconds: 1));
    expect(events.map((e) => e.runtimeType), [KeyDownEvent, KeyUpEvent]);
    keyboard.dispose();
  });

  testWidgets(
    'physical keyboard state survives gamepad press and cancellation',
    (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Focus(autofocus: true, child: SizedBox()),
        ),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
      final keyboard = PadKeyboard();
      keyboard.update({PadControl.left});
      expect(
        HardwareKeyboard.instance.physicalKeysPressed,
        containsAll([
          PhysicalKeyboardKey.arrowLeft,
          padPhysicalKey(PadControl.left),
        ]),
      );
      keyboard.release();
      expect(
        HardwareKeyboard.instance.physicalKeysPressed,
        contains(PhysicalKeyboardKey.arrowLeft),
      );
      expect(
        HardwareKeyboard.instance.physicalKeysPressed,
        isNot(contains(padPhysicalKey(PadControl.left))),
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
      keyboard.dispose();
    },
  );

  testWidgets(
    'focus traversal, confirm, dialog priority, back and media actions',
    (tester) async {
      var confirm = 0, plays = 0;
      final first = FocusNode(), second = FocusNode();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      late BuildContext page;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('home')),
          ),
          GoRoute(
            path: '/next',
            builder: (context, _) {
              page = context;
              return Scaffold(
                body: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(
                      LogicalKeyboardKey.mediaPlayPause,
                    ): () =>
                        plays++,
                  },
                  child: Row(
                    children: [
                      TextButton(
                        focusNode: first,
                        autofocus: true,
                        onPressed: () => confirm++,
                        child: const Text('first'),
                      ),
                      TextButton(
                        focusNode: second,
                        onPressed: () => confirm++,
                        child: const Text('second'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          builder: (_, child) => GamepadInput(router: router, child: child!),
        ),
      );
      router.push('/next');
      await tester.pumpAndSettle();
      final keyboard = PadKeyboard();
      addTearDown(keyboard.dispose);
      keyboard.update({PadControl.right});
      keyboard.update({});
      await tester.pump();
      expect(second.hasFocus, isTrue);
      keyboard.update({PadControl.confirm});
      keyboard.update({});
      expect(confirm, 1);
      keyboard.update({PadControl.playPause});
      keyboard.update({});
      expect(plays, 1);
      showDialog<void>(
        context: page,
        builder: (_) => const AlertDialog(title: Text('dialog')),
      );
      await tester.pumpAndSettle();
      keyboard.update({PadControl.playPause});
      keyboard.update({});
      expect(plays, 1);
      keyboard.update({PadControl.back});
      keyboard.update({});
      await tester.pumpAndSettle();
      expect(find.text('dialog'), findsNothing);
      expect(router.canPop(), isTrue);
      keyboard.update({PadControl.back});
      keyboard.update({});
      await tester.pumpAndSettle();
      expect(router.canPop(), isFalse);
    },
  );

  testWidgets('remapped Enter plus direct confirm remains two actions', (
    tester,
  ) async {
    var count = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextButton(
            autofocus: true,
            onPressed: () => count++,
            child: const Text('confirm'),
          ),
        ),
      ),
    );
    await tester.pump();
    final keyboard = PadKeyboard();
    keyboard.update({PadControl.confirm});
    keyboard.update({});
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(count, 2);
    if (const bool.fromEnvironment('GAMEPAD_DIAGNOSTICS')) {
      stdout.writeln('PAD_FIXTURE direct_plus_remapped_confirm_actions=$count');
    }
    keyboard.dispose();
  });
}
