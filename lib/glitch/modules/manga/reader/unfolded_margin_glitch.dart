import 'dart:ui' show DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/providers/unfolded_margin_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:shiori/shiori.dart';

export 'package:mangayomi/glitch/providers/unfolded_margin_glitch.dart';

class UnfoldedMarginTileGlitch extends ConsumerStatefulWidget {
  const UnfoldedMarginTileGlitch({super.key});

  @override
  ConsumerState<UnfoldedMarginTileGlitch> createState() =>
      _UnfoldedMarginState();
}

class _UnfoldedMarginState extends ConsumerState<UnfoldedMarginTileGlitch> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final setting = ref.watch(unfoldedMarginProviderGlitch);
    return ShioriSliderRow(
      title: context.koGlitch
          ? '펼친 화면 웹툰·세로 읽기 좌우 여백'
          : 'Webtoon and vertical side margins when unfolded',
      value: _drag ?? (setting.value ?? 0).toDouble(),
      min: 0,
      max: UnfoldedMarginNotifierGlitch.max.toDouble(),
      divisions: UnfoldedMarginNotifierGlitch.max,
      valueLabel: (value) => '${value.round()}%',
      onChanged: setting.hasValue
          ? (value) => setState(() => _drag = value)
          : null,
      onChangeEnd: (value) async {
        try {
          await ref
              .read(unfoldedMarginProviderGlitch.notifier)
              .set(value.round());
        } catch (_) {
          if (context.mounted) toastSaveFailedGlitch(context);
        } finally {
          if (mounted && _drag == value) setState(() => _drag = null);
        }
      },
    );
  }
}

int unfoldedMarginGlitch(BuildContext context, WidgetRef ref, ReaderMode mode) {
  if (!mode.isVertical) return 0;
  final unfolded = DuoGlitch.current
      ? !duoFoldedGlitch(MediaQuery.sizeOf(context))
      : MediaQuery.displayFeaturesOf(context).any(
          (feature) =>
              (feature.type == DisplayFeatureType.fold ||
                  feature.type == DisplayFeatureType.hinge) &&
              feature.state == DisplayFeatureState.postureFlat,
        );
  return unfolded ? ref.watch(unfoldedMarginProviderGlitch).value ?? 0 : 0;
}

double unfoldedPageWidthGlitch(double width, int margin) =>
    width * (1 - margin / 100);

Widget unfoldedPageGlitch(int margin, Widget child) {
  if (margin == 0) return child;
  return LayoutBuilder(
    builder: (context, constraints) {
      final width = unfoldedPageWidthGlitch(constraints.maxWidth, margin);
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: (constraints.maxWidth - width) / 2,
        ),
        child: UnfoldedPageGlitch._(width, child: child),
      );
    },
  );
}

class UnfoldedPageGlitch extends InheritedWidget {
  const UnfoldedPageGlitch._(this.width, {required super.child});

  final double width;

  static double? maybeWidthOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UnfoldedPageGlitch>()?.width;

  static double widthOf(BuildContext context) =>
      maybeWidthOf(context) ?? MediaQuery.sizeOf(context).width;

  @override
  bool updateShouldNotify(UnfoldedPageGlitch oldWidget) =>
      width != oldWidget.width;
}
