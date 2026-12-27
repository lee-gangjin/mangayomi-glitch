import 'dart:convert';
import 'dart:io';

import 'package:flutter_qjs/quickjs/ffi.dart';
import 'package:mangayomi/services/external_browser.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/models/oauth.dart';
import 'package:mangayomi/providers/track_providers.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/http/m_client.dart';

import 'base_tracker.dart';
import 'tracker_account.dart';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mangayomi/utils/error_toast.dart';
part 'simkl.g.dart';

/// Which Simkl library a mangayomi library maps to.
///
/// Simkl keeps anime apart from tv, with their own endpoints. Asking the tv
/// ones for an anime is why tracked entries landed under TV Shows (#922):
/// searching `/search/tv` for "frieren" returns nothing, while
/// `/search/anime` returns the series.
///
/// Manga stays mapped onto movies, which is what it already did. Simkl has no
/// manga library and changing that is a separate question.
String simklMediaType(bool isManga) => isManga ? "movies" : "anime";

/// The same choice where Simkl uses the singular: a search path and a public
/// URL.
String simklSearchType(bool isManga) => isManga ? "tv" : "anime";

@riverpod
class Simkl extends _$Simkl implements BaseTracker {
  final http = MClient.init(reqcopyWith: {'useDartHttpClient': true});
  static const _baseOAuthUrl = 'https://simkl.com/oauth';
  static const _baseApiUrl = 'https://api.simkl.com';
  static final _isDesktop = (Platform.isWindows || Platform.isLinux);
  static final _redirectUri = _isDesktop
      ? 'http://localhost:43824'
      : 'mangayomi://';
  static const _clientId =
      '1e0a52930b1bdface4e30c1a94a44641475f3c80b69a5ea939562153fccffb68';
  static const _clientSecret =
      'aed1dc0fa8b9906c493b87c513b430fde75ea5cdad0087e8d129fbc5d36f9be0';

  String getFallbackClientId(String usedId) {
    return _clientId;
  }

  @override
  void build({
    required int syncId,
    required ItemType? itemType,
    required dynamic widgetRef,
  }) {}

  Future<bool?> login() async {
    final callbackUrlScheme = _isDesktop
        ? 'http://localhost:43824'
        : 'mangayomi';
    final loginUrl = _authUrl();

    try {
      final uri = await ExternalBrowser.openOAuth(
        "$loginUrl&redirect_uri=$_redirectUri",
        port: 43824,
        callbackUrlScheme: callbackUrlScheme,
      );
      final code = uri?.queryParameters['code'];
      if (code == null) return null;

      final oAuthData = await _getOAuth(code);
      final oAuth = _buildOAuth(oAuthData, _clientId);
      final username = await _getUserName(oAuth.accessToken!);
      _saveOAuth(username, oAuth);

      return true;
    } catch (error, stackTrace) {
      recordError(error, stack: stackTrace, source: 'simkl');
      return false;
    }
  }

  @override
  Future<List<TrackSearch>> fetchGeneralData({
    bool isManga = true,
    String rankingType = "trending",
  }) async {
    /// isManga <> isMovie
    // Simkl keeps anime apart from tv, with its own endpoints. Asking the tv
    // ones for an anime is why entries landed under TV Shows (#922).
    final type = simklMediaType(isManga);
    final accessToken = await _getAccessToken();
    final url = Uri.parse('$_baseApiUrl/$type/$rankingType').replace(
      queryParameters: {
        'extended': 'overview',
        if (rankingType == "airing") 'date': 'today',
        if (rankingType == "airing") 'sort': 'rank',
        if (rankingType == "best") 'filter': 'all',
        if (rankingType == "best") 'type': 'series',
        'client_id': _clientId,
        'limit': '15',
      },
    );
    final result = await _makeGetRequest(url, accessToken);
    if (result.statusCode < 200 || result.statusCode >= 300) return [];
    final decoded = jsonDecode(utf8.decode(result.bodyBytes));
    final data = decoded is List ? decoded : null;
    return data?.map((e) {
          return TrackSearch(
            mediaId: e['ids']?['simkl_id'] ?? e['ids']?['simkl'],
            summary: e['overview'] ?? 'No summary available.',
            totalChapter: 0,
            coverUrl: e['fanart'] != null
                ? 'https://wsrv.nl/?url=https://simkl.in/fanart/${e['fanart']}_medium.jpg'
                : e['poster'] != null
                ? 'https://wsrv.nl/?url=https://simkl.in/posters/${e['poster']}_m.webp'
                : '',
            title: e['title'] ?? 'Unknown Title',
            score: (e["ratings"]?["simkl"]?["rating"] as num?)?.toDouble(),
            startDate: e["release_date"] ?? "",
            publishingType: isManga ? "movie" : "tv",
            publishingStatus: e["status"],
            trackingUrl:
                "https://simkl.com/$type/${e['ids']?['simkl_id'] ?? e['ids']?['simkl']}",
            syncId: syncId,
          );
        }).toList() ??
        [];
  }

