import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/more/download_queue/download_ahead_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';

Chapter _chapter(int id, {bool read = false}) =>
    Chapter(id: id, mangaId: 1, name: 'c$id', isRead: read);

Download _download(int id, {bool done = false, bool started = true}) =>
    Download(
      id: id,
      succeeded: 0,
      failed: 0,
      total: 100,
      isDownload: done,
      isStartDownload: started,
    );

Manga _manga(
  ItemType type, {
  bool favorite = true,
  bool localArchive = false,
}) => Manga(
  source: 's',
  author: '',
  artist: '',
  genre: const [],
  imageUrl: '',
  lang: 'en',
  link: '',
  name: 'n',
  status: Status.ongoing,
  description: '',
  sourceId: 1,
  favorite: favorite,
  itemType: type,
  isLocalArchive: localArchive,
);

void main() {
  test('only library works that are not local archives download ahead', () {
    int count(Manga? manga) =>
        downloadAheadCountGlitch(manga, comic: 2, novel: 3, anime: 5);
    expect(count(_manga(ItemType.novel)), 3);
    expect(count(_manga(ItemType.anime)), 5);
    expect(count(_manga(ItemType.manga)), 2);
    expect(count(_manga(ItemType.novel, favorite: false)), 0);
    expect(count(_manga(ItemType.anime, localArchive: true)), 0);
    expect(count(null), 0);
  });

  test('only the items right after the current one are selected, so '
      'reopening it does not reach further', () {
    final order = [
      _chapter(1),
      _chapter(2),
      _chapter(3, read: true),
      _chapter(4),
      _chapter(5),
      _chapter(6),
      _chapter(7),
    ];
    List<int?> select(int current, int count) => [
      for (final chapter in selectDownloadAheadGlitch(
        order,
        _chapter(current),
        count: count,
        downloads: [_download(4, done: true), _download(5)],
      ))
        chapter.id,
    ];
    expect(select(1, 2), [2]);
    expect(select(3, 2), isEmpty);
    expect(select(2, 5), [6, 7]);
    expect(select(7, 3), isEmpty);
    expect(select(99, 3), isEmpty);
    expect(select(1, 0), isEmpty);
  });
}
