import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/db.dart';

// GLITCH
class LibraryEntryCountsGlitch {
  const LibraryEntryCountsGlitch({
    this.total = 0,
    this.unreadTotal = 0,
    this.unreadByScanlator = const {},
    this.downloaded = 0,
    this.bookmarked = 0,
    this.lastUpload = '',
  });

  static const empty = LibraryEntryCountsGlitch();

  final int total;
  final int unreadTotal;
  final Map<String, int> unreadByScanlator;
  final int downloaded;
  final int bookmarked;

  final String lastUpload;

  @override
  bool operator ==(Object other) =>
      other is LibraryEntryCountsGlitch &&
      total == other.total &&
      unreadTotal == other.unreadTotal &&
      downloaded == other.downloaded &&
      bookmarked == other.bookmarked &&
      lastUpload == other.lastUpload &&
      mapEquals(unreadByScanlator, other.unreadByScanlator);

  @override
  int get hashCode =>
      Object.hash(total, unreadTotal, downloaded, bookmarked, lastUpload);

  int unread(List<String> excludedScanlators) {
    if (excludedScanlators.isEmpty) return unreadTotal;
    var hidden = 0;
    for (final scanlator in excludedScanlators) {
      hidden += unreadByScanlator[scanlator] ?? 0;
    }
    return unreadTotal - hidden;
  }
}

class LibraryCountsGlitch {
  const LibraryCountsGlitch(this.byManga, this.revision);

  final Map<int, LibraryEntryCountsGlitch> byManga;
  final int revision;

  LibraryEntryCountsGlitch of(int? mangaId) =>
      (mangaId == null ? null : byManga[mangaId]) ??
      LibraryEntryCountsGlitch.empty;
}

@visibleForTesting
int libraryCountsComputationsGlitch = 0;

@visibleForTesting
int libraryDownloadScansGlitch = 0;

@visibleForTesting
int libraryDownloadLookupsGlitch = 0;

class _Accumulator {
  int total = 0;
  int unread = 0;
  Map<String, int>? unreadByScanlator;
  int downloaded = 0;
  int bookmarked = 0;
  int lastId = -1;
  String lastUpload = '';
}

@visibleForTesting
int libraryCountsScanThresholdGlitch = 64;

Future<LibraryCountsGlitch> computeLibraryCountsGlitch(
  Isar isar,
  int revision, {
  Set<int>? onlyMangaIds,
  Set<int>? downloadedIds,
}) async {
  libraryCountsComputationsGlitch++;
  return isar.txn(() async {
    final favorites =
        onlyMangaIds ??
        (await isar.mangas
                .where()
                .favoriteEqualToAnyItemType(true)
                .idProperty()
                .findAll())
            .toSet();
    if (favorites.isEmpty) return LibraryCountsGlitch(const {}, revision);
    final downloaded =
        downloadedIds ??
        (await isar.downloads
                .filter()
                .isDownloadEqualTo(true)
                .idProperty()
                .findAll())
            .toSet();
    final chapters = favorites.length > libraryCountsScanThresholdGlitch
        ? isar.chapters.where().anyMangaIdIsRead()
        : isar.chapters.where().anyOf(
            favorites,
            (q, id) => q.mangaIdEqualToAnyIsRead(id),
          );
    final mangaIds = await chapters.mangaIdProperty().findAll();
    final ids = await chapters.idProperty().findAll();
    final reads = await chapters.isReadProperty().findAll();
    final bookmarks = await chapters.isBookmarkedProperty().findAll();
    final scanlators = await chapters.scanlatorProperty().findAll();
    final uploads = await chapters.dateUploadProperty().findAll();
    final length = ids.length;

    final accumulators = <int, _Accumulator>{};
    for (var i = 0; i < length; i++) {
      if (i > 0 && i % 512 == 0) await Future<void>.delayed(Duration.zero);
      final mangaId = mangaIds[i];
      if (mangaId == null || !favorites.contains(mangaId)) continue;
      final acc = accumulators.putIfAbsent(mangaId, _Accumulator.new);
      acc.total++;
      if (!(reads[i] ?? false)) {
        acc.unread++;
        final scanlator = scanlators[i] ?? '';
        final map = acc.unreadByScanlator ??= <String, int>{};
        map[scanlator] = (map[scanlator] ?? 0) + 1;
      }
      if (bookmarks[i] ?? false) acc.bookmarked++;
      final id = ids[i];
      if (downloaded.contains(id)) acc.downloaded++;
      if (id > acc.lastId) {
        acc.lastId = id;
        acc.lastUpload = uploads[i] ?? '';
      }
    }
    return LibraryCountsGlitch({
      for (final entry in accumulators.entries)
        entry.key: LibraryEntryCountsGlitch(
          total: entry.value.total,
          unreadTotal: entry.value.unread,
          unreadByScanlator: entry.value.unreadByScanlator ?? const {},
          downloaded: entry.value.downloaded,
          bookmarked: entry.value.bookmarked,
          lastUpload: entry.value.lastUpload,
        ),
    }, revision);
  });
}

