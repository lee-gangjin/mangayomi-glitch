import 'dart:async';

import 'package:flutter/services.dart';
import 'package:mangayomi/services/gamepad/evdev.dart';

const padKeys = [
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.escape,
  LogicalKeyboardKey.mediaPlayPause,
];

PhysicalKeyboardKey padPhysicalKey(PadControl control) =>
    PhysicalKeyboardKey(0x0067616d0001 + control.index);

bool isPadKey(KeyEvent event) => PadControl.values.any(
  (control) => event.physicalKey == padPhysicalKey(control),
);

bool dispatchPadKey(KeyEvent event, {bool focus = true}) {
  final keyboard = HardwareKeyboard.instance;
  if (event is! KeyDownEvent &&
      !keyboard.physicalKeysPressed.contains(event.physicalKey)) {
    return false;
  }
  final handled = keyboard.handleKeyEvent(event);
  if (!focus) return handled;
  // ignore: deprecated_member_use
  final handler = ServicesBinding.instance.keyEventManager.keyMessageHandler;
  // ignore: deprecated_member_use
  return (handler?.call(KeyMessage([event], null)) ?? false) || handled;
}

class PadKeyboard {
  PadKeyboard({this.dispatch = dispatchPadKey});
  final bool Function(KeyEvent, {bool focus}) dispatch;
  final _held = <PadControl>{};
  final _timers = <PadControl, Timer>{};
  final _clock = Stopwatch()..start();
  bool _disposed = false;
  int _revision = 0;

  void update(Set<PadControl> next) {
    if (_disposed) return;
    final revision = _revision;
    for (final control in _held.difference(next)) {
      _held.remove(control);
      _timers.remove(control)?.cancel();
      _emit(control, 0, focus: control != PadControl.back);
      if (_revision != revision) return;
    }
    for (final control in next.difference(_held)) {
      _held.add(control);
      _emit(control, 1);
      if (_revision != revision) return;
      if (control.index < 4 && _held.contains(control)) {
        _timers[control] = Timer(const Duration(milliseconds: 400), () {
          _emit(control, 2);
          if (_held.contains(control)) {
            _timers[control] = Timer.periodic(
              const Duration(milliseconds: 100),
              (_) => _emit(control, 2),
            );
          }
        });
      }
    }
  }

  void release() {
    _revision++;
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    final held = _held.toList();
    _held.clear();
    for (final control in held) {
      _emit(control, 0, focus: false);
    }
  }

  void dispose() {
    release();
    _disposed = true;
  }

  void _emit(PadControl control, int edge, {bool focus = true}) {
    final physical = padPhysicalKey(control), logical = padKeys[control.index];
    final event = switch (edge) {
      1 => KeyDownEvent(
        physicalKey: physical,
        logicalKey: logical,
        timeStamp: _clock.elapsed,
      ),
      2 => KeyRepeatEvent(
        physicalKey: physical,
        logicalKey: logical,
        timeStamp: _clock.elapsed,
      ),
      _ => KeyUpEvent(
        physicalKey: physical,
        logicalKey: logical,
        timeStamp: _clock.elapsed,
      ),
    };
    dispatch(event, focus: focus);
  }
}
