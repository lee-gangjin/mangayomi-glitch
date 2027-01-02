// GLITCH
import 'package:mangayomi/services/trackers/expiring_oauth_tracker.dart';
import 'dart:convert';
import 'dart:io';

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
import 'package:mangayomi/utils/log/logger.dart';

import 'base_tracker.dart';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mangayomi/utils/error_toast.dart';
part 'trakt_tv.g.dart';

@riverpod
class TraktTv extends _$TraktTv
    with ExpiringOAuthTracker // GLITCH
    implements BaseTracker {
  final http = MClient.init(reqcopyWith: {'useDartHttpClient': true});
  static const _baseOAuthUrl = 'https://api.trakt.tv/oauth';
  static const _baseApiUrl = 'https://api.trakt.tv';
  static final _isDesktop = (Platform.isWindows || Platform.isLinux);
  static final _redirectUri = _isDesktop
      ? 'http://localhost:43824'
      : 'mangayomi://';
  static const _clientId =
      '5520c7e24da0d8d73ec80315b61b9849483583b013cb7f296c6db723eb9886a1';
  static const _clientSecret =
      'b512565ad92d4179290de257b6e435d03ee47b2e4371b3bd918081beb6121734';
  static final Map<String, ({String? title, String? overview})>
  _koTranslationCache = {};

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
      final oAuth = buildExpiringOAuth(oAuthData, _clientId);
      final username = await _getUserName(oAuth.accessToken!);
      _saveOAuth(username, oAuth);

      return true;
    } catch (error, stackTrace) {
      recordError(error, stack: stackTrace, source: 'trakt_tv');
      return false;
    }
  }

  @override
  Future<List<TrackSearch>> fetchGeneralData({
    bool isManga = true,
    String rankingType = "trending",
  }) async {
    /// isManga <> isMovie
    final type = isManga ? "movies" : "shows";
    final accessToken = await getAccessToken();
    final url = Uri.parse('$_baseApiUrl/$type/$rankingType').replace(
      queryParameters: {
        'extended': 'full,images',
        'clientId': _clientId,
        'limit': '15',
      },
    );
    final result = await _makeGetRequest(url, accessToken);
    final data = jsonDecode(utf8.decode(result.bodyBytes)) as List?;
    if (data == null || data.isEmpty) return [];
    final entries = <(TrackSearch, bool)>[];
    for (final e in data) {
      final type = isManga ? "movie" : "show";
      final typeName = type == 'movie' ? 'movies' : 'shows';
      final media = e[type] is Map ? e[type] : e;
      final available = media?['available_translations'];
      final hasKorean = available is List && available.contains('ko');
      final item = TrackSearch(
        mediaId: e['ids']?['trakt'] ?? e[type]?['ids']?['trakt'],
        summary:
            e['overview'] ?? e[type]?['overview'] ?? 'No summary available.',
        totalChapter: e['aired_episodes'] ?? e[type]?['aired_episodes'] ?? 1,
        coverUrl: (e['images']?['fanart'] as List?)?.isNotEmpty ?? false
            ? 'https://wsrv.nl/?url=${e['images']?['fanart'][0]}'
            : (e[type]?['images']?['fanart'] as List?)?.isNotEmpty ?? false
            ? 'https://wsrv.nl/?url=${e[type]?['images']?['fanart'][0]}'
            : (e['images']?['poster'] as List?)?.isNotEmpty ?? false
            ? 'https://wsrv.nl/?url=${e['images']?['poster'][0]}'
            : (e[type]?['images']?['poster'] as List?)?.isNotEmpty ?? false
            ? 'https://wsrv.nl/?url=${e[type]?['images']?['poster'][0]}'
            : '',
        title: e['title'] ?? e[type]?['title'] ?? 'Unknown Title',
        score: double.tryParse(
          (e["rating"] ?? e[type]?["rating"] as num?)
                  ?.toDouble()
                  .toStringAsFixed(2) ??
              "",
        ),
        startDate: e["first_aired"] ?? e[type]?["first_aired"] ?? "",
        publishingType: type,
        publishingStatus: e["status"] ?? e[type]?["status"],
        trackingUrl:
            "https://trakt.tv/$typeName/${e['ids']?['slug'] ?? e[type]?['ids']?['slug']}",
        syncId: syncId,
      );
      entries.add((item, hasKorean));
    }
    return _applyKoreanTranslations(entries, accessToken);
  }

  @override
  Future<List<TrackSearch>> fetchUserData({bool isManga = true}) async {
    // NOTE: In Trakt, isManga=true maps to "movies" and isManga=false to "shows".
    // This follows the existing convention in the Trakt tracker implementation.
    final type = isManga ? "movies" : "shows";
    final accessToken = await getAccessToken();

    // Fetch watched items only
    final watchedUrl = Uri.parse('$_baseApiUrl/sync/watched/$type')
        .replace(queryParameters: {"extended": "full,images"});
    final watchedResult = await _makeGetRequest(watchedUrl, accessToken);
    final watchedData =
        (jsonDecode(utf8.decode(watchedResult.bodyBytes)) as List?) ?? [];

    return _applyKoreanTranslations(
      _parseTraktItemsWithFlag(watchedData),
      accessToken,
    );
  }

  // Watchlist backlog fetching
  Future<List<TrackSearch>> fetchWatchlistData({bool isManga = true}) async {
    // NOTE: isManga=true maps to "movies", isManga=false to "shows" (Trakt convention).
    final type = isManga ? "movies" : "shows";
    final accessToken = await getAccessToken();

    // Fetch watchlist items only
    final watchlistUrl = Uri.parse('$_baseApiUrl/sync/watchlist/$type')
        .replace(queryParameters: {"extended": "full,images"});
    final watchlistResult = await _makeGetRequest(watchlistUrl, accessToken);
    final watchlistData =
        (jsonDecode(utf8.decode(watchlistResult.bodyBytes)) as List?) ?? [];

    return _applyKoreanTranslations(
      _parseTraktItemsWithFlag(watchlistData),
      accessToken,
    );
  }

  // Shared parser helper that identifies items by inspecting JSON keys ('movie' vs 'show')
  List<(TrackSearch, bool)> _parseTraktItemsWithFlag(List items) {
    final Set<int> seenMediaIds = {};
    final List<(TrackSearch, bool)> resultList = [];

    for (final e in items) {
      final itemType = e['movie'] != null ? "movie" : "show";
      final typeName = itemType == 'movie' ? 'movies' : 'shows';
      final mediaId = e[itemType]?['ids']?['trakt'] as int?;
      if (mediaId == null || seenMediaIds.contains(mediaId)) continue;
      seenMediaIds.add(mediaId);
      final available = e[itemType]?['available_translations'];
      final hasKorean = available is List && available.contains('ko');

      resultList.add((
        TrackSearch(
          mediaId: mediaId,
          summary: e[itemType]?['overview'] ?? 'No summary available.',
          totalChapter: e[itemType]?['aired_episodes'] ?? 1,
          coverUrl: (e['images']?['fanart'] as List?)?.isNotEmpty ?? false
              ? 'https://wsrv.nl/?url=${e['images']?['fanart'][0]}'
              : (e[itemType]?['images']?['fanart'] as List?)?.isNotEmpty ??
                    false
              ? 'https://wsrv.nl/?url=${e[itemType]?['images']?['fanart'][0]}'
              : (e['images']?['poster'] as List?)?.isNotEmpty ?? false
              ? 'https://wsrv.nl/?url=${e['images']?['poster'][0]}'
              : (e[itemType]?['images']?['poster'] as List?)?.isNotEmpty ??
                    false
              ? 'https://wsrv.nl/?url=${e[itemType]?['images']?['poster'][0]}'
              : '',
          title: e[itemType]?['title'] ?? 'Unknown Title',
          score: double.tryParse(
            (e[itemType]?["rating"] as num?)?.toDouble().toStringAsFixed(2) ??
                "",
          ),
          startDate: e[itemType]?["first_aired"] ?? "",
          publishingType: itemType,
          publishingStatus: e[itemType]?["status"],
          trackingUrl:
              "https://trakt.tv/$typeName/${e[itemType]?['ids']?['slug']}",
          syncId: syncId,
        ),
        hasKorean,
      ));
    }
    return resultList;
  }

  @override
  Future<Track?> findLibItem(Track track, bool isManga) async {
    final accessToken = await getAccessToken();
    final isMovie =
        track.trackingUrl?.replaceAll("https://trakt.tv/", "").split("/")[0] ==
        "movies";
    final type = isMovie ? "movies" : "shows";

    // Check history first
    final historyUrl =
        Uri.parse('$_baseApiUrl/sync/history/$type/${track.mediaId}').replace(
          queryParameters: {"extended": "full", "page": "1", "limit": "3000"},
        );
    final historyResult = await _makeGetRequest(historyUrl, accessToken);
    final historyData =
        jsonDecode(utf8.decode(historyResult.bodyBytes)) as List?;

    if (historyData?.isNotEmpty ?? false) {
      final data = historyData!;
      if (isMovie) {
        track.lastChapterRead = 1;
        track.status = TrackStatus.completed;
      } else {
        track.lastChapterRead = data
            .where((e) => e["type"] == "episode")
            .map((e) => e["episode"]?["ids"]?["trakt"])
            .whereType<int>()
            .toSet()
            .length;
        if ((track.totalChapter ?? 0) > 0 &&
            (track.lastChapterRead ?? 0) >= (track.totalChapter ?? 0)) {
          track.status = TrackStatus.completed;
        } else {
          track.status = TrackStatus.watching;
        }
      }
      track.finishedReadingDate = DateTime.tryParse(
        data.firstOrNull?["watched_at"] ?? "",
      )?.millisecondsSinceEpoch;
      return track;
    }

    // Check watchlist if not in history
    try {
      final watchlistUrl = Uri.parse('$_baseApiUrl/sync/watchlist/$type')
          .replace(queryParameters: {"extended": "full"});
      final watchlistResult = await _makeGetRequest(watchlistUrl, accessToken);
      final watchlistData =
          jsonDecode(utf8.decode(watchlistResult.bodyBytes)) as List?;

      final inWatchlist =
          watchlistData?.any((e) {
            final item = e[isMovie ? 'movie' : 'show'];
            return item?['ids']?['trakt'] == track.mediaId;
          }) ??
          false;

      if (inWatchlist) {
        track.status = TrackStatus.planToWatch;
        track.lastChapterRead = 0;
        return track;
      }
    } catch (_) {}

    // Not in history or watchlist - default to plan to watch without modifying remote
    track.status = TrackStatus.planToWatch;
    track.lastChapterRead = 0;
    return track;
  }

  @override
  Future<List<TrackSearch>> search(String query, bool isManga) async {
    final accessToken = await getAccessToken();
    final url = Uri.parse('$_baseApiUrl/search/movie,show').replace(
      queryParameters: {
        'query': query,
        'fields': 'title,original_title,aliases,translations',
        'extended': 'full,images',
        'clientId': _clientId,
        'limit': '15',
      },
    );
    final result = await _makeGetRequest(url, accessToken);
    final data = jsonDecode(utf8.decode(result.bodyBytes)) as List?;
    if (data == null || data.isEmpty) return [];

    final entries = <(TrackSearch, bool)>[];
    for (final e in data) {
      final type = e['type'];
      final typeName = type == 'movie' ? 'movies' : 'shows';
      final media = e[type];
      final available = media?['available_translations'];
      final hasKorean = available is List && available.contains('ko');
      final item = TrackSearch(
        mediaId: media?['ids']?['trakt'],
        summary: media?['overview'] ?? 'No summary available.',
        totalChapter: media?['aired_episodes'] ?? 1,
        coverUrl: (e['images']?['fanart'] as List?)?.isNotEmpty ?? false
            ? 'https://wsrv.nl/?url=${e['images']?['fanart'][0]}'
            : (media?['images']?['fanart'] as List?)?.isNotEmpty ?? false
            ? 'https://wsrv.nl/?url=${media?['images']?['fanart'][0]}'
            : (e['images']?['poster'] as List?)?.isNotEmpty ?? false
            ? 'https://wsrv.nl/?url=${e['images']?['poster'][0]}'
            : (media?['images']?['poster'] as List?)?.isNotEmpty ?? false
            ? 'https://wsrv.nl/?url=${media?['images']?['poster'][0]}'
            : '',
        title: media?['title'] ?? 'Unknown Title',
        score: double.tryParse(
          (e["rating"] ?? media?["rating"] as num?)
                  ?.toDouble()
                  .toStringAsFixed(2) ??
              "",
        ),
        startDate: media?["first_aired"] ?? "",
        publishingType: type,
        publishingStatus: media?["status"],
        trackingUrl: "https://trakt.tv/$typeName/${media?['ids']?['slug']}",
        syncId: syncId,
      );
      entries.add((item, hasKorean));
    }

    return _applyKoreanTranslations(entries, accessToken);
  }

  /// Fetches Korean `/translations/ko` entries for Trakt items advertising a
  /// `ko` translation, with an in-memory cache and a cap of 12 remote lookups
  /// per list call.
  Future<List<TrackSearch>> _applyKoreanTranslations(
    List<(TrackSearch, bool)> entries,
    String accessToken,
  ) async {
    final toFetch = <(TrackSearch, String)>[];
    for (final (item, hasKorean) in entries) {
      if (!hasKorean || item.mediaId == null) continue;
      final typePath = item.publishingType == 'movie' ? 'movies' : 'shows';
      final cacheKey = '$typePath:${item.mediaId}';
      final cached = _koTranslationCache[cacheKey];
      if (cached != null) {
        if (cached.title != null) item.title = cached.title;
        if (cached.overview != null) item.summary = cached.overview;
      } else if (toFetch.length < 12) {
        toFetch.add((item, cacheKey));
      }
    }

    if (toFetch.isNotEmpty) {
      await Future.wait(
        toFetch.map((pair) async {
          final (item, cacheKey) = pair;
          final typePath = item.publishingType == 'movie' ? 'movies' : 'shows';
          try {
            final tUrl = Uri.parse(
              '$_baseApiUrl/$typePath/${item.mediaId}/translations/ko',
            );
            final tRes = await _makeGetRequest(
              tUrl,
              accessToken,
            ).timeout(const Duration(seconds: 4));
            if (tRes.statusCode >= 200 && tRes.statusCode < 300) {
              final decoded = jsonDecode(utf8.decode(tRes.bodyBytes));
              final prevTitle = item.title;
              final prevSummary = item.summary;
              applyKoreanTranslationPayload(item, decoded);
              _koTranslationCache[cacheKey] = (
                title: item.title != prevTitle ? item.title : null,
                overview: item.summary != prevSummary ? item.summary : null,
              );
            }
          } catch (_) {
            // Keep original English title/overview when translation lookup fails.
          }
        }),
      );
    }

    return [for (final (item, _) in entries) item];
  }

  /// Applies a Trakt `/translations/ko` JSON response onto [item], replacing
  /// [TrackSearch.title] and [TrackSearch.summary] when Korean text is present.
  static void applyKoreanTranslationPayload(
    TrackSearch item,
    Object? decoded,
  ) {
    if (decoded is! List || decoded.isEmpty) return;
    final first = decoded.first;
    if (first is! Map) return;
    final koTitle = first['title'];
    if (koTitle is String && koTitle.trim().isNotEmpty) {
      item.title = koTitle.trim();
    }
    final koOverview = first['overview'];
    if (koOverview is String && koOverview.trim().isNotEmpty) {
      item.summary = koOverview.trim();
    }
  }

  @override
  List<TrackStatus> statusList(bool isManga) => [
    TrackStatus.watching,
    TrackStatus.completed,
    TrackStatus.planToWatch,
  ];

  @override
  Future<Track> update(Track track, bool isManga) async {
    final accessToken = await getAccessToken();
    final isMovie =
        track.trackingUrl?.replaceAll("https://trakt.tv/", "").split("/")[0] ==
        "movies";

    // 1. planToWatch 상태 -> Watchlist에 추가
    if (track.status == TrackStatus.planToWatch) {
      final watchlistUrl = Uri.parse("$_baseApiUrl/sync/watchlist")
          .replace(queryParameters: {'clientId': _clientId});
      final watchlistBody = isMovie
          ? {
              'movies': [
                {
                  'ids': {'trakt': track.mediaId},
                },
              ],
            }
          : {
              'shows': [
                {
                  'ids': {'trakt': track.mediaId},
                },
              ],
            };
      final watchlistRes = await _makePostRequest(
        watchlistUrl,
        accessToken,
        watchlistBody,
      );
      if (watchlistRes.statusCode < 200 || watchlistRes.statusCode >= 300) {
        throw StateError(
          'Trakt watchlist update failed (${watchlistRes.statusCode})',
        );
      }
    } else {
      // 2. watching / completed -> History에 동기화
      // 실제로 본 에피소드 수를 결정: completed이고 totalChapter가 있으면 전체 수, 아니면 lastChapterRead
      final lastRead = track.lastChapterRead ?? 0;
      final episodesCount =
          track.status == TrackStatus.completed && (track.totalChapter ?? 0) > 0
          ? track.totalChapter!
          : lastRead;

      // 에피소드가 0개이면 Trakt API가 빈 배열 에러를 냄 -> 건너뜀
      if (!isMovie && episodesCount <= 0) return track;

      final previousRead = !isMovie && track.mangaId != null
          ? (trackRepository
                    .findBySyncIdAndMangaId(syncId, track.mangaId)
                    ?.lastChapterRead ??
                0)
          : 0;
      final shouldSendHistory = isMovie || episodesCount > previousRead;

      if (shouldSendHistory) {
        final fromEp = previousRead + 1;
        final now = DateTime.timestamp().toIso8601String();
        List<Map<String, dynamic>> seasonPayload = [];
        if (!isMovie) {
          final seasons = await _getSeasonStructure(track.mediaId!, accessToken);
          seasonPayload = seasons.isNotEmpty
              ? _mapAbsoluteToSeasons(episodesCount, seasons, fromEp: fromEp)
              : [
                  {
                    'number': 1,
                    'episodes': [
                      for (int i = fromEp; i <= episodesCount; i++)
                        {
                          'watched_at': now,
                          'number': i,
                        },
                    ],
                  },
                ];
        }

        if (isMovie || seasonPayload.isNotEmpty) {
          final historyUrl = Uri.parse(
            "$_baseApiUrl/sync/history",
          ).replace(queryParameters: {'extended': 'full', 'clientId': _clientId});

          final historyBody = isMovie
              ? {
                  'movies': [
                    {
                      'watched_at': now,
                      'ids': {'trakt': track.mediaId},
                    },
                  ],
                }
              : {
                  'shows': [
                    {
                      'ids': {'trakt': track.mediaId},
                      'seasons': seasonPayload,
                    },
                  ],
                };
          final historyRes = await _makePostRequest(
            historyUrl,
            accessToken,
            historyBody,
          );
          if (historyRes.statusCode < 200 || historyRes.statusCode >= 300) {
            throw StateError(
              'Trakt history update failed (${historyRes.statusCode})',
            );
          }
        }
      }
    }

    // 3. Sync rating if user set a score (1-10)
    if (track.score != null && track.score! > 0) {
      try {
        final ratingsUrl = Uri.parse("$_baseApiUrl/sync/ratings")
            .replace(queryParameters: {'clientId': _clientId});
        final ratingsBody = isMovie
            ? {
                'movies': [
                  {
                    'rating': track.score,
                    'ids': {'trakt': track.mediaId},
                  },
                ],
              }
            : {
                'shows': [
                  {
                    'rating': track.score,
                    'ids': {'trakt': track.mediaId},
                  },
                ],
              };
        await _makePostRequest(ratingsUrl, accessToken, ratingsBody);
      } catch (e) {
        AppLogger.log("Trakt sync rating error: $e");
      }
    }

    return track;
  }

  /// Returns a list of (seasonNumber, episodeCount) pairs, excluding season 0 (specials).
  /// e.g. [(1, 26), (2, 11), (3, 24)]
  Future<List<(int, int)>> _getSeasonStructure(
    int mediaId,
    String accessToken,
  ) async {
    try {
      final url = Uri.parse('$_baseApiUrl/shows/$mediaId/seasons')
          .replace(queryParameters: {'extended': 'episodes'});
      final result = await _makeGetRequest(url, accessToken);
      final data = jsonDecode(utf8.decode(result.bodyBytes)) as List?;
      if (data == null) return [];

      return data
          .where((s) => (s['number'] as int? ?? 0) > 0) // 시즌 0(스페셜) 제외
          .map((s) {
            final seasonNum = s['number'] as int;
            final episodes = (s['episodes'] as List?)?.length ?? 0;
            return (seasonNum, episodes);
          })
          .where((s) => s.$2 > 0) // 에피소드가 없는 시즌 제외
          .toList();
    } catch (e) {
      AppLogger.log("Trakt getSeasonStructure error: $e");
      return [];
    }
  }

  /// Maps an absolute episode range ([fromEp]..[absoluteEp]) to season/episode payloads for Trakt API.
  /// e.g. fromEp=26, absoluteEp=27, seasons=[(1,26),(2,11)] → [{season:1, episodes:[26]}, {season:2, episodes:[1]}]
  List<Map<String, dynamic>> _mapAbsoluteToSeasons(
    int absoluteEp,
    List<(int, int)> seasons, {
    int fromEp = 1,
  }) {
    final result = <Map<String, dynamic>>[];
    final start = fromEp < 1 ? 1 : fromEp;
    if (start > absoluteEp) return result;
    final now = DateTime.timestamp().toIso8601String();
    int offset = 0;

    for (final (seasonNum, epCount) in seasons) {
      final seasonStart = offset + 1;
      final seasonEnd = offset + epCount;
      offset = seasonEnd;
      if (seasonEnd < start) continue;
      if (seasonStart > absoluteEp) break;

      final firstInSeason = start > seasonStart ? start - seasonStart + 1 : 1;
      final lastInSeason =
          absoluteEp < seasonEnd ? absoluteEp - seasonStart + 1 : epCount;
      result.add({
        'number': seasonNum,
        'episodes': [
          for (int i = firstInSeason; i <= lastInSeason; i++)
            {'watched_at': now, 'number': i},
        ],
      });
    }

    return result;
  }

  /// Fetches upcoming aired/airing episodes from the user's Trakt personal
  /// calendar (`/calendars/my/shows/{start_date}/{days}`).
  Future<List<({int traktId, DateTime airingAt, int? season, int? episode})>>
  fetchCalendarShows({int days = 30}) async {
    try {
      final accessToken = await getAccessToken();
      final now = DateTime.now();
      final start =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final url = Uri.parse('$_baseApiUrl/calendars/my/shows/$start/$days');
      final res = await _makeGetRequest(url, accessToken);
      if (res.statusCode < 200 || res.statusCode >= 300) return const [];
      if (res.bodyBytes.isEmpty) return const [];
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! List) return const [];
      final out =
          <({int traktId, DateTime airingAt, int? season, int? episode})>[];
      for (final raw in decoded) {
        if (raw is! Map<String, dynamic>) continue;
        final traktId = (raw['show']?['ids']?['trakt'] as num?)?.toInt();
        final airedRaw = raw['first_aired'];
        final airingAt = airedRaw is String
            ? DateTime.tryParse(airedRaw)?.toLocal()
            : null;
        if (traktId == null || airingAt == null) continue;
        final ep = raw['episode'] as Map<String, dynamic>?;
        out.add((
          traktId: traktId,
          airingAt: airingAt,
          season: (ep?['season'] as num?)?.toInt(),
          episode: (ep?['number'] as num?)?.toInt(),
        ));
      }
      return out;
    } catch (e) {
      AppLogger.log('Trakt fetchCalendarShows error: $e');
      return const [];
    }
  }

  /// Fetches external IDs (`tmdb`, `tvdb`, `imdb`) plus English title/year so
  /// trackers like Simkl can match works accurately without Korean title issues.
  Future<({int? tmdb, int? tvdb, String? imdb, String? title, int? year})>
  fetchExternalIds({required int mediaId, required bool isMovie}) async {
    try {
      final accessToken = await getAccessToken();
      final type = isMovie ? 'movies' : 'shows';
      final url = Uri.parse('$_baseApiUrl/$type/$mediaId');
      final res = await _makeGetRequest(url, accessToken);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return (tmdb: null, tvdb: null, imdb: null, title: null, year: null);
      }
      final data = jsonDecode(utf8.decode(res.bodyBytes));
      if (data is! Map<String, dynamic>) {
        return (tmdb: null, tvdb: null, imdb: null, title: null, year: null);
      }
      final ids = data['ids'] as Map<String, dynamic>?;
      final imdb = ids?['imdb'];
      return (
        tmdb: (ids?['tmdb'] as num?)?.toInt(),
        tvdb: (ids?['tvdb'] as num?)?.toInt(),
        imdb: imdb is String ? imdb : null,
        title: data['title'] is String ? data['title'] as String : null,
        year: (data['year'] as num?)?.toInt(),
      );
    } catch (e) {
      AppLogger.log('Trakt fetchExternalIds error: $e');
      return (tmdb: null, tvdb: null, imdb: null, title: null, year: null);
    }
  }

  @override
  Future<OAuth?> refreshOAuth(OAuth oldOAuth) async {
    String primaryClientId = oldOAuth.clientId ?? _clientId;

    Future<OAuth?> tryRefresh(String cid) async {
      final params = {
        'refresh_token': oldOAuth.refreshToken,
        'client_id': cid,
        'client_secret': _clientSecret,
        'redirect_uri': _redirectUri,
        'grant_type': 'refresh_token',
      };
      final response = await http.post(
        Uri.parse('$_baseOAuthUrl/token'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(params),
      );
      if (!trackerRefreshAcceptedGlitch(response.statusCode, response.body)) return null; // GLITCH
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return buildExpiringOAuth(body, cid);
    }

    return await tryRefresh(primaryClientId) ??
        await tryRefresh(getFallbackClientId(primaryClientId));
  }

  void _saveOAuth(String username, OAuth oAuth) {
    widgetRef
        .read(tracksProvider(syncId: syncId).notifier)
        .login(
          TrackPreference(
            syncId: syncId,
            username: username,
            prefs: "",
            oAuth: jsonEncode(oAuth.toJson()),
          ),
        );
  }

  Future<String> _getUserName(String accessToken) async {
    final response = await _makeGetRequest(
      Uri.parse('$_baseApiUrl/users/settings'),
      accessToken,
    );
    return "${jsonDecode(response.body)['user']['username']}";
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
    final response = await http.post(
      Uri.parse('$_baseOAuthUrl/token'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(params),
    );
    return jsonDecode(response.body);
  }

  Future<Response> _makeGetRequest(Uri url, String accessToken) async {
    return await http.get(
      url,
      headers: {
        'Authorization': 'Bearer $accessToken',
        'trakt-api-key': _clientId,
        'trakt-api-version': "2",
        'Content-Type': 'application/json',
      },
    );
  }

  Future<Response> _makePostRequest(
    Uri url,
    String accessToken,
    Object? body,
  ) async {
    return await http.post(
      url,
      headers: {
        'Authorization': 'Bearer $accessToken',
        'trakt-api-key': _clientId,
        'trakt-api-version': "2",
        'Content-Type': 'application/json',
      },
      body: jsonEncode(body),
    );
  }

  @override
  String displayScore(int score) {
    return score.toString();
  }

  @override
  (int, int) getScoreValue() {
    return (10, 1);
  }

  @override
  Future<bool> checkRefresh() async {
    try {
      await getAccessToken(bypass: true);
      AppLogger.log("Refreshed Trakt.tv token!");
      return true;
    } catch (e) {
      AppLogger.log(
        "Failed to refresh Trakt.tv token:",
        logLevel: LogLevel.error,
      );
      AppLogger.log(e.toString(), logLevel: LogLevel.error);
      return false;
    } finally {
      widgetRef
          .read(tracksProvider(syncId: syncId).notifier)
          .setRefreshing(false);
    }
  }
}
