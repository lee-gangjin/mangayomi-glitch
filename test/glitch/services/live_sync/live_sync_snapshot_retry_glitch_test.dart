import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/request_retry_glitch.dart';

void main() {
  test(
    'transient page failure retries the same request and respects backoff',
    () async {
      var attempts = 0;
      final waits = <Duration>[];
      final result = await retryLiveSyncReadGlitch(
        () async {
          if (++attempts < 3) throw const LiveSyncErrorGlitch('network_error');
          return 'page';
        },
        active: () => true,
        wait: (d) async => waits.add(d),
      );
      expect(result, 'page');
      expect(waits, [const Duration(seconds: 2), const Duration(seconds: 4)]);
    },
  );
  test('permanent errors and exhausted retries stop', () async {
    for (final code in ['network_error', 'invalid_response', 'unauthorized']) {
      var attempts = 0;
      await expectLater(
        retryLiveSyncReadGlitch(
          () async {
            attempts++;
            throw LiveSyncErrorGlitch(code);
          },
          active: () => true,
          wait: (_) async {},
        ),
        throwsA(isA<LiveSyncErrorGlitch>()),
      );
      expect(attempts, code == 'network_error' ? 3 : 1);
    }
  });
  test('cancellation during backoff prevents another request', () async {
    var active = true;
    var attempts = 0;
    await expectLater(
      retryLiveSyncReadGlitch(
        () async {
          attempts++;
          throw const LiveSyncErrorGlitch('network_error');
        },
        active: () => active,
        wait: (_) async {
          active = false;
        },
      ),
      throwsA(isA<LiveSyncErrorGlitch>()),
    );
    expect(attempts, 1);
  });
}
