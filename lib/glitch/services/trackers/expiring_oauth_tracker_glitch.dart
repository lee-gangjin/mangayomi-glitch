import 'dart:convert';

import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:mangayomi/models/oauth.dart';
import 'package:mangayomi/providers/track_providers.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/trackers/expiring_oauth_tracker.dart';
import 'package:mangayomi/utils/localized_message.dart';

bool trackerRefreshAcceptedGlitch(int status, String body) {
  if (status == 200) return true;
  if (status == 400 || status == 401) {
    try {
      final error = jsonDecode(body);
      if (error is Map &&
          const {'invalid_grant', 'invalid_client'}.contains(error['error'])) {
        return false;
      }
    } on FormatException {
      // Non-JSON error body from gateway/proxy: treat as transient failure.
    }
  }
  throw StateError('Tracker token refresh failed ($status)');
}

mixin ExpiringOAuthTrackerGlitch on ExpiringOAuthTracker {
  static final _pending = <String, Future<String>>{};
  static final _refreshing = <String>{};

  @override
  Future<String> getAccessToken({bool bypass = false}) async {
    final before = trackRepository.getPreferenceById(syncId)?.oAuth;
    if (before == null) {
      throw StateError('Tracker account is not logged in');
    }
    final key = '$syncId:$before';
    final existing = _pending[key];
    if (existing != null && (!bypass || _refreshing.contains(key))) {
      return existing;
    }
    final old = OAuth.fromJson(jsonDecode(before) as Map<String, dynamic>);
    const expiryBufferMs = 30000;
    final needsRefresh =
        bypass ||
        old.accessToken?.isNotEmpty != true ||
        DateTime.now().millisecondsSinceEpoch >=
            (old.expiresIn ?? 0) - expiryBufferMs;
    if (!needsRefresh) return old.accessToken!;
    _refreshing.add(key);
    final future = _refreshGlitch(before, old).whenComplete(() {
      _refreshing.remove(key);
      _pending.remove(key);
    });
    _pending[key] = future;
    return future;
  }

  Future<String> _refreshGlitch(String before, OAuth old) async {
    final refreshed = await refreshOAuth(old);
    if (refreshed == null) {
      if (widgetRef != null) {
        await widgetRef.read(tracksProvider(syncId: syncId).notifier).logout();
        botToast(
          localizedMessage((l10n) => l10n.tracker_token_expired(trackerName)),
        );
      }
      throw StateError('Tracker token was rejected');
    }
    if (refreshed.accessToken?.isNotEmpty != true ||
        refreshed.expiresIn == null) {
      throw StateError('Invalid tracker token response');
    }
    refreshed.refreshToken ??= old.refreshToken;
    await trackRepository.writeTransaction(() {
      final current = trackRepository.getPreferenceById(syncId);
      if (current == null || current.oAuth != before) {
        throw StateError('Tracker account changed during refresh');
      }
      current
        ..oAuth = jsonEncode(refreshed.toJson())
        ..refreshing = false;
      trackRepository.putAllPreferencesSync([current]);
    });
    if (widgetRef != null) {
      widgetRef.invalidate(tracksProvider(syncId: syncId));
    }
    return refreshed.accessToken!;
  }
}
