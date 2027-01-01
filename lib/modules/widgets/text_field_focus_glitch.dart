import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/utils/platform_utils.dart';

bool get tvUpDownShortcutsGlitch => false;

class TvTextKeysGlitch extends StatelessWidget {
  const TvTextKeysGlitch({super.key, required this.child, this.enabled});
  final Widget child;
  final bool? enabled;

  static KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final focus = primaryFocus;
    final field = focus?.context?.findAncestorStateOfType<EditableTextState>();
    if (field == null || event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.select) {
      field.requestKeyboard();
      return KeyEventResult.handled;
    }
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => TraversalDirection.up,
      LogicalKeyboardKey.arrowDown => TraversalDirection.down,
      _ => null,
    };
    if (direction == null || field.widget.maxLines != 1) {
      return KeyEventResult.ignored;
    }
    focus!.focusInDirection(direction);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => (enabled ?? isTv)
      ? Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _onKey,
          child: child,
        )
      : child;
}

class AutofocusGlitch extends StatefulWidget {
  const AutofocusGlitch({
    super.key,
    required this.enabled,
    required this.child,
  });
  final bool enabled;
  final Widget child;

  @override
  State<AutofocusGlitch> createState() => _AutofocusGlitchState();
}

class _AutofocusGlitchState extends State<AutofocusGlitch> {
  @override
  void initState() {
    super.initState();
    if (!widget.enabled) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.visitChildElements(_focus);
    });
  }

  void _focus(Element element) {
    if (element case StatefulElement(state: final EditableTextState field)) {
      field.widget.focusNode.requestFocus();
    } else {
      element.visitChildren(_focus);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
