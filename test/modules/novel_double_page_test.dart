import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/novel/utils/novel_paginator.dart';

void main() {
  test('page and spread helpers stay inside the pages', () {
    final res = NovelPaginationResult(
      pages: [for (var i = 0; i < 5; i++) '<p>$i</p>'],
      blockToPageMap: const {},
      totalBlocks: 0,
    );
    expect(res.spreadCount, 3);
    expect(res.pageLabelForIndex(0), '1 / 5');
    expect(res.spreadLabelForSpread(0), startsWith('1-2'));
    expect(res.pageForProgress(0), 0);
    expect(res.pageForProgress(1), 4);
    expect(res.progressForPage(0), 0);
    expect(res.progressForPage(4), 1);
  });
}
