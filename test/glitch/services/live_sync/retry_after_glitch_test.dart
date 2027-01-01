import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Retry-After supports seconds and dates with the LiveSync bounds',
    () async {
      for (final (header, minimum, maximum) in <(String?, int, int)>[
        (' 7 ', 7, 7),
        ('-1', 1, 1),
        ('99999', 3600, 3600),
        (
          HttpDate.format(DateTime.now().add(const Duration(seconds: 60))),
          55,
          60,
        ),
        (HttpDate.format(DateTime(2000)), 1, 1),
        ('invalid', 30, 30),
        (null, 30, 30),
      ]) {
        final api = LiveSyncApiGlitch(
          MockClient(
            (_) async => Response(
              '{"error":"request_failed"}',
              429,
              headers: {'retry-after': ?header},
            ),
          ),
        );
        await expectLater(
          api.request('https://sync.example', 'test'),
          throwsA(
            isA<LiveSyncErrorGlitch>().having(
              (error) => error.retryAfter!.inSeconds,
              'bounded retry',
              inInclusiveRange(minimum, maximum),
            ),
          ),
        );
      }
    },
  );
}
