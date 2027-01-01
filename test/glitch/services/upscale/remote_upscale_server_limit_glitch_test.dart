import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/manga/reader/remote_upscale_glitch.dart';
import 'package:mangayomi/services/upscale/remote_upscale_server_limit_glitch.dart';

void main() {
  const config = RemoteUpscaleConfigGlitch(
    enabled: true,
    url: 'http://test',
    concurrency: 10,
  );
  test(
    'one health request serves a burst and caches the server ceiling',
    () async {
      var calls = 0;
      final held = Completer<int>();
      final limit = RemoteUpscaleServerLimitGlitch(
        fetch: (_, _) {
          calls++;
          return held.future;
        },
      );
      final requests = List.generate(10, (_) => limit.read(config));
      await Future<void>.delayed(Duration.zero);
      expect(calls, 1);
      held.complete(2);
      expect(await Future.wait(requests), List.filled(10, 2));
      expect(await limit.read(config), 2);
      expect(calls, 1);
    },
  );
  test(
    'unknown or failed health is conservative, not a ten-request burst',
    () async {
      for (final value in [-1, 0]) {
        final limit = RemoteUpscaleServerLimitGlitch(
          fetch: (_, _) async => value,
        );
        expect(await limit.read(config), 1);
      }
      final limit = RemoteUpscaleServerLimitGlitch(
        fetch: (_, _) => throw StateError('offline'),
      );
      expect(await limit.read(config), 1);
      expect(await limit.read(config), 1);
    },
  );
  test('expiry and token changes refresh; stale responses cannot overwrite a new server', () async {
    var capacity = 2;
    final limit = RemoteUpscaleServerLimitGlitch(
      ttl: Duration.zero,
      fetch: (_, _) async => capacity,
    );
    expect(await limit.read(config), 2);
    capacity = 1;
    expect(await limit.read(config), 1);
    final held = Completer<int>();
    final switched = RemoteUpscaleServerLimitGlitch(
      fetch: (_, token) => token.isEmpty ? held.future : Future.value(3),
    );
    final old = switched.read(config);
    expect(await switched.read(config.copyWith(token: 'new')), 3);
    held.complete(10);
    expect(await old, 1);
    expect(await switched.read(config.copyWith(token: 'new')), 3);
  });
}
