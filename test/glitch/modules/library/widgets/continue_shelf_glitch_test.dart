import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/history/providers/isar_providers.dart';
import 'package:mangayomi/modules/library/providers/library_filter_provider.dart';
import 'package:mangayomi/modules/library/widgets/continue_shelf.dart';

void main() {
  final manga = Manga.fromJson({
    'id': 1,
    'name': 'Series',
    'favorite': true,
    'status': 0,
  });
  final other = Manga.fromJson({
    'id': 2,
    'name': 'Other',
    'favorite': true,
    'status': 0,
  });
  final data = (
    entries: [
      History(itemType: ItemType.manga, chapterId: 10, mangaId: 1, date: '9'),
      History(itemType: ItemType.manga, chapterId: 20, mangaId: 2, date: '99'),
      History(itemType: ItemType.manga, chapterId: 11, mangaId: 1, date: '100'),
      History(
        itemType: ItemType.manga,
        chapterId: 999,
        mangaId: 1,
        date: '1000',
      ),
    ],
    chapters: {
      10: Chapter(name: 'Chapter', id: 10, mangaId: 1),
      11: Chapter(name: 'Chapter', id: 11, mangaId: 1),
      20: Chapter(name: 'Chapter', id: 20, mangaId: 2),
    },
    mangas: {1: manga, 2: other},
  );
  const counts = LibraryCountsGlitch({
    1: LibraryEntryCountsGlitch(total: 100000, unreadTotal: 25000),
  }, 1);

  test('continue shelf uses aggregates without loading any chapter links', () {
    final result = continueEntriesGlitch(data, counts);
    expect(result.map((e) => e.manga.id), [1, 2]);
    expect(result.first.chapter.id, 11);
    expect(result.first.progress, 0.75);
    expect(result.last.progress, 0);
    expect(manga.chapters.isLoaded, false);
    expect(other.chapters.isLoaded, false);
    expect(continueEntriesGlitch(data, counts, limit: 1), hasLength(1));
    expect(continueEntriesGlitch(data, counts, limit: 0), isEmpty);
  });

  test('cached shelf updates progress from the aggregate without new history reads', () async {
    var historyReads = 0;
    final changes = StreamController<LibraryCountsGlitch>();
    final container = ProviderContainer(
      overrides: [
        historyDataGlitchProvider((ItemType.manga, ''))
            .overrideWith((ref) async {
              historyReads++;
              return data;
            }),
        libraryCountsGlitchProvider.overrideWith((ref) => changes.stream),
      ],
    );
    final provider = continueShelfEntriesGlitchProvider(ItemType.manga);
    final subscription = container.listen(provider, (_, _) {});
    changes.add(counts);
    expect((await container.read(provider.future)).first.progress, 0.75);
    for (var i = 0; i < 30; i++) {
      container.read(provider);
    }
    expect(historyReads, 1);
    changes.add(
      const LibraryCountsGlitch({
        1: LibraryEntryCountsGlitch(total: 100000, unreadTotal: 0),
      }, 2),
    );
    await container.pump();
    expect((await container.read(provider.future)).first.progress, 1);
    expect(historyReads, 1);
    subscription.close();
    container.dispose();
    await changes.close();
  });
}