  @override
  Future<List<TrackSearch>> fetchUserData({bool isManga = true}) async {
    final type = simklMediaType(isManga);
    final accessToken = await _getAccessToken();
    final url = Uri.parse('$_baseApiUrl/sync/all-items/$type');
    final result = await _makeGetRequest(url, accessToken);
    if (result.statusCode < 200 || result.statusCode >= 300) return [];
    final decoded = jsonDecode(utf8.decode(result.bodyBytes));
    final data = decoded is Map<String, dynamic> ? decoded : null;
    return (data?[type] as List?)?.map((e) {
          // Simkl models anime as shows internally, so an entry under the
          // anime key can still arrive with a "show" node. Accept either
          // rather than depend on which one this account happens to get.
          final node = e['anime'] ?? e['show'] ?? e['movie'];
          if (node is! Map) return null;
          return TrackSearch(
            mediaId: node['ids']?['simkl'],
            summary: 'No summary available.',
            totalChapter: isManga ? 1 : e['total_episodes_count'],
            coverUrl: node['poster'] != null
                ? "https://wsrv.nl/?url=https://simkl.in/posters/${node['poster']}_m.jpg"
                : "",
            title: node['title'] ?? 'Unknown Title',
            score: (e['user_rating'] as num?)?.toDouble(),
            startDate: "",
            publishingType: isManga ? "movie" : "anime",
            publishingStatus: e["status"],
            trackingUrl: "https://simkl.com/$type/${node['ids']?['simkl']}",
            syncId: syncId,
          );
        }).whereType<TrackSearch>().toList() ??
        [];
  }

  @override
  Future<Track?> findLibItem(Track track, bool isManga) async {
    final accessToken = await _getAccessToken();
    final url = Uri.parse('$_baseApiUrl/sync/watched/')
        .replace(queryParameters: {"extended": "episodes,specials,counters"});
    final result = await _makePostRequest(url, accessToken, [
      {"simkl": track.mediaId},
    ]);
    if (result.statusCode < 200 || result.statusCode >= 300) return null;
    final decoded = jsonDecode(utf8.decode(result.bodyBytes));
    final data = decoded is List ? decoded : null;
    final node = data?.firstOrNull;
    if (node is! Map || node["result"] == "not_found") return null;
    if (node["result"] == false) return null;
    if (node["list"] is String) {
      track.status = _trackFromSimklStatus(node["list"]);
      if (track.status == TrackStatus.completed &&
          node["last_watched_at"] is String) {
        track.finishedReadingDate = DateTime.tryParse(
          node["last_watched_at"],
        )?.millisecondsSinceEpoch;
      }
    }
    if (node["episodes_watched"] is num) {
      track.lastChapterRead = (node["episodes_watched"] as num).toInt();
    }
    if (node["episodes_total"] is num) {
      track.totalChapter = (node["episodes_total"] as num).toInt();
    }
    track.libraryId = 1;
    return track;
  }

