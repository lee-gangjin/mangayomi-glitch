import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/providers/track_state_providers.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/trackers/anilist.dart';
import 'package:mangayomi/services/trackers/base_tracker.dart';
import 'package:mangayomi/services/trackers/kitsu.dart';
import 'package:mangayomi/services/trackers/mangabaka.dart';
import 'package:mangayomi/services/trackers/myanimelist.dart';
import 'package:mangayomi/services/trackers/simkl.dart';
import 'package:mangayomi/services/trackers/trakt_tv.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shiori/shiori.dart';

const _prefsFileName = 'auto_track_glitch.json';
final _inFlightMangaIds = <int>{};

final _defaultMangaSyncIds = <int>{
  TrackerProviders.mangaBaka.syncId,
  TrackerProviders.anilist.syncId,
};
final _defaultAnimeSyncIds = <int>{
  TrackerProviders.trakt.syncId,
  TrackerProviders.simkl.syncId,
};

class AutoTrackSettingsGlitch {
  final bool enabled;
  final Set<int> mangaSyncIds;
  final Set<int> animeSyncIds;

  const AutoTrackSettingsGlitch({
    required this.enabled,
    required this.mangaSyncIds,
    required this.animeSyncIds,
  });

  factory AutoTrackSettingsGlitch.defaults() => AutoTrackSettingsGlitch(
    enabled: false,
    mangaSyncIds: {..._defaultMangaSyncIds},
    animeSyncIds: {..._defaultAnimeSyncIds},
  );

  AutoTrackSettingsGlitch copyWith({
    bool? enabled,
    Set<int>? mangaSyncIds,
    Set<int>? animeSyncIds,
  }) => AutoTrackSettingsGlitch(
    enabled: enabled ?? this.enabled,
    mangaSyncIds: mangaSyncIds ?? this.mangaSyncIds,
    animeSyncIds: animeSyncIds ?? this.animeSyncIds,
  );
}

AutoTrackSettingsGlitch? _cachedSettings;

void resetAutoTrackSettingsCacheGlitch() {
  _cachedSettings = null;
}

/// Dynamically returns all tracker providers applicable to manga/novel or anime
/// so any newly added `TrackerProviders` entry appears automatically.
List<TrackerProviders> autoTrackCandidatesForGlitch({required bool isAnime}) {
  return TrackerProviders.values.where((provider) {
    if (provider == TrackerProviders.local) return false;
    if (isAnime) {
      return provider != TrackerProviders.mangaBaka;
    }
    return provider != TrackerProviders.simkl &&
        provider != TrackerProviders.trakt;
  }).toList();
}

Future<File> _prefsFile() async {
  final dir = await getApplicationSupportDirectory();
  return File(p.join(dir.path, _prefsFileName));
}

Set<int> _parseSyncIds(Object? raw, Set<int> fallback) {
  if (raw is! List) return {...fallback};
  return {
    for (final item in raw)
      if (item is int) item else if (item is num) item.toInt(),
  };
}

Future<AutoTrackSettingsGlitch> loadAutoTrackSettingsGlitch() async {
  if (_cachedSettings != null) return _cachedSettings!;
  try {
    final file = await _prefsFile();
    if (!await file.exists()) {
      _cachedSettings = AutoTrackSettingsGlitch.defaults();
      return _cachedSettings!;
    }
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is Map<String, dynamic>) {
      _cachedSettings = AutoTrackSettingsGlitch(
        enabled: decoded['enabled'] == true,
        mangaSyncIds: _parseSyncIds(
          decoded['mangaSyncIds'],
          _defaultMangaSyncIds,
        ),
        animeSyncIds: _parseSyncIds(
          decoded['animeSyncIds'],
          _defaultAnimeSyncIds,
        ),
      );
      return _cachedSettings!;
    }
  } catch (e) {
    AppLogger.log(
      'auto_track_glitch: failed to read setting: $e',
      logLevel: LogLevel.warning,
    );
  }
  _cachedSettings = AutoTrackSettingsGlitch.defaults();
  return _cachedSettings!;
}

Future<void> saveAutoTrackSettingsGlitch(
  AutoTrackSettingsGlitch settings,
) async {
  _cachedSettings = settings;
  try {
    final file = await _prefsFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode({
        'enabled': settings.enabled,
        'mangaSyncIds': settings.mangaSyncIds.toList()..sort(),
        'animeSyncIds': settings.animeSyncIds.toList()..sort(),
      }),
    );
  } catch (e) {
    AppLogger.log(
      'auto_track_glitch: failed to save setting: $e',
      logLevel: LogLevel.warning,
    );
  }
}

Future<bool> isAutoTrackOnFavoriteEnabled() async =>
    (await loadAutoTrackSettingsGlitch()).enabled;

Future<void> setAutoTrackOnFavoriteEnabled(bool enabled) async {
  final current = await loadAutoTrackSettingsGlitch();
  await saveAutoTrackSettingsGlitch(current.copyWith(enabled: enabled));
}

