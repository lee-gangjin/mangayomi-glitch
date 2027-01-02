import 'package:mangayomi/modules/library/providers/hidden_categories_glitch.dart'; // GLITCH
import 'package:mangayomi/modules/library/providers/library_filter_provider.dart'; // GLITCH
import 'package:mangayomi/repositories/history_repository.dart';
// GLITCH
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/history/providers/isar_providers.dart';
import 'package:mangayomi/modules/library/widgets/library_entry_utils.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:shiori/shiori.dart';

/// Whether libraries open on the "Continue" row.
class ContinueShelfState extends Notifier<bool> {
  @override
  bool build() => settingsRepository.current.showContinueShelf ?? true;

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.showContinueShelf = value);
  }
}

final continueShelfProvider = NotifierProvider<ContinueShelfState, bool>(
  ContinueShelfState.new,
);

/// A series to pick up again: where the reader stopped, and how far through
/// the series that is.
class ContinueEntry {
  const ContinueEntry({
    required this.manga,
    required this.chapter,
    required this.progress,
  });

  final Manga manga;
  final Chapter chapter;

  /// Read chapters over all chapters, 0 to 1.
  final double progress;
}

/// The series to offer under "Continue": the most recently read first, each
/// once, only those still in the library, at most [limit].
///
/// [chapterById] and [mangaById] are resolved in one batch by the caller,
/// so building the shelf costs two reads rather than two per row.
List<ContinueEntry> continueEntries(
  List<History> history, {
  required Map<int, Chapter> chapterById,
  required Map<int, Manga> mangaById,
  int limit = 12,
}) {
  int when(History h) => int.tryParse(h.date ?? '') ?? 0;
  final sorted = [...history]..sort((a, b) => when(b).compareTo(when(a)));
  final seen = <int>{};
  final out = <ContinueEntry>[];
  for (final h in sorted) {
    final chapter = chapterById[h.chapterId];
    final manga = mangaById[chapter?.mangaId ?? h.mangaId];
    if (chapter == null || manga == null || manga.id == null) continue;
    if (!(manga.favorite ?? false) || !seen.add(manga.id!)) continue;
    final chapters = manga.chapters.toList();
    final read = chapters.where((c) => c.isRead ?? false).length;
    out.add(
      ContinueEntry(
        manga: manga,
        chapter: chapter,
        progress: chapters.isEmpty ? 0 : read / chapters.length,
      ),
    );
    if (out.length == limit) break;
  }
  return out;
}

/// "Continue" at the top of a library: the series in progress for this
/// media, one tap from the reader. Renders nothing when there is none.
class ContinueShelf extends ConsumerWidget {
  const ContinueShelf({
    super.key,
    required this.itemType,
    this.entriesGlitch,
  }); // GLITCH

  final List<ContinueEntry>? entriesGlitch; // GLITCH

  final ItemType itemType;

