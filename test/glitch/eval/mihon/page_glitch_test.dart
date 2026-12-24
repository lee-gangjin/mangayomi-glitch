import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/eval/mihon/page_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/source_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';

void main() {
  test('a page with its own image request is resolved when it is shown', () {
    final source = Source(id: 7);
    final plain = {
      'index': 0,
      'url': '',
      'imageUrl': 'https://a.example/1.png',
    };
    expect(mihonPageGlitch(source, plain, []).url, plain['imageUrl']);
    final own = mihonPageGlitch(source, {
      'index': 0,
      'url': 'https://node.example,token',
      'imageUrl': '/data/1.gif',
      'request': true,
    }, []);
    expect(own, isA<MihonPageGlitch>());
    expect(own.url, allOf(startsWith('mihon-page://7/0/'), endsWith('.gif')));
    expect(pageResolverGlitch(own), isNotNull);
    final (url, headers) = mihonImageRequestGlitch({
      'url': 'https://node.example/data/1.gif',
      'headers': {'referer': 'https://source.example/'},
    });
    expect(url.host, 'node.example');
    expect(headers, {'referer': 'https://source.example/'});
    expect(
      mihonImageBytesGlitch({
        'url': 'https://node.example/1',
        'headers': {},
        'body': [0xff, 0xd8],
      })?.$3,
      [0xff, 0xd8],
    );
    expect(
      () => mihonImageRequestGlitch({'url': '/data/1.gif', 'headers': {}}),
      throwsFormatException,
    );
  });

  test('a page list request names the work of its chapter', () async {
    await Isar.initializeIsarCore(download: true);
    final dir = Directory.systemTemp.createTempSync('mihon_page');
    final db = await Isar.open(
      [ChapterSchema, MangaSchema, HistorySchema, UpdateSchema, DownloadSchema],
      directory: dir.path,
      name: 'test',
    );
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });
    Manga work(String source, String link) => Manga(
      source: source,
      author: '',
      artist: '',
      genre: [],
      imageUrl: '',
      lang: 'en',
      link: link,
      sourceId: null,
      name: link,
      status: Status.ongoing,
      description: '',
    );
    db.writeTxnSync(() {
      for (final manga in [
        work('Other', '/manga/b/'),
        work('Site', '/manga/a/'),
      ]) {
        db.mangas.putSync(manga);
        db.chapters.putSync(
          Chapter(
            mangaId: manga.id,
            name: '1 - ${manga.source}',
            url: 'chapter-1',
            scanlator: 'Team',
            dateUpload: '1616072807000',
          )..manga.value = manga,
        );
      }
    });
    final source = Source()
      ..name = 'Site'
      ..lang = 'en';
    expect(mihonChapterGlitch(source, 'chapter-1', db), {
      'chapterData': {
        'url': 'chapter-1',
        'name': '1 - Site',
        'scanlator': 'Team',
        'date_upload': 1616072807000,
      },
      'mangaData': {'url': '/manga/a/'},
    });
    expect(mihonChapterGlitch(source, 'chapter-9', db), {
      'chapterData': {'url': 'chapter-9'},
    });
    expect(mihonChapterGlitch(source..lang = 'ko', 'chapter-1', db), {
      'chapterData': {'url': 'chapter-1'},
    });
  });

  test(
    'the title of a work outside the library is found by its link',
    () async {
      await Isar.initializeIsarCore(download: true);
      final dir = Directory.systemTemp.createTempSync('mihon_title');
      final db = await Isar.open(
        [
          ChapterSchema,
          MangaSchema,
          HistorySchema,
          UpdateSchema,
          DownloadSchema,
        ],
        directory: dir.path,
        name: 'mangayomiDb',
      );
      addTearDown(() async {
        await db.close();
        dir.deleteSync(recursive: true);
      });
      db.writeTxnSync(
        () => db.mangas.putSync(
          Manga(
            source: 'Site',
            author: '',
            artist: '',
            genre: [],
            imageUrl: '',
            lang: 'en',
            link: '12815',
            sourceId: 7,
            name: 'Shown title',
            status: Status.ongoing,
            description: '',
          ),
        ),
      );
      final source = Source(id: 7, lang: 'en', itemType: ItemType.manga)
        ..sourceCodeLanguage = SourceCodeLanguage.mihon;
      expect(storedMihonTitleGlitch(source, '12815'), isNull);
      expect(
        storedMihonTitleGlitch(source, '12815', favorite: false),
        'Shown title',
      );
    },
  );
}
