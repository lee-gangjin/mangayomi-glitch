# Linux gamepad input

Settings › General › Other › **Direct gamepad input** (한국어: **게임패드 직접 입력**) is Linux-only and off by default. The `linux_gamepad` file in the application support directory is local to this installation. Backup and LiveSync do not export or restore it. No environment variable enables it.

The app reads one standard evdev gamepad. It requires South/East buttons plus a left stick, hat or D-pad. Keyboard, mouse, relative-pointer and digitizer capabilities reject a node before reading it. Sysfs classification is checked again with ioctl after a read-only, nonblocking open. Unreadable nodes are skipped and retried; no permission change or exclusive grab is requested.

| Control | Existing app input |
| --- | --- |
| D-pad / hat / left stick | Arrow keys; first repeat at 400ms, then every 100ms |
| South (A / cross) | Enter; no repeat |
| East (B / circle) | Escape; focused dialogs/menus/readers/player first, then route back |
| Start / Options | Media play/pause; no repeat |

Stick ranges and kernel flat zones come from EVIOCGABS. The stick uses a 0.5 deadzone and its dominant axis. Hat, button and stick directions are merged at SYN_REPORT. Initial state is queried and must become neutral before a new connection can act. SYN_DROPPED discards the reader and starts a new neutral-gated session.

The worker polls nonblocking reads every 8ms and rescans every two seconds. Disabling, leaving the window, a lifecycle pause, disconnect, worker exit or shutdown clears synthetic pressed keys and repeat timers. Returning to the window reopens the reader and waits for neutral. Queued messages from an earlier focus session are ignored. The worker closes its file descriptor before stopping; it is not killed while blocked in read.

Synthetic keys have separate physical IDs. Actual keyboard pressed state is preserved. Cancellation releases do not reach the focus handler, and Back's release does not pop a second route. Flutter's deprecated KeyMessage envelope is still required for its FocusManager dispatch; the compatibility call is confined to `services/gamepad/keyboard.dart` and covered by widget tests.

The xpad share-button capability KEY_RECORD (167), including Xbox Series USB 045e:0b12, is allowed only alongside the required gamepad controls. Other keyboard, pointer and digitizer capabilities still reject the node. Share presses, releases and repeats are ignored by the decoder and are neither mapped nor retained in its button state. This capability exception does not use a vendor whitelist.

## Remappers and device selection

Physical devices take priority over sysfs virtual devices and Steam's `28de:11ff` virtual pad. Only one eligible reader is open, retained while available. When only virtual gamepads exist, one may be used. If physical candidates exist but are unreadable, the app does not silently fall back to their virtual duplicates. Multiple physical pads are not merged and there is no controller picker.

This prevents the app from reading both the physical and virtual representations of a pad. It cannot prevent a remapper or KWin from also delivering ordinary keyboard events. Such events cannot safely be distinguished from a real keyboard. No timing-based keyboard filter is used. With direct input off, no gamepad node is opened and existing remappers keep their previous input path. When enabling direct input, disable that pad's keyboard mapping. Closing a node on blur can cause KWin's gamecontroller integration to resume key conversion; that interaction still needs a real Linux-session test.

## Process-local tests

The test fixtures do not create uinput devices, read real input nodes, capture ordinary keys, modify permissions or use user accounts. `FakePad` replaces only the reader; selection, polling, neutral gating, key dispatch and repeat logic use production implementations.

```sh
flutter test --no-pub --concurrency=1 test/services/gamepad
flutter test --no-pub --concurrency=1 --dart-define=GAMEPAD_DIAGNOSTICS=true test/services/gamepad
dart run tool/gamepad_fixture.dart --diagnostics
```

Diagnostics are off by default and belong only to tests/the fixture executable. They print fixed fixture names and counters, never user input. Remove the define or `--diagnostics` for the default mode. A Linux build host can provide the pure device-loop fixture to a machine without an SDK:

```sh
dart compile exe tool/gamepad_fixture.dart -o gamepad-fixture-linux-x64
./gamepad-fixture-linux-x64 --diagnostics
```

That executable tests device selection and lifecycle only. It does not contain Flutter, test window integration, exercise real ioctl calls, or validate the reader/player UI. Run the widget tests on the build host for those simulated UI paths; a built app and physical controller are still required for real hardware validation.

| Fixture | Expected count |
| --- | --- |
| Each direction held 500ms | 1 down, 2 repeats, 1 up |
| Confirm, Back or Play held 500ms | 1 down, 0 repeats, 1 up |
| Physical plus Steam virtual | 1 confirm action; 1 selected reader |
| Virtual alone | 1 confirm action |
| Direct confirm plus remapped Enter | 2 actions; documented unsupported simultaneous mapping |
| Focus loss/disconnect/shutdown | No further repeats; held state empty |
| Reconnect/focus restore while held | 0 new actions until neutral and a fresh press |
| Modal dialog over media shortcut | 0 background play/pause actions; Back closes dialog first |

Local widget tests use an isolated HOME and the existing temporary-keychain fixture on macOS. No actual Linux evdev node, gamepad, Steam Input process or KWin session is exercised by these fixtures.

Bluetooth pads exposed through BlueZ UHID under /devices/virtual/misc/uhid/ are treated as physical candidates only when bustype is BUS_BLUETOOTH (0005); Steam 28de:11ff remains virtual regardless. Other virtual paths or bus types retain virtual priority. This is a selection heuristic, not physical identity authentication.

A physical node held with EVIOCGRAB by another process can open successfully but deliver no events. The app deliberately does not infer this from inactivity or switch to a virtual duplicate after a timeout. Disable the external grab/remapping or turn direct input off. Keyboard-converted input can still duplicate direct input; no keyboard blocking is applied.