BaseTracker? buildTrackerForGlitch(int syncId, ItemType itemType, dynamic appRef) {
  return switch (syncId) {
    1 => appRef.read(
      myAnimeListProvider(
        syncId: syncId,
        itemType: itemType,
        widgetRef: appRef,
      ).notifier,
    ),
    2 => appRef.read(
      anilistProvider(
        syncId: syncId,
        itemType: itemType,
        widgetRef: appRef,
      ).notifier,
    ),
    3 => appRef.read(
      kitsuProvider(
        syncId: syncId,
        itemType: itemType,
        widgetRef: appRef,
      ).notifier,
    ),
    4 => appRef.read(
      simklProvider(
        syncId: syncId,
        itemType: itemType,
        widgetRef: appRef,
      ).notifier,
    ),
    5 => appRef.read(
      traktTvProvider(
        syncId: syncId,
        itemType: itemType,
        widgetRef: appRef,
      ).notifier,
    ),
    7 => MangaBakaTracker(
      syncId: syncId,
      itemType: itemType,
      widgetRef: appRef,
    ),
    _ => null,
  };
}

/// Captures tracker notifiers synchronously using the keepAlive `appRef` so
/// auto-linking remains safe even if the calling dialog closes right after
/// adding the work to the library.
void triggerAutoTrackOnFavorite({
  required BuildContext context,
  required WidgetRef ref,
  required Manga manga,
}) {
  final mangaId = manga.id;
  final title = (manga.name ?? '').trim();
  if (mangaId == null || title.isEmpty) return;

  final isAnime = manga.itemType == ItemType.anime;
  final rootContext = Navigator.of(context, rootNavigator: true).context;
  final appRef = ref.read(trackerSyncProvider.notifier).appRef;

  // Read count snapshot before leaving the current frame.
  var readCount = 0;
  try {
    if (!manga.chapters.isLoaded) {
      manga.chapters.loadSync();
    }
    readCount = manga.chapters.where((c) => c.isRead == true).length;
  } catch (_) {}

  Future<void>(() async {
    final settings = await loadAutoTrackSettingsGlitch();
    if (!settings.enabled) return;

    final selectedIds = isAnime ? settings.animeSyncIds : settings.mangaSyncIds;
    final candidates = autoTrackCandidatesForGlitch(isAnime: isAnime);
    final targets = <(int, String, BaseTracker)>[];
    for (final provider in candidates) {
      if (!selectedIds.contains(provider.syncId)) continue;
      if (trackRepository.findPreferenceBySyncId(provider.syncId) == null) {
        continue;
      }
      final tracker = buildTrackerForGlitch(provider.syncId, manga.itemType, appRef);
      if (tracker != null) {
        targets.add((provider.syncId, provider.name, tracker));
      }
    }
    // Resolve MangaBaka before AniList, and Trakt before Simkl so cross-tracker
    // ID and title hints can be reused.
    int priority(int syncId) {
      if (syncId == TrackerProviders.mangaBaka.syncId) return 0;
      if (syncId == TrackerProviders.trakt.syncId) return 1;
      return 2;
    }
    targets.sort((a, b) => priority(a.$1).compareTo(priority(b.$1)));
    if (targets.isEmpty) return;
    if (!_inFlightMangaIds.add(mangaId)) return;

    try {
      final isManga = !isAnime;
      final initialStatus = readCount > 3
          ? (isAnime ? TrackStatus.watching : TrackStatus.reading)
          : (isAnime ? TrackStatus.planToWatch : TrackStatus.planToRead);

      final existingSyncIds = {
        for (final t in trackRepository.getAllByMangaIdItemType(
          mangaId,
          manga.itemType,
        ))
          if (t.syncId != null) t.syncId!,
      };

      final failed = <String>[];
      int? aniListIdHint;
      String? altTitleHint;
      int? traktTmdbHint;
      int? traktTvdbHint;
      String? traktImdbHint;
      String? traktTitleHint;
      int? traktYearHint;
      bool traktIsMovieHint = false;

      for (final (syncId, label, tracker) in targets) {
        if (existingSyncIds.contains(syncId)) continue;
        try {
          final hintId = aniListIdHint;
          final hintTitle = altTitleHint;
          final tTmdb = traktTmdbHint;
          final tTvdb = traktTvdbHint;
          final tImdb = traktImdbHint;
          final tTitle = traktTitleHint;
          final tYear = traktYearHint;
          final tIsMovie = traktIsMovieHint;
          TrackSearch? matched;
          if (tracker is MangaBakaTracker) {
            final resolved = await tracker
                .resolveSeriesWithHints(title: title)
                .timeout(const Duration(seconds: 12));
            matched = resolved.series;
            aniListIdHint ??= resolved.anilistId;
            altTitleHint ??= resolved.altTitle;
          } else if (syncId == TrackerProviders.anilist.syncId &&
              hintId != null &&
              hintId > 0) {
            final pathSegment = isAnime ? 'anime' : 'manga';
            matched = TrackSearch(
              mediaId: hintId,
              syncId: syncId,
              title: hintTitle ?? title,
              trackingUrl: 'https://anilist.co/$pathSegment/$hintId',
            );
          } else if (tracker is Simkl &&
              (tTmdb != null || tTvdb != null || tImdb != null || tTitle != null)) {
            matched = await tracker
                .resolveSeriesWithHints(
                  tmdbId: tTmdb,
                  tvdbId: tTvdb,
                  imdbId: tImdb,
                  titleHint: tTitle ?? title,
                  yearHint: tYear,
                  isMovie: tIsMovie,
                  isManga: isManga,
                )
                .timeout(const Duration(seconds: 15));
          } else {
            final queries = <String>[
              if (syncId == TrackerProviders.anilist.syncId &&
                  hintTitle != null &&
                  hintTitle.toLowerCase() != title.toLowerCase())
                hintTitle,
              title,
            ];
            for (final q in queries) {
              final results = await tracker
                  .search(q, isManga)
                  .timeout(const Duration(seconds: 12));
              final normQ = q.trim().toLowerCase();
              for (final item in results) {
                if ((item.title ?? '').trim().toLowerCase() == normQ) {
                  matched = item;
                  break;
                }
              }
              if (matched != null) break;
            }
          }

          if (tracker is TraktTv && matched != null && matched.mediaId != null) {
            final isMovie = matched.publishingType == 'movie' ||
                (matched.trackingUrl?.contains('/movies/') ?? false);
            final ext = await tracker
                .fetchExternalIds(mediaId: matched.mediaId!, isMovie: isMovie)
                .timeout(const Duration(seconds: 10));
            traktTmdbHint ??= ext.tmdb;
            traktTvdbHint ??= ext.tvdb;
            traktImdbHint ??= ext.imdb;
            traktTitleHint ??= ext.title ?? matched.title;
            traktYearHint ??= ext.year;
            traktIsMovieHint = isMovie;
          }

          if (matched == null || matched.mediaId == null) {
            failed.add(label);
            continue;
          }

          final candidate = Track(
            mangaId: mangaId,
            syncId: syncId,
            mediaId: matched.mediaId,
            itemType: manga.itemType,
            title: matched.title ?? title,
            trackingUrl: matched.trackingUrl,
            totalChapter: matched.totalChapter ?? 0,
            status: initialStatus,
            lastChapterRead: readCount,
            score: 0,
            startedReadingDate: readCount > 0
                ? DateTime.now().millisecondsSinceEpoch
                : 0,
            finishedReadingDate: 0,
          );

          final remote = await tracker
              .findLibItem(
                Track(
                  mangaId: mangaId,
                  syncId: syncId,
                  mediaId: matched.mediaId,
                  itemType: manga.itemType,
                  title: matched.title ?? title,
                  trackingUrl: matched.trackingUrl,
                  status: initialStatus,
                ),
                isManga,
              )
              .timeout(const Duration(seconds: 12));

          var needsRemoteUpdate = remote == null;
          if (remote != null) {
            candidate.libraryId = remote.libraryId;
            if ((remote.lastChapterRead ?? 0) >=
                (candidate.lastChapterRead ?? 0)) {
              candidate.lastChapterRead = remote.lastChapterRead;
              candidate.status = remote.status;
            } else {
              needsRemoteUpdate = true;
            }
            if ((remote.score ?? 0) > 0) {
              candidate.score = remote.score;
            }
            if ((remote.startedReadingDate ?? 0) > 0) {
              candidate.startedReadingDate = remote.startedReadingDate;
            }
            if ((remote.finishedReadingDate ?? 0) > 0) {
              candidate.finishedReadingDate = remote.finishedReadingDate;
            }
          }

          final saved = needsRemoteUpdate
              ? await tracker
                    .update(candidate, isManga)
                    .timeout(const Duration(seconds: 15))
              : candidate;
          await trackRepository.save(saved);
        } catch (e) {
          AppLogger.log(
            'auto_track_glitch: $label failed for "$title": $e',
            logLevel: LogLevel.warning,
          );
          failed.add(label);
        }
      }

      if (failed.isNotEmpty && rootContext.mounted) {
        await showDialog(
          context: rootContext,
          builder: (dialogContext) => ShioriDialog(
            title: '자동 트래킹 미연동 안내',
            content: Text(
              '"$title" 작품을 다음 트래커에 자동으로 찾지 못했습니다:\n'
              '${failed.join(', ')}\n\n'
              '작품 상세 화면의 트래킹 메뉴에서 수동으로 연결해 주세요.',
            ),
            actions: [
              ShioriButton(
                label: '확인',
                onPressed: () => Navigator.pop(dialogContext),
              ),
            ],
          ),
        );
      }
    } finally {
      _inFlightMangaIds.remove(mangaId);
    }
  });
}
