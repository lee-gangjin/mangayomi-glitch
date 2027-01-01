import 'dart:async';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/services/gamepad/evdev.dart';
import 'package:mangayomi/services/gamepad/keyboard.dart';
import 'package:mangayomi/services/gamepad/settings.dart';
import 'package:mangayomi/services/gamepad/session.dart';
import 'package:window_manager/window_manager.dart';

class GamepadInput extends StatefulWidget {
  const GamepadInput({super.key, required this.router, required this.child});
  final GoRouter router;
  final Widget child;

  @override
  State<GamepadInput> createState() => _GamepadInputState();
}

class _GamepadInputState extends State<GamepadInput>
    with WindowListener, WidgetsBindingObserver {
  final session = PadSession(PadKeyboard());
  SendPort? _commands;
  ReceivePort? _events;
  ReceivePort? _exits;
  bool _focused = false, _starting = false, _disposed = false;
  int _focusRevision = 0;

  @override
  void initState() {
    super.initState();
    if (!GamepadSettings.supported) return;
    windowManager.addListener(this);
    WidgetsBinding.instance.addObserver(this);
    GamepadSettings.enabled.addListener(_configure);
    unawaited(GamepadSettings.load());
    _refreshFocus();
  }

  void _refreshFocus() {
    final revision = _focusRevision;
    windowManager.isFocused().then((value) {
      if (!_disposed && revision == _focusRevision) _focus(value);
    }, onError: (Object _) {});
  }

  void _focus(bool value) {
    _focusRevision++;
    _focused = value;
    _configure();
  }

  @override
  void onWindowFocus() => _focus(true);
  @override
  void onWindowBlur() => _focus(false);
  @override
  void onWindowClose() => _focus(false);
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _focus(false);
    } else {
      _refreshFocus();
    }
  }

  void _configure() {
    final active = !_disposed && _focused && GamepadSettings.enabled.value;
    if (_commands != null && session.active == active) return;
    final command = session.configure(
      enabled: !_disposed && GamepadSettings.enabled.value,
      focused: _focused,
    );
    if (_commands case final commands?) {
      commands.send(command);
    } else if (session.active && !_starting) {
      unawaited(_start());
    }
  }

  Future<void> _start() async {
    _starting = true;
    final events = _events = ReceivePort();
    final exits = _exits = ReceivePort();
    exits.listen((_) {
      session.keyboard.release();
      events.close();
      exits.close();
      _commands = null;
      _starting = false;
    });
    events.listen((message) {
      if (message is SendPort) {
        _commands = message;
        if (_disposed) {
          message.send(null);
        } else {
          message.send((session.generation, session.active));
        }
      } else if (!_disposed && message is (int, List<int>, bool)) {
        session.receive(message);
      }
    });
    try {
      await Isolate.spawn(
        gamepadWorker,
        events.sendPort,
        onExit: exits.sendPort,
        onError: exits.sendPort,
        errorsAreFatal: true,
      );
    } catch (_) {
      events.close();
      exits.close();
      _starting = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (GamepadSettings.supported) {
      windowManager.removeListener(this);
      WidgetsBinding.instance.removeObserver(this);
      GamepadSettings.enabled.removeListener(_configure);
    }
    session.dispose();
    _commands?.send(null);
    if (!_starting) {
      _events?.close();
      _exits?.close();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: (_, event) {
      if (isPadKey(event) && event.logicalKey == LogicalKeyboardKey.escape) {
        if (event is KeyDownEvent && widget.router.canPop()) {
          widget.router.pop();
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: widget.child,
  );
}
