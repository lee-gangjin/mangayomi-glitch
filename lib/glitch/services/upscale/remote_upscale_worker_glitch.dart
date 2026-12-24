import 'dart:async';
import 'dart:isolate';

import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/engine_workers_glitch.dart';

typedef RemoteUpscaleProcessGlitch = Future<int> Function(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled,
);

class RemoteUpscaleWorkerGlitch {
  RemoteUpscaleWorkerGlitch();

  static final instance = RemoteUpscaleWorkerGlitch();

  final _pending = <int, Completer<int>>{};
  Future<SendPort>? _worker;
  int _next = 0;

  Future<int> run(
    RemoteUpscaleProcessGlitch process,
    RemoteUpscaleRequestGlitch request,
    Future<void> cancelled,
  ) async {
    final id = _next++;
    final done = _pending[id] = Completer<int>();
    try {
      final worker = await _spawn();
      worker.send((id, process, request));
      unawaited(
        cancelled.then((_) {
          if (done.isCompleted) return;
          worker.send(id);
          done.complete(0);
        }),
      );
      return await done.future;
    } catch (_) {
      return remoteUpscaleFailedGlitch;
    } finally {
      _pending.remove(id);
    }
  }

  Future<SendPort> _spawn() => _worker ??= () async {
    final port = ReceivePort();
    final ready = Completer<SendPort>();
    port.listen((message) {
      if (message is SendPort) {
        ready.complete(message);
      } else if (message is (int, int)) {
        _pending[message.$1]?.complete(message.$2);
      } else {
        port.close();
        _worker = null;
        for (final waiting in _pending.values) {
          if (!waiting.isCompleted) waiting.complete(remoteUpscaleFailedGlitch);
        }
        if (!ready.isCompleted) ready.completeError(StateError('worker died'));
      }
    });
    try {
      engineWorkerGlitch(
        await Isolate.spawn(
          _main,
          port.sendPort,
          onError: port.sendPort,
          onExit: port.sendPort,
        ),
      );
    } catch (error) {
      port.close();
      _worker = null;
      rethrow;
    }
    return ready.future;
  }();
}

void _main(SendPort out) {
  final inbox = ReceivePort();
  out.send(inbox.sendPort);
  final cancels = <int, Completer<void>>{};
  inbox.listen((message) async {
    if (message is int) {
      cancels[message]?.complete();
      return;
    }
    final (id, process, request) =
        message
            as (int, RemoteUpscaleProcessGlitch, RemoteUpscaleRequestGlitch);
    final cancel = cancels[id] = Completer<void>();
    int result;
    try {
      result = await process(request, cancel.future);
    } catch (_) {
      result = remoteUpscaleFailedGlitch;
    }
    cancels.remove(id);
    out.send((id, result));
  });
}
