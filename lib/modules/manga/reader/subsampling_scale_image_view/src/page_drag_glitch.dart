import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

class ReaderPageDragGlitch {
  Drag? _drag;
  ScrollPosition? _position;

  bool update(ScrollPosition position, Offset excess, Offset globalPosition) {
    if (_position != position || _drag == null) {
      cancel();
      _position = position;
      _drag = position.drag(
        DragStartDetails(globalPosition: globalPosition),
        () {
          _drag = null;
          _position = null;
        },
      );
    }
    final horizontal =
        axisDirectionToAxis(position.axisDirection) == Axis.horizontal;
    final delta = horizontal ? excess.dx : excess.dy;
    _drag!.update(
      DragUpdateDetails(
        globalPosition: globalPosition,
        delta: horizontal ? Offset(delta, 0) : Offset(0, delta),
        primaryDelta: delta,
      ),
    );
    return true;
  }

  bool end(Velocity velocity) {
    final drag = _drag;
    final position = _position;
    if (drag == null || position == null) return false;
    _drag = null;
    _position = null;
    final horizontal =
        axisDirectionToAxis(position.axisDirection) == Axis.horizontal;
    final cap = position.physics.maxFlingVelocity;
    final speed =
        (horizontal ? velocity.pixelsPerSecond.dx : velocity.pixelsPerSecond.dy)
            .clamp(-cap, cap);
    drag.end(
      DragEndDetails(
        velocity: Velocity(
          pixelsPerSecond: horizontal ? Offset(speed, 0) : Offset(0, speed),
        ),
        primaryVelocity: speed,
      ),
    );
    return true;
  }

  void cancel() {
    final drag = _drag;
    _drag = null;
    _position = null;
    drag?.cancel();
  }
}
