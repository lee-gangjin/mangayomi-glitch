import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:shiori/shiori.dart';

class GlitchSmoothPagePhysics extends PageScrollPhysics {
  const GlitchSmoothPagePhysics({
    super.parent = const ClampingScrollPhysics(),
    this.instant = false,
    this.curl = false,
  });

  final bool instant;
  final bool curl;

  static const double flingVelocityCap = 8000;

  @override
  GlitchSmoothPagePhysics applyTo(ScrollPhysics? ancestor) =>
      GlitchSmoothPagePhysics(
        parent: buildParent(ancestor),
        instant: instant,
        curl: curl,
      );

  @override
  bool shouldUpdate(covariant GlitchSmoothPagePhysics old) =>
      old.curl != curl || old.instant != instant || super.shouldUpdate(old);

  @override
  double get maxFlingVelocity => flingVelocityCap;
  @override
  double get minFlingVelocity => 400;
  @override
  double get minFlingDistance => 25;

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position is! PageMetrics || position.outOfRange) {
      return super.createBallisticSimulation(position, velocity);
    }
    velocity = velocity.clamp(-maxFlingVelocity, maxFlingVelocity);
    final page = position.page!;
    final bias = velocity.abs() > minFlingVelocity ? velocity.sign * .5 : 0;
    final extent = position.viewportDimension * position.viewportFraction;
    if (extent <= 0) return null;
    final distance = ((page + bias).roundToDouble() - page) * extent;
    final target = (position.pixels + distance).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < toleranceFor(position).distance) {
      return null;
    }
    final travel = target - position.pixels;
    return _PageSettleGlitch(
      position.pixels,
      target,
      instant
          ? instantDuration
          : curl
          ? curlDuration(position.viewportDimension, travel)
          : settleDuration(
              position.viewportDimension,
              travel,
              turn: velocity.sign == travel.sign,
            ),
      velocity,
    );
  }

  static const double instantDuration = 0.001;

  static double curlDuration(double viewport, double distance) =>
      ShioriMotion.readerCurl.inMilliseconds *
      math.max(.3, math.min(1.0, distance.abs() / viewport)) /
      1000;

  static double settleDuration(
    double viewport,
    double distance, {
    bool turn = false,
  }) {
    final remaining = math.min(1.0, distance.abs() / viewport);
    final ms = 70 + (110 * remaining).round();
    return (turn ? ms * .8 : ms) / 1000;
  }
}

class _PageSettleGlitch extends Simulation {
  _PageSettleGlitch(this.start, this.end, this.duration, double velocity)
    : velocity = end >= start
          ? velocity.clamp(0.0, 3 * (end - start) / duration)
          : velocity.clamp(3 * (end - start) / duration, 0.0);
  final double start, end, duration, velocity;

  @override
  double x(double time) {
    final s = (time / duration).clamp(0.0, 1.0);
    final d = end - start;
    return start +
        d * (3 - 2 * s) * s * s +
        velocity * duration * (s - 1) * (s - 1) * s;
  }

  @override
  double dx(double time) {
    if (time >= duration) return 0;
    final s = (time / duration).clamp(0.0, 1.0);
    final d = end - start;
    return (d * 6 * s * (1 - s) + velocity * duration * (3 * s - 1) * (s - 1)) /
        duration;
  }

  @override
  bool isDone(double time) => time >= duration;
}
