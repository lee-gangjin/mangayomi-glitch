import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/modules/reader_common/mixins/reader_gestures.dart';
import 'package:mangayomi/utils/platform_utils.dart';

Widget readerKeyboardGlitch(
  ReaderKeyboardHandler handler, {
  required Widget child,
  required bool isReverseHorizontal,
  FocusNode? focusNode,
}) => Focus(
  autofocus: true,
  focusNode: focusNode,
  onKeyEvent: (node, event) {
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
    if (handler.handleKeyEvent(
      event,
      isReverseHorizontal: isReverseHorizontal,
    )) {
      return KeyEventResult.handled;
    }
    if (isTv &&
        handler.onToggleUI != null &&
        const [
          LogicalKeyboardKey.select,
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.numpadEnter,
          LogicalKeyboardKey.gameButtonA,
        ].contains(event.logicalKey)) {
      if (event is KeyDownEvent) handler.onToggleUI!();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  },
  child: child,
);
