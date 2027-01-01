import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/gamepad/evdev.dart';
import 'package:mangayomi/services/gamepad/keyboard.dart';
import 'package:mangayomi/services/gamepad/session.dart';

import 'harness.dart';

void main() {
  setUp(isolateGamepadHarness);

  testWidgets('disabled, blur, reconnect and shutdown reject queued presses', (
    tester,
  ) async {
    final events = <KeyEvent>[];
    final focusedUps = <KeyEvent>[];
    final session = PadSession(
      PadKeyboard(
        dispatch: (event, {bool focus = true}) {
          events.add(event);
          if (focus && event is KeyUpEvent) focusedUps.add(event);
          return true;
        },
      ),
    );
    var generation = session.configure(enabled: false, focused: true).$1;
    session.receive((generation, [PadControl.left.index], false));
    expect(events, isEmpty);
    generation = session.configure(enabled: true, focused: true).$1;
    session.receive((generation, [PadControl.left.index], false));
    expect(events.whereType<KeyDownEvent>(), hasLength(1));
    session.configure(enabled: true, focused: false);
    session.receive((generation, [PadControl.right.index], false));
    await tester.pump(const Duration(seconds: 1));
    expect(events.whereType<KeyRepeatEvent>(), isEmpty);
    expect(events.whereType<KeyUpEvent>(), hasLength(1));
    expect(focusedUps, isEmpty);
    final next = session.configure(enabled: true, focused: true).$1;
    session.receive((generation, [PadControl.confirm.index], false));
    expect(events.whereType<KeyDownEvent>(), hasLength(1));
    session.receive((next, [PadControl.left.index], false));
    session.receive((next, [], true));
    await tester.pump(const Duration(seconds: 1));
    expect(events.whereType<KeyRepeatEvent>(), isEmpty);
    session.receive((next, [PadControl.left.index], false));
    session.dispose();
    session.receive((next, [PadControl.confirm.index], false));
    expect(events.whereType<KeyDownEvent>(), hasLength(3));
    expect(events.whereType<KeyUpEvent>(), hasLength(3));
    expect(focusedUps, isEmpty);
  });

  testWidgets(
    'process-local physical and Steam virtual fixtures yield one action',
    (tester) async {
      const physical = PadDevice('physical', 'physical', virtual: false);
      const steam = PadDevice('steam', '28de:11ff', virtual: true);
      for (final devices in [
        [physical, steam],
        [steam],
      ]) {
        var actions = 0;
        final keyboard = PadKeyboard(
          dispatch: (event, {bool focus = true}) {
            if (event is KeyDownEvent) actions++;
            return true;
          },
        );
        final selected = gamepadCandidates(devices).first;
        final decoders = {
          for (final device in devices)
            device.identity: PadDecoder({})..frame(),
        };
        for (final device in devices) {
          final decoder = decoders[device.identity]!..update(1, 0x130, 1);
          if (device.identity == selected.identity) {
            keyboard.update(decoder.frame());
          }
        }
        await tester.pump(const Duration(seconds: 1));
        expect(actions, 1);
        keyboard.dispose();
        if (const bool.fromEnvironment('GAMEPAD_DIAGNOSTICS')) {
          stdout.writeln(
            'PAD_FIXTURE sources=${devices.length} confirm_actions=$actions',
          );
        }
      }
    },
  );
}
