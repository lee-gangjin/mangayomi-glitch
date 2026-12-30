import 'package:mangayomi/repositories/library_counts.dart'; // GLITCH
export 'package:mangayomi/repositories/library_counts.dart'; // GLITCH
import 'package:material_ui/material_ui.dart'; // GLITCH
import 'package:mangayomi/modules/widgets/entry_badge_chip.dart'; // GLITCH
import 'package:mangayomi/modules/widgets/error_state.dart'; // GLITCH
import 'package:flutter_riverpod/flutter_riverpod.dart'; // GLITCH
import 'package:shiori/shiori.dart'; // GLITCH
import 'package:mangayomi/modules/library/providers/isar_providers.dart' show libraryActivityGlitchProvider; // GLITCH
import 'package:flutter/foundation.dart'; // GLITCH

import 'dart:collection'; // GLITCH

import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'library_filter_provider.g.dart';

/// Sorts unread counts while keeping fully-read entries at the end.
///
/// Reversing the active unread values must not promote the inactive zero
/// value above titles that still have something to read.
List<T> sortByUnreadCount<T>(
  Iterable<T> values, {
  required int Function(T value) unreadCountOf,
  bool descending = false,
}) {
  final sorted = values.toList();
  final counts = <T, int>{
    for (final value in sorted) value: unreadCountOf(value),
  };
  sorted.sort((a, b) {
    final aCount = counts[a]!;
    final bCount = counts[b]!;
    if (aCount == 0 && bCount != 0) return 1;
    if (bCount == 0 && aCount != 0) return -1;
    return descending ? bCount.compareTo(aCount) : aCount.compareTo(bCount);
  });
  return sorted;
}

/// Pre-fetches all downloaded chapter IDs in a single Isar query.
/// Returns a [Set<int>] for O(1) lookup instead of per-chapter queries.
@riverpod
Stream<Set<int>> downloadedChapterIds(Ref ref) {
  return downloadRepository.watchDownloaded().map(
    (list) => list.map((d) => d.id).whereType<int>().toSet(),
  );
}

/// Pre-fetches all manga IDs that have at least one tracking entry reactively.
@riverpod
Stream<Set<int>> trackedMangaIds(Ref ref) {
  return trackRepository.watchAll().map(
    (tracks) => tracks.map((t) => t.mangaId).whereType<int>().toSet(),
  );
}

/// Filters and sorts a list of [Manga] based on library filter/sort settings.
@riverpod
List<Manga> filteredLibraryManga(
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
  // GLITCH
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
      mangas = sortByUnreadCount(
        mangas,
        unreadCountOf: (manga) => manga.id == null
            ? 0
            : countsOf(manga).unread(scanlatorFilterGlitch(settings, manga.id)),
      );
    } else if (sortType == 4) {
      mangas.sort((a, b) => countsOf(a).total.compareTo(countsOf(b).total));
    } else if (sortType == 5) {
      mangas.sort(
        (a, b) => countsOf(a).lastUpload.compareTo(countsOf(b).lastUpload),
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
  bool matches(String? field) {
    if (field == null) return false;
    final lower = field.toLowerCase();
    for (final keyword in keywords) {
      if (lower.contains(keyword)) return true;
    }
    return false;
  }

  return matches(manga.name) ||
      matches(manga.source) ||
      (manga.genre?.any(matches) ?? false);
}

// GLITCH
@immutable
class LibraryFilterCacheKey {
  final List<Manga> data;
  final List<Object?> options;
  final List<String> sourceIds;
  final Settings settings;
  final Set<int> downloadedIds;
  final Set<int> trackedIds;
  final int _hash;

  LibraryFilterCacheKey({
    required this.data,
    required this.options,
    required this.sourceIds,
    required this.settings,
    required this.downloadedIds,
    required this.trackedIds,
  }) : _hash = Object.hash(
         data.length,
         data.isEmpty ? 0 : identityHashCode(data.first),
         data.isEmpty ? 0 : identityHashCode(data.last),
         Object.hashAll(options),
         Object.hashAll(sourceIds),
         identityHashCode(settings),
         identityHashCode(downloadedIds),
         identityHashCode(trackedIds),
       );

  @override
  int get hashCode => _hash;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LibraryFilterCacheKey) return false;
    if (_hash != other._hash) return false;
    if (!identical(settings, other.settings) ||
        !identical(downloadedIds, other.downloadedIds) ||
        !identical(trackedIds, other.trackedIds)) {
      return false;
    }
    if (!listEquals(options, other.options) ||
        !listEquals(sourceIds, other.sourceIds)) {
      return false;
    }
    if (identical(data, other.data)) return true;
    if (data.length != other.data.length) return false;
    for (var i = 0; i < data.length; i++) {
      if (!identical(data[i], other.data[i])) return false;
    }
    return true;
  }
}

