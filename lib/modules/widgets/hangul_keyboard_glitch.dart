import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/utils/hangul_composer_glitch.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class HangulKeyboardGlitch extends StatefulWidget {
  const HangulKeyboardGlitch({
    super.key,
    required this.controller,
    required this.child,
    this.onChanged,
    this.enabled,
  });

  final TextEditingController controller;
  final Widget child;
  final ValueChanged<String>? onChanged;
  final bool? enabled;

  static final mode = ValueNotifier<bool>(false);

  static final toggleKeys = {
    LogicalKeyboardKey.hangulMode,
    LogicalKeyboardKey.lang1,
    LogicalKeyboardKey.altRight,
  };

  @override
  State<HangulKeyboardGlitch> createState() => _HangulKeyboardGlitchState();
}

class _HangulKeyboardGlitchState extends State<HangulKeyboardGlitch> {
  final _composer = HangulComposerGlitch();

  bool get _enabled => widget.enabled ?? isTv;

  void _render() {
    final text = _composer.text;
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    widget.onChanged?.call(text);
  }

  void _commit() {
    if (!_composer.composing) return;
    _composer.flush();
    _render();
  }

  void _toggle() {
    _commit();
    HangulKeyboardGlitch.mode.value = !HangulKeyboardGlitch.mode.value;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!_enabled || event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (HangulKeyboardGlitch.toggleKeys.contains(key)) {
      _toggle();
      return KeyEventResult.handled;
    }
    if (!HangulKeyboardGlitch.mode.value) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.backspace) {
      if (!_composer.composing) return KeyEventResult.ignored;
      _composer.backspace();
      _render();
      return KeyEventResult.handled;
    }
    final character = event.character;
    if (character != null && HangulComposerGlitch.keys.containsKey(character)) {
      if (!_composer.composing) _composer.committed = widget.controller.text;
      _composer.type(character);
      _render();
      return KeyEventResult.handled;
    }
    _commit();
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final child = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      onFocusChange: (focused) {
        if (!focused) _commit();
      },
      child: widget.child,
    );
    if (!_enabled) return child;
    return Stack(
      alignment: Alignment.centerRight,
      children: [
        child,
        Padding(
          padding: const EdgeInsets.only(right: 48),
          child: ValueListenableBuilder<bool>(
            valueListenable: HangulKeyboardGlitch.mode,
            builder: (context, hangul, _) => ActionChip(
              visualDensity: VisualDensity.compact,
              label: Text(hangul ? '한' : 'A'),
              onPressed: _toggle,
            ),
          ),
        ),
      ],
    );
  }
}
