import 'dart:convert';

import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/glitch/repositories/track_preference_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/trackers/base_tracker.dart';
import 'package:mangayomi/utils/log/logger.dart';

/// MangaBaka (https://mangabaka.org/) tracker using the v1 REST API and
/// a Personal Access Token (PAT) generated in account settings.
/// Supports manga, manhwa, manhua, and light novels / web novels.
class MangaBakaTracker implements BaseTracker {
  MangaBakaTracker({
    required this.syncId,
    required this.itemType,
    required this.widgetRef,
  });

  final int syncId;
  final ItemType? itemType;
  final dynamic widgetRef;

  static const _baseUrl = 'https://mangabaka.org';
  static const _baseApiUrl = 'https://api.mangabaka.org';
  static const _libraryUrl = '$_baseApiUrl/v1/my/library';

  static InterceptedClient? _sharedHttp;
  InterceptedClient get http =>
      _sharedHttp ??= MClient.init(reqcopyWith: {'useDartHttpClient': true});

  Future<(bool, String)> login(String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      return (false, 'Token is required');
    }
    try {
      final response = await _get(
        Uri.parse('$_baseApiUrl/v1/my/profile'),
        trimmed,
      );
      if (response.statusCode == 401 || response.statusCode == 403) {
        return (false, 'Invalid token (${response.statusCode})');
      }
      if (response.statusCode != 200) {
        return (false, 'Login failed (${response.statusCode})');
      }
      final body =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final profile = body['data'] as Map<String, dynamic>?;
      final id = profile?['id']?.toString();
      if (id == null || id.isEmpty) {
        return (false, 'Unexpected profile response');
      }
      final displayName =
          _nonEmpty(profile?['nickname']) ??
          _nonEmpty(profile?['preferred_username']) ??
          id;
      await trackRepository.savePreference(
        TrackPreference(
          syncId: syncId,
          username: id,
          displayName: displayName,
          prefs: '',
          oAuth: jsonEncode({'access_token': trimmed}),
        ),
      );
      return (true, '');
    } catch (e) {
      AppLogger.log('MangaBaka login failed: $e', logLevel: LogLevel.error);
      return (false, e.toString());
    }
  }

  @override
  Future<bool> checkRefresh() async {
    final token = _getAccessToken();
    if (token == null) return false;
    try {
      final response = await _get(
        Uri.parse('$_baseApiUrl/v1/my/profile'),
        token,
      );
      if (response.statusCode == 401 || response.statusCode == 403) {
        return false;
      }
      return response.statusCode == 200;
    } catch (e) {
      AppLogger.log('MangaBaka checkRefresh failed: $e', logLevel: LogLevel.error);
      return false;
    } finally {
      await setTrackerRefreshingGlitch(syncId, false);
    }
  }

  @override
  List<TrackStatus> statusList(bool isManga) => const [
    TrackStatus.reading,
    TrackStatus.completed,
    TrackStatus.onHold,
    TrackStatus.dropped,
    TrackStatus.planToRead,
    TrackStatus.reReading,
  ];

  @override
  (int, int) getScoreValue() => (100, 1);

  @override
  String displayScore(int score) => score.toString();

  @override
  Future<List<TrackSearch>> search(String query, bool isManga) async {
    final uri = Uri.parse('$_baseApiUrl/v1/series/search').replace(
      queryParameters: {'q': query, 'limit': '50'},
    );
    final response = await http.get(uri, headers: _headers(_getAccessToken()));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('MangaBaka search failed (${response.statusCode})');
    }
    final decoded =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final list = decoded['data'] as List<dynamic>? ?? const [];
    return [
      for (final raw in list)
        if (raw is Map<String, dynamic>)
          if (_toTrackSearch(raw) case final item?) item,
    ];
  }

  @override
  Future<Track?> findLibItem(Track track, bool isManga) async {
    final token = _requireAccessToken();
    final mediaId = track.mediaId;
    if (mediaId == null) return null;

    final libRes = await _get(Uri.parse('$_libraryUrl/$mediaId'), token);
    if (libRes.statusCode == 404) return null;
    if (libRes.statusCode < 200 || libRes.statusCode >= 300) {
      throw StateError('MangaBaka library lookup failed (${libRes.statusCode})');
    }
    final libBody =
        jsonDecode(utf8.decode(libRes.bodyBytes)) as Map<String, dynamic>;
    final entry = libBody['data'] as Map<String, dynamic>?;
    if (entry == null) return null;

    Map<String, dynamic>? series;
    try {
      final seriesRes = await _get(
        Uri.parse('$_baseApiUrl/v1/series/$mediaId'),
        token,
      );
      if (seriesRes.statusCode == 200) {
        final sBody =
            jsonDecode(utf8.decode(seriesRes.bodyBytes)) as Map<String, dynamic>;
        series = sBody['data'] as Map<String, dynamic>?;
      }
    } catch (_) {}

    final progress = _toInt(entry['progress_chapter']);
    final rating = _toInt(entry['rating']);
    return track
      ..mediaId = mediaId
      ..libraryId = mediaId
      ..syncId = syncId
      ..trackingUrl = _seriesUrl(mediaId, series)
      ..title = series != null ? _bestTitle(series) : track.title
      ..totalChapter = series != null
          ? _totalChapters(series)
          : (track.totalChapter ?? 0)
      ..status = _fromApiStatus(entry['state']?.toString())
      ..score = rating ?? 0
      ..lastChapterRead = progress ?? 0
      ..startedReadingDate = _parseIsoDate(entry['start_date']?.toString())
      ..finishedReadingDate = _parseIsoDate(entry['finish_date']?.toString());
  }

  @override
  Future<Track> update(Track track, bool isManga) async {
    final token = _requireAccessToken();
    final mediaId = track.mediaId;
    if (mediaId == null) {
      throw StateError('MangaBaka mediaId is missing');
    }

    final isNew = track.libraryId == null;
    final uri = Uri.parse('$_libraryUrl/$mediaId');
    final payload = <String, dynamic>{
      'state': _toApiStatus(track.status),
      if ((track.lastChapterRead ?? 0) > 0)
        'progress_chapter': track.lastChapterRead,
      if ((track.score ?? 0) > 0) 'rating': track.score!.clamp(0, 100),
      if ((track.startedReadingDate ?? 0) > 0)
        'start_date': _formatIsoDate(track.startedReadingDate!),
      if ((track.finishedReadingDate ?? 0) > 0)
        'finish_date': _formatIsoDate(track.finishedReadingDate!),
    };

    final body = jsonEncode(payload);
    final response = isNew
        ? await http.post(uri, headers: _headers(token), body: body)
        : await http.put(uri, headers: _headers(token), body: body);

    // If an entry already existed remotely, retry as PUT on 409;
    // if it was removed remotely, retry as POST on 404.
    Response finalRes = response;
    if (isNew && response.statusCode == 409) {
      finalRes = await http.put(uri, headers: _headers(token), body: body);
    } else if (!isNew && response.statusCode == 404) {
      finalRes = await http.post(uri, headers: _headers(token), body: body);
    }

    if (finalRes.statusCode < 200 || finalRes.statusCode >= 300) {
      throw StateError('MangaBaka update failed (${finalRes.statusCode})');
    }
    track.libraryId = mediaId;
    track.syncId = syncId;
    track.trackingUrl ??= '$_baseUrl/$mediaId';
    return track;
  }

  @override
  Future<List<TrackSearch>> fetchGeneralData({
    bool isManga = true,
    String rankingType = '',
  }) async {
    return const [];
  }

  @override
  Future<List<TrackSearch>> fetchUserData({bool isManga = true}) async {
    final token = _requireAccessToken();
    final uri = Uri.parse(_libraryUrl).replace(
      queryParameters: {'limit': '50'},
    );
    final response = await _get(uri, token);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('MangaBaka library fetch failed (${response.statusCode})');
    }
    final decoded =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final list = decoded['data'] as List<dynamic>? ?? const [];
    final results = <TrackSearch>[];
    for (final raw in list) {
      if (raw is! Map<String, dynamic>) continue;
      final series = raw['series'] is Map<String, dynamic>
          ? raw['series'] as Map<String, dynamic>
          : raw;
      final idRaw = series['id'] ?? raw['series_id'];
      final id = idRaw is num ? idRaw.toInt() : int.tryParse('$idRaw');
      if (id == null) continue;
      final item = _toTrackSearch({...series, 'id': id});
      if (item == null) continue;
      final userRating = _toDouble(raw['rating']);
      item
        ..libraryId = id
        ..status = _fromApiStatus(raw['state']?.toString()).name
        ..score = userRating ?? item.score
        ..lastChapterRead = _toInt(raw['progress_chapter']) ?? 0
        ..startedReadingDate = _parseIsoDate(raw['start_date']?.toString())
        ..finishedReadingDate = _parseIsoDate(raw['finish_date']?.toString());
      results.add(item);
    }
    return results;
  }

  TrackSearch? _toTrackSearch(Map<String, dynamic> item) {
    final id = _toInt(item['id']);
    if (id == null) return null;
    final coverMap = item['cover'] as Map<String, dynamic>?;
    final coverUrl =
        _nonEmpty((coverMap?['x250'] as Map<String, dynamic>?)?['x1']) ??
        _nonEmpty((coverMap?['raw'] as Map<String, dynamic>?)?['url']) ??
        '';
    final published = item['published'] as Map<String, dynamic>?;
    final rating = _toDouble(item['rating']);
    final type = item['type']?.toString() ?? '';
    return TrackSearch(
      mediaId: id,
      syncId: syncId,
      title: _bestTitle(item),
      summary: item['description']?.toString().trim() ?? '',
      coverUrl: coverUrl,
      trackingUrl: _seriesUrl(id, item),
      startDate: published?['start_date']?.toString() ?? '',
      publishingStatus: item['status']?.toString() ?? '',
      publishingType: type.isEmpty
          ? ''
          : '${type[0].toUpperCase()}${type.substring(1)}',
      score: rating,
      totalChapter: _totalChapters(item),
    );
  }

  String _seriesUrl(int id, Map<String, dynamic>? series) {
    final canonical = _nonEmpty(series?['canonical_url']);
    return canonical ?? '$_baseUrl/$id';
  }

  String _bestTitle(Map<String, dynamic> item) {
    final direct = _nonEmpty(item['title']);
    if (direct != null) return direct;
    final titles = item['titles'];
    if (titles is List) {
      const priorities = [
        'en',
        'ja-Latn',
        'ja',
        'ko-Latn',
        'ko',
        'zh-Latn',
        'zh',
      ];
      for (final lang in priorities) {
        final match = titles
            .whereType<Map<String, dynamic>>()
            .firstWhere(
              (t) => t['language'] == lang && _nonEmpty(t['title']) != null,
              orElse: () => const {},
            );
        if (match.isNotEmpty) return match['title'].toString().trim();
      }
      for (final t in titles.whereType<Map<String, dynamic>>()) {
        final text = _nonEmpty(t['title']);
        if (text != null) return text;
      }
    }
    return 'ID: ${item['id']}';
  }

  int _totalChapters(Map<String, dynamic> item) =>
      _toInt(item['total_chapters']) ?? 0;

  int? _toInt(Object? raw) {
    if (raw is num) return raw.toInt();
    if (raw is String) return double.tryParse(raw)?.toInt();
    return null;
  }

  double? _toDouble(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw);
    return null;
  }

  String _toApiStatus(TrackStatus status) => switch (status) {
    TrackStatus.reading => 'reading',
    TrackStatus.completed => 'completed',
    TrackStatus.onHold => 'paused',
    TrackStatus.dropped => 'dropped',
    TrackStatus.planToRead => 'plan_to_read',
    TrackStatus.reReading => 'rereading',
    TrackStatus.watching => 'reading',
    TrackStatus.planToWatch => 'plan_to_read',
    TrackStatus.reWatching => 'rereading',
  };

  TrackStatus _fromApiStatus(String? status) => switch (status) {
    'reading' => TrackStatus.reading,
    'completed' => TrackStatus.completed,
    'paused' => TrackStatus.onHold,
    'dropped' => TrackStatus.dropped,
    'rereading' => TrackStatus.reReading,
    'plan_to_read' || 'considering' => TrackStatus.planToRead,
    _ => TrackStatus.planToRead,
  };

  int _parseIsoDate(String? iso) {
    if (iso == null || iso.isEmpty) return 0;
    final datePart = iso.split('T').first;
    final parsed = DateTime.tryParse(datePart);
    if (parsed == null) return 0;
    return DateTime(parsed.year, parsed.month, parsed.day).millisecondsSinceEpoch;
  }

  String _formatIsoDate(int millis) {
    final date = DateTime.fromMillisecondsSinceEpoch(millis);
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '${date.year}-$m-$d';
  }

  String? _nonEmpty(Object? value) {
    if (value is! String || value.trim().isEmpty) return null;
    return value.trim();
  }

  String? _getAccessToken() {
    final raw = trackRepository.getPreferenceById(syncId)?.oAuth;
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return _nonEmpty(decoded['access_token']);
    } catch (_) {
      return null;
    }
  }

  String _requireAccessToken() {
    final token = _getAccessToken();
    if (token == null) {
      throw StateError('MangaBaka account is not logged in');
    }
    return token;
  }

  Map<String, String> _headers(String? token) => {
    'Content-Type': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<Response> _get(Uri uri, String token) =>
      http.get(uri, headers: _headers(token));
}