  @override
  Future<List<TrackSearch>> search(String query, bool isManga) async {
    final accessToken = await _getAccessToken();
    final urlMovies = Uri.parse('$_baseApiUrl/search/movie').replace(
      queryParameters: {
        'q': query,
        'extended': 'full',
        'client_id': _clientId,
        'limit': '15',
      },
    );
    final resultMovies = await _makeGetRequest(urlMovies, accessToken);
    final decodedMovies =
        (resultMovies.statusCode >= 200 && resultMovies.statusCode < 300)
        ? jsonDecode(utf8.decode(resultMovies.bodyBytes))
        : null;
    final dataMovies = decodedMovies is List ? decodedMovies : null;
    final movies =
        dataMovies?.map((e) {
          return TrackSearch(
            mediaId: e['ids']?['simkl_id'] ?? e['ids']?['simkl'],
            summary: e['overview'] ?? 'No summary available.',
            totalChapter:
                ((e['ep_count'] ?? e['total_episodes'] ?? e['all_time_eps'])
                        as num?)
                    ?.toInt() ??
                0,
            coverUrl: e['poster'] != null
                ? 'https://wsrv.nl/?url=https://simkl.in/posters/${e['poster']}_m.webp'
                : '',
            title: e['title'] ?? 'Unknown Title',
            score: (e["ratings"]?["simkl"]?["rating"] as num?)?.toDouble(),
            startDate: e["release_date"] ?? e["year"]?.toString() ?? "",
            publishingType: "movie",
            publishingStatus: e["status"],
            trackingUrl:
                "https://simkl.com/movie/${e['ids']?['simkl_id'] ?? e['ids']?['simkl']}",
            syncId: syncId,
          );
        }).toList() ??
        [];
    final urlSeries =
        Uri.parse('$_baseApiUrl/search/${simklSearchType(isManga)}').replace(
          queryParameters: {
            'q': query,
            'extended': 'full',
            'client_id': _clientId,
            'limit': '15',
          },
        );
    final resultSeries = await _makeGetRequest(urlSeries, accessToken);
    final decodedSeries =
        (resultSeries.statusCode >= 200 && resultSeries.statusCode < 300)
        ? jsonDecode(utf8.decode(resultSeries.bodyBytes))
        : null;
    final dataSeries = decodedSeries is List ? decodedSeries : null;
    final series =
        dataSeries?.map((e) {
          return TrackSearch(
            mediaId: e['ids']?['simkl_id'] ?? e['ids']?['simkl'],
            summary: e['overview'] ?? 'No summary available.',
            totalChapter:
                ((e['ep_count'] ?? e['total_episodes'] ?? e['all_time_eps'])
                        as num?)
                    ?.toInt() ??
                0,
            coverUrl: e['poster'] != null
                ? 'https://wsrv.nl/?url=https://simkl.in/posters/${e['poster']}_m.webp'
                : '',
            title: e['title'] ?? 'Unknown Title',
            score: (e["ratings"]?["simkl"]?["rating"] as num?)?.toDouble(),
            startDate: e["release_date"] ?? e["year"]?.toString() ?? "",
            publishingType: e["anime_type"] ?? simklSearchType(isManga),
            publishingStatus: e["status"],
            trackingUrl:
                "https://simkl.com/${simklSearchType(isManga)}/${e['ids']?['simkl_id'] ?? e['ids']?['simkl']}",
            syncId: syncId,
          );
        }).toList() ??
        [];
    return isManga ? movies + series : series + movies;
  }

  /// Resolves a Simkl entry using external IDs first (`imdb` -> `tmdb` ->
  /// `tvdb` via `/search/id`), then falling back to English title/year search.
  Future<TrackSearch?> resolveSeriesWithHints({
    int? tmdbId,
    int? tvdbId,
    String? imdbId,
    String? titleHint,
    int? yearHint,
    bool isMovie = false,
    bool isManga = false,
  }) async {
    final accessToken = await _getAccessToken();
    final idLookups = <(String, String)>[
      if (imdbId != null && imdbId.trim().isNotEmpty) ('imdb', imdbId.trim()),
      if (tmdbId != null && tmdbId > 0) ('tmdb', '$tmdbId'),
      if (tvdbId != null && tvdbId > 0) ('tvdb', '$tvdbId'),
    ];
    for (final (key, value) in idLookups) {
      final url = Uri.parse('$_baseApiUrl/search/id').replace(
        queryParameters: {key: value, 'client_id': _clientId},
      );
      final res = await _makeGetRequest(url, accessToken);
      if (res.statusCode < 200 || res.statusCode >= 300) continue;
      if (res.bodyBytes.isEmpty) continue;
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! List || decoded.isEmpty) continue;
      Map<String, dynamic>? picked;
      for (final raw in decoded) {
        if (raw is! Map<String, dynamic>) continue;
        final type = raw['type'] as String?;
        if (isMovie && type == 'movie') {
          picked = raw;
          break;
        }
        if (!isMovie && (type == 'show' || type == 'anime')) {
          picked = raw;
          break;
        }
      }
      picked ??= decoded.whereType<Map<String, dynamic>>().firstOrNull;
      if (picked == null) continue;
      final type = (picked['type'] as String?) ?? (isMovie ? 'movie' : 'show');
      final inner = picked[type] is Map<String, dynamic>
          ? picked[type] as Map<String, dynamic>
          : picked;
      final id =
          (inner['ids']?['simkl'] as num?)?.toInt() ??
          (inner['ids']?['simkl_id'] as num?)?.toInt();
      if (id == null) continue;
      final pathType = type == 'movie'
          ? 'movie'
          : (isManga ? 'tv' : 'anime');
      return TrackSearch(
        mediaId: id,
        title: inner['title'] as String? ?? titleHint ?? 'Unknown Title',
        startDate: inner['year']?.toString() ?? '',
        publishingType: type,
        trackingUrl: 'https://simkl.com/$pathType/$id',
        syncId: syncId,
      );
    }

