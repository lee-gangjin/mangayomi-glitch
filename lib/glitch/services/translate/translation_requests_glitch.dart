import 'dart:async';

import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';

class TranslationRequestsGlitch<T> {
  final _pending = <String, _Request<T>>{};

  Future<T> run(
    String identity,
    GlitchRequestCancellation? cancellation,
    Future<T> Function(GlitchRequestCancellation) start,
  ) async {
    cancellation?.throwIfCancelled();
    final request = _pending.putIfAbsent(identity, () {
      final request = _Request<T>();
      request.result = Future.sync(() => start(request.cancellation));
      return request;
    });
    request.owners++;
    final cancelled = Completer<T>();
    final detach = cancellation?.listen(() {
      if (!cancelled.isCompleted) {
        cancelled.completeError(const GlitchRequestCancelled());
      }
    });
    try {
      final value = await Future.any([request.result, cancelled.future]);
      cancellation?.throwIfCancelled();
      return value;
    } finally {
      detach?.call();
      if (--request.owners == 0) {
        if (identical(_pending[identity], request)) _pending.remove(identity);
        request.cancellation.cancel();
      }
    }
  }
}

class _Request<T> {
  final cancellation = GlitchRequestCancellation();
  late final Future<T> result;
  int owners = 0;
}
