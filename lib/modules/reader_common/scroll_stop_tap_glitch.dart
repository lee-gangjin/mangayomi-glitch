import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

class ReaderScrollStopScopeGlitch extends InheritedWidget {
  const ReaderScrollStopScopeGlitch({
    super.key,
    required this.controller,
    required super.child,
  });
  final ScrollController? controller;

  @override
  bool updateShouldNotify(ReaderScrollStopScopeGlitch oldWidget) =>
      controller != oldWidget.controller;
}

class ReaderStopTapGlitch extends StatefulWidget {
  const ReaderStopTapGlitch({
    super.key,
    required this.onTap,
    required this.builder,
  });
  final VoidCallback onTap;
  final Widget Function(VoidCallback onTap) builder;

  @override
  State<ReaderStopTapGlitch> createState() => _ReaderStopTapGlitchState();
}

class _ReaderStopTapGlitchState extends State<ReaderStopTapGlitch> {
  final _intent = ReaderScrollTapIntentGlitch();

  @override
  Widget build(BuildContext context) {
    final controller = context
        .dependOnInheritedWidgetOfExactType<ReaderScrollStopScopeGlitch>()
        ?.controller;
    return _intent.wrap(
      continuous: controller != null,
      controller: controller,
      child: widget.builder(
        () => _intent.run(widget.onTap, continuous: controller != null),
      ),
    );
  }
}

class ReaderScrollTapIntentGlitch {
  bool _moving = false;
  bool _suppressTap = false;
  int _generation = 0;
  final _pointers = <int>{};

  void run(VoidCallback action, {required bool continuous}) {
    if (!continuous || !_suppressTap) action();
  }

  Widget wrap({
    required bool continuous,
    required ScrollController? controller,
    required Widget child,
  }) {
    if (!continuous) {
      _generation++;
      _moving = _suppressTap = false;
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (event) {
        if (!continuous ||
            event.depth != 0 ||
            event.metrics.axis != Axis.vertical) {
          return false;
        }
        if (event is ScrollStartNotification) {
          _generation++;
          _moving = true;
        } else if (event is ScrollEndNotification) {
          final generation = ++_generation;
          scheduleMicrotask(() {
            if (generation == _generation) _moving = false;
          });
        }
        return false;
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (_pointers.isEmpty) _suppressTap = false;
          _pointers.add(event.pointer);
          _suppressTap |=
              continuous &&
              event.kind == PointerDeviceKind.touch &&
              controller != null &&
              controller.hasClients &&
              (_moving ||
                  controller.positions.any((p) => p.isScrollingNotifier.value));
        },
        onPointerUp: (event) => _pointers.remove(event.pointer),
        onPointerCancel: (event) => _pointers.remove(event.pointer),
        child: child,
      ),
    );
  }
}
