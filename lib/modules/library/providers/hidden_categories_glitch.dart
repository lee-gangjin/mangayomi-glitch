import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/more/categories/providers/isar_providers.dart';

/// In-memory toggle for temporarily showing hidden categories in the library.
/// Defaults to `false` on every app launch so hidden categories stay hidden.
class ShowHiddenCategoriesGlitchNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

final showHiddenCategoriesGlitchProvider =
    NotifierProvider<ShowHiddenCategoriesGlitchNotifier, bool>(
      ShowHiddenCategoriesGlitchNotifier.new,
    );

/// In-memory set of category IDs to show exclusively (tag-like filter),
/// scoped per [ItemType]. Empty means all allowed categories are shown.
class OnlyCategoryIdsGlitchNotifier extends Notifier<Set<int>> {
  OnlyCategoryIdsGlitchNotifier(this.itemType);
  final ItemType itemType;

  @override
  Set<int> build() => const <int>{};

  void set(Set<int> ids) => state = Set<int>.unmodifiable(ids);

  void removeAll(Set<int> ids) {
    if (state.isEmpty || ids.isEmpty) return;
    final next = state.difference(ids);
    if (next.length != state.length) {
      state = Set<int>.unmodifiable(next);
    }
  }

  void clear() {
    if (state.isNotEmpty) state = const <int>{};
  }
}

final onlyCategoryIdsGlitchProvider =
    NotifierProvider.family<OnlyCategoryIdsGlitchNotifier, Set<int>, ItemType>(
      OnlyCategoryIdsGlitchNotifier.new,
    );

/// IDs of categories marked `hide == true`.
Set<int> hiddenCategoryIdsGlitch(Iterable<Category> categories) => {
  for (final c in categories)
    if ((c.hide ?? false) && c.id != null) c.id!,
};

/// Reuses the existing `getMangaCategorieStreamProvider` so no extra Isar
/// stream is opened.
final hiddenCategoryIdsGlitchProvider = Provider.family<Set<int>, ItemType>((
  ref,
  itemType,
) {
  final categories = ref
      .watch(getMangaCategorieStreamProvider(itemType: itemType))
      .asData
      ?.value;
  if (categories == null) return const <int>{};
  return hiddenCategoryIdsGlitch(categories);
});

/// Option B: a work is hidden only when it belongs to at least one category
/// and **every** category it belongs to is hidden.
bool isHiddenOnlyMangaGlitch(Manga manga, Set<int> hiddenCategoryIds) {
  if (hiddenCategoryIds.isEmpty) return false;
  final cats = manga.categories ?? const <int>[];
  return cats.isNotEmpty && cats.every(hiddenCategoryIds.contains);
}

/// Applies hidden-category visibility (Option B) and optional
/// "only selected categories" filtering to [mangas].
List<Manga> filterLibraryVisibilityGlitch({
  required List<Manga> mangas,
  required Set<int> hiddenCategoryIds,
  required bool showHidden,
  Set<int> onlyCategoryIds = const <int>{},
}) {
  final hideHidden = !showHidden && hiddenCategoryIds.isNotEmpty;
  final filterOnly = onlyCategoryIds.isNotEmpty;
  if (!hideHidden && !filterOnly) return mangas;

  final effectiveOnly = hideHidden
      ? onlyCategoryIds.difference(hiddenCategoryIds)
      : onlyCategoryIds;
  if (filterOnly && effectiveOnly.isEmpty) return const [];

  return mangas.where((manga) {
    if (hideHidden && isHiddenOnlyMangaGlitch(manga, hiddenCategoryIds)) {
      return false;
    }
    if (filterOnly) {
      final cats = manga.categories ?? const <int>[];
      if (!cats.any(effectiveOnly.contains)) return false;
    }
    return true;
  }).toList();
}

/// Filters visible category tabs according to [showHidden] and
/// [onlyCategoryIds].
List<Category> visibleLibraryCategoriesGlitch(
  List<Category> categories, {
  required bool showHidden,
  Set<int> onlyCategoryIds = const <int>{},
}) {
  return categories.where((c) {
    if (!showHidden && (c.hide ?? false)) return false;
    if (onlyCategoryIds.isNotEmpty &&
        (c.id == null || !onlyCategoryIds.contains(c.id))) {
      return false;
    }
    return true;
  }).toList();
}

/// Toggles hidden categories globally and strips hidden IDs from any active
/// "only selected categories" filters when turning display off.
void setShowHiddenCategoriesGlitch(WidgetRef ref, bool show) {
  ref.read(showHiddenCategoriesGlitchProvider.notifier).set(show);
  if (!show) {
    for (final type in ItemType.values) {
      final hidden = ref.read(hiddenCategoryIdsGlitchProvider(type));
      if (hidden.isNotEmpty) {
        ref
            .read(onlyCategoryIdsGlitchProvider(type).notifier)
            .removeAll(hidden);
      }
    }
  }
}
