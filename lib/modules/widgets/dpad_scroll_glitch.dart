import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shiori/shiori.dart';

class DpadScrollGlitch extends StatelessWidget {
  const DpadScrollGlitch({super.key, required this.child});

  final Widget child;

  static ScrollPosition? _list(Element root) {
    ScrollPosition? found;
    void visit(Element element) {
      if (found != null) return;
      if (element case StatefulElement(state: final ScrollableState state)
          when state.position.axis == Axis.vertical) {
        found = state.position;
        return;
      }
      element.visitChildren(visit);
    }

    root.visitChildren(visit);
    return found;
  }

  KeyEventResult _key(BuildContext context, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => TraversalDirection.down,
      LogicalKeyboardKey.arrowUp => TraversalDirection.up,
      _ => null,
    };
    final focus = FocusManager.instance.primaryFocus;
    if (direction == null || focus == null) return KeyEventResult.ignored;
    if (focus.focusInDirection(direction)) return KeyEventResult.handled;
    final position = _list(context as Element);
    if (position == null) return KeyEventResult.ignored;
    final step = position.viewportDimension / 2;
    final target =
        (position.pixels +
                (direction == TraversalDirection.down ? step : -step))
            .clamp(position.minScrollExtent, position.maxScrollExtent);
    if (target == position.pixels) return KeyEventResult.ignored;
    position.animateTo(
      target,
      duration: ShioriMotion.standard,
      curve: Curves.easeOut,
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: (_, event) => _key(context, event),
    child: child,
  );
}
