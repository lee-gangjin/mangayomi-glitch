import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/modules/updates/providers/update_data_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/update.dart';

void main() {
  late Directory directory;
  late Isar db;

  Manga work(int id, String name, ItemType type) => Manga(
    id: id,
    source: 's',
    author: '',
    artist: '',
    genre: const [],
    imageUrl: null,
    lang: 'ko',
    link: '/$id',
    name: name,
    status: Status.ongoing,
    description: '',
    sourceId: 1,
    itemType: type,
  );

  int update(int manga, String name, {bool linked = true}) =>
      db.writeTxnSync(() {
        final chapter = Chapter(mangaId: manga, name: name);
        db.chapters.putSync(chapter);
        final row = Update(mangaId: manga, chapterName: name, date: '0');
        if (linked) row.chapter.value = chapter;
        final id = db.updates.putSync(row);
        row.chapter.saveSync();
        return id;
      });

  setUp(() async {
    await Isar.initializeIsarCore(download: false);
    directory = Directory.systemTemp.createTempSync('update-data');
    db = await Isar.open(
      [MangaSchema, ChapterSchema, UpdateSchema],
      directory: directory.path,
      name: 'update-data',
    );
    app.isar = db;
    db.writeTxnSync(
      () => db.mangas.putAllSync([
        work(1, 'Alpha', ItemType.manga),
        work(2, 'Beta', ItemType.manga),
        work(3, 'Alpha', ItemType.novel),
      ]),
    );
  });

  tearDown(() async {
    await db.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });

  test('updates come with their chapters and series, read without the links '
      'being loaded one by one on the caller', () async {
    final first = update(1, 'a1');
    final second = update(2, 'b1');
    update(3, 'n1');
    final orphan = update(1, 'gone', linked: false);
    final unlisted = update(999, 'no series');
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final key = updateDataGlitchProvider((ItemType.manga, ''));
    final keep = container.listen(key, (_, _) {});
    addTearDown(keep.close);
    var data = await container.read(key.future);
    expect(data.entries.map((e) => e.id), [first, second]);
    expect(data.entries.any((e) => e.id == orphan || e.id == unlisted), false);
    expect(data.chapters[first]!.name, 'a1');
    expect(data.mangas[data.chapters[second]!.mangaId]!.name, 'Beta');

    final searched = await container.read(
      updateDataGlitchProvider((ItemType.manga, 'bet')).future,
    );
    expect(searched.entries.map((e) => e.id), [second]);

    final third = update(2, 'b2');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    data = await container.read(key.future);
    expect(data.entries.map((e) => e.id), [first, second, third]);
  });
}
