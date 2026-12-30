import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/library/providers/library_filter_provider.dart';
import 'package:mangayomi/modules/library/providers/library_state_provider.dart';

Manga manga(int id) => Manga(
  id: id,
  source: 's',
  author: '',
  artist: '',
  genre: [],
  imageUrl: null,
  lang: 'ko',
  link: '/$id',
  name: '$id',
  status: Status.ongoing,
  description: '',
  sourceId: 1,
);
void main() {
  testWidgets('selection rebuilds only the affected tile', (tester) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final builds = [0, 0];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Row(
            children: [
              for (var i = 0; i < 2; i++)
                Consumer(
                  builder: (context, ref, child) {
                    builds[i]++;
                    return Text(
                      '${i + 1}:${librarySelectedGlitch(ref, i + 1)}',
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
    expect(builds, [1, 1]);
    c.read(mangasListStateProvider.notifier).selectSome(manga(1));
    await tester.pump();
    expect(builds, [2, 1]);
    expect(find.text('1:true'), findsOneWidget);
  });
  test(
    'plain sorting ignores count updates; count sorting waits without links',
    () async {
      final stream = StreamController<LibraryCountsGlitch>();
      final c = ProviderContainer(
        overrides: [
          libraryCountsGlitchProvider.overrideWith((ref) => stream.stream),
        ],
      );
      addTearDown(() async {
        c.dispose();
        await stream.close();
      });
      final data = [manga(2), manga(1)];
      final settings = Settings();
      final plain = filteredLibraryMangaProvider(
        data: data,
        downloadFilterType: 0,
        unreadFilterType: 0,
        startedFilterType: 0,
        bookmarkedFilterType: 0,
        completedFilterType: 0,
        trackingFilterType: 0,
        sortType: 0,
        downloadedOnly: false,
        searchQuery: '',
        ignoreFiltersOnSearch: false,
        sourceIds: const [],
        settings: settings,
      );
      final counted = filteredLibraryMangaProvider(
        data: data,
        downloadFilterType: 0,
        unreadFilterType: 1,
        startedFilterType: 0,
        bookmarkedFilterType: 0,
        completedFilterType: 0,
        trackingFilterType: 0,
        sortType: 3,
        downloadedOnly: false,
        searchQuery: '',
        ignoreFiltersOnSearch: false,
        sourceIds: const [],
        settings: settings,
      );
      var plainUpdates = 0;
      c.listen(plain, (_, _) => plainUpdates++);
      c.listen(counted, (_, _) {});
      expect(c.read(counted), isEmpty);
      final before = c.read(plain);
      stream.add(
        const LibraryCountsGlitch({
          1: LibraryEntryCountsGlitch(total: 1, unreadTotal: 1),
        }, 1),
      );
      await Future<void>.delayed(Duration.zero);
      expect(c.read(counted).map((v) => v.id), [1]);
      stream.add(
        const LibraryCountsGlitch({
          2: LibraryEntryCountsGlitch(total: 1, unreadTotal: 1),
        }, 1),
      );
      await Future<void>.delayed(Duration.zero);
      expect(c.read(counted).map((v) => v.id), [2]);
      expect(identical(c.read(plain), before), isTrue);
      expect(plainUpdates, 0);
      expect(data.every((v) => !v.chapters.isLoaded), isTrue);
    },
  );
}
