import 'dart:convert';

import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/glitch/repositories/track_preference_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/discovery/title_match.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/trackers/base_tracker.dart';
import 'package:mangayomi/utils/log/logger.dart';

/// MangaBaka (https://mangabaka.org/) tracker using the v1 REST API.
/// Authenticates Personal Access Tokens via `x-api-key` (with a fallback
/// to `Authorization: Bearer` for OAuth access tokens during login).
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
  static const _userAgent = 'ToonViewer/0.9.678';
  static const _completedStatuses = {'completed', 'cancelled'};
  static const _validRatingSteps = {1, 5, 10, 20, 25};
  static const _libraryCacheTtl = Duration(seconds: 60);

  static InterceptedClient? _sharedHttp;
  InterceptedClient get http =>
      _sharedHttp ??= MClient.init(reqcopyWith: {'useDartHttpClient': true});

  Future<(bool, String)> login(String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      return (false, 'Token is required');
    }
    try {
      // MangaBaka PATs use `x-api-key`; OAuth access tokens use `Authorization: Bearer`.
      var authHeader = 'x-api-key';
      var response = await _get(
        Uri.parse('$_baseApiUrl/v1/my/profile'),
        _MangaBakaAuth(trimmed, authHeader),
      );
      if (response.statusCode == 401 || response.statusCode == 403) {
        authHeader = 'bearer';
        response = await _get(
          Uri.parse('$_baseApiUrl/v1/my/profile'),
          _MangaBakaAuth(trimmed, authHeader),
        );
      }
      if (response.statusCode != 200) {
        final detail = _errorDetail(response);
        return (
          false,
          detail.isEmpty
              ? 'Login failed (${response.statusCode})'
              : 'Login failed (${response.statusCode}): $detail',
        );
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final body = decoded is Map<String, dynamic> ? decoded : const {};
      final profile = body['data'] as Map<String, dynamic>?;
      final id = profile?['id']?.toString();
      if (id == null || id.isEmpty) {
        return (false, 'Unexpected profile response');
      }
      final displayName =
          _nonEmpty(profile?['nickname']) ??
          _nonEmpty(profile?['preferred_username']) ??
          _nonEmpty(profile?['username']) ??
          id;
      final ratingSteps = _parseRatingSteps(profile?['rating_steps']);
      await trackRepository.savePreference(
        TrackPreference(
          syncId: syncId,
          username: displayName,
          displayName: displayName,
          prefs: jsonEncode({'rating_steps': ratingSteps}),
          oAuth: jsonEncode({
            'access_token': trimmed,
            'auth_header': authHeader,
          }),
        ),
      );
      _invalidateLibraryCache();
      return (true, '');
    } catch (e) {
      AppLogger.log('MangaBaka login failed: $e', logLevel: LogLevel.error);
      return (false, e.toString());
    }
  }

  @override
  Future<bool> checkRefresh() async {
    final auth = _getAuth();
    if (auth == null) return false;
    try {
      final response = await _get(
        Uri.parse('$_baseApiUrl/v1/my/profile'),
        auth,
      );
      if (response.statusCode == 401 || response.statusCode == 403) {
        return false;
      }
      if (response.statusCode != 200) return false;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final body = decoded is Map<String, dynamic> ? decoded : const {};
      final profile = body['data'] as Map<String, dynamic>?;
      if (profile != null) {
        await trackRepository.writeTransaction(() {
          final current = trackRepository.getPreferenceById(syncId);
          if (current == null) return;
          final name =
              _nonEmpty(profile['nickname']) ??
              _nonEmpty(profile['preferred_username']) ??
              _nonEmpty(profile['username']) ??
              current.displayName ??
              current.username;
          current
            ..username = name
            ..displayName = name
            ..prefs = jsonEncode({
              'rating_steps': _parseRatingSteps(profile['rating_steps']),
            });
          trackRepository.putAllPreferencesSync([current]);
        });
      }
      return true;
    } catch (e) {
      AppLogger.log(
        'MangaBaka checkRefresh failed: $e',
        logLevel: LogLevel.error,
      );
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
  (int, int) getScoreValue() {
    final raw = trackRepository.getPreferenceById(syncId)?.prefs;
    var step = 1;
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          step = _parseRatingSteps(decoded['rating_steps']);
        }
      } catch (e) {
        AppLogger.log(
          'MangaBaka: failed to parse rating_steps: $e',
          logLevel: LogLevel.warning,
        );
      }
    }
    return (100, step);
  }

  @override
  String displayScore(int score) => score.toString();

  @override
  Future<List<TrackSearch>> search(String query, bool isManga) async {
    final uri = Uri.parse('$_baseApiUrl/v1/series/search').replace(
      queryParameters: {'q': query, 'limit': '50'},
    );
    final response = await http
        .get(uri, headers: _headers(_getAuth()))
        .timeout(const Duration(seconds: 15));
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

  /// Finds a MangaBaka series matching an AniList entry.
  /// Tries direct AniList source lookup first, then searches by title and
  /// accepts only an exact `source.anilist.id` or exact normalized title match.
  Future<TrackSearch?> findSeriesByAniList({
    int? anilistId,
    required String title,
  }) async =>
      (await resolveSeriesWithHints(anilistId: anilistId, title: title)).series;

  /// Resolves a MangaBaka series along with cross-tracker hints
  /// (`source.anilist.id` and a preferred non-Korean fallback title).
  Future<({TrackSearch? series, int? anilistId, String? altTitle})>
  resolveSeriesWithHints({int? anilistId, required String title}) async {
    final auth = _getAuth();
    if (anilistId != null && anilistId > 0) {
      try {
        final uri = Uri.parse('$_baseApiUrl/v1/source/anilist/$anilistId');
        final res = await http
            .get(uri, headers: _headers(auth))
            .timeout(const Duration(seconds: 10));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(res.bodyBytes));
          if (decoded is Map<String, dynamic>) {
            final data = decoded['data'];
            Map<String, dynamic>? series;
            if (data is Map<String, dynamic>) {
              series = data['series'] is Map<String, dynamic>
                  ? data['series'] as Map<String, dynamic>
                  : (data['Series'] is Map<String, dynamic>
                        ? data['Series'] as Map<String, dynamic>
                        : data);
            } else if (data is List && data.isNotEmpty) {
              final first = data.first;
              if (first is Map<String, dynamic>) {
                series = first['series'] is Map<String, dynamic>
                    ? first['series'] as Map<String, dynamic>
                    : first;
              }
            }
            if (series != null) {
              final matched = _toTrackSearch(series);
              if (matched != null) {
                return (
                  series: matched,
                  anilistId: _sourceAniListId(series) ?? anilistId,
                  altTitle: _altTitleForAniList(series),
                );
              }
            }
          }
        }
      } catch (e) {
        AppLogger.log(
          'MangaBaka: AniList source lookup failed ($anilistId): $e',
          logLevel: LogLevel.warning,
        );
      }
    }

    final query = title.trim();
    if (query.isEmpty) {
      return (series: null, anilistId: null, altTitle: null);
    }

    final uri = Uri.parse('$_baseApiUrl/v1/series/search').replace(
      queryParameters: {'q': query, 'limit': '10'},
    );
    final response = await http
        .get(uri, headers: _headers(auth))
        .timeout(const Duration(seconds: 10));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return (series: null, anilistId: null, altTitle: null);
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      return (series: null, anilistId: null, altTitle: null);
    }
    final list = (decoded['data'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();

    if (anilistId != null && anilistId > 0) {
      for (final raw in list) {
        if (_sourceAniListId(raw) == anilistId) {
          final matched = _toTrackSearch(raw);
          if (matched != null) {
            return (
              series: matched,
              anilistId: anilistId,
              altTitle: _altTitleForAniList(raw),
            );
          }
        }
      }
    }

    final normalized = query.toLowerCase();
    for (final raw in list) {
      if (_matchesExactTitle(raw, normalized)) {
        final matched = _toTrackSearch(raw);
        if (matched != null) {
          return (
            series: matched,
            anilistId: _sourceAniListId(raw),
            altTitle: _altTitleForAniList(raw),
          );
        }
      }
    }
    return (series: null, anilistId: null, altTitle: null);
  }

  String? _altTitleForAniList(Map<String, dynamic> raw) {
    final titles = raw['titles'];
    if (titles is List) {
      final list = titles.whereType<Map<String, dynamic>>();
      for (final lang in const ['en', 'ja-Latn', 'ko-Latn']) {
        final match = list.firstWhere(
          (t) => t['language'] == lang && _nonEmpty(t['title']) != null,
          orElse: () => const {},
        );
        if (match.isNotEmpty) return match['title'].toString().trim();
      }
    }
    final direct = _nonEmpty(raw['title']);
    if (direct != null) return direct;
    return null;
  }

  int? _sourceAniListId(Map<String, dynamic> raw) {
    final source = raw['source'];
    if (source is Map<String, dynamic>) {
      final anilist = source['anilist'];
      if (anilist is Map<String, dynamic>) {
        return _toInt(anilist['id']);
      }
    }
    return null;
  }

  /// Fetches cross-tracker hints (`source.anilist.id` and preferred fallback
  /// title) directly from `/v1/series/{mediaId}` without re-searching by title.
  Future<({int? anilistId, String? altTitle})> fetchHintsById(
    int mediaId,
  ) async {
    final auth = _getAuth();
    final res = await http
        .get(Uri.parse('$_baseApiUrl/v1/series/$mediaId'), headers: _headers(auth))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      return (anilistId: null, altTitle: null);
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map<String, dynamic> ||
        decoded['data'] is! Map<String, dynamic>) {
      return (anilistId: null, altTitle: null);
    }
    final series = decoded['data'] as Map<String, dynamic>;
    return (
      anilistId: _sourceAniListId(series),
      altTitle: _altTitleForAniList(series),
    );
  }

  bool _matchesExactTitle(Map<String, dynamic> raw, String normalizedTarget) {
    final target = normalizeTitle(normalizedTarget);
    if (target.isEmpty) return false;
    final direct = _nonEmpty(raw['title']);
    if (direct != null && normalizeTitle(direct) == target) return true;
    final titles = raw['titles'];
    if (titles is List) {
      for (final t in titles.whereType<Map<String, dynamic>>()) {
        final candidate = _nonEmpty(t['title']);
        if (candidate != null && normalizeTitle(candidate) == target) {
          return true;
        }
      }
    }
    return false;
  }

  @override
  Future<Track?> findLibItem(Track track, bool isManga) async {
    final auth = _requireAuth();
    final mediaId = track.mediaId;
    if (mediaId == null) return null;

    final libRes = await _get(Uri.parse('$_libraryUrl/$mediaId'), auth);
    if (libRes.statusCode == 404) return null;
    if (libRes.statusCode < 200 || libRes.statusCode >= 300) {
      throw StateError(
        'MangaBaka library lookup failed (${libRes.statusCode})',
      );
    }
    final libDecoded = jsonDecode(utf8.decode(libRes.bodyBytes));
    final libBody = libDecoded is Map<String, dynamic>
        ? libDecoded
        : const <String, dynamic>{};
    final entry = libBody['data'] as Map<String, dynamic>?;
    if (entry == null) return null;

    Map<String, dynamic>? series;
    try {
      final seriesRes = await _get(
        Uri.parse('$_baseApiUrl/v1/series/$mediaId'),
        auth,
      );
      if (seriesRes.statusCode == 200) {
        final sBody = jsonDecode(utf8.decode(seriesRes.bodyBytes));
        if (sBody is Map<String, dynamic> &&
            sBody['data'] is Map<String, dynamic>) {
          series = sBody['data'] as Map<String, dynamic>;
        }
      }
    } catch (e) {
      AppLogger.log(
        'MangaBaka: series metadata lookup failed ($mediaId): $e',
        logLevel: LogLevel.warning,
      );
    }

    final progress = _toInt(entry['progress_chapter']);
    final rating = _toDouble(entry['rating'])?.round();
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
    final auth = _requireAuth();
    final mediaId = track.mediaId;
    if (mediaId == null) {
      throw StateError('MangaBaka mediaId is missing');
    }

    final isNew = track.libraryId == null;
    final uri = Uri.parse('$_libraryUrl/$mediaId');
    final payload = <String, dynamic>{
      'state': _toApiStatus(track.status),
      'progress_chapter': track.lastChapterRead ?? 0,
      if ((track.score ?? 0) > 0) 'rating': track.score!.clamp(0, 100),
      if ((track.startedReadingDate ?? 0) > 0)
        'start_date': _formatIsoDate(track.startedReadingDate!),
      if ((track.finishedReadingDate ?? 0) > 0)
        'finish_date': _formatIsoDate(track.finishedReadingDate!),
    };

    final body = jsonEncode(payload);
    final response =
        (isNew
                ? http.post(uri, headers: _headers(auth), body: body)
                : http.put(uri, headers: _headers(auth), body: body))
            .timeout(const Duration(seconds: 15));
    final firstRes = await response;

    // If an entry already existed remotely, retry as PUT on 409;
    // if it was removed remotely, retry as POST on 404.
    Response finalRes = firstRes;
    if (isNew && firstRes.statusCode == 409) {
      finalRes = await http
          .put(uri, headers: _headers(auth), body: body)
          .timeout(const Duration(seconds: 15));
    } else if (!isNew && firstRes.statusCode == 404) {
      finalRes = await http
          .post(uri, headers: _headers(auth), body: body)
          .timeout(const Duration(seconds: 15));
    }

    if (finalRes.statusCode < 200 || finalRes.statusCode >= 300) {
      throw StateError('MangaBaka update failed (${finalRes.statusCode})');
    }
    track.libraryId = mediaId;
    track.syncId = syncId;
    track.trackingUrl ??= '$_baseUrl/$mediaId';
    _invalidateLibraryCache();
    return track;
  }

  @override
  Future<List<TrackSearch>> fetchGeneralData({
    bool isManga = true,
    String rankingType = '',
  }) async {
    final sortBy = rankingType.isEmpty ? 'popularity_asc' : rankingType;
    final uri = Uri.parse('$_baseApiUrl/v1/series/search').replace(
      queryParameters: {'sort_by': sortBy, 'limit': '30'},
    );
    final response = await http
        .get(uri, headers: _headers(_getAuth()))
        .timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        'MangaBaka general fetch failed (${response.statusCode})',
      );
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) return const [];
    final list = decoded['data'] as List<dynamic>? ?? const [];
    return [
      for (final raw in list)
        if (raw is Map<String, dynamic>)
          if (_toTrackSearch(raw) case final item?) item,
    ];
  }

  static Future<List<TrackSearch>>? _inFlightLibrary;
  static String? _inFlightLibraryToken;
  static List<TrackSearch>? _cachedLibrary;
  static String? _cachedLibraryToken;
  static DateTime? _cachedLibraryAt;

  static void _invalidateLibraryCache() {
    _cachedLibrary = null;
    _cachedLibraryToken = null;
    _cachedLibraryAt = null;
  }

  @override
  Future<List<TrackSearch>> fetchUserData({bool isManga = true}) async {
    final all = await _fetchAllLibrary();
    return all
        .where(
          (item) =>
              item.status == TrackStatus.reading.name ||
              item.status == TrackStatus.reReading.name,
        )
        .toList();
  }

  Future<List<TrackSearch>> fetchPlanningData({bool isManga = true}) async {
    final all = await _fetchAllLibrary();
    return all
        .where((item) => item.status == TrackStatus.planToRead.name)
        .toList();
  }

  Future<List<TrackSearch>> _fetchAllLibrary() {
    final auth = _requireAuth();
    final cached = _cachedLibrary;
    final cachedAt = _cachedLibraryAt;
    if (cached != null &&
        cachedAt != null &&
        _cachedLibraryToken == auth.token &&
        DateTime.now().difference(cachedAt) < _libraryCacheTtl) {
      return Future.value(cached);
    }
    final existing = _inFlightLibrary;
    if (existing != null && _inFlightLibraryToken == auth.token) {
      return existing;
    }
    final future = _fetchAllLibraryUncached(auth).then((items) {
      _cachedLibrary = items;
      _cachedLibraryToken = auth.token;
      _cachedLibraryAt = DateTime.now();
      return items;
    });
    _inFlightLibrary = future;
    _inFlightLibraryToken = auth.token;
    return future.whenComplete(() {
      if (identical(_inFlightLibrary, future)) {
        _inFlightLibrary = null;
        _inFlightLibraryToken = null;
      }
    });
  }

  Future<List<TrackSearch>> _fetchAllLibraryUncached(
    _MangaBakaAuth auth,
  ) async {
    const pageSize = 50;
    const maxPages = 20;
    final list = <dynamic>[];
    for (var page = 1; page <= maxPages; page++) {
      final uri = Uri.parse(_libraryUrl).replace(
        queryParameters: {'limit': '$pageSize', 'page': '$page'},
      );
      final response = await _get(uri, auth);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (page == 1) {
          throw StateError(
            'MangaBaka library fetch failed (${response.statusCode})',
          );
        }
        break;
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) break;
      final pageItems = decoded['data'] as List<dynamic>? ?? const [];
      if (pageItems.isEmpty) break;
      list.addAll(pageItems);
      if (pageItems.length < pageSize) break;
    }
    final entries = <(int, Map<String, dynamic>, Map<String, dynamic>?)>[];
    for (final raw in list) {
      if (raw is! Map<String, dynamic>) continue;
      final nested = raw['Series'] is Map<String, dynamic>
          ? raw['Series'] as Map<String, dynamic>
          : (raw['series'] is Map<String, dynamic>
                ? raw['series'] as Map<String, dynamic>
                : null);
      final id = _toInt(raw['series_id'] ?? nested?['id'] ?? raw['id']);
      if (id == null) continue;
      entries.add((id, raw, nested));
    }

    // MangaBaka /v1/my/library may omit embedded series metadata; fetch details in small batches.
    final fetchedSeries = <int, Map<String, dynamic>>{};
    final missingIds = [
      for (final (id, _, nested) in entries)
        if (nested == null || _nonEmpty(nested['title']) == null) id,
    ];
    for (var i = 0; i < missingIds.length; i += 8) {
      final batch = missingIds.skip(i).take(8);
      await Future.wait(
        batch.map((id) async {
          try {
            final sRes = await _get(
              Uri.parse('$_baseApiUrl/v1/series/$id'),
              auth,
            );
            if (sRes.statusCode == 200) {
              final sBody = jsonDecode(utf8.decode(sRes.bodyBytes));
              if (sBody is Map<String, dynamic> &&
                  sBody['data'] is Map<String, dynamic>) {
                fetchedSeries[id] = sBody['data'] as Map<String, dynamic>;
              }
            }
          } catch (e) {
            AppLogger.log(
              'MangaBaka: batch series lookup failed ($id): $e',
              logLevel: LogLevel.warning,
            );
          }
        }),
      );
    }

    final sortable = <(TrackSearch, int, int)>[];
    for (final (id, raw, nested) in entries) {
      final series = fetchedSeries[id] ?? nested ?? raw;
      final item = _toTrackSearch({...series, 'id': id});
      if (item == null) continue;
      final userRating = _toDouble(raw['rating']);
      item
        ..libraryId = id
        ..status = _fromApiStatus(raw['state']?.toString()).name
        ..score = (userRating != null && userRating > 0)
            ? userRating
            : item.score
        ..lastChapterRead = _toInt(raw['progress_chapter']) ?? 0
        ..startedReadingDate = _parseIsoDate(raw['start_date']?.toString())
        ..finishedReadingDate = _parseIsoDate(raw['finish_date']?.toString());
      sortable.add((item, _entryUpdatedAt(raw), sortable.length));
    }
    sortable.sort((a, b) {
      final cmp = b.$2.compareTo(a.$2);
      return cmp != 0 ? cmp : a.$3.compareTo(b.$3);
    });
    return [for (final (item, _, _) in sortable) item];
  }

  TrackSearch? _toTrackSearch(Map<String, dynamic> item) {
    final id = _toInt(item['id']);
    if (id == null) return null;
    final coverMap = item['cover'] as Map<String, dynamic>?;
    final coverUrl =
        _nonEmpty((coverMap?['x250'] as Map<String, dynamic>?)?['x1']) ??
        _nonEmpty((coverMap?['x250'] as Map<String, dynamic>?)?['x2']) ??
        _nonEmpty((coverMap?['x350'] as Map<String, dynamic>?)?['x1']) ??
        _nonEmpty((coverMap?['x150'] as Map<String, dynamic>?)?['x1']) ??
        _nonEmpty((coverMap?['raw'] as Map<String, dynamic>?)?['url']) ??
        '';
    final published = item['published'] as Map<String, dynamic>?;
    final rating = _toDouble(item['rating']);
    final type = item['type']?.toString() ?? '';
    return TrackSearch(
      mediaId: id,
      syncId: syncId,
      title: _bestTitle(item),
      summary: _bestDescriptionStatic(item),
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

  /// Picks the best display title (`ko` primary → `ko` any → default `title`
  /// → prioritised fallback languages → `ID: <id>`).
  static String bestTitleForTest(Map<String, dynamic> item) => _bestTitleStatic(item);

  /// Picks the Korean description if MangaBaka returns a localized
  /// `descriptions` list; otherwise falls back to `item['description']`.
  static String bestDescriptionForTest(Map<String, dynamic> item) =>
      _bestDescriptionStatic(item);

  static String _bestDescriptionStatic(Map<String, dynamic> item) {
    final descriptions = item['descriptions'];
    if (descriptions is List) {
      for (final d in descriptions.whereType<Map<String, dynamic>>()) {
        if (d['language'] == 'ko') {
          final text = _nonEmptyStatic(d['description'] ?? d['text']);
          if (text != null) return text;
        }
      }
    } else if (descriptions is Map) {
      final ko = _nonEmptyStatic(descriptions['ko']);
      if (ko != null) return ko;
    }
    return _nonEmptyStatic(item['description']) ?? '';
  }

  /// Parses MangaBaka `rating_steps` to a supported step (defaults to 1).
  static int parseRatingStepsForTest(Object? raw) => _parseRatingStepsStatic(raw);

  /// Returns final chapter count only for completed/cancelled series.
  static int totalChaptersForTest(Map<String, dynamic> item) =>
      _totalChaptersStatic(item);

  String _bestTitle(Map<String, dynamic> item) => _bestTitleStatic(item);

  static String _bestTitleStatic(Map<String, dynamic> item) {
    final titles = item['titles'];
    if (titles is List) {
      final list = titles.whereType<Map<String, dynamic>>();
      final koPrimary = list.firstWhere(
        (t) =>
            t['language'] == 'ko' &&
            t['is_primary'] == true &&
            _nonEmptyStatic(t['title']) != null,
        orElse: () => const {},
      );
      if (koPrimary.isNotEmpty) return koPrimary['title'].toString().trim();

      final koAny = list.firstWhere(
        (t) => t['language'] == 'ko' && _nonEmptyStatic(t['title']) != null,
        orElse: () => const {},
      );
      if (koAny.isNotEmpty) return koAny['title'].toString().trim();
    }

    final direct = _nonEmptyStatic(item['title']);
    if (direct != null) return direct;

    if (titles is List) {
      const priorities = [
        'en',
        'ja-Latn',
        'ja',
        'ko-Latn',
        'zh-Latn',
        'zh',
      ];
      for (final lang in priorities) {
        final match = titles
            .whereType<Map<String, dynamic>>()
            .firstWhere(
              (t) =>
                  t['language'] == lang &&
                  _nonEmptyStatic(t['title']) != null,
              orElse: () => const {},
            );
        if (match.isNotEmpty) return match['title'].toString().trim();
      }
      for (final t in titles.whereType<Map<String, dynamic>>()) {
        final text = _nonEmptyStatic(t['title']);
        if (text != null) return text;
      }
    }
    return 'ID: ${item['id']}';
  }

  // Matches Mihon: only treat total_chapters as final for completed/cancelled works
  // so ongoing series aren't prematurely marked completed.
  int _totalChapters(Map<String, dynamic> item) => _totalChaptersStatic(item);

  static int _totalChaptersStatic(Map<String, dynamic> item) {
    final status = item['status']?.toString().toLowerCase();
    if (!_completedStatuses.contains(status)) return 0;
    return _toIntStatic(item['total_chapters']) ?? 0;
  }

  int _parseRatingSteps(Object? raw) => _parseRatingStepsStatic(raw);

  static int _parseRatingStepsStatic(Object? raw) {
    final parsed = _toIntStatic(raw);
    return _validRatingSteps.contains(parsed) ? parsed! : 1;
  }

  int? _toInt(Object? raw) => _toIntStatic(raw);

  static int? _toIntStatic(Object? raw) {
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

  int _entryUpdatedAt(Map<String, dynamic> raw) {
    for (final key in const [
      'updated_at',
      'last_read_at',
      'last_updated_at',
      'modified_at',
      'created_at',
    ]) {
      final ts = _parseIsoTimestamp(raw[key]);
      if (ts > 0) return ts;
    }
    return _parseIsoDate(raw['start_date']?.toString());
  }

  int _parseIsoTimestamp(Object? value) {
    if (value is num) {
      return value > 1000000000000 ? value.toInt() : (value * 1000).toInt();
    }
    if (value is String && value.trim().isNotEmpty) {
      return DateTime.tryParse(value.trim())?.millisecondsSinceEpoch ?? 0;
    }
    return 0;
  }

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

  String? _nonEmpty(Object? value) => _nonEmptyStatic(value);

  static String? _nonEmptyStatic(Object? value) {
    if (value is! String || value.trim().isEmpty) return null;
    return value.trim();
  }

  String _errorDetail(Response response) {
    try {
      final text = utf8.decode(response.bodyBytes).trim();
      if (text.isEmpty) return '';
      final decoded = jsonDecode(text);
      if (decoded is Map) {
        final msg = decoded['message'] ?? decoded['error'] ?? decoded['detail'];
        if (msg != null && '$msg'.trim().isNotEmpty) return '$msg'.trim();
      }
      return text.length > 120 ? '${text.substring(0, 120)}…' : text;
    } catch (_) {
      return '';
    }
  }

  _MangaBakaAuth? _getAuth() {
    final raw = trackRepository.getPreferenceById(syncId)?.oAuth;
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final token = _nonEmpty(decoded['access_token']);
      if (token == null) return null;
      final header = decoded['auth_header'] == 'bearer'
          ? 'bearer'
          : 'x-api-key';
      return _MangaBakaAuth(token, header);
    } catch (_) {
      return null;
    }
  }

  _MangaBakaAuth _requireAuth() {
    final auth = _getAuth();
    if (auth == null) {
      throw StateError('MangaBaka account is not logged in');
    }
    return auth;
  }

  Map<String, String> _headers(_MangaBakaAuth? auth) => {
    'Content-Type': 'application/json',
    'User-Agent': _userAgent,
    if (auth != null && auth.header == 'bearer')
      'Authorization': 'Bearer ${auth.token}',
    if (auth != null && auth.header != 'bearer') 'x-api-key': auth.token,
  };

  Future<Response> _get(Uri uri, _MangaBakaAuth auth) =>
      http.get(uri, headers: _headers(auth)).timeout(const Duration(seconds: 15));
}

class _MangaBakaAuth {
  const _MangaBakaAuth(this.token, this.header);
  final String token;
  final String header;
}
