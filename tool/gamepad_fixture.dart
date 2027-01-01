import 'dart:io';

import 'package:mangayomi/services/gamepad/evdev.dart';

import '../test/services/gamepad/fake_pad.dart';

void check(bool value, String label) {
  if (!value) throw StateError(label);
}

void main(List<String> arguments) {
  final diagnostics = arguments.contains('--diagnostics');
  const physical = PadDevice('fixture:physical', 'physical', virtual: false);
  const steam = PadDevice('fixture:steam', '28de:11ff', virtual: true);
  var devices = [physical, steam];
  var scans = 0, opens = 0, confirms = 0, cancellations = 0;
  var held = <PadControl>{};
  var reconnectHeld = false;
  late FakePad pad;
  final pump = PadPump(
    scan: () {
      scans++;
      return devices;
    },
    open: (device) {
      opens++;
      return pad = FakePad(device, held: reconnectHeld);
    },
    emit: (next, cancel) {
      if (next.contains(PadControl.confirm) &&
          !held.contains(PadControl.confirm)) {
        confirms++;
      }
      if (cancel) cancellations++;
      held = next;
    },
  );
  pump.tick();
  check(scans == 0 && opens == 0, 'Disabled input opened a node');
  pump.configure(true);
  pump.tick();
  check(
    opens == 1 && pad.device.identity == physical.identity,
    'Physical and virtual selection',
  );
  pad.frames.add([(1, 0x130, 1)]);
  pump.tick();
  check(confirms == 1, 'Physical plus Steam virtual duplicated confirm');
  if (diagnostics) {
    stdout.writeln(
      'PAD_FIXTURE physical_plus_steam confirm_actions=$confirms opened=$opens',
    );
  }
  final physicalReader = pad;
  devices = [steam];
  reconnectHeld = true;
  for (var n = 0; n < 250; n++) {
    pump.tick();
  }
  check(physicalReader.closed && pad.device.virtual, 'Reader replacement');
  check(held.isEmpty && confirms == 1, 'Held reconnect triggered an action');
  pad.frames.addAll([
    [(1, 0x130, 0)],
    [(1, 0x130, 1)],
  ]);
  pump.tick();
  check(confirms == 2, 'Virtual-only fresh press');
  if (diagnostics) {
    stdout.writeln('PAD_FIXTURE virtual_only confirm_actions=${confirms - 1}');
  }
  final beforeBlur = opens;
  pump.configure(false);
  check(pad.closed && held.isEmpty, 'Blur failed to close and release');
  for (var n = 0; n < 500; n++) {
    pump.tick();
  }
  check(opens == beforeBlur, 'Unfocused input opened a node');
  pump.configure(true);
  pump.tick();
  check(confirms == 2, 'Focus restoration replayed a held button');
  pad.frames.addAll([
    [(1, 0x130, 0)],
    [(1, 0x130, 1)],
  ]);
  pump.tick();
  pad.connected = false;
  pump.tick();
  check(
    pad.closed && held.isEmpty && confirms == 3,
    'Unplug failed to release',
  );
  pump.configure(false);
  if (diagnostics) {
    stdout.writeln(
      'PAD_FIXTURE blur_reconnect_unplug confirm_actions=$confirms cancellations=$cancellations',
    );
  }
  stdout.writeln(
    'PASS: process-local gamepad selection, neutral gating, focus and disconnect fixtures; no input devices opened.',
  );
}