class LibraryFilterCacheGlitch {
  LibraryFilterCacheGlitch._();

  static const int maxEntries = 32;

  static final LinkedHashMap<LibraryFilterCacheKey, List<Manga>> _entries =
      LinkedHashMap();

  static int hits = 0;
  static int misses = 0;

  static LibraryFilterCacheKey key({
    required List<Manga> data,
    required List<Object?> options,
    required List<String> sourceIds,
    required Settings settings,
    required Set<int> downloadedIds,
    required Set<int> trackedIds,
  }) => LibraryFilterCacheKey(
    data: data,
    options: options,
    sourceIds: sourceIds,
    settings: settings,
    downloadedIds: downloadedIds,
    trackedIds: trackedIds,
  );

  static List<Manga>? lookup(LibraryFilterCacheKey key) {
    final hit = _entries.remove(key);
    if (hit == null) {
      misses++;
      return null;
    }
    hits++;
    _entries[key] = hit;
    return hit;
  }

  static List<Manga> store(LibraryFilterCacheKey key, List<Manga> result) {
    _entries.remove(key);
    _entries[key] = result;
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    return result;
  }

  static int get length => _entries.length;

  @visibleForTesting
  static void clear() {
    _entries.clear();
    hits = 0;
    misses = 0;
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

LibraryEntryCountsGlitch libraryCountsOfGlitch(WidgetRef ref, int? mangaId) =>
    ref.watch(
      libraryCountsGlitchProvider.select(
        (value) =>
            value.asData?.value.of(mangaId) ?? LibraryEntryCountsGlitch.empty,
      ),
    );

final libraryCountsGlitchProvider =
    StreamProvider.autoDispose<LibraryCountsGlitch>((ref) {
      final counts = watchLibraryCounts(
        ref.read(libraryActivityGlitchProvider),
      );
      ref.listen(
        libraryActivityGlitchProvider,
        (_, next) => counts.setActive(next),
      );
      ref.onDispose(counts.close);
      return counts.stream;
    });

int libraryUnreadCountGlitch(WidgetRef ref, Manga manga, Settings settings) {
  final counts = ref.watch(libraryCountsGlitchProvider).asData?.value;
  return counts
          ?.of(manga.id)
          .unread(scanlatorFilterGlitch(settings, manga.id)) ??
      0;
}

Widget libraryEmptyStateGlitch(WidgetRef ref, Widget empty) =>
    libraryEmptyPendingGlitch(ref) ?? empty;

Widget? libraryEmptyPendingGlitch(WidgetRef ref) {
  final counts = ref.watch(libraryCountsGlitchProvider);
  return counts.when(
    data: (_) => null,
    loading: () => const ShioriLoading(),
    error: (error, _) => ErrorState(
      detail: error.toString(),
      onRetry: () => ref.invalidate(libraryCountsGlitchProvider),
    ),
  );
}

final filteredLibraryMangaGlitch = filteredLibraryManga;
