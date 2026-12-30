import 'dart:async'; // GLITCH
import 'dart:collection'; // GLITCH
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/library_update_activity_glitch.dart'; // GLITCH
import 'package:mangayomi/services/isolate_service.dart'; // GLITCH
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/security_state_provider.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/services/library_update_rules.dart';
import 'package:mangayomi/services/update_errors_provider.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:mangayomi/utils/log/logger.dart';

/// Tracks whether a library update is running and lets the UI request its
/// cancellation. The update loop checks [LibraryUpdateState.cancelRequested]
/// between entries and stops early.
class LibraryUpdateState {
  final bool running;
  final bool cancelRequested;
  const LibraryUpdateState({
    this.running = false,
    this.cancelRequested = false,
  });
  LibraryUpdateState copyWith({bool? running, bool? cancelRequested}) =>
      LibraryUpdateState(
        running: running ?? this.running,
        cancelRequested: cancelRequested ?? this.cancelRequested,
      );
}

/// What a library update did.
class LibraryUpdateResult {
  const LibraryUpdateResult({this.failures = const [], this.queued = 0});

  /// The entries that failed to update.
  final List<UpdateError> failures;

  /// New chapters added to the download queue; the queue itself is started
  /// by the caller.
  final int queued;
}

class LibraryUpdateNotifier extends Notifier<LibraryUpdateState> {
  @override
  LibraryUpdateState build() => const LibraryUpdateState();
  void begin() => state = const LibraryUpdateState(running: true);
  void requestCancel() {
    if (state.running) state = state.copyWith(cancelRequested: true);
  }

  void end() => state = const LibraryUpdateState();

  /// Refreshes every entry in [mangaList], reporting progress through
  /// [onProgress] rather than touching the UI, so the same loop can run both
  /// behind the library's update button and unattended on launch.
  ///
  /// Returns the entries that failed and the new chapters queued for
  /// download. Honours the Stop button: the caller has already marked the run
  /// as started, and this checks for a cancellation between entries.
  ///
  /// Entries the update restrictions leave out are dropped first; with
  /// [wholeLibrary], so are those in a category set to skip updates.
  Future<LibraryUpdateResult> runUpdate({
    required List<Manga> mangaList,
    required String itemtype,
    bool wholeLibrary = false,
    bool bypassSmartSkip = false,
    void Function(int done, int failed, int total)? onProgress,
  }) async {
    // GLITCH
    return runLibraryUpdateWithDownloadsGlitch(
      ref: ref,
      mangaList: filterForUpdate(mangaList, wholeLibrary: wholeLibrary),
      itemtype: itemtype,
      cancelled: () => state.cancelRequested,
      queueNewChapters: _queueNewChapters,
      bypassSmartSkip: bypassSmartSkip,
      onProgress: onProgress,
    );
  }

  /// Queues the unread chapters of [manga] that are not in [before], oldest
  /// first, and returns how many were queued.
  Future<int> _queueNewChapters(Manga manga, Set<int?> before) async {
    final fresh =
        chapterRepository
            .getAllByMangaId(manga.id)
            .where((c) => !before.contains(c.id) && c.isRead != true)
            .toList()
          ..sort((a, b) => a.id!.compareTo(b.id!));
    var queued = 0;
    for (final chapter in fresh) {
      if (await downloadRepository.enqueue(chapter) != null) queued++;
    }
    return queued;
  }

  /// Runs the scheduled library refresh when one is due, then records when it
  /// started so the next launch knows to leave it alone. Resolves to the
  /// run's result, or null when none ran.
  Future<LibraryUpdateResult?> autoUpdateIfDue() async {
    if (!ref.read(appUnlockedStateProvider)) return null;

    final settings = settingsRepository.current;
    if (!isLibraryUpdateDue(
      intervalHours: settings.autoLibraryUpdateInterval ?? 0,
      lastRun: settings.lastAutoLibraryUpdate,
      now: DateTime.now().millisecondsSinceEpoch,
    )) {
      return null;
    }

    if (state.running) return null;
    begin();

    try {
      if (settings.autoLibraryUpdateWifiOnly ?? true) {
        final connectivity = await Connectivity().checkConnectivity();
        final unmetered =
            connectivity.contains(ConnectivityResult.wifi) ||
            connectivity.contains(ConnectivityResult.ethernet);
        if (!unmetered) {
          AppLogger.log(
            "Scheduled library update skipped: metered connection.",
          );
          return null;
        }
      }

      // Local archives have no source to refresh from, so they're left out.
      final entries = <Manga>[];
      for (final itemType in ItemType.values) {
        entries.addAll(
          await mangaRepository.getFavoritesNonLocalArchiveByItemType(itemType),
        );
      }
      if (entries.isEmpty) return null;

      // Stamped before the run rather than after: a run cut short by the app
      // closing shouldn't make every following launch start over. Nothing above
      // stamps, so a run that never starts stays due.
      await settingsRepository.update(
        (s) => s.lastAutoLibraryUpdate = DateTime.now().millisecondsSinceEpoch,
      );

      AppLogger.log(
        "Starting scheduled library update (${entries.length} entries)...",
      );
      final result = await runUpdate(
        mangaList: entries,
        itemtype: "Library",
        wholeLibrary: true,
      );
      ref.read(updateErrorsProvider.notifier).set(result.failures);
      AppLogger.log(
        "Scheduled library update finished, ${result.failures.length} of "
        "${entries.length} failed.",
      );
      return result;
    } finally {
      end();
    }
  }
}

