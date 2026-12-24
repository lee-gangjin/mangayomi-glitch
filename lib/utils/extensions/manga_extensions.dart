import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/chapter_gaps.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

/// Sort/identity keys that only bucket by season if numbering actually
/// repeats across seasons (a real reset) — otherwise chapters key by raw
/// number. Precise (not truncated) so split chapters (12, 12.1, 12.5, ...)
/// sort and dedup correctly instead of colliding at the same integer. A
/// null value means the name had no detectable number at all (e.g.
/// "Special") — distinct from a genuine chapter 0, so callers know not to
/// treat every such chapter as a duplicate of every other one.
Map<int?, double?> _chapterSortKeys(
  String mangaTitle,
  List<Chapter> chapterList,
) {
  final raw = <int?, (int, double?)>{
    for (final c in chapterList)
      c.id: ChapterRecognition.remembered(mangaTitle, c.name ?? ''),
  };
  final episodeToSeasons = <double, Set<int>>{};
  for (final pair in raw.values) {
    if (pair.$2 == null) continue;
    episodeToSeasons.putIfAbsent(pair.$2!, () => {}).add(pair.$1);
  }
  final numbered = raw.values.where((pair) => pair.$2 != null).length;
  final seasonLabelled = raw.values
      .where((pair) => pair.$2 != null && pair.$1 > 0)
      .length;
  final mostlySeasonLabelled = numbered > 0 && seasonLabelled / numbered >= 0.5;
  // A single collision is more likely a stray "S1-5 Recap"-style title
  // falsely matching the season regex than a real reset — require several
  // before trusting it, since a genuine per-season reset repeats numbers
  // across many chapters, not just one.
  final collisions = episodeToSeasons.values
      .where((seasons) => seasons.length > 1)
      .length;
  final resets = collisions >= 3 || (collisions >= 1 && mostlySeasonLabelled);
  return {
    for (final entry in raw.entries)
      entry.key: switch (entry.value.$2) {
        null => null,
        final ep =>
          resets
              ? (entry.value.$1 > 0 ? entry.value.$1 * 100000 + ep : ep)
              : ep,
      },
  };
}

class _ChapterLists {
  List<Object?> seen = const [];
  final lists = <Object, Object>{};
}

final _chapterLists = Expando<_ChapterLists>();

T _chapterList<T extends Object>(
  Iterable<Chapter> source,
  String title,
  Object key,
  T Function() compute,
) {
  final kept = _chapterLists[source] ??= _ChapterLists();
  final seen = kept.seen;
  var i = 1;
  var same = seen.isNotEmpty && seen[0] == title;
  if (same) {
    for (final c in source) {
      if (i + 7 > seen.length ||
          !identical(seen[i], c) ||
          seen[i + 1] != c.id ||
          seen[i + 2] != c.name ||
          seen[i + 3] != c.isRead ||
          seen[i + 4] != c.isBookmarked ||
          seen[i + 5] != c.scanlator ||
          seen[i + 6] != c.dateUpload) {
        same = false;
        break;
      }
      i += 7;
    }
  }
  if (!same || i != seen.length) {
    kept.seen = [
      title,
      for (final c in source) ...[
        c,
        c.id,
        c.name,
        c.isRead,
        c.isBookmarked,
        c.scanlator,
        c.dateUpload,
      ],
    ];
    kept.lists.clear();
  }
  return (kept.lists[key] ??= compute()) as T;
}

extension MangaExtensions on Manga {
  /// Number of unread chapters, excluding chapters from scanlators the user has
  /// filtered out for this manga. Mirrors the chapter list's scanlator filter,
  /// so the library "unread" badge and the unread sort reflect what the user
  /// actually sees rather than counting duplicate chapters from hidden
  /// scanlators (#796).
  int unreadChaptersCount(Settings settings) {
    final filter = settings.filterScanlatorList
        ?.where((e) => e.mangaId == id)
        .firstOrNull
        ?.scanlators;
    if (filter == null || filter.isEmpty) {
      return chapters.where((c) => !(c.isRead ?? false)).length;
    }
    return chapters
        .where((c) => !(c.isRead ?? false) && !filter.contains(c.scanlator))
        .length;
  }

  /// Every chapter, by chapter number.
  List<Chapter> _chaptersByNumber([List<Chapter>? chaptersOverride]) => List.of(
    _chapterList(
      chaptersOverride ?? chapters,
      name ?? '',
      #byNumber,
      () => _sortByNumber(chaptersOverride),
    ),
  );

  List<Chapter> _sortByNumber(List<Chapter>? chaptersOverride) {
    final data = (chaptersOverride ?? chapters).toList();
    final sortKeys = _chapterSortKeys(name ?? '', data);
    // List.sort isn't stable, so chapters tying at the same key (notably
    // every unrecognized-number chapter, which falls back to 0) would
    // otherwise shuffle unpredictably between rebuilds. Break ties by
    // original position to keep them in a consistent, deterministic order.
    final originalIndex = {for (var i = 0; i < data.length; i++) data[i].id: i};
    data.sort((a, b) {
      final cmp = (sortKeys[a.id] ?? 0).compareTo(sortKeys[b.id] ?? 0);
      if (cmp != 0) return cmp;
      return (originalIndex[a.id] ?? 0).compareTo(originalIndex[b.id] ?? 0);
    });
    return data;
  }

