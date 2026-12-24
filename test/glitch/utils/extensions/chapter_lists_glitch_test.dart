import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

void main() {
  late Directory dir;
  late Manga manga;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Isar.initializeIsarCore(download: true);
  });

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('chapter_lists');
    isar = await StorageProvider().initDB(dir.path);
    manga = Manga(
      source: 'Demo',
      author: '',
      artist: '',
      genre: const [],
      imageUrl: null,
      lang: 'en',
      link: '/series',
      name: 'Series',
      status: Status.ongoing,
      description: '',
      sourceId: null,
      favorite: true,
    );
    isar.writeTxnSync(() {
      isar.mangas.putSync(manga);
      for (var i = 1; i <= 5; i++) {
        final chapter = Chapter(
          mangaId: manga.id,
          name: 'Chapter $i',
          isRead: false,
          dateUpload: '${10 - i}',
        )..manga.value = manga;
        isar.chapters.putSync(chapter);
      }
    });
    manga = isar.mangas.getSync(manga.id!)!;
    manga.chapters.loadSync();
  });

  tearDown(() async {
    settingsRepository.forget();
    await isar.close(deleteFromDisk: true);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  List<String?> names(Iterable<Chapter> list) => [for (final c in list) c.name];
  Chapter chapter(int number) =>
      manga.chapters.firstWhere((c) => c.name == 'Chapter $number');

  test('the same chapters give the same list, as a copy', () {
    final first = manga.getSortedFilteredChapters();
    expect(names(first).first, 'Chapter 5');
    first.clear();
    expect(names(manga.getSortedFilteredChapters()).length, 5);
    final reading = manga.getChapterListForReading()..removeLast();
    expect(reading.length, 4);
    expect(manga.getChapterListForReading().length, 5);
    expect(manga.getFilteredChapters().length, 5);
  });

  test('progress from another device changes the lists', () async {
    await settingsRepository.update(
      (s) => s
        ..skipReadChapters = true
        ..chapterFilterUnreadList = [
          ChapterFilterUnread(mangaId: manga.id, type: 1),
        ],
    );
    final current = chapter(1);
    expect(manga.getChapterListForReading(current: current).length, 5);
    expect(manga.getSortedFilteredChapters().length, 5);

    isar.writeTxnSync(() {
      final row = isar.chapters.getSync(chapter(3).id!)!..isRead = true;
      isar.chapters.putSync(row);
    });
    manga.chapters.loadSync();
    expect(
      names(manga.getChapterListForReading(current: chapter(1))),
      isNot(contains('Chapter 3')),
    );
    expect(names(manga.getSortedFilteredChapters()), [
      'Chapter 5',
      'Chapter 4',
      'Chapter 2',
      'Chapter 1',
    ]);

    chapter(4).isRead = true;
    expect(names(manga.getFilteredChapters()), [
      'Chapter 1',
      'Chapter 2',
      'Chapter 5',
    ]);
  });

  test('a list handed in is answered with its own chapters', () {
    final before = manga.getSortedFilteredChapters();
    final live = isar.chapters.where().findAllSync();
    final sorted = manga.getSortedFilteredChapters(chaptersOverride: live);
    expect(names(sorted), names(before));
    expect(sorted.every((c) => live.any((l) => identical(l, c))), isTrue);
    live.last.name = 'Chapter 0';
    expect(
      names(manga.getSortedFilteredChapters(chaptersOverride: live)).last,
      'Chapter 0',
    );
  });

  test('a finished download changes the downloaded filter', () async {
    await settingsRepository.update(
      (s) => s.chapterFilterDownloadedList = [
        ChapterFilterDownloaded(mangaId: manga.id, type: 1),
      ],
    );
    expect(manga.getSortedFilteredChapters(), isEmpty);
    isar.writeTxnSync(
      () => isar.downloads.putSync(
        Download(
          id: chapter(2).id,
          succeeded: 1,
          failed: 0,
          total: 1,
          isDownload: true,
          isStartDownload: false,
        ),
      ),
    );
    expect(names(manga.getSortedFilteredChapters()), ['Chapter 2']);
    expect(names(manga.getChapterListForReading()), ['Chapter 2']);
  });

  test('sort and filter changes change the list', () async {
    expect(names(manga.getSortedFilteredChapters()).first, 'Chapter 5');
    await settingsRepository.update(
      (s) => s.sortChapterList = [
        SortChapter(mangaId: manga.id, index: 1, reverse: true),
      ],
    );
    expect(names(manga.getSortedFilteredChapters()).first, 'Chapter 1');
    await settingsRepository.update(
      (s) => s.sortChapterList = [
        SortChapter(mangaId: manga.id, index: 2, reverse: true),
      ],
    );
    expect(names(manga.getSortedFilteredChapters()).first, 'Chapter 5');
    chapter(2).isBookmarked = true;
    await settingsRepository.update(
      (s) => s.chapterFilterBookmarkedList = [
        ChapterFilterBookmarked(mangaId: manga.id, type: 1),
      ],
    );
    expect(names(manga.getSortedFilteredChapters()), ['Chapter 2']);
    chapter(2).scanlator = 'Group';
    await settingsRepository.update(
      (s) => s.filterScanlatorList = [
        FilterScanlator(mangaId: manga.id, scanlators: ['Group']),
      ],
    );
    expect(manga.getSortedFilteredChapters(), isEmpty);
    expect(manga.getChapterListForReading(), isEmpty);
    await settingsRepository.update((s) => s.skipFilteredChapters = false);
    expect(manga.getChapterListForReading().length, 5);
  });
}
