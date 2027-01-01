import 'dart:async';
import 'dart:math';

class RemoteUpscaleBudgetGlitch {
  RemoteUpscaleBudgetGlitch({this.capacity = 128 * 1024 * 1024});
  static final shared = RemoteUpscaleBudgetGlitch();
  final int capacity;
  int _used = 0;
  Completer<void> _changed = Completer<void>();

  static int estimate(int inputBytes, int maxPixels, {bool lossless = true}) {
    final ceiling =
        (maxPixels > 0 ? maxPixels : 8 * 1024 * 1024) * (lossless ? 8 : 2);
    final likely = inputBytes * (lossless ? 24 : 6);
    return 8 * 1024 * 1024 + min(ceiling, likely);
  }

  Future<int> run({
    required int bytes,
    required Future<void> cancelled,
    required bool Function() isCancelled,
    required Future<int> Function() action,
  }) async {
    final weight = bytes.clamp(1, capacity);
    while (_used + weight > capacity) {
      if (isCancelled()) return -4;
      await Future.any([_changed.future, cancelled]);
    }
    if (isCancelled()) return -4;
    _used += weight;
    try {
      return await action();
    } finally {
      _used -= weight;
      final changed = _changed;
      _changed = Completer<void>();
      changed.complete();
    }
  }
}