    final query = titleHint?.trim() ?? '';
    if (query.isEmpty) return null;
    final results = await search(query, isManga);
    final norm = query.toLowerCase();
    final yearStr = yearHint?.toString();
    TrackSearch? titleMatch;
    for (final item in results) {
      final itemTitle = (item.title ?? '').trim().toLowerCase();
      final itemIsMovie = item.publishingType == 'movie';
      final itemYearMatches =
          yearStr != null && (item.startDate ?? '').startsWith(yearStr);
      if (itemTitle == norm && itemIsMovie == isMovie && itemYearMatches) {
        return item;
      }
      if (titleMatch == null && itemTitle == norm && itemIsMovie == isMovie) {
        titleMatch = item;
      }
    }
    return titleMatch ??
        results.where((item) => (item.title ?? '').trim().toLowerCase() == norm).firstOrNull;
  }

  @override
  List<TrackStatus> statusList(bool isManga) => [
    TrackStatus.watching,
    TrackStatus.completed,
    TrackStatus.onHold,
    TrackStatus.dropped,
    TrackStatus.planToWatch,
  ];

  @override
  Future<Track> update(Track track, bool isManga) async {
    final accessToken = await _getAccessToken();
    final existRemote = track.libraryId == 1;
    final isMovie = const {'movie', 'movies'}.contains(
      track.trackingUrl?.replaceAll("https://simkl.com/", "").split("/")[0],
    );
    final url =
        Uri.parse(
          existRemote
              ? "$_baseApiUrl/sync/history"
              : "$_baseApiUrl/sync/add-to-list",
        ).replace(
          queryParameters: {
            'extended': 'full',
            'client_id': _clientId,
            'limit': '15',
          },
        );
    final previousRead = !isMovie && track.mangaId != null
        ? (trackRepository
                  .findBySyncIdAndMangaId(syncId, track.mangaId)
                  ?.lastChapterRead ??
              0)
        : 0;
    final targetRead = track.lastChapterRead ?? 0;
    final body = isMovie
        ? {
            'movies': [
              {
                if (!existRemote) 'to': _trackToSimklStatus(track),
                if (existRemote) 'status': _trackToSimklStatus(track),
                'ids': {'simkl': track.mediaId},
              },
            ],
          }
        : {
            'shows': [
              {
                if (!existRemote) 'to': _trackToSimklStatus(track),
                if (existRemote) 'status': _trackToSimklStatus(track),
                'ids': {'simkl': track.mediaId},
                if (targetRead > previousRead)
                  'episodes': [
                    for (int i = previousRead + 1; i <= targetRead; i++)
                      {'number': i},
                  ],
              },
            ],
          };
    final result = await _makePostRequest(url, accessToken, body);
    if (result.statusCode < 200 || result.statusCode >= 300) {
      throw StateError('Simkl update failed (${result.statusCode})');
    }
    track.libraryId = 1;
    if (result.statusCode == 201 || result.bodyBytes.isEmpty) {
      return track;
    }
    final decoded = jsonDecode(utf8.decode(result.bodyBytes));
    final temp = decoded is Map<String, dynamic>
        ? decoded["added"] as Map<String, dynamic>?
        : null;
    final rawList = temp?[isMovie ? "movies" : "shows"];
    final data = _extractTrackData(
      rawList is List ? rawList : null,
      track.mediaId,
    );
    return _parseTrack(track, data);
  }

  Map<String, dynamic>? _extractTrackData(List? data, int? mediaId) {
    return data?.firstWhereOrNull((e) {
      if (e is! Map) return false;
      final ids = e["ids"];
      if (ids is! Map) return false;
      return ids["simkl"] == mediaId || ids["simkl_id"] == mediaId;
    });
  }

  Track _parseTrack(Track track, Map<String, dynamic>? data) {
    if (data?["to"] is String) {
      track.status = _trackFromSimklStatus(data!["to"]);
    }
    return track;
  }

  String _trackToSimklStatus(Track track) => switch (track.status) {
    TrackStatus.completed => "completed",
    TrackStatus.watching => "watching",
    TrackStatus.onHold => "hold",
    TrackStatus.dropped => "dropped",
    _ => "plantowatch",
  };

  TrackStatus _trackFromSimklStatus(String status) => switch (status) {
    "completed" => TrackStatus.completed,
    "watching" => TrackStatus.watching,
    "hold" => TrackStatus.onHold,
    "dropped" => TrackStatus.dropped,
    _ => TrackStatus.planToWatch,
  };

  Future<String> _getAccessToken() async {
    final track = widgetRef.read(tracksProvider(syncId: syncId));
    final raw = track?.oAuth;
    if (raw == null || raw.isEmpty) {
      throw StateError('Simkl account is not logged in');
    }
    final mALOAuth = OAuth.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    final token = mALOAuth.accessToken;
    if (token == null || token.isEmpty) {
      throw StateError('Simkl access token is missing');
    }
    return token;
  }

  OAuth _buildOAuth(Map<String, dynamic> json, String clientId) {
    return OAuth.fromJson(json)..clientId = clientId;
  }

  void _saveOAuth(TrackerAccount user, OAuth oAuth) {
    widgetRef
        .read(tracksProvider(syncId: syncId).notifier)
        .login(
          TrackPreference(
            syncId: syncId,
            username: user.id,
            displayName: user.name,
            avatarUrl: user.avatarUrl,
            prefs: "",
            oAuth: jsonEncode(oAuth.toJson()),
          ),
        );
  }

  /// The account behind the token.
  ///
  /// Same split as AniList: the id is what other calls need, the name is what
  /// a person recognises, and `/users/settings` answers with both already.
  Future<TrackerAccount> _getUserName(String accessToken) async {
    final response = await _makeGetRequest(
      Uri.parse('$_baseApiUrl/users/settings'),
      accessToken,
    );
    return simklAccount(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  String _authUrl() {
    return '$_baseOAuthUrl/authorize?client_id=$_clientId&response_type=code';
  }

  Future<dynamic> _getOAuth(String code) async {
    final params = {
      'code': code,
      'client_id': _clientId,
      'client_secret': _clientSecret,
      'redirect_uri': _redirectUri,
      'grant_type': 'authorization_code',
    };
    final response = await http
        .post(
          Uri.parse('$_baseApiUrl/oauth/token'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(params),
        )
        .timeout(const Duration(seconds: 15));
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<Response> _makeGetRequest(Uri url, String accessToken) async {
    return await http
        .get(
          url,
          headers: {
            'Authorization': 'Bearer $accessToken',
            'simkl-api-key': _clientId,
            'Content-Type': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 15));
  }

  Future<Response> _makePostRequest(
    Uri url,
    String accessToken,
    Object? body,
  ) async {
    return await http
        .post(
          url,
          headers: {
            'Authorization': 'Bearer $accessToken',
            'simkl-api-key': _clientId,
            'Content-Type': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));
  }

  @override
  String displayScore(int score) {
    throw UnimplementedError();
  }

  @override
  (int, int) getScoreValue() {
    throw UnimplementedError();
  }

  @override
  Future<bool> checkRefresh() async {
    widgetRef
        .read(tracksProvider(syncId: syncId).notifier)
        .setRefreshing(false);
    return true;
  }
}
