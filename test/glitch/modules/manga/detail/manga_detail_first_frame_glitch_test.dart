import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/detail/manga_detail_first_frame_glitch.dart';
import 'package:mangayomi/repositories/db.dart';

Manga _manga(String name) => Manga(
  id: 7,
  source: 's',
  author: null,
  artist: null,
  genre: null,
  imageUrl: null,
  lang: 'ko',
  link: null,
  name: name,
  status: Status.unknown,
  description: null,
  sourceId: null,
);

void main() {
  late Directory directory;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
  });

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('first_frame');
    isar = await Isar.open(
      [MangaSchema, ChapterSchema, CategorySchema],
      directory: directory.path,
      name: 'first_frame_${directory.path.hashCode}',
    );
    isar.writeTxnSync(() => isar.mangas.putSync(_manga('seven')));
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  test('loading reads the stored manga synchronously', () {
    final v = firstFrameMangaGlitch(const AsyncValue.loading(), 7);
    expect(v.hasValue, isTrue);
    expect(v.value?.name, 'seven');
  });

  test('loading of an unknown id stays empty', () {
    expect(firstFrameMangaGlitch(const AsyncValue.loading(), 8).value, isNull);
  });

  test('data and error pass through', () {
    final data = AsyncValue<Manga?>.data(_manga('stream'));
    expect(firstFrameMangaGlitch(data, 7), same(data));
    final error = AsyncValue<Manga?>.error('x', StackTrace.empty);
    expect(firstFrameMangaGlitch(error, 7), same(error));
  });
}
