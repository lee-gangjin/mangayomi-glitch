import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/providers/hidden_categories_glitch.dart';

Manga _manga(int id, {List<int>? categories}) => Manga(
  id: id,
  name: 'Work $id',
  source: 'test',
  author: '',
  artist: '',
  genre: const [],
  imageUrl: '',
  lang: 'ko',
  link: '/work/$id',
  status: Status.ongoing,
  description: '',
  sourceId: 1,
  categories: categories,
);

Category _cat(int id, String name, {bool? hide}) =>
    Category(id: id, name: name, forItemType: ItemType.manga, hide: hide);

void main() {
  group('hiddenCategoryIdsGlitch', () {
    test('collects only IDs with hide == true', () {
      final cats = [
        _cat(1, 'Visible', hide: false),
        _cat(2, 'Hidden', hide: true),
        _cat(3, 'Default'),
        _cat(4, 'Hidden2', hide: true),
      ];
      expect(hiddenCategoryIdsGlitch(cats), {2, 4});
    });
  });

  group('isHiddenOnlyMangaGlitch (Option B)', () {
    test('hides only when every category is hidden', () {
      final hidden = {2, 4};

      expect(isHiddenOnlyMangaGlitch(_manga(1), hidden), isFalse);
      expect(
        isHiddenOnlyMangaGlitch(_manga(2, categories: const []), hidden),
        isFalse,
      );
      expect(
        isHiddenOnlyMangaGlitch(_manga(3, categories: [1]), hidden),
        isFalse,
      );
      expect(
        isHiddenOnlyMangaGlitch(_manga(4, categories: [1, 2]), hidden),
        isFalse,
      );
      expect(
        isHiddenOnlyMangaGlitch(_manga(5, categories: [2]), hidden),
        isTrue,
      );
      expect(
        isHiddenOnlyMangaGlitch(_manga(6, categories: [2, 4]), hidden),
        isTrue,
      );
    });
  });

  group('filterLibraryVisibilityGlitch', () {
    final mangas = [
      _manga(1),
      _manga(2, categories: [1]),
      _manga(3, categories: [2]),
      _manga(4, categories: [1, 2]),
      _manga(5, categories: [3]),
    ];

    test('hides hidden-only works when showHidden is false', () {
      final out = filterLibraryVisibilityGlitch(
        mangas: mangas,
        hiddenCategoryIds: {2},
        showHidden: false,
      );
      expect(out.map((m) => m.id).toList(), [1, 2, 4, 5]);
    });

    test('shows all works when showHidden is true', () {
      final out = filterLibraryVisibilityGlitch(
        mangas: mangas,
        hiddenCategoryIds: {2},
        showHidden: true,
      );
      expect(out.map((m) => m.id).toList(), [1, 2, 3, 4, 5]);
    });

    test('narrows to selected categories only', () {
      final out = filterLibraryVisibilityGlitch(
        mangas: mangas,
        hiddenCategoryIds: {2},
        showHidden: false,
        onlyCategoryIds: {1, 3},
      );
      expect(out.map((m) => m.id).toList(), [2, 4, 5]);
    });

    test('prevents hidden-only filter from leaking when showHidden is false', () {
      final hiddenOnly = filterLibraryVisibilityGlitch(
        mangas: mangas,
        hiddenCategoryIds: {2},
        showHidden: false,
        onlyCategoryIds: {2},
      );
      expect(hiddenOnly, isEmpty);

      final mixed = filterLibraryVisibilityGlitch(
        mangas: mangas,
        hiddenCategoryIds: {2},
        showHidden: false,
        onlyCategoryIds: {1, 2},
      );
      expect(mixed.map((m) => m.id).toList(), [2, 4]);
    });

    test('allows filtering to a hidden category when showHidden is true', () {
      final out = filterLibraryVisibilityGlitch(
        mangas: mangas,
        hiddenCategoryIds: {2},
        showHidden: true,
        onlyCategoryIds: {2},
      );
      expect(out.map((m) => m.id).toList(), [3, 4]);
    });
  });

  group('visibleLibraryCategoriesGlitch', () {
    final cats = [
      _cat(1, 'A'),
      _cat(2, 'B', hide: true),
      _cat(3, 'C'),
    ];

    test('respects showHidden and onlyCategoryIds', () {
      expect(
        visibleLibraryCategoriesGlitch(cats, showHidden: false)
            .map((c) => c.id)
            .toList(),
        [1, 3],
      );
      expect(
        visibleLibraryCategoriesGlitch(cats, showHidden: true)
            .map((c) => c.id)
            .toList(),
        [1, 2, 3],
      );
      expect(
        visibleLibraryCategoriesGlitch(
          cats,
          showHidden: false,
          onlyCategoryIds: {2, 3},
        ).map((c) => c.id).toList(),
        [3],
      );
      expect(
        visibleLibraryCategoriesGlitch(
          cats,
          showHidden: true,
          onlyCategoryIds: {2},
        ).map((c) => c.id).toList(),
        [2],
      );
    });
  });
}
