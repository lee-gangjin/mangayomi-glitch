import 'library_activity_glitch.dart';

import 'package:shiori/shiori.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/modules/widgets/entry_badge_chip.dart';
import 'package:mangayomi/glitch/modules/library/providers/library_filter_cache_glitch.dart';
import 'package:mangayomi/modules/library/providers/library_filter_provider.dart';
import 'package:material_ui/material_ui.dart';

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

Widget categoryBadgeGlitch(int count) => Padding(
  padding: const EdgeInsetsDirectional.only(start: ShioriSpace.s4),
  child: EntryBadgeChip(label: count.toString()),
);

Map<int, int> categoryTotalsGlitch(List<Manga> visible) {
  final totals = <int, int>{};
  for (final manga in visible) {
    final ids = manga.categories;
    if (ids == null) continue;
    for (final id in ids.length > 1 ? ids.toSet() : ids) {
      totals[id] = (totals[id] ?? 0) + 1;
    }
  }
  return totals;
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

final _scanlatorFilters = Expando<Map<int?, List<String>>>();

List<String> scanlatorFilterGlitch(Settings settings, int? mangaId) {
  final filters = settings.filterScanlatorList;
  if (filters == null) return const [];
  final byManga = _scanlatorFilters[filters] ??= {
    for (final filter in filters.reversed)
      filter.mangaId: filter.scanlators ?? const [],
  };
  return byManga[mangaId] ?? const [];
}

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

LibraryEntryCountsGlitch libraryCountsOfGlitch(WidgetRef ref, int? mangaId) =>
    ref.watch(
      libraryCountsGlitchProvider.select(
        (value) =>
            value.asData?.value.of(mangaId) ?? LibraryEntryCountsGlitch.empty,
      ),
    );

final libraryCountsGlitchProvider =
    StreamProvider.autoDispose<LibraryCountsGlitch>((ref) {
      var active = ref.read(libraryActivityGlitchProvider);
      final isar = app.isar;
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
      ref.listen(libraryActivityGlitchProvider, (_, next) {
        active = next;
        if (next) schedule();
      });
      controller.onListen = run;
      controller.onResume = schedule;
      ref.onDispose(() {
        timer?.cancel();
        for (final subscription in [...subscriptions, ...watches.values]) {
          subscription.cancel();
        }
        controller.close();
      });
      return controller.stream;
    });

int libraryUnreadCountGlitch(WidgetRef ref, Manga manga, Settings settings) {
  final counts = ref.watch(libraryCountsGlitchProvider).asData?.value;
  return counts
          ?.of(manga.id)
          .unread(scanlatorFilterGlitch(settings, manga.id)) ??
      0;
}

List<Manga> filteredLibraryMangaGlitch(
  Ref ref, {
  required List<Manga> data,
  required int downloadFilterType,
  required int unreadFilterType,
  required int startedFilterType,
  required int bookmarkedFilterType,
  required int completedFilterType,
  required int trackingFilterType,
  required int sortType,
  required bool downloadedOnly,
  required String searchQuery,
  required bool ignoreFiltersOnSearch,
  required List<String> sourceIds,
  required Settings settings,
}) {
  final bypass = searchQuery.isNotEmpty && ignoreFiltersOnSearch;
  final needsCounts =
      (sortType >= 3 && sortType <= 5) ||
      (!bypass &&
          (downloadFilterType != 0 ||
              downloadedOnly ||
              unreadFilterType != 0 ||
              startedFilterType != 0 ||
              bookmarkedFilterType != 0));
  final trackedIds = !bypass && trackingFilterType != 0
      ? ref.watch(trackedMangaIdsProvider).asData?.value ?? const <int>{}
      : const <int>{};
  const downloadedIds = <int>{};
  final counts = needsCounts
      ? ref.watch(libraryCountsGlitchProvider).asData?.value
      : null;
  if (needsCounts && counts == null) return const [];
  final key = LibraryFilterCacheGlitch.key(
    data: data,
    options: [
      downloadFilterType,
      unreadFilterType,
      startedFilterType,
      bookmarkedFilterType,
      completedFilterType,
      trackingFilterType,
      sortType,
      downloadedOnly,
      searchQuery,
      ignoreFiltersOnSearch,
      if (counts != null)
        for (final manga in data) counts.of(manga.id),
    ],
    sourceIds: sourceIds,
    settings: settings,
    downloadedIds: downloadedIds,
    trackedIds: trackedIds,
  );
  final cached = LibraryFilterCacheGlitch.lookup(key);
  if (cached != null) return cached;

  LibraryEntryCountsGlitch countsOf(Manga manga) =>
      counts?.of(manga.id) ?? LibraryEntryCountsGlitch.empty;
  bool hasDownloaded(Manga manga) => countsOf(manga).downloaded > 0;
  bool hasUnread(Manga manga) => countsOf(manga).unreadTotal > 0;
  bool hasBookmarked(Manga manga) => countsOf(manga).bookmarked > 0;

  final keywords = searchQuery
      .toLowerCase()
      .split(',')
      .map((keyword) => keyword.trim())
      .where((keyword) => keyword.isNotEmpty)
      .toList();
  final selectedSources = sourceIds.toSet();

  List<Manga> mangas;
  if (searchQuery.isNotEmpty && ignoreFiltersOnSearch) {
    mangas = data
        .where((element) => _matchesSearchQuery(element, keywords))
        .toList();
  } else {
    mangas = data.where((element) {
      if (downloadFilterType == 1 || downloadedOnly) {
        if (!hasDownloaded(element)) return false;
      } else if (downloadFilterType == 2) {
        if (hasDownloaded(element)) return false;
      }
      if (unreadFilterType == 1 || startedFilterType == 1) {
        if (!hasUnread(element)) return false;
      } else if (unreadFilterType == 2 || startedFilterType == 2) {
        if (hasUnread(element)) return false;
      }
      if (bookmarkedFilterType == 1) {
        if (!hasBookmarked(element)) return false;
      } else if (bookmarkedFilterType == 2) {
        if (hasBookmarked(element)) return false;
      }
      if (completedFilterType == 1) {
        if (element.status != Status.completed) return false;
      } else if (completedFilterType == 2) {
        if (element.status == Status.completed) return false;
      }
      if (trackingFilterType == 1) {
        if (element.id == null || !trackedIds.contains(element.id)) {
          return false;
        }
      } else if (trackingFilterType == 2) {
        if (element.id != null && trackedIds.contains(element.id)) {
          return false;
        }
      }
      if (sourceIds.isNotEmpty) {
        if (element.source == null ||
            !selectedSources.contains(element.source)) {
          return false;
        }
      }
      if (searchQuery.isNotEmpty) {
        if (!_matchesSearchQuery(element, keywords)) return false;
      }
      return true;
    }).toList();
  }

  if (mangas.isNotEmpty && sortType >= 0) {
    if (sortType == 3) {
      final scanlatorsByManga = <int?, List<String>>{};
      for (final filter
          in settings.filterScanlatorList ?? <FilterScanlator>[]) {
        scanlatorsByManga.putIfAbsent(
          filter.mangaId,
          () => filter.scanlators ?? const [],
        );
      }
      final unreadCounts = <int, int>{
        for (final manga in mangas)
          if (manga.id != null)
            manga.id!: countsOf(manga)
                .unread(scanlatorsByManga[manga.id] ?? const []),
      };
      mangas = sortByUnreadCount(
        mangas,
        unreadCountOf: (manga) =>
            manga.id != null ? (unreadCounts[manga.id] ?? 0) : 0,
      );
    } else if (sortType == 4) {
      final totalCounts = <int, int>{
        for (final manga in mangas)
          if (manga.id != null) manga.id!: countsOf(manga).total,
      };
      mangas.sort((a, b) {
        final aVal = a.id != null ? (totalCounts[a.id] ?? 0) : 0;
        final bVal = b.id != null ? (totalCounts[b.id] ?? 0) : 0;
        return aVal.compareTo(bVal);
      });
    } else if (sortType == 5) {
      final lastUpload = {
        for (final manga in mangas) manga.id: countsOf(manga).lastUpload,
      };
      mangas.sort(
        (a, b) => (lastUpload[a.id] ?? '').compareTo(lastUpload[b.id] ?? ''),
      );
    } else {
      mangas.sort((a, b) {
        switch (sortType) {
          case 0:
            return a.name!.compareTo(b.name!);
          case 1:
            return a.lastRead!.compareTo(b.lastRead!);
          case 2:
            return a.lastUpdate?.compareTo(b.lastUpdate ?? 0) ?? 0;
          case 6:
            return a.dateAdded?.compareTo(b.dateAdded ?? 0) ?? 0;
          default:
            return 0;
        }
      });
    }
  }
  return LibraryFilterCacheGlitch.store(key, mangas);
}

bool _matchesSearchQuery(Manga manga, List<String> keywords) {
  return keywords.any(
    (keyword) =>
        (manga.name?.toLowerCase().contains(keyword) ?? false) ||
        (manga.source?.toLowerCase().contains(keyword) ?? false) ||
        (manga.genre?.any((g) => g.toLowerCase().contains(keyword)) ?? false),
  );
}

Widget libraryEmptyStateGlitch(WidgetRef ref, Widget empty) {
  final counts = ref.watch(libraryCountsGlitchProvider);
  return counts.when(
    data: (_) => empty,
    loading: () => const ShioriLoading(),
    error: (error, _) => ErrorState(
      detail: error.toString(),
      onRetry: () => ref.invalidate(libraryCountsGlitchProvider),
    ),
  );
}
