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
import 'package:mangayomi/services/trackers/mangabaka.dart';
import 'package:mangayomi/services/trackers/trakt_tv.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shiori/shiori.dart';

const _prefsFileName = 'auto_track_glitch.json';
bool? _cachedEnabled;
final _inFlightMangaIds = <int>{};

Future<File> _prefsFile() async {
  final dir = await getApplicationSupportDirectory();
  return File(p.join(dir.path, _prefsFileName));
}

Future<bool> isAutoTrackOnFavoriteEnabled() async {
  if (_cachedEnabled != null) return _cachedEnabled!;
  try {
    final file = await _prefsFile();
    if (!await file.exists()) {
      _cachedEnabled = false;
      return false;
    }
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is Map<String, dynamic>) {
      _cachedEnabled = decoded['enabled'] == true;
      return _cachedEnabled!;
    }
  } catch (e) {
    AppLogger.log(
      'auto_track_glitch: failed to read setting: $e',
      logLevel: LogLevel.warning,
    );
  }
  _cachedEnabled = false;
  return false;
}

Future<void> setAutoTrackOnFavoriteEnabled(bool enabled) async {
  _cachedEnabled = enabled;
  try {
    final file = await _prefsFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode({'enabled': enabled}));
  } catch (e) {
    AppLogger.log(
      'auto_track_glitch: failed to save setting: $e',
      logLevel: LogLevel.warning,
    );
  }
}

/// Captures tracker notifiers synchronously so auto-linking remains safe even
/// if the calling dialog closes right after adding the work to the library.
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

  final targets = <(int, String, BaseTracker)>[];
  if (isAnime) {
    if (trackRepository.findPreferenceBySyncId(TrackerProviders.trakt.syncId) !=
        null) {
      targets.add((
        TrackerProviders.trakt.syncId,
        'Trakt',
        appRef.read(
          traktTvProvider(
            syncId: TrackerProviders.trakt.syncId,
            itemType: manga.itemType,
            widgetRef: appRef,
          ).notifier,
        ),
      ));
    }
  } else {
    if (trackRepository.findPreferenceBySyncId(
          TrackerProviders.mangaBaka.syncId,
        ) !=
        null) {
      targets.add((
        TrackerProviders.mangaBaka.syncId,
        'MangaBaka',
        MangaBakaTracker(
          syncId: TrackerProviders.mangaBaka.syncId,
          itemType: manga.itemType,
          widgetRef: appRef,
        ),
      ));
    }
    if (trackRepository.findPreferenceBySyncId(
          TrackerProviders.anilist.syncId,
        ) !=
        null) {
      targets.add((
        TrackerProviders.anilist.syncId,
        'AniList',
        appRef.read(
          anilistProvider(
            syncId: TrackerProviders.anilist.syncId,
            itemType: manga.itemType,
            widgetRef: appRef,
          ).notifier,
        ),
      ));
    }
  }
  if (targets.isEmpty) return;

  // Read count snapshot before leaving the current frame.
  var readCount = 0;
  try {
    if (!manga.chapters.isLoaded) {
      manga.chapters.loadSync();
    }
    readCount = manga.chapters.where((c) => c.isRead == true).length;
  } catch (_) {}

  Future<void>(() async {
    if (!await isAutoTrackOnFavoriteEnabled()) return;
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

      for (final (syncId, label, tracker) in targets) {
        if (existingSyncIds.contains(syncId)) continue;
        try {
          final hintId = aniListIdHint;
          final hintTitle = altTitleHint;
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
            final pathSegment = manga.itemType == ItemType.anime
                ? 'anime'
                : 'manga';
            matched = TrackSearch(
              mediaId: hintId,
              syncId: syncId,
              title: hintTitle ?? title,
              trackingUrl: 'https://anilist.co/$pathSegment/$hintId',
            );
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