  /// Filtered chapters respecting the user's active filters (unread,
  /// bookmarked, downloaded, scanlator). Sorted by chapter number ascending.
  /// Base list — no user-chosen sort, no deduplication.
  List<Chapter> getFilteredChapters([
    Settings? settingsOverride,
    List<Chapter>? chaptersOverride,
  ]) {
    // GLITCH
    final settings = settingsOverride ?? settingsRepository.current;
    final filters = _filters(settings);
    final key = _filtersKey(filters);
    if (key == null) return _filter(chaptersOverride, filters);
    return List.of(
      _chapterList(chaptersOverride ?? chapters, name ?? '', (
        #filtered,
        key,
      ), () => _filter(chaptersOverride, filters)),
    );
  }

  (int, int, int, List<String>) _filters(Settings settings) {
    final filterUnread =
        ((settings.chapterFilterUnreadList ?? const [])
                    .where((e) => e.mangaId == id)
                    .firstOrNull ??
                ChapterFilterUnread(mangaId: id, type: 0))
            .type!;

    final filterBookmarked =
        ((settings.chapterFilterBookmarkedList ?? const [])
                    .where((e) => e.mangaId == id)
                    .firstOrNull ??
                ChapterFilterBookmarked(mangaId: id, type: 0))
            .type!;

    final filterDownloaded =
        ((settings.chapterFilterDownloadedList ?? const [])
                    .where((e) => e.mangaId == id)
                    .firstOrNull ??
                ChapterFilterDownloaded(mangaId: id, type: 0))
            .type!;

    final scanlators = settings.filterScanlatorList ?? [];
    final filter = scanlators.where((e) => e.mangaId == id);
    final filterScanlator = filter.firstOrNull?.scanlators ?? [];
    return (filterUnread, filterBookmarked, filterDownloaded, filterScanlator);
  }

  Object? _filtersKey((int, int, int, List<String>) filters) =>
      filters.$3 == 0 ? (filters.$1, filters.$2, filters.$4.join('\n')) : null;

  List<Chapter> _filter(
    List<Chapter>? chaptersOverride,
    (int, int, int, List<String>) filters,
  ) {
    final (filterUnread, filterBookmarked, filterDownloaded, filterScanlator) =
        filters;
    final data = _chaptersByNumber(chaptersOverride);

    final chapterIds = data.map((c) => c.id).whereType<int>().toList();
    final downloadedIds = (filterDownloaded == 0 || chapterIds.isEmpty)
        ? const <int>{}
        : downloadRepository.getDownloadedIdsAmong(chapterIds).toSet();

    return data
        .where(
          (e) => filterUnread == 1
              ? e.isRead == false
              : filterUnread == 2
              ? e.isRead == true
              : true,
        )
        .where(
          (e) => filterBookmarked == 1
              ? e.isBookmarked == true
              : filterBookmarked == 2
              ? e.isBookmarked == false
              : true,
        )
        .where((e) {
          if (filterDownloaded == 0) return true;
          final dl = downloadedIds.contains(e.id);
          return filterDownloaded == 1 ? dl : !dl;
        })
        .where((e) => !filterScanlator.contains(e.scanlator))
        .toList();
  }

  /// Filtered chapters for display in the chapter list UI: same filters as
  /// [getFilteredChapters] with the user's chosen sort order and direction applied.
  List<Chapter> getSortedFilteredChapters({
    List<Chapter>? chaptersOverride,
    SortChapter? sortOverrideGlitch, // GLITCH
  }) {
    final settings = settingsRepository.current;

    final sortChapterEntry =
        sortOverrideGlitch ?? // GLITCH
        (settings.sortChapterList ?? const [])
            .where((e) => e.mangaId == id)
            .firstOrNull ??
        SortChapter(mangaId: id, index: 1);
    final sortIndex = sortChapterEntry.index!;
    final reverse = sortChapterEntry.reverse!;
    final key = _filtersKey(_filters(settings));
    List<Chapter> sorted() =>
        _sort(settings, chaptersOverride, sortIndex, reverse);
    if (key == null) return sorted();
    return List.of(
      _chapterList(chaptersOverride ?? chapters, name ?? '', (
        #sorted,
        key,
        sortIndex,
        reverse,
      ), sorted),
    );
  }

