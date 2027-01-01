import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/more/settings/downloaded_works_glitch.dart';

Manga _manga(int id, String name) => Manga(
  source: null,
  author: null,
  artist: null,
  genre: null,
  imageUrl: null,
  lang: null,
  link: null,
  name: name,
  status: Status.unknown,
  description: null,
  sourceId: null,
)..id = id;

Download _download(
  int id,
  Manga manga,
  String chapterName, {
  bool done = true,
}) {
  final chapter = Chapter(id: id, mangaId: manga.id, name: chapterName)
    ..manga.value = manga;
  return Download(
    id: id,
    succeeded: 100,
    failed: 0,
    total: 100,
    isDownload: done,
    isStartDownload: true,
  )..chapter.value = chapter;
}

void main() {
  test('groups completed downloads by work, sorted by name and chapter', () {
    final b = _manga(2, 'Bravo');
    final a = _manga(1, 'alpha');
    final works = groupDownloadedWorksGlitch([
      _download(10, b, 'Chapter 3'),
      _download(11, a, 'Chapter 1'),
      _download(12, b, 'Chapter 12'),
      _download(13, b, 'Chapter 2', done: false),
      _download(14, a, 'Chapter 10'),
    ]);
    expect(works.map((w) => w.manga.name), ['alpha', 'Bravo']);
    expect(works[0].chapters.map((c) => c.name), ['Chapter 10', 'Chapter 1']);
    expect(works[1].chapters.map((c) => c.name), ['Chapter 12', 'Chapter 3']);
  });

  test('rows without a chapter or work are skipped', () {
    final orphan = Download(
      id: 5,
      succeeded: 100,
      failed: 0,
      total: 100,
      isDownload: true,
      isStartDownload: true,
    );
    final noWork = Download(
      id: 6,
      succeeded: 100,
      failed: 0,
      total: 100,
      isDownload: true,
      isStartDownload: true,
    )..chapter.value = Chapter(id: 6, mangaId: 9, name: 'x');
    expect(groupDownloadedWorksGlitch([orphan, noWork]), isEmpty);
  });
}
