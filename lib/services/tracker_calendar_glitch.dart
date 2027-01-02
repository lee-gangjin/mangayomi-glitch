import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/providers/track_providers.dart';
import 'package:mangayomi/providers/track_state_providers.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/discovery/service_availability.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/trackers/trakt_tv.dart';
import 'package:mangayomi/utils/log/logger.dart';

/// Upcoming episode information fetched from a tracker (Trakt / AniList).
class TrackerAiringEventGlitch {
  const TrackerAiringEventGlitch({
    required this.airingAt,
    required this.sourceLabel,
    this.season,
    this.episode,
  });

  final DateTime airingAt;
  final String sourceLabel;
  final int? season;
  final int? episode;

  String get badge {
    final ep = episode;
    final s = season;
    final epText = ep != null
        ? (s != null && s > 0 ? 'S${s}E$ep' : 'EP $ep')
        : '';
    if (epText.isEmpty) return sourceLabel;
    return '$epText · $sourceLabel';
  }
}

Future<Map<int, TrackerAiringEventGlitch>> _fetchAniListAiringGlitch(
  List<Track> anilistTracks,
) async {
  final byMediaId = <int, List<int>>{};
  for (final t in anilistTracks) {
    final mediaId = t.mediaId;
    final mangaId = t.mangaId;
    if (mediaId == null || mangaId == null) continue;
    byMediaId.putIfAbsent(mediaId, () => []).add(mangaId);
  }
  if (byMediaId.isEmpty) return const {};
  if (ServiceAvailability.outage(DiscoveryService.anilist) != null) {
    return const {};
  }

  final result = <int, TrackerAiringEventGlitch>{};
  final ids = byMediaId.keys.toList();
  final http = MClient.init(reqcopyWith: {'useDartHttpClient': true});
  try {
    // AniList Page.media returns up to 50 items per request.
    for (var i = 0; i < ids.length; i += 50) {
      final chunk = ids.sublist(i, (i + 50 > ids.length) ? ids.length : i + 50);
      const query = r'''
        query ($ids: [Int]) {
          Page(perPage: 50) {
            media(id_in: $ids, type: ANIME) {
              id
              nextAiringEpisode {
                episode
                airingAt
              }
            }
          }
        }
      ''';
      final res = await http
          .post(
            Uri.parse('https://graphql.anilist.co'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'query': query, 'variables': {'ids': chunk}}),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 429) {
        AppLogger.log(
          'tracker_calendar_glitch: AniList rate limited (429)',
          logLevel: LogLevel.warning,
        );
        break;
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        Map<String, dynamic>? decodedMap;
        if (res.bodyBytes.isNotEmpty) {
          try {
            final decoded = jsonDecode(utf8.decode(res.bodyBytes));
            if (decoded is Map<String, dynamic>) decodedMap = decoded;
          } catch (_) {
            // Non-JSON error body (e.g. HTML 502/503 page from upstream proxy).
          }
        }
        final refusal = anilistRefusal(res.statusCode, decodedMap);
        if (refusal != null) {
          ServiceAvailability.markDown(DiscoveryService.anilist, refusal);
          break;
        }
        continue;
      }
      if (res.bodyBytes.isEmpty) continue;
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map<String, dynamic>) continue;
      ServiceAvailability.markUp(DiscoveryService.anilist);
      final mediaList = decoded['data']?['Page']?['media'];
      if (mediaList is! List) continue;
      for (final item in mediaList) {
        if (item is! Map<String, dynamic>) continue;
        final mediaId = (item['id'] as num?)?.toInt();
        final next = item['nextAiringEpisode'] as Map<String, dynamic>?;
        final airingSec = (next?['airingAt'] as num?)?.toInt();
        final episode = (next?['episode'] as num?)?.toInt();
        if (mediaId == null || airingSec == null) continue;
        final airingAt = DateTime.fromMillisecondsSinceEpoch(
          airingSec * 1000,
          isUtc: true,
        ).toLocal();
        final mangaIds = byMediaId[mediaId] ?? const [];
        for (final mangaId in mangaIds) {
          result[mangaId] = TrackerAiringEventGlitch(
            airingAt: airingAt,
            sourceLabel: 'AniList',
            episode: episode,
          );
        }
      }
    }
  } catch (e) {
    AppLogger.log('tracker_calendar_glitch: AniList failed: $e');
  } finally {
    http.close();
  }
  return result;
}

/// Fetches upcoming anime airing dates for tracked library works.
/// Trakt takes precedence; AniList fills in works without a Trakt schedule.
final trackerAiringEventsProviderGlitch =
    FutureProvider<Map<int, TrackerAiringEventGlitch>>((ref) async {
      ref.watch(tracksProvider(syncId: TrackerProviders.trakt.syncId));
      ref.watch(tracksProvider(syncId: TrackerProviders.anilist.syncId));
      final result = <int, TrackerAiringEventGlitch>{};
      final appRef = ref.read(trackerSyncProvider.notifier).appRef;

      // 1. Trakt (primary)
      final traktId = TrackerProviders.trakt.syncId;
      if (trackRepository.findPreferenceBySyncId(traktId) != null) {
        final traktTracks = trackRepository.getBySyncIdAndItemType(
          traktId,
          ItemType.anime,
        );
        final byTraktMediaId = <int, List<int>>{};
        for (final t in traktTracks) {
          final mediaId = t.mediaId;
          final mangaId = t.mangaId;
          if (mediaId == null || mangaId == null) continue;
          byTraktMediaId.putIfAbsent(mediaId, () => []).add(mangaId);
        }
        if (byTraktMediaId.isNotEmpty) {
          try {
            final trakt = appRef.read(
              traktTvProvider(
                syncId: traktId,
                itemType: ItemType.anime,
                widgetRef: appRef,
              ).notifier,
            );
            final events = await trakt
                .fetchCalendarShows(days: 30)
                .timeout(const Duration(seconds: 12));
            for (final ev in events) {
              final mangaIds = byTraktMediaId[ev.traktId];
              if (mangaIds == null) continue;
              for (final mangaId in mangaIds) {
                final existing = result[mangaId];
                if (existing == null ||
                    ev.airingAt.isBefore(existing.airingAt)) {
                  result[mangaId] = TrackerAiringEventGlitch(
                    airingAt: ev.airingAt,
                    sourceLabel: 'Trakt',
                    season: ev.season,
                    episode: ev.episode,
                  );
                }
              }
            }
          } catch (e) {
            AppLogger.log('tracker_calendar_glitch: Trakt failed: $e');
          }
        }
      }

      // 2. AniList (fills in remaining tracked anime)
      final anilistId = TrackerProviders.anilist.syncId;
      if (trackRepository.findPreferenceBySyncId(anilistId) != null) {
        final anilistTracks = trackRepository
            .getBySyncIdAndItemType(anilistId, ItemType.anime)
            .where((t) => t.mangaId != null && !result.containsKey(t.mangaId))
            .toList();
        if (anilistTracks.isNotEmpty) {
          final extra = await _fetchAniListAiringGlitch(anilistTracks);
          for (final entry in extra.entries) {
            result.putIfAbsent(entry.key, () => entry.value);
          }
        }
      }

      return result;
    });
