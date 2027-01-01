import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/download_status_glitch.dart';

void main() {
  late Isar database;
  late Directory databaseDirectory;

  setUpAll(() async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
  });

  setUp(() async {
    databaseDirectory = await Directory.systemTemp.createTemp(
      'mangayomi-download-status-',
    );
    database = await Isar.open(
      [MangaSchema, ChapterSchema, DownloadSchema],
      directory: databaseDirectory.path,
      name: 'download_status_glitch_test',
    );
    app.isar = database;
  });

  tearDown(() async {
    await database.close(deleteFromDisk: true);
    if (await databaseDirectory.exists()) {
      await databaseDirectory.delete(recursive: true);
    }
  });

  Download row(int id, {bool isDownload = false, int succeeded = 0}) =>
      Download(
        id: id,
        succeeded: succeeded,
        failed: 0,
        total: 0,
        isDownload: isDownload,
        isStartDownload: false,
      );

  Future<void> put(Download download) =>
      database.writeTxn(() => database.downloads.put(download));

  test('lookup is by primary key and tolerates a missing row', () async {
    expect(downloadByChapterIdGlitch(null), isNull);
    expect(downloadByChapterIdGlitch(7), isNull);
    await put(row(7, isDownload: true));
    expect(downloadByChapterIdGlitch(7)?.isDownload, isTrue);
  });

  test('same stream instance while listened, new one after release', () async {
    final first = watchDownloadByChapterIdGlitch(7);
    final subscription = first.listen((_) {});
    expect(identical(first, watchDownloadByChapterIdGlitch(7)), isTrue);
    expect(identical(first, watchDownloadByChapterIdGlitch(8)), isFalse);
    await subscription.cancel();
    expect(identical(first, watchDownloadByChapterIdGlitch(7)), isFalse);
  });

  test('emits the row on change and an empty list on delete', () async {
    final seen = <List<Download>>[];
    final subscription = watchDownloadByChapterIdGlitch(7).listen(seen.add);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await put(row(7, succeeded: 3));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await database.writeTxn(() => database.downloads.delete(7));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await subscription.cancel();
    expect(seen.first, isEmpty);
    expect(
      seen.where((e) => e.isNotEmpty).map((e) => e.single.succeeded),
      contains(3),
    );
    expect(seen.last, isEmpty);
  });

  test('two listeners share one watcher and release together', () async {
    final stream = watchDownloadByChapterIdGlitch(9);
    final a = stream.listen((_) {});
    final b = stream.listen((_) {});
    await a.cancel();
    expect(identical(stream, watchDownloadByChapterIdGlitch(9)), isTrue);
    await b.cancel();
    expect(identical(stream, watchDownloadByChapterIdGlitch(9)), isFalse);
  });
}
