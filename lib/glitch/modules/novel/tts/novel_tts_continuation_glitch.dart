import 'dart:async';

class NovelTtsContinuationGlitch {
  NovelTtsContinuationGlitch({
    required this.advance,
    required this.play,
    required this.stop,
  });

  final Future<bool> Function() advance;
  final void Function(String html) play;
  final void Function() stop;
  Timer? _timer;
  int _generation = 0;
  bool pending = false;
  bool _disposed = false;

  bool completed({
    required bool enabled,
    required bool hasNext,
    required int delaySeconds,
  }) {
    if (_disposed || !enabled || !hasNext) return false;
    if (pending) return true;
    pending = true;
    final generation = ++_generation;
    _timer = Timer(Duration(seconds: delaySeconds), () async {
      _timer = null;
      try {
        final moved = await advance();
        if (generation == _generation && !moved) failed();
      } catch (_) {
        if (generation == _generation) failed();
      }
    });
    return true;
  }

  void ready(String html) {
    if (!pending || _disposed) return;
    cancel();
    if (html.trim().isEmpty) {
      stop();
    } else {
      play(html);
    }
  }

  void failed() {
    if (!pending) return;
    cancel();
    stop();
  }

  void cancel() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    pending = false;
  }

  void dispose() {
    cancel();
    _disposed = true;
  }
}
