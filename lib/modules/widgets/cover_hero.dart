import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:mangayomi/router/shell_hero_glitch.dart';

/// The Hero tag a series' cover flies under, from a library cover to the
/// cover at the top of its detail page.
///
/// A record compares by value, so the two ends agree without sharing an
/// object. Only one grid cover per series may carry it on a screen.
Object coverHeroTag(int mangaId) => ('shiori-cover', mangaId);

Widget coverFlightShuttleGlitch(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection direction,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  if (ShellBranchGlitch.hidden(toHeroContext)) return const SizedBox.shrink();
  double barBottom(BuildContext context) {
    final scaffold = Scaffold.maybeOf(context);
    final box = scaffold?.context.findRenderObject();
    if (scaffold == null || box is! RenderBox || !box.hasSize) return 0;
    return box.localToGlobal(Offset.zero).dy + (scaffold.appBarMaxHeight ?? 0);
  }

  return _ClipBelowGlitch(
    top: math.max(barBottom(fromHeroContext), barBottom(toHeroContext)),
    animation: animation,
    child: (toHeroContext.widget as Hero).child,
  );
}

double clipCutGlitch(double barBottom, double top, double height) =>
    (barBottom - top).clamp(0.0, height);

class _ClipBelowGlitch extends SingleChildRenderObjectWidget {
  const _ClipBelowGlitch({
    required this.top,
    required this.animation,
    required super.child,
  });
  final double top;
  final Animation<double> animation;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderClipBelowGlitch(top, animation);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderClipBelowGlitch renderObject,
  ) => renderObject
    ..top = top
    ..animation = animation;
}

class _RenderClipBelowGlitch extends RenderProxyBox {
  _RenderClipBelowGlitch(this.top, this._animation);
  double top;
  Animation<double> _animation;
  set animation(Animation<double> value) {
    if (value == _animation) return;
    if (attached) _animation.removeListener(markNeedsPaint);
    _animation = value;
    if (attached) _animation.addListener(markNeedsPaint);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _animation.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _animation.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final cut = clipCutGlitch(top, localToGlobal(Offset.zero).dy, size.height);
    if (cut == 0) return super.paint(context, offset);
    context.pushClipRect(
      needsCompositing,
      offset,
      Rect.fromLTWH(0, cut, size.width, size.height - cut),
      super.paint,
    );
  }
}