  List<Chapter> _sort(
    Settings settings,
    List<Chapter>? chaptersOverride,
    int sortIndex,
    bool reverse,
  ) {
    // Build on getFilteredChapters so filter logic lives in one place.
    List<Chapter> list = getFilteredChapters(
      settings,
      chaptersOverride,
    ); // GLITCH

    switch (sortIndex) {
      case 0: // by scanlator, then chapter number
        final sortKeys = _chapterSortKeys(
          name ?? '',
          (chaptersOverride ?? chapters).toList(),
        ); // GLITCH
        // Same stability concern as getFilteredChapters: break remaining
        // ties by list's current (already deterministic) order.
        final originalIndex = {
          for (var i = 0; i < list.length; i++) list[i].id: i,
        };
        list.sort((a, b) {
          final s = (a.scanlator ?? '').compareTo(b.scanlator ?? '');
          if (s != 0) return s;
          final cmp = (sortKeys[a.id] ?? 0).compareTo(sortKeys[b.id] ?? 0);
          if (cmp != 0) return cmp;
          return (originalIndex[a.id] ?? 0).compareTo(originalIndex[b.id] ?? 0);
        });
        break;
      case 2: // by upload date
        list.sort((a, b) {
          if (a.dateUpload == null || b.dateUpload == null) return 0;
          return (int.tryParse(a.dateUpload!) ?? 0).compareTo(
            int.tryParse(b.dateUpload!) ?? 0,
          );
        });
        break;
      case 3: // by name
        list.sort((a, b) {
          if (a.name == null || b.name == null) return 0;
          return a.name!.compareTo(b.name!);
        });
        break;
      case 1:
      default:
        // getFilteredChapters already sorted by chapter number; nothing to do.
        break;
    }

    return reverse ? list : list.reversed.toList();
  }

  /// Filtered chapters ready for sequential reading: same filters as
  /// [getFilteredChapters] but with duplicate chapter numbers collapsed to a
  /// single entry so the reader advances to the next story chapter rather than
  /// another scanlator's copy of the same one. Chapters with no detectable
  /// number (key is null — e.g. "Special") are never collapsed: there is no
  /// reliable way to tell them apart, so treating them all as duplicates
  /// would silently drop real chapters instead of just scanlator copies.
  ///
  /// The reader's skip settings decide what goes: filtered chapters, other
  /// copies of a chapter, and, with [current] given (the chapter being read,
  /// which always stays), read chapters. Among copies of a chapter, the one
  /// from [current]'s scanlator is kept.
  List<Chapter> getChapterListForReading({Chapter? current}) {
    final settings = settingsRepository.current;
    final skipFiltered = settings.skipFilteredChapters ?? true;
    final key = skipFiltered ? _filtersKey(_filters(settings)) : #all;
    if (key == null) return _readingList(settings, current);
    return List.of(
      _chapterList(chapters, name ?? '', (
        #reading,
        key,
        settings.skipReadChapters ?? false,
        settings.skipDuplicateChapters ?? true,
        current == null,
        current?.id,
        current?.scanlator,
      ), () => _readingList(settings, current)),
    );
  }

  List<Chapter> _readingList(Settings settings, Chapter? current) {
    var list = (settings.skipFilteredChapters ?? true)
        ? getFilteredChapters(settings)
        : _chaptersByNumber();
    if (current != null && (settings.skipReadChapters ?? false)) {
      list = [
        for (final c in list)
          if (c.isRead != true || c.id == current.id) c,
      ];
    }
    if (!(settings.skipDuplicateChapters ?? true)) return list;
    final sortKeys = _chapterSortKeys(name ?? '', list);
    // The copy kept for each chapter number: the first one, unless another
    // is [current] or from its scanlator.
    final kept = <double, Chapter>{};
    int rank(Chapter c) => c.id == current?.id
        ? 2
        : current != null && c.scanlator == current.scanlator
        ? 1
        : 0;
    for (final c in list) {
      final key = sortKeys[c.id];
      if (key == null) continue;
      final previous = kept[key];
      if (previous == null || rank(c) > rank(previous)) kept[key] = c;
    }
    // Each number at the place of its first copy.
    final seen = <double>{};
    final result = <Chapter>[];
    for (final c in list) {
      final key = sortKeys[c.id];
      if (key == null) {
        result.add(c);
      } else if (seen.add(key)) {
        result.add(kept[key]!);
      }
    }
    return result;
  }

  /// Number of currently-filtered chapters whose name has no detectable
  /// chapter/episode number at all — surfaced to the user since it means
  /// automatic sort/dedup can't place them reliably.
  int unrecognizedChapterNumberCount() {
    int count() {
      final list = getFilteredChapters();
      final sortKeys = _chapterSortKeys(name ?? '', list);
      return list.where((c) => sortKeys[c.id] == null).length;
    }

    final key = _filtersKey(_filters(settingsRepository.current));
    if (key == null) return count();
    return _chapterList(chapters, name ?? '', (#unrecognized, key), count);
  }

  /// The whole chapter numbers absent from the series, as runs: chapters
  /// 1, 2, 4, 5 present gives 3. Decimal extras (12.5) count for their whole
  /// chapter, as they are not part of the main numbering.
  ///
  /// Over every chapter, not the filtered list: a chapter hidden by a filter
  /// still exists, and was counted as missing.
  List<ChapterNumberRange> missingChapterRanges() =>
      missingNumberRanges(recognizedChapterNumbers(name ?? '', chapters));

}
