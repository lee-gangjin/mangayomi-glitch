import 'dart:async';

import 'package:flutter/services.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/providers/player_input_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

class TvSeekGlitch {
  TvSeekGlitch({
    required this.position,
    required this.duration,
    required this.seek,
    this.linger = const Duration(milliseconds: 900),
  });

  static final _byPlayer = Expando<TvSeekGlitch>();

  static TvSeekGlitch of(Player player) => _byPlayer[player] ??= TvSeekGlitch(
    position: () => player.state.position,
    duration: () => player.state.duration,
    seek: player.seek,
  );

  final Duration Function() position;
  final Duration Function() duration;
  final Future<void> Function(Duration) seek;
  final Duration linger;
  final accumulated = ValueNotifier<int>(0);
  Timer? _clear;
  Duration? _target;

  bool handleKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    final k = event.logicalKey;
    final sign = k == LogicalKeyboardKey.arrowRight
        ? 1
        : k == LogicalKeyboardKey.arrowLeft
        ? -1
        : 0;
    if (sign == 0) return false;
    final total = duration();
    if (total <= Duration.zero) return true;
    final from = _target ?? position();
    var to =
        from + Duration(seconds: PlayerInputGlitch.current.seekSeconds * sign);
    if (to < Duration.zero) to = Duration.zero;
    if (to > total) to = total;
    _target = to;
    seek(to);
    final moved = ((to - from).inMilliseconds / 1000).round();
    final same = accumulated.value.sign == sign;
    accumulated.value = (same ? accumulated.value : 0) + moved;
    _clear?.cancel();
    _clear = Timer(linger, () {
      accumulated.value = 0;
      _target = null;
    });
    return true;
  }
}

class TvSeekIndicatorGlitch extends StatefulWidget {
  const TvSeekIndicatorGlitch({super.key, required this.controller});

  final TvSeekGlitch controller;

  @override
  State<TvSeekIndicatorGlitch> createState() => _TvSeekIndicatorGlitchState();
}

class _TvSeekIndicatorGlitchState extends State<TvSeekIndicatorGlitch> {
  int _shown = 0;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: widget.controller.accumulated,
      builder: (context, secs, _) {
        if (secs != 0) _shown = secs;
        final right = _shown > 0;
        return Align(
          alignment: right ? Alignment.centerRight : Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s48),
            child: AnimatedOpacity(
              opacity: secs == 0 ? 0 : 1,
              duration: ShioriMotion.of(context, ShioriMotion.fast),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: ShioriScrim.panel,
                  borderRadius: BorderRadius.circular(ShioriShape.pill),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: ShioriSpace.s16,
                    vertical: ShioriSpace.s8,
                  ),
                  child: Text(
                    right ? '+${_shown}s' : '−${_shown.abs()}s',
                    style: ShioriType.reference.section.copyWith(
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
