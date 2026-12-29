import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/library_update_activity_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/glitch/repositories/chapter_query_glitch.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/services/library_update_rules.dart';
import 'package:mangayomi/services/library_updater.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:mangayomi/utils/log/logger.dart';

const _msPerDay = 86400000;

int? _parseUploadMs(String? raw) {
  final text = raw?.trim() ?? '';
  if (text.isEmpty) return null;
  final numeric = int.tryParse(text);
  if (numeric != null && numeric > 0) {
    return numeric < 100000000000 ? numeric * 1000 : numeric;
  }
  return DateTime.tryParse(text)?.millisecondsSinceEpoch;
}

/// Returns true when smart update rules decide [manga] can be skipped for
/// this refresh cycle.
///
/// - Skips `completed`, `publishingFinished`, and `canceled` when
///   [smartSkipFinished] is true.
/// - Honours explicit `manga.smartUpdateDays` when present.
/// - Otherwise computes the median of up to the last 5 chapter upload
///   intervals (clamped to 1..30 days) and waits `80%` of that interval
///   (minimum 1 day) after `manga.lastUpdate`.
bool shouldSmartSkipMangaGlitch(
  Manga manga, {
  required bool smartUpdate,
  required bool smartSkipFinished,
  required int nowMs,
  List<Chapter>? chaptersOverride,
}) {
  if (smartSkipFinished &&
      (manga.status == Status.completed ||
          manga.status == Status.publishingFinished ||
          manga.status == Status.canceled)) {
    return true;
  }
  if (!smartUpdate) return false;
  final lastUpdate = manga.lastUpdate ?? 0;
  if (lastUpdate <= 0) return false;
  final elapsedMs = nowMs - lastUpdate;
  if (elapsedMs < 0) return false;

  final explicitDays = manga.smartUpdateDays ?? 0;
  if (explicitDays > 0 && explicitDays != 7) {
    return elapsedMs < explicitDays * _msPerDay;
  }

  final chapters = chaptersOverride ?? chapterRepository.getAllByMangaId(manga.id);
  final timestamps = <int>{
    for (final c in chapters)
      if (_parseUploadMs(c.dateUpload) case final ts?) ts,
  }.toList()
    ..sort();
  if (timestamps.length < 3) {
    return explicitDays > 0 && elapsedMs < explicitDays * _msPerDay;
  }

  final intervals = <int>[];
  for (var i = 1; i < timestamps.length; i++) {
    final diff = timestamps[i] - timestamps[i - 1];
    if (diff > 0) intervals.add(diff);
  }
  if (intervals.isEmpty) return false;
  final recent = intervals.length > 5
      ? intervals.sublist(intervals.length - 5)
      : intervals;
  recent.sort();
  final mid = recent.length ~/ 2;
  final medianMs = recent.length.isOdd
      ? recent[mid].toDouble()
      : (recent[mid - 1] + recent[mid]) / 2.0;
  final intervalDays = (medianMs / _msPerDay).clamp(1.0, 30.0);
  final waitMs = (intervalDays * 0.8 * _msPerDay).round().clamp(
    _msPerDay,
    30 * _msPerDay,
  );
  return elapsedMs < waitMs;
}

Future<LibraryUpdateResult?> runLibraryUpdateWithDownloadsGlitch({
  required Ref ref,
  required List<Manga> mangaList,
  required String itemtype,
  required bool Function() cancelled,
  required Future<int> Function(Manga, Set<int?>) queueNewChapters,
  bool bypassSmartSkip = false,
  void Function(int, int, int)? onProgress,
}) async {
  await ref.read(libraryUpdateConfigGlitchProvider.notifier).ready;
  final config = ref.read(libraryUpdateConfigGlitchProvider);
  final settings = settingsRepository.current;
  final nowMs = DateTime.now().millisecondsSinceEpoch;
  final targets =
      !bypassSmartSkip && (config.smartUpdate || config.smartSkipFinished)
      ? [
          for (final manga in mangaList)
            if (!shouldSmartSkipMangaGlitch(
              manga,
              smartUpdate: config.smartUpdate,
              smartSkipFinished: config.smartSkipFinished,
              nowMs: nowMs,
            ))
              manga,
        ]
      : mangaList;
  final skipped = mangaList.length - targets.length;
  if (skipped > 0) {
    AppLogger.log(
      'Smart update skipped $skipped / ${mangaList.length} $itemtype items',
    );
  }
  if (targets.isEmpty) {
    return const LibraryUpdateResult(failures: [], queued: 0);
  }
  var queued = 0;
  Manga? last;
  BackgroundWork.begin(BackgroundWorkKind.libraryUpdate);
  LibraryUpdateActivityGlitch.report(0, 0, targets.length);
  try {
    final failures = await runLibraryUpdateGlitch(
      mangaList: targets,
      concurrency: config.concurrency,
      perSource: config.perSource,
      itemtype: itemtype,
      cancelled: cancelled,
      onDone: (manga) => last = manga,
      onProgress: (done, failed, total) {
        onProgress?.call(done, failed, total);
        LibraryUpdateActivityGlitch.report(done, failed, total);
        BackgroundWork.report(
          BackgroundWorkKind.libraryUpdate,
          BackgroundWorkProgress(done: done, total: total, detail: last?.name),
        );
      },
      update: (manga) async {
        final before =
            settings.downloadNewChapters == true &&
                downloadsNewChaptersOf(
                  manga,
                  included: settings.downloadNewChaptersCategories ?? const [],
                  excluded:
                      settings.downloadNewChaptersExcludedCategories ??
                      const [],
                )
            ? chapterIdsForUpdateGlitch(manga.id)
            : const <int?>{};
        await runBackgroundExtensionGlitch(
          () => ref.read(
            updateMangaDetailProvider(
              mangaId: manga.id,
              isInit: false,
              showToast: false,
            ).future,
          ),
        );
        if (before.isNotEmpty) {
          final count = await queueNewChapters(manga, before);
          queued += count;
        }
      },
    );
    return LibraryUpdateResult(failures: failures, queued: queued);
  } finally {
    BackgroundWork.end(BackgroundWorkKind.libraryUpdate);
    LibraryUpdateActivityGlitch.end();
  }
}
