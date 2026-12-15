import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:mangayomi/glitch/utils/duo_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_reserved_regions_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/widgets/system_bars_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/novel/widgets/novel_html_content.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';

class NovelReaderSurfaceGlitch extends ConsumerWidget {
  const NovelReaderSurfaceGlitch({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final background = parseNovelColor(
      ref.watch(novelReaderThemeStateProvider),
      // shiori: reading background when the reader theme stores no colour
      fallback: const Color(0xFF292832),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBarsStyleGlitch(background),
      child: Material(color: background, child: child),
    );
  }
}

class NovelReaderBodyGlitch extends ConsumerWidget {
  const NovelReaderBodyGlitch({
    super.key,
    required this.child,
    required this.progress,
    required this.isUiVisible,
  });

  final Widget child;
  final Widget? progress;
  final bool isUiVisible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!DuoGlitch.current) {
      return Column(
        children: [
          Flexible(child: child),
          ?progress,
        ],
      );
    }
    final size = MediaQuery.sizeOf(context);
    final folded = duoFoldedGlitch(size);
    final readingPadding = ref.watch(novelReaderPaddingStateProvider);
    return ValueListenableBuilder<List<Rect>>(
      valueListenable: DuoReservedRegionsGlitch.regions,
      child: child,
      builder: (context, regions, child) {
        double? cameraBottom;
        for (final region in regions) {
          if (region.right > size.width / 2 &&
              region.left < size.width &&
              region.top < size.height / 2 &&
              region.bottom > 0 &&
              (cameraBottom == null || region.bottom < cameraBottom)) {
            cameraBottom = region.bottom;
          }
        }
        final top = folded
            ? ((cameraBottom ?? MediaQuery.viewPaddingOf(context).top) -
                      readingPadding)
                  .clamp(0.0, size.height)
            : 0.0;
        return Column(
          children: [
            Flexible(
              child: Padding(
                padding: EdgeInsets.only(top: top),
                child: child,
              ),
            ),
            if (progress != null)
              Padding(
                padding: EdgeInsets.only(bottom: folded ? ShioriSpace.s4 : 0),
                child: Visibility(
                  visible: !folded || !isUiVisible,
                  maintainState: true,
                  maintainAnimation: true,
                  maintainSize: true,
                  child: progress!,
                ),
              ),
          ],
        );
      },
    );
  }
}

class NovelReaderSafeAreaGlitch extends StatefulWidget {
  const NovelReaderSafeAreaGlitch({
    super.key,
    this.top = true,
    this.bottom = true,
    this.right = true,
    required this.child,
  });

  final bool top, bottom, right;
  final Widget child;

  @override
  State<NovelReaderSafeAreaGlitch> createState() =>
      _NovelReaderSafeAreaGlitchState();
}

class _NovelReaderSafeAreaGlitchState extends State<NovelReaderSafeAreaGlitch> {
  Size? _size;
  late EdgeInsets _kept;

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.of(context);
    final live = data.padding;
    if (_size != data.size) {
      _size = data.size;
      _kept = live;
    }
    _kept = EdgeInsets.only(
      top: math.min(_kept.top, live.top),
      bottom: math.min(_kept.bottom, live.bottom),
    );
    return _NovelReaderInsetsGlitch(
      insets: EdgeInsets.fromLTRB(
        live.left,
        widget.top ? _kept.top : 0.0,
        widget.right ? live.right : 0.0,
        widget.bottom ? _kept.bottom : 0.0,
      ),
      child: widget.child,
    );
  }
}

class _NovelReaderInsetsGlitch extends InheritedWidget {
  const _NovelReaderInsetsGlitch({required this.insets, required super.child});

  final EdgeInsets insets;

  @override
  bool updateShouldNotify(_NovelReaderInsetsGlitch old) => insets != old.insets;
}

class NovelReaderInsetGlitch extends StatelessWidget {
  const NovelReaderInsetGlitch({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final insets = context
        .dependOnInheritedWidgetOfExactType<_NovelReaderInsetsGlitch>()!
        .insets;
    final data = MediaQuery.of(context);
    return Padding(
      padding: insets,
      child: MediaQuery(
        data: data.copyWith(
          padding: EdgeInsets.fromLTRB(
            0,
            data.padding.top - insets.top,
            data.padding.right - insets.right,
            data.padding.bottom - insets.bottom,
          ),
        ),
        child: child,
      ),
    );
  }
}
