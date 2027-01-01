import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/physics.dart';

class GlitchScrollBehavior extends MaterialScrollBehavior {
  const GlitchScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.unknown,
  };

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    if (getPlatform(context) != TargetPlatform.android) {
      return super.buildOverscrollIndicator(context, child, details);
    }
    return GlitchStretchOverscrollIndicator(
      axisDirection: details.direction,
      clipBehavior: details.decorationClipBehavior ?? Clip.hardEdge,
      child: child,
    );
  }
}

class GlitchStretchOverscrollIndicator extends StatefulWidget {
  const GlitchStretchOverscrollIndicator({
    super.key,
    required this.axisDirection,
    this.clipBehavior = Clip.hardEdge,
    required this.child,
  });

  final AxisDirection axisDirection;
  final Clip clipBehavior;
  final Widget child;

  Axis get axis => axisDirectionToAxis(axisDirection);

  @override
  State<GlitchStretchOverscrollIndicator> createState() =>
      _GlitchStretchOverscrollIndicatorState();
}

class _GlitchStretchOverscrollIndicatorState
    extends State<GlitchStretchOverscrollIndicator>
    with TickerProviderStateMixin {
  late final _StretchController _controller = _StretchController(vsync: this);
  ScrollNotification? _lastNotification;
  OverscrollNotification? _lastOverscroll;
  double _totalOverscroll = 0;
  bool _accepted = true;

  bool _onNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification.metrics.axis != widget.axis) return false;
    if (notification is ScrollStartNotification) {
      _accepted = true;
      _totalOverscroll = 0;
    } else if (notification is OverscrollNotification) {
      _lastOverscroll = notification;
      if (_lastNotification is! OverscrollNotification) {
        final confirmation = _IndicatorNotification(
          leading: notification.overscroll < 0,
        );
        confirmation.dispatch(context);
        _accepted = confirmation.isAccepted;
      }
      if (_accepted) {
        _totalOverscroll += notification.overscroll;
        if (notification.velocity != 0) {
          _controller.absorbImpact(notification.velocity);
        } else if (notification.dragDetails != null) {
          final pull =
              _totalOverscroll / notification.metrics.viewportDimension;
          _controller.pull(clampDouble(pull, -1, 1));
        }
      }
    } else if (notification is ScrollEndNotification) {
      var velocity = switch (widget.axis) {
        Axis.vertical =>
          notification.dragDetails?.velocity.pixelsPerSecond.dy ?? 0,
        Axis.horizontal =>
          notification.dragDetails?.velocity.pixelsPerSecond.dx ?? 0,
      };
      if (notification.metrics.axisDirection == AxisDirection.left ||
          notification.metrics.axisDirection == AxisDirection.up) {
        velocity = -velocity;
      }
      _totalOverscroll = 0;
      if (_accepted) _controller.scrollEnd(velocity);
    } else if (notification is ScrollUpdateNotification) {
      _totalOverscroll = 0;
      _controller.scrollEnd(0);
    }
    _lastNotification = notification;
    return false;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onNotification,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final stretch = _controller.overscroll;
          final mainAxisSize = switch (widget.axis) {
            Axis.horizontal => MediaQuery.widthOf(context),
            Axis.vertical => MediaQuery.heightOf(context),
          };
          final viewportDimension =
              _lastOverscroll?.metrics.viewportDimension ?? mainAxisSize;
          var strength = -stretch;
          if (widget.axisDirection == AxisDirection.up ||
              widget.axisDirection == AxisDirection.left) {
            strength = -strength;
          }
          final forward = strength > 0;
          final rtl = Directionality.of(context) == TextDirection.rtl;
          final alignment = switch (widget.axis) {
            Axis.vertical =>
              forward ? Alignment.topCenter : Alignment.bottomCenter,
            Axis.horizontal =>
              forward != rtl ? Alignment.centerLeft : Alignment.centerRight,
          };
          final scale = 1 + strength.abs();
          return ClipRect(
            clipBehavior: stretch != 0 && viewportDimension != mainAxisSize
                ? widget.clipBehavior
                : Clip.none,
            child: Transform(
              alignment: alignment,
              transform: switch (widget.axis) {
                Axis.vertical => Matrix4.diagonal3Values(1, scale, 1),
                Axis.horizontal => Matrix4.diagonal3Values(scale, 1, 1),
              },
              child: child,
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}

class _StretchController extends Listenable {
  _StretchController({required this.vsync});

  final TickerProvider vsync;
  AnimationController? _controller;
  final ValueNotifier<double> _overscroll = ValueNotifier(0);
  double _interrupted = 0;

  static const double _exponentialScalar = math.e / 0.33;
  static const double _stretchIntensity = 0.016;
  static const double _flingVelocityFriction = 1 / 6000;
  static const double _absorbImpactVelocityFriction = 1 / 3000;
  static const double _maxFlingVelocity = 0.5;
  static const double _maxAbsorbImpactVelocity = 1.25;
  static const double _naturalFrequency = 24.657;
  static const double _dampingRatio = 0.98;
  static const double _timeCorrection = 0.8;
  static final SpringDescription _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness:
        _naturalFrequency *
        _naturalFrequency *
        _timeCorrection *
        _timeCorrection,
    ratio: _dampingRatio,
  );

  double get overscroll => _overscroll.value;
  set overscroll(double value) => _overscroll.value = clampDouble(value, -1, 1);

  @override
  void addListener(VoidCallback listener) => _overscroll.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _overscroll.removeListener(listener);

  SpringSimulation _simulation(double velocity) =>
      SpringSimulation(_spring, overscroll, 0, velocity * _timeCorrection);

  void absorbImpact(double velocity) {
    if (velocity == 0) return;
    _animate(
      _simulation(
        clampDouble(
          velocity * _absorbImpactVelocityFriction,
          -_maxAbsorbImpactVelocity,
          _maxAbsorbImpactVelocity,
        ),
      ),
    );
  }

  void scrollEnd(double velocity) {
    if (velocity == 0 && overscroll == 0) return;
    final scaled = clampDouble(
      -(velocity * _flingVelocityFriction),
      -_maxFlingVelocity,
      _maxFlingVelocity,
    );
    if (_controller == null) _animate(_simulation(scaled));
  }

  void _animate(Simulation simulation) {
    final controller = AnimationController.unbounded(vsync: vsync)
      ..addListener(() => overscroll = _controller?.value ?? 0)
      ..animateWith(simulation).whenComplete(() {
        overscroll = 0;
        _interrupted = 0;
        _controller!.dispose();
        _controller = null;
      });
    _controller?.dispose();
    _controller = controller;
  }

  void pull(double normalized) {
    if (_controller != null) {
      _interrupted = _controller!.value;
      _controller!.dispose();
      _controller = null;
    }
    final distance = normalized.abs();
    final linear = _stretchIntensity * distance;
    final exponential =
        _stretchIntensity * (1 - math.exp(-distance * _exponentialScalar));
    overscroll = normalized.sign * (linear + exponential) + _interrupted;
  }

  void dispose() {
    _controller?.dispose();
    _overscroll.dispose();
  }
}

class _IndicatorNotification extends OverscrollIndicatorNotification {
  _IndicatorNotification({required super.leading});

  bool get isAccepted => accepted;
}
