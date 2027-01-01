import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const tvBackKeysGlitch = [
  LogicalKeyboardKey.goBack,
  LogicalKeyboardKey.browserBack,
  LogicalKeyboardKey.escape,
  LogicalKeyboardKey.gameButtonB,
];

class BackKeyUpGlitch extends StatefulWidget {
  const BackKeyUpGlitch({super.key, required this.child, this.enabled});
  final Widget child;
  final bool? enabled;

  @override
  State<BackKeyUpGlitch> createState() => _BackKeyUpGlitchState();
}

class _BackKeyUpGlitchState extends State<BackKeyUpGlitch> {
  bool _downReachedRoot = false;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!tvBackKeysGlitch.contains(event.logicalKey)) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) {
      _downReachedRoot = true;
      return KeyEventResult.ignored;
    }
    final swallow = !_downReachedRoot;
    if (event is KeyUpEvent) _downReachedRoot = false;
    return swallow ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => (widget.enabled ?? Platform.isAndroid)
      ? Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _onKey,
          child: widget.child,
        )
      : widget.child;
}
