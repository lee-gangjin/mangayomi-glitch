import 'dart:async';

class CloudflareResolutionGlitch {
  final _pending = <String, Future<bool>>{};

  Future<bool> resolve(Uri url, Future<bool> Function() solve) {
    return _pending.putIfAbsent(url.origin, () async {
      try {
        return await Future<bool>.sync(solve);
      } finally {
        _pending.remove(url.origin);
      }
    });
  }
}

Future<bool> waitForClearanceGlitch({
  required String? previous,
  required Future<String?> Function() read,
  required Future<void> Function() save,
  Duration timeout = const Duration(seconds: 15),
  Duration interval = const Duration(milliseconds: 300),
}) async {
  final clock = Stopwatch()..start();
  while (clock.elapsed < timeout) {
    final remaining = timeout - clock.elapsed;
    final current = await read().timeout(remaining);
    if (current != null && current.isNotEmpty && current != previous) {
      await save().timeout(timeout - clock.elapsed);
      return true;
    }
    await Future<void>.delayed(interval);
  }
  return false;
}

Future<void> startCloudflareWebviewGlitch({
  required Future<void> Function() start,
  required Future<void> Function() dispose,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final pending = Future<void>.sync(start);
  try {
    await pending.timeout(timeout);
  } on TimeoutException {
    unawaited(pending.then((_) => dispose()).catchError((Object _) {}));
    rethrow;
  }
}
