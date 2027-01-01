import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:mangayomi/models/oauth.dart';
import 'package:mangayomi/repositories/track_repository.dart';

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

mixin ExpiringOAuthTracker {
  int get syncId;
  @protected
  Future<OAuth?> refreshOAuth(OAuth expired);

  @protected
  OAuth buildExpiringOAuth(Map<String, dynamic> json, String clientId) {
    return OAuth.fromJson(json)
      ..expiresIn = DateTime.now()
          .add(Duration(seconds: json['expires_in']))
          .millisecondsSinceEpoch
      ..clientId = clientId;
  }

  static final _pending = <int, Future<String>>{};

  Future<String> getAccessToken({bool bypass = false}) =>
      _pending[syncId] ??= _refreshGlitch().whenComplete(() {
        _pending.remove(syncId);
      });

  Future<String> _refreshGlitch() async {
    final before = trackRepository.getPreferenceById(syncId)?.oAuth;
    if (before == null) throw StateError('Tracker account is not logged in');
    final old = OAuth.fromJson(jsonDecode(before) as Map<String, dynamic>);
    if (DateTime.now().millisecondsSinceEpoch < (old.expiresIn ?? 0)) {
      return old.accessToken!;
    }
    final refreshed = await refreshOAuth(old);
    if (refreshed == null) throw StateError('Tracker token was rejected');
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
    return refreshed.accessToken!;
  }
}
