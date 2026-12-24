import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:flutter/services.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/anime/video_enhance_tiles_glitch.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';

class PlayerSettingsTabsGlitch extends StatefulWidget {
  const PlayerSettingsTabsGlitch({
    super.key,
    required this.child,
    this.expanded = false,
    this.tabsFocusNode,
    this.sourceId,
  });
  final Widget child;
  final int? sourceId;
  final bool expanded;
  final FocusNode? tabsFocusNode;

  @override
  State<PlayerSettingsTabsGlitch> createState() =>
      _PlayerSettingsTabsGlitchState();
}

class _PlayerSettingsTabsGlitchState extends State<PlayerSettingsTabsGlitch>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  int _index = 0;
  bool _focused = false;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _select(int index) {
    _tabs.animateTo(index);
    setState(() => _index = index);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final k = event.logicalKey;
    if (k == LogicalKeyboardKey.arrowRight && _index < 1) {
      _select(_index + 1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft && _index > 0) {
      _select(_index - 1);
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        (k == LogicalKeyboardKey.select ||
            k == LogicalKeyboardKey.enter ||
            k == LogicalKeyboardKey.numpadEnter ||
            k == LogicalKeyboardKey.gameButtonA)) {
      _select(1 - _index);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    final body = _index == 0
        ? widget.child
        : Material(
            type: MaterialType.transparency,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(ShioriSpace.s12),
              child: VideoEnhanceSectionGlitch(sourceId: widget.sourceId),
            ),
          );
    Widget bar = TabBar(
      controller: _tabs,
      onTap: _select,
      tabs: [
        Tab(text: context.l10n.player),
        Tab(text: ko ? '글리치' : 'Glitch'),
      ],
    );
    if (widget.expanded) {
      bar = Focus(
        focusNode: widget.tabsFocusNode,
        descendantsAreFocusable: false,
        onFocusChange: (f) => setState(() => _focused = f),
        onKeyEvent: _onKey,
        child: AnimatedContainer(
          duration: ShioriMotion.of(context, ShioriMotion.fast),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ShioriShape.card),
            color: _focused
                ? context.shiori.color.accentInk.withValues(
                    alpha: Alphas.tvFocus,
                  )
                : null,
          ),
          child: bar,
        ),
      );
    }
    final tabs = Column(
      mainAxisSize: widget.expanded ? MainAxisSize.max : MainAxisSize.min,
      children: [
        bar,
        if (widget.expanded)
          Expanded(child: body)
        else
          Flexible(child: SingleChildScrollView(child: body)),
      ],
    );
    return widget.expanded
        ? tabs
        : ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.85,
            ),
            child: tabs,
          );
  }
}
