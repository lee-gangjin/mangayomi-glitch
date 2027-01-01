import 'package:mangayomi/services/live_sync/account_glitch.dart';

Future<T> retryLiveSyncReadGlitch<T>(
  Future<T> Function() request, {
  required bool Function() active,
  Future<void> Function(Duration) wait = Future<void>.delayed,
}) async {
  for (var attempt = 0; ; attempt++) {
    if (!active()) throw const LiveSyncErrorGlitch('initial_sync_cancelled');
    try {
      return await request();
    } on LiveSyncErrorGlitch catch (error) {
      if (attempt >= 2 ||
          !{
            'network_error',
            'busy',
            'unavailable',
            'rate_limited',
          }.contains(error.code)) {
        rethrow;
      }
      await wait(error.retryAfter ?? Duration(seconds: 2 * (attempt + 1)));
    }
  }
}
