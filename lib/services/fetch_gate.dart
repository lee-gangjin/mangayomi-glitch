import 'dart:async';
import 'dart:collection'; // GLITCH

/// Caps how many source rows fetch at once.
///
/// Every row used to call getPopular/search in initState, so opening the
/// screen fired one isolate evaluation per installed source simultaneously —
/// the more extensions installed, the worse the stall. Gating it to a
/// handful in flight keeps the device's isolate pool from being flooded
/// while still finishing the full scan in the background.
class FetchGate {
  FetchGate(this._maxConcurrent);
  final int _maxConcurrent;
  int _active = 0;
  final _waiting = Queue<Completer<void>>(); // GLITCH

  Future<void> acquire() {
    if (_active < _maxConcurrent) {
      _active++;
      return Future.value();
    }
    final completer = Completer<void>();
    _waiting.add(completer);
    return completer.future;
  }

  void release() {
    if (_waiting.isEmpty) {
      _active--;
    } else {
      _waiting.removeFirst().complete();
    }
  }
}