/// [mangaList] without the entries the update restrictions leave out; with
/// [wholeLibrary], also without those in a category set to skip updates.
List<Manga> filterForUpdate(
  List<Manga> mangaList, {
  bool wholeLibrary = false,
}) {
  final rules = LibraryUpdateRules.fromSettings(
    settingsRepository.current,
    skippedCategoryIds: wholeLibrary
        ? {
            for (final category in categoryRepository.getAll())
              if (category.shouldUpdate == false) category.id!,
          }
        : const {},
  );
  if (rules.isEmpty) return mangaList;
  return [
    for (final manga in mangaList)
      if (rules.allows(manga, chapterRepository.getAllByMangaId(manga.id)))
        manga,
  ];
}

final libraryUpdateProvider =
    NotifierProvider<LibraryUpdateNotifier, LibraryUpdateState>(
      LibraryUpdateNotifier.new,
    );

/// The refresh intervals offered in settings, in hours. 0 means never.
const libraryUpdateIntervals = <int>[0, 12, 24, 48, 168];

/// Whether a scheduled refresh is due, given the configured [intervalHours]
/// (0 meaning never), when the last one started, and the current time. All
/// times are epoch milliseconds.
///
/// A library that has never refreshed automatically counts as due, so turning
/// the setting on runs one at the next opportunity rather than a day later.
bool isLibraryUpdateDue({
  required int intervalHours,
  required int? lastRun,
  required int now,
}) {
  if (intervalHours <= 0) return false;
  return now - (lastRun ?? 0) >= intervalHours * Duration.millisecondsPerHour;
}

/// Runs the scheduled library refresh when one is due, then records when it
/// started so the next launch knows to leave it alone.
Future<LibraryUpdateResult?> autoUpdateLibraryIfDue(dynamic ref) =>
    ref.read(libraryUpdateProvider.notifier).autoUpdateIfDue();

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

// GLITCH
Future<LibraryUpdateResult> runLibraryUpdateWithDownloadsGlitch({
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

// GLITCH
Future<List<UpdateError>> runLibraryUpdateGlitch({
  required List<Manga> mangaList,
  required int concurrency,
  required Future<void> Function(Manga manga) update,
  required bool Function() cancelled,
  int perSource = libraryUpdatePerSourceDefaultGlitch,
  void Function(int done, int failed, int total)? onProgress,
  void Function(Manga manga)? onDone,
  String itemtype = 'manga',
}) async {
  final total = mangaList.length;
  final pending = List<Manga>.of(mangaList);
  final queues = <int?, Queue<int>>{};
  final ready = SplayTreeSet<int>();
  for (final (index, manga) in pending.indexed) {
    final queue = queues.putIfAbsent(manga.sourceId, Queue<int>.new);
    if (queue.isEmpty) ready.add(index);
    queue.add(index);
  }
  final active = <int?, int>{};
  final failures = <UpdateError>[];
  final finished = Completer<void>();
  var running = 0;
  var done = 0;
  final limit = concurrency < 1 ? 1 : concurrency;
  final sourceLimit = perSource < 1 ? 1 : perSource;

  void pump() {
    while (running < limit && ready.isNotEmpty && !cancelled()) {
      final index = ready.first;
      ready.remove(index);
      final manga = pending[index];
      final source = manga.sourceId;
      final queue = queues[source]!..removeFirst();
      final count = active[source] = (active[source] ?? 0) + 1;
      if (count < sourceLimit && queue.isNotEmpty) ready.add(queue.first);
      running++;
      Future.sync(() => update(manga))
          .catchError((Object e) {
            AppLogger.log(
              'Failed to update $itemtype:',
              logLevel: LogLevel.error,
            );
            AppLogger.log(e.toString(), logLevel: LogLevel.error);
            failures.add(
              UpdateError(
                mangaId: manga.id!,
                name: manga.name ?? 'Unknown $itemtype',
                error: e.toString(),
              ),
            );
          })
          .whenComplete(() {
            if (active[source] == sourceLimit && queue.isNotEmpty) {
              ready.add(queue.first);
            }
            active[source] = active[source]! - 1;
            running--;
            done++;
            onDone?.call(manga);
            onProgress?.call(done, failures.length, total);
            pump();
          });
    }
    if (running == 0 && !finished.isCompleted) finished.complete();
  }

  pump();
  await finished.future;
  return failures;
}
