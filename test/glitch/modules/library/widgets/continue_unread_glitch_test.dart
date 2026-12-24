import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/glitch/modules/library/providers/library_counts_glitch.dart';
import 'package:mangayomi/glitch/modules/library/widgets/continue_unread_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';

void main() {
  testWidgets('continue button reads unread from the library counts', (
    tester,
  ) async {
    final manga = Manga(
      id: 7,
      source: 's',
      author: '',
      artist: '',
      genre: const [],
      imageUrl: null,
      lang: 'ko',
      link: '/x',
      name: 'x',
      status: Status.ongoing,
      description: '',
      sourceId: 1,
    );
    final seen = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryCountsGlitchProvider.overrideWith(
            (ref) => Stream.value(
              const LibraryCountsGlitch({
                7: LibraryEntryCountsGlitch(total: 5, unreadTotal: 3),
              }, 1),
            ),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            seen.add(continueUnreadGlitch(ref, manga, Settings()));
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pump();
    expect(seen.first, 0);
    expect(seen.last, 3);
  });

  test(
    'unread chapters are counted without reading them, as the list would',
    () async {
      await Isar.initializeIsarCore(download: false);
      final directory = Directory.systemTemp.createTempSync('continue-unread');
      final db = await Isar.open(
        [MangaSchema, ChapterSchema],
        directory: directory.path,
        name: 'continue-unread',
      );
      addTearDown(() async {
        await db.close(deleteFromDisk: true);
        directory.deleteSync(recursive: true);
      });
      Manga work(int id) => Manga(
        id: id,
        source: 's',
        author: '',
        artist: '',
        genre: const [],
        imageUrl: null,
        lang: 'ko',
        link: '/$id',
        name: '$id',
        status: Status.ongoing,
        description: '',
        sourceId: 1,
      );
      final rows = [
        (1, false, 'a'),
        (1, null, 'b'),
        (1, true, 'a'),
        (1, false, null),
        (1, false, 'b'),
        (2, false, 'a'),
      ];
      db.writeTxnSync(() {
        final works = {1: work(1), 2: work(2), 3: work(3)};
        db.mangas.putAllSync(works.values.toList());
        for (final (manga, read, scanlator) in rows) {
          final chapter = Chapter(
            mangaId: manga,
            name: 'c',
            isRead: read,
            scanlator: scanlator,
          )..manga.value = works[manga];
          db.chapters.putSync(chapter);
          chapter.manga.saveSync();
        }
      });
      for (final hidden in [
        null,
        <String>[],
        ['b'],
        ['a', 'b'],
        ['x'],
      ]) {
        final settings = Settings()
          ..filterScanlatorList = [
            if (hidden != null)
              FilterScanlator()
                ..mangaId = 1
                ..scanlators = hidden,
          ];
        for (final id in [1, 2, 3]) {
          final counted = unreadCountGlitch(db.mangas.getSync(id)!, settings);
          final read = db.mangas.getSync(id)!;
          expect(read.chapters.isLoaded, isFalse);
          expect(
            counted,
            read.unreadChaptersCount(settings),
            reason: '$id $hidden',
          );
        }
      }
      expect(unreadCountGlitch(db.mangas.getSync(1)!, Settings()), 4);
    },
  );
}
