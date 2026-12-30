import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/providers/library_filter_provider.dart';
import 'package:mangayomi/glitch/modules/library/tv_resume_glitch.dart';

void main() {
  test(
    'TV counts and resume leave a large chapter collection unloaded',
    () async {
      await Isar.initializeIsarCore(download: true);
      final directory = await Directory.systemTemp.createTemp('tv-memory');
      final db = await Isar.open([
        MangaSchema,
        ChapterSchema,
        HistorySchema,
        DownloadSchema,
      ], directory: directory.path);
      app.isar = db;
      try {
        final manga = Manga(
          source: null,
          author: null,
          artist: null,
          genre: null,
          imageUrl: null,
          lang: null,
          link: null,
          name: 'Large series',
          status: Status.ongoing,
          description: null,
          sourceId: null,
          favorite: true,
        );
        await db.writeTxn(() async {
          await db.mangas.put(manga);
          for (var i = 0; i < 2000; i++) {
            final c = Chapter(mangaId: manga.id, name: '$i', isRead: i < 1000)
              ..manga.value = manga;
            await db.chapters.put(c);
            await c.manga.save();
          }
        });
        final stored = db.mangas.getSync(manga.id!)!;
        expect(stored.chapters.isLoaded, isFalse);
        final counts = (await computeLibraryCountsGlitch(db, 0)).of(stored.id);
        expect(counts.total, 2000);
        expect(counts.unreadTotal, 1000);
        expect(tvResumeChapterGlitch(stored)?.name, '0');
        final last = db.chapters
            .where(sort: Sort.desc)
            .anyId()
            .findFirstSync()!;
        final history = History(
          itemType: ItemType.anime,
          chapterId: last.id,
          mangaId: stored.id,
          date: '1',
        )..chapter.value = last;
        await db.writeTxn(() async {
          await db.historys.put(history);
          await history.chapter.save();
        });
        expect(tvResumeChapterGlitch(stored)?.id, last.id);
        expect(stored.chapters.isLoaded, isFalse);
      } finally {
        await db.close(deleteFromDisk: true);
        await directory.delete(recursive: true);
      }
    },
  );
}
