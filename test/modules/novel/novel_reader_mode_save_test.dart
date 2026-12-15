import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/novel/novel_reader_controller_provider.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';

void main() {
  late Directory directory;
  setUpAll(() => Isar.initializeIsarCore(download: false));
  setUp(() async {
    directory = Directory.systemTemp.createTempSync('novel-mode-save-');
    app.isar = await StorageProvider().initDB(directory.path);
  });
  tearDown(() async {
    await app.isar.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });

  test('the layout button keeps both the view and the page mode', () async {
    final manga = Manga(
      source: 'source',
      author: '',
      artist: '',
      genre: const [],
      imageUrl: '',
      lang: 'en',
      link: '/novel',
      name: 'Novel',
      status: Status.ongoing,
      description: '',
      sourceId: 1,
      itemType: ItemType.novel,
    );
    final chapter = Chapter(name: 'One', url: '/1', mangaId: 0);
    app.isar.writeTxnSync(() {
      app.isar.settings.putSync(Settings());
      chapter.mangaId = app.isar.mangas.putSync(manga);
      chapter.manga.value = manga;
      app.isar.chapters.putSync(chapter);
      chapter.manga.saveSync();
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = novelReaderControllerProvider(chapter: chapter);
    container.listen(provider, (_, _) {});
    // What the novel bar's layout button does, in one go.
    container.read(provider.notifier)
      ..setReaderMode(ReaderMode.ltr)
      ..setPageMode(PageMode.doublePage)
      ..setAutoScroll(true, 3);
    await dbWriteQueue.run(() async {});

    final saved = container.read(provider.notifier);
    expect(saved.getReaderMode(), ReaderMode.ltr);
    expect(saved.getPageMode(), PageMode.doublePage);
    expect(saved.autoScrollValues(), (true, 3.0));
  });
}
