import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/services/upscale/remote_upscale_worker_glitch.dart';

int _calls = 0;

Future<int> _count(RemoteUpscaleRequestGlitch request, Future<void> _) async =>
    ++_calls;

Future<int> _stall(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled,
) async {
  await cancelled;
  return 7;
}

Future<int> _crash(RemoteUpscaleRequestGlitch request, Future<void> _) async =>
    throw StateError('boom');

const _request = ('/in', '/out', 1, 1, 'http://127.0.0.1:1', '', 'png', 0);

void main() {
  test('one worker isolate serves every request and keeps running', () async {
    final worker = RemoteUpscaleWorkerGlitch();
    final never = Completer<void>().future;
    expect(await worker.run(_count, _request, never), 1);
    expect(await worker.run(_count, _request, never), 2);
    expect(
      await Future.wait([
        worker.run(_count, _request, never),
        worker.run(_count, _request, never),
      ]),
      unorderedEquals([3, 4]),
    );
    expect(_calls, 0, reason: 'the fake runs in the worker, not here');
  });

  test('cancel resolves immediately and the worker sees it', () async {
    final worker = RemoteUpscaleWorkerGlitch();
    final cancel = Completer<void>();
    final stalled = worker.run(_stall, _request, cancel.future);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    cancel.complete();
    expect(await stalled.timeout(const Duration(seconds: 2)), 0);
    expect(await worker.run(_count, _request, Completer<void>().future), 1);
  });

  test('a throwing process reports the remote failure code', () async {
    final worker = RemoteUpscaleWorkerGlitch();
    expect(
      await worker.run(_crash, _request, Completer<void>().future),
      remoteUpscaleFailedGlitch,
    );
  });
}
