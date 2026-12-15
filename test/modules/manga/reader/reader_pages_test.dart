import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/manga/reader/reader_pages.dart';
import 'package:mangayomi/modules/manga/reader/u_chap_data_preload.dart';
import 'package:mangayomi/modules/manga/reader/utils/reader_page_index_math.dart';

final ch1 = Chapter(id: 101, mangaId: 1, name: 'Chapter 1', url: '/c1');
final ch2 = Chapter(id: 102, mangaId: 1, name: 'Chapter 2', url: '/c2');

UChapDataPreload page(Chapter ch, int index, {bool wide = false}) =>
    UChapDataPreload(ch, null, null, null, null, index, null, index)
      ..loadedWidth = wide ? 2000 : 1000
      ..loadedHeight = 1400;

List<UChapDataPreload> chapterPages(Chapter ch, int count, {int? wideAt}) => [
  for (var i = 0; i < count; i++) page(ch, i, wide: i == wideAt),
];

ReaderPageIndexMath doublePage(List<UChapDataPreload> pages) =>
    ReaderPageIndexMath(
      isDoublePageActive: true,
      singleFirst: false,
      pageCount: pages.length,
      pages: pages,
    );

void main() {
  group('page counter in double-page mode', () {
    test('a page of the next chapter is labelled from its own spread', () {
      // Chapter 2's page 6 is looked up among its own pages, not at slot 5 of the list.
      final pages = [...chapterPages(ch1, 5), ...chapterPages(ch2, 8)];

      final math = doublePage(pages);

      expect(math.chapterPageLabel(5, ch2.id, 8), '5-6');
      expect(math.chapterPageLabel(0, ch2.id, 8), '1-2');
    });

    test('a wide page earlier in the list does not shift the next chapter', () {
      final pages = [
        ...chapterPages(ch1, 6, wideAt: 2),
        ...chapterPages(ch2, 6),
      ];

      // Chapter 1's own spreads are 1-2, 3, 4-5, 6; chapter 2 pairs from 1.
      expect(doublePage(pages).chapterPageLabel(2, ch2.id, 6), '3-4');
    });

    test('single-page mode shows the page number as is', () {
      final pages = chapterPages(ch1, 4);
      final math = ReaderPageIndexMath(
        isDoublePageActive: false,
        singleFirst: false,
        pageCount: pages.length,
        pages: pages,
      );

      expect(math.chapterPageLabel(2, ch1.id, 4), '3');
    });

    test('a page that is not loaded falls back to its number', () {
      expect(
        doublePage(chapterPages(ch1, 4)).chapterPageLabel(9, 999, 4),
        '10',
      );
    });
  });

  group('splitting a wide page', () {
    test('every later page moves one slot down', () {
      final manager = ReaderPages()..initialize(chapterPages(ch1, 4));
      final wide = manager.pages[1];

      manager.replacePage(1, [
        UChapDataPreload(ch1, null, null, null, null, 1, null, 1)
          ..srcRect = const Rect.fromLTWH(0, 0, 500, 1400),
        UChapDataPreload(ch1, null, null, null, null, 1, null, 1)
          ..srcRect = const Rect.fromLTWH(500, 0, 500, 1400),
      ]);

      expect(manager.pages, hasLength(5));
      expect(manager.pages.map((p) => p.pageIndex), [0, 1, 2, 3, 4]);
      // The pages after the split still know which page of the chapter
      // they are.
      expect(manager.pages.map((p) => p.index), [0, 1, 1, 2, 3]);
      expect(manager.pages, isNot(contains(wide)));
    });

    test('the two halves get different widget keys', () {
      final left = UChapDataPreload(ch1, null, null, null, null, 1, null, 1)
        ..srcRect = const Rect.fromLTWH(0, 0, 500, 1400);
      final right = UChapDataPreload(ch1, null, null, null, null, 1, null, 2)
        ..srcRect = const Rect.fromLTWH(500, 0, 500, 1400);

      expect(left.widgetKey(1), isNot(right.widgetKey(2)));
      expect(page(ch1, 1).widgetKey(1), '101-1');
    });
  });

  test('chapters join on either side and leave whole', () {
    final ch3 = Chapter(id: 103, mangaId: 1, name: 'Chapter 3', url: '/c3');
    final manager = ReaderPages()..initialize(chapterPages(ch2, 2));
    manager
      ..join(chapterPages(ch3, 2), before: false)
      ..join(chapterPages(ch1, 3), before: true)
      // Held already: not a second time.
      ..join(chapterPages(ch1, 3), before: true);
    expect(manager.pages.map((p) => p.chapter?.id), [
      101, 101, 101, 102, 102, 103, 103, //
    ]);
    expect(manager.pages.map((p) => p.pageIndex), [0, 1, 2, 3, 4, 5, 6]);

    expect(manager.remove(101), hasLength(3));
    expect(manager.holds(101), isFalse);
    expect(manager.pages.map((p) => p.pageIndex), [0, 1, 2, 3]);
    expect(manager.pages.first.chapter?.id, 102);
  });
}