@visibleForTesting
Duration libraryCountsDebounceGlitch = const Duration(milliseconds: 150);

({
  Stream<LibraryCountsGlitch> stream,
  void Function(bool) setActive,
  void Function() close,
})
watchLibraryCounts(bool active) {
  final controller = StreamController<LibraryCountsGlitch>();
  final watches = <int, StreamSubscription<void>>{};
  final dirty = <int>{};
  final counts = <int, LibraryEntryCountsGlitch>{};
  Set<int> downloaded = {};
  var revision = 0;
  var running = false;
  var pending = false;
  var first = true;
  var downloadsDirty = true;
  var favoritesDirty = true;
  LibraryCountsGlitch? previous;
  Timer? timer;
  late void Function() schedule;

  Future<void> run() async {
    if (controller.isClosed || controller.isPaused || !active) return;
    if (running) {
      pending = true;
      return;
    }
    running = true;
    try {
      if (favoritesDirty) {
        favoritesDirty = false;
        final favorites =
            (await isar.mangas
                    .where()
                    .favoriteEqualToAnyItemType(true)
                    .idProperty()
                    .findAll())
                .toSet();
        if (controller.isClosed) return;
        for (final id in watches.keys.toList()) {
          if (!favorites.contains(id)) {
            await watches.remove(id)!.cancel();
            counts.remove(id);
            dirty.remove(id);
          }
        }
        if (controller.isClosed) return;
        for (final id in favorites) {
          if (watches.containsKey(id)) continue;
          dirty.add(id);
          watches[id] = isar.chapters
              .where()
              .mangaIdEqualToAnyIsRead(id)
              .watchLazy()
              .listen((_) {
                dirty.add(id);
                schedule();
              });
        }
      }
      if (downloadsDirty) {
        downloadsDirty = false;
        libraryDownloadScansGlitch++;
        final nextDownloaded =
            (await isar.downloads
                    .filter()
                    .isDownloadEqualTo(true)
                    .idProperty()
                    .findAll())
                .toSet();
        final changedDownloads = first
            ? const <int>{}
            : (downloaded.difference(nextDownloaded)
                ..addAll(nextDownloaded.difference(downloaded)));
        downloaded = nextDownloaded;
        if (changedDownloads.isNotEmpty) {
          libraryDownloadLookupsGlitch += changedDownloads.length;
          for (final chapter in await isar.chapters.getAll(
            changedDownloads.toList(),
          )) {
            if (chapter != null && watches.containsKey(chapter.mangaId)) {
              dirty.add(chapter.mangaId!);
            }
          }
        }
      }
      if (controller.isClosed) return;
      final selected = dirty.toSet();
      dirty.clear();
      if (selected.isNotEmpty || first) {
        final result = await computeLibraryCountsGlitch(
          isar,
          ++revision,
          onlyMangaIds: selected,
          downloadedIds: downloaded,
        );
        for (final id in selected) {
          counts.remove(id);
        }
        counts.addAll(result.byManga);
      }
      first = false;
      if (active &&
          !controller.isClosed &&
          !controller.isPaused &&
          !mapEquals(previous?.byManga, counts)) {
        previous = LibraryCountsGlitch(Map.of(counts), ++revision);
        controller.add(previous!);
      }
    } catch (error, stack) {
      downloadsDirty = true;
      favoritesDirty = true;
      previous = null;
      dirty.addAll(watches.keys);
      if (!controller.isClosed) controller.addError(error, stack);
    } finally {
      running = false;
      if (pending) {
        pending = false;
        schedule();
      }
    }
  }

  schedule = () {
    if (controller.isClosed || controller.isPaused || !active) return;
    if (running) {
      pending = true;
      return;
    }
    if (timer?.isActive == true) return;
    timer = Timer(libraryCountsDebounceGlitch, run);
  };
  final subscriptions = [
    isar.mangas.watchLazy().listen((_) {
      favoritesDirty = true;
      schedule();
    }),
    isar.downloads.filter().isDownloadEqualTo(true).watchLazy().listen((_) {
      downloadsDirty = true;
      schedule();
    }),
  ];
  controller.onListen = run;
  controller.onResume = schedule;
  return (
    stream: controller.stream,
    setActive: (next) {
      active = next;
      if (next) schedule();
    },
    close: () {
      timer?.cancel();
      for (final subscription in [...subscriptions, ...watches.values]) {
        subscription.cancel();
      }
      controller.close();
    },
  );
}