  static const double _coverWidth = 96;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(continueShelfProvider)) return const SizedBox.shrink();
    final history = entriesGlitch == null
        ? ref.watch(getAllHistoryStreamProvider(itemType: itemType))
        : const AsyncData<List<History>>([]); // GLITCH
    final entries =
        entriesGlitch ??
        history.whenOrNull(
          // GLITCH
          data: (rows) {
            final chapterIds = rows.map((h) => h.chapterId).nonNulls.toList();
            final chapterById = {
              for (final c
                  in chapterRepository.getAllByIds(chapterIds).nonNulls)
                c.id!: c,
            };
            final mangaIds = chapterById.values
                .map((c) => c.mangaId)
                .nonNulls
                .toSet()
                .toList();
            final mangaById = {
              for (final m in mangaRepository.getAllByIds(mangaIds).nonNulls)
                m.id!: m,
            };
            return continueEntries(
              rows,
              chapterById: chapterById,
              mangaById: mangaById,
            );
          },
        );
    if (entries == null || entries.isEmpty) return const SizedBox.shrink();

    final tokens = context.shiori;
    final text = tokens.text;
    // A cover, then two lines of title and one of chapter under it,
    // measured in the fonts and text size they are drawn in: an estimate
    // from the font sizes alone fell a few pixels short of a two-line title.
    // Each style is merged into the ambient one, as Text does, so the
    // measure uses the theme's font family and not the default one.
    final scaler = MediaQuery.textScalerOf(context);
    final ambient = DefaultTextStyle.of(context).style;
    double linesOf(TextStyle style, int count) {
      final painter = TextPainter(
        text: TextSpan(
          text: List.filled(count, 'Hg').join('\n'),
          style: ambient.merge(style),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final tileHeight =
        _coverWidth / coverAspect +
        ShioriSpace.s4 +
        linesOf(text.card, 2) +
        linesOf(text.meta, 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShioriSectionHeader(
          title: context.l10n.continue_reading,
          overline: true,
        ),
        SizedBox(
          height: tileHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
            itemCount: entries.length,
            separatorBuilder: (_, _) => const SizedBox(width: ShioriSpace.s12),
            itemBuilder: (context, i) {
              final e = entries[i];
              return SizedBox(
                width: _coverWidth,
                child: ShioriCoverTile(
                  subtitle: e.chapter.name,
                  cover: ShioriCover(
                    image: resolveCoverImage(e.manga, ref),
                    title: e.manga.name ?? '',
                    progress: e.progress,
                    onTap: () => e.chapter.pushToReaderView(context),
                    onLongPress: () =>
                        context.push('/manga-reader/detail', extra: e.manga.id),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: ShioriSpace.s8),
      ],
    );
  }
}

// GLITCH
final continueShelfEntriesGlitchProvider = FutureProvider.autoDispose
    .family<List<ContinueEntry>, ItemType>((ref, itemType) async {
      final history = ref.watch(
        historyDataGlitchProvider((itemType, '')).future,
      );
      final counts = ref.watch(libraryCountsGlitchProvider.future);
      return continueEntriesGlitch(await history, await counts);
    });

List<ContinueEntry> continueEntriesGlitch(
  HistoryDataGlitch data,
  LibraryCountsGlitch counts, {
  int limit = 12,
}) {
  if (limit <= 0) return const [];
  final sorted = [
    for (final row in data.entries) (row, int.tryParse(row.date ?? '') ?? 0),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  final seen = <int>{};
  final entries = <ContinueEntry>[];
  for (final (row, _) in sorted) {
    final chapter = data.chapters[row.chapterId];
    final manga = data.mangas[chapter?.mangaId ?? row.mangaId];
    if (chapter == null ||
        manga?.id == null ||
        manga!.favorite != true ||
        !seen.add(manga.id!)) {
      continue;
    }
    final aggregate = counts.of(manga.id);
    entries.add(
      ContinueEntry(
        manga: manga,
        chapter: chapter,
        progress: aggregate.total == 0
            ? 0
            : (aggregate.total - aggregate.unreadTotal) / aggregate.total,
      ),
    );
    if (entries.length == limit) break;
  }
  return entries;
}

class ContinueShelfGlitch extends ConsumerWidget {
  const ContinueShelfGlitch({super.key, required this.itemType});
  final ItemType itemType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(continueShelfProvider)) return const SizedBox.shrink();
    final entries = ref.watch(continueShelfEntriesGlitchProvider(itemType));
    final showHidden = ref.watch(showHiddenCategoriesGlitchProvider); // GLITCH
    final hiddenIds = ref.watch(
      hiddenCategoryIdsGlitchProvider(itemType),
    ); // GLITCH
    final visible = showHidden || hiddenIds.isEmpty
        ? (entries.value ?? const [])
        : (entries.value ?? const [])
              .where((e) => !isHiddenOnlyMangaGlitch(e.manga, hiddenIds))
              .toList(); // GLITCH
    return ContinueShelf(itemType: itemType, entriesGlitch: visible);
  }
}
