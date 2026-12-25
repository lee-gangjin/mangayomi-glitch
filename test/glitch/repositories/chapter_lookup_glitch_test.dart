import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';

void main() {
  late Directory directory;

  setUp(() async {
    await Isar.initializeIsarCore(download: false);
    directory = Directory.systemTemp.createTempSync('chapter_lookup');
    isar = await Isar.open(
      [ChapterSchema, MangaSchema],
      directory: directory.path,
      name: 'chapter_lookup_${directory.path.hashCode}',
    );
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  Chapter chapter(int id, {int? clientId, bool? isRead, String name = 'one'}) =>
      Chapter(id: id, clientId: clientId, mangaId: 1, name: name)
        ..isRead = isRead;

  test('a client id finds the lowest row carrying it or named by it', () {
    isar.writeTxnSync(
      () => isar.chapters.putAllSync([
        chapter(3, clientId: 9),
        chapter(5, clientId: 9),
        chapter(9),
        chapter(20, clientId: 12),
        chapter(12),
        chapter(30),
      ]),
    );
    expect(chapterRepository.getByClientId(9)!.id, 3);
    expect(chapterRepository.getByClientId(12)!.id, 12);
    expect(chapterRepository.getByClientId(30)!.id, 30);
    expect(chapterRepository.getByClientId(5)!.id, 5);
    expect(chapterRepository.getByClientId(4), isNull);
  });

  test(
    'a name finds the lowest chapter of the work whatever its read mark',
    () {
      isar.writeTxnSync(
        () => isar.chapters.putAllSync([
          chapter(1, isRead: true),
          chapter(2, isRead: false),
          chapter(3, name: 'two'),
          Chapter(id: 4, mangaId: 2, name: 'three'),
        ]),
      );
      expect(chapterRepository.findByMangaIdAndName(1, 'one')!.id, 1);
      expect(chapterRepository.findByMangaIdAndName(1, 'two')!.id, 3);
      expect(chapterRepository.findByMangaIdAndName(1, 'three'), isNull);
    },
  );
}
