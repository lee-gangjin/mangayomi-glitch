import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/browse_identity_glitch.dart';
import 'package:mangayomi/utils/live_sync_url_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/storage_provider.dart';

import '../services/live_sync/hitomi_url_glitch.dart';

void main() {
  late Directory directory;
  late Isar db;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Isar.initializeIsarCore(download: true);
  });
  setUp(() async {
    directory = Directory.systemTemp.createTempSync('browse_identity');
    db = await StorageProvider().initDB(directory.path);
    app.isar = db;
  });
  tearDown(() async {
    await db.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });
  Manga work(String link) => Manga(
    source: 'Hitomi',
    sourceId: 1,
    lang: 'ko',
    link: link,
    name: 'Title',
    author: '',
    artist: '',
    genre: [],
    imageUrl: '',
    status: Status.unknown,
    description: '',
  );

  test(
    'raw and escaped titles reopen the stored ID without rewriting it',
    () async {
      const raw = hitomiRawGlitch;
      final encoded = serverLiveSyncURLGlitch(raw)!;
      for (final (stored, incoming) in [(raw, encoded), (encoded, raw)]) {
        final manga = work(stored)..categories = [7];
        db.writeTxnSync(() {
          db.mangas.clearSync();
          db.mangas.putSync(manga);
        });
        final found = await browseIdentityGlitch(
          work(incoming)..name = 'New title',
        );
        expect(found?.id, manga.id);
        expect(found?.link, stored);
        expect(found?.categories, [7]);
        expect(db.mangas.countSync(), 1);
      }
    },
  );

  test('reserved escapes, queries, gallery IDs and source boundaries stay distinct', () async {
    for (final (stored, incoming) in [
      ('/title/a%2Fb', '/title/a/b'),
      ('/title/a%3Fb', '/title/a?b'),
      ('/title/a%23b', '/title/a#b'),
      ('/title/a%25b', '/title/a%b'),
      ('/title?a=1&b=2', '/title?b=2&a=1'),
      ('/manga/title-123.html', '/manga/title-124.html'),
    ]) {
      db.writeTxnSync(() {
        db.mangas.clearSync();
        db.mangas.putSync(work(stored));
      });
      expect(await browseIdentityGlitch(work(incoming)), isNull);
    }
    final stored = work('/title/사실')..sourceId = 2;
    db.writeTxnSync(() {
      db.mangas.clearSync();
      db.mangas.putSync(stored);
    });
    expect(
      await browseIdentityGlitch(work('/title/%EC%82%AC%EC%8B%A4')),
      isNull,
    );
    stored.sourceId = 1;
    stored.lang = 'ja';
    db.writeTxnSync(() => db.mangas.putSync(stored));
    expect(
      await browseIdentityGlitch(work('/title/%EC%82%AC%EC%8B%A4')),
      isNull,
    );
    stored.lang = 'ko';
    stored.itemType = ItemType.anime;
    db.writeTxnSync(() => db.mangas.putSync(stored));
    expect(
      await browseIdentityGlitch(work('/title/%EC%82%AC%EC%8B%A4')),
      isNull,
    );
  });

  test(
    'existing duplicates retain exact-match priority and both records',
    () async {
      final raw = work('/title/사실')..lastRead = 200;
      final encoded = work('/title/%EC%82%AC%EC%8B%A4')..lastRead = 100;
      db.writeTxnSync(() => db.mangas.putAllSync([raw, encoded]));
      expect((await browseIdentityGlitch(work(encoded.link!)))?.id, encoded.id);
      expect((await browseIdentityGlitch(work(raw.link!)))?.id, raw.id);
      expect(db.mangas.countSync(), 2);
    },
  );
}
