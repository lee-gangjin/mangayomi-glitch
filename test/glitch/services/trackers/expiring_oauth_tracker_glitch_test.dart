import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/services/trackers/expiring_oauth_tracker.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/oauth.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/providers/track_providers.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/track_repository.dart';

class _Tracker extends Object
    with ExpiringOAuthTracker {
  final result = Completer<OAuth?>();
  int calls = 0;
  @override
  int get syncId => 1;
  @override
  Future<OAuth?> refreshOAuth(OAuth expired) {
    calls++;
    return result.future;
  }
}

void main() {
  late Isar db;
  late Directory directory;
  const before =
      '{"access_token":"old","refresh_token":"refresh",'
      '"expires_in":1}';
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
  });
  setUp(() async {
    directory = Directory.systemTemp.createTempSync('tracker_refresh_glitch');
    db = await Isar.open([TrackPreferenceSchema], directory: directory.path);
    app.isar = db;
    await trackRepository.savePreference(
      TrackPreference(
        syncId: 1,
        username: 'account',
        oAuth: before,
        displayName: 'Name',
        prefs: '{"scoreFormat":"POINT_10"}',
        refreshing: true,
      ),
    );
  });
  tearDown(() async {
    await db.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });

  test('temporary HTTP failures do not look like rejected credentials', () {
    expect(trackerRefreshAcceptedGlitch(200, '{}'), true);
    expect(
      trackerRefreshAcceptedGlitch(400, '{"error":"invalid_grant"}'),
      false,
    );
    for (final status in [429, 500, 502, 503]) {
      expect(
        () => trackerRefreshAcceptedGlitch(status, '{}'),
        throwsStateError,
      );
    }
    expect(
      () => trackerRefreshAcceptedGlitch(
        400,
        '{"error":"temporarily_unavailable"}',
      ),
      throwsStateError,
    );
  });
  test(
    'startup finally cannot overwrite rotated credentials with cached state',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final subscription = container.listen(
        tracksProvider(syncId: 1),
        (_, _) {},
      );
      addTearDown(subscription.close);
      expect(subscription.read()!.oAuth, before);
      final tracker = _Tracker();
      final pending = tracker.getAccessToken();
      tracker.result.complete(
        OAuth(
          accessToken: 'new',
          refreshToken: 'rotated',
          expiresIn: 9999999999999,
        ),
      );
      await pending;
      container.read(tracksProvider(syncId: 1).notifier).setRefreshing(false);
      await dbWriteQueue.run(() {});
      final account = trackRepository.getPreferenceById(1)!;
      expect(jsonDecode(account.oAuth!)['refresh_token'], 'rotated');
      expect(account.refreshing, false);
      expect((await trackRepository.watchAllNotRefreshing().first).length, 1);
      await trackRepository.deletePreference(1);
      container.read(tracksProvider(syncId: 1).notifier).setRefreshing(false);
      await dbWriteQueue.run(() {});
      expect(trackRepository.getPreferenceById(1), null);
    },
  );
  test(
    'concurrent refresh saves rotated token once and keeps account metadata',
    () async {
      final tracker = _Tracker();
      final first = tracker.getAccessToken();
      final second = _Tracker().getAccessToken(bypass: true);
      expect(tracker.calls, 1);
      tracker.result.complete(
        OAuth(
          accessToken: 'new',
          refreshToken: 'rotated',
          expiresIn: 9999999999999,
        ),
      );
      expect(await Future.wait([first, second]), ['new', 'new']);
      final saved = trackRepository.getPreferenceById(1)!;
      expect(jsonDecode(saved.oAuth!)['refresh_token'], 'rotated');
      expect(saved.displayName, 'Name');
      expect(saved.prefs, '{"scoreFormat":"POINT_10"}');
      expect(saved.refreshing, false);
      expect(await _Tracker().getAccessToken(), 'new');
    },
  );
  test(
    'failed refresh keeps credentials and releases the in-flight request',
    () async {
      final tracker = _Tracker();
      final pending = tracker.getAccessToken();
      tracker.result.completeError(const SocketException('offline'));
      await expectLater(pending, throwsA(isA<SocketException>()));
      expect(trackRepository.getPreferenceById(1)!.oAuth, before);
      final retry = _Tracker();
      final again = retry.getAccessToken();
      retry.result.complete(null);
      await expectLater(again, throwsStateError);
      expect(retry.calls, 1);
      expect(trackRepository.getPreferenceById(1)!.oAuth, before);
    },
  );
  test('logout during refresh cannot resurrect an account', () async {
    final tracker = _Tracker();
    final pending = tracker.getAccessToken();
    await trackRepository.deletePreference(1);
    tracker.result.complete(
      OAuth(accessToken: 'new', expiresIn: 9999999999999),
    );
    await expectLater(pending, throwsStateError);
    expect(trackRepository.getPreferenceById(1), null);
  });
}
