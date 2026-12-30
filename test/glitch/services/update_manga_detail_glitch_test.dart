import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';

void main() {
  _claimedUrls();
  Manga manga() => Manga(
    source: 'Source',
    author: 'Author',
    artist: 'Artist',
    genre: const ['Action', 'Drama'],
    imageUrl: 'https://x/cover.jpg',
    lang: 'en',
    link: '/manga/1',
    name: 'Series',
    status: Status.ongoing,
    description: 'Desc',
    sourceId: 1,
    favorite: true,
    lastUpdate: 1,
    updatedAt: 1,
  )..smartUpdateDays = 7;

  group('MangaUpdateSnapshot', () {
    test(
      'the first catalog fetch is saved even when metadata is unchanged',
      () {
        final m = manga()..lastUpdate = null;
        final before = MangaUpdateSnapshot.of(m);
        m.lastUpdate = 1;
        expect(before.differsFrom(m), isTrue);
      },
    );

    test(
      'ignores the lastUpdate / updatedAt stamps the refresh always sets',
      () {
        final m = manga();
        final before = MangaUpdateSnapshot.of(m);
        m
          ..lastUpdate = 999
          ..updatedAt = 999;
        expect(before.differsFrom(m), isFalse);
      },
    );

    test(
      'a successful unchanged catalog still advances the calendar reference',
      () {
        final m = manga();
        final before = MangaUpdateSnapshot.of(m);
        m.lastUpdate = 999;
        expect(
          before.shouldWriteAfterChapters(
            m,
            newChapters: const [],
            chaptersToUpdate: const [],
            duplicateIds: const {},
          ),
          isTrue,
        );
      },
    );

    test('ignores a genre list that was rebuilt with the same values', () {
      final m = manga();
      final before = MangaUpdateSnapshot.of(m);
      m.genre = ['Action', 'Drama'];
      expect(before.differsFrom(m), isFalse);
    });

    test('notices each content field', () {
      final cases = <String, void Function(Manga)>{
        'imageUrl': (m) => m.imageUrl = 'https://x/other.jpg',
        'name': (m) => m.name = 'Other',
        'genre': (m) => m.genre = ['Action'],
        'author': (m) => m.author = 'Someone',
        'artist': (m) => m.artist = 'Someone',
        'status': (m) => m.status = Status.completed,
        'description': (m) => m.description = 'Changed',
        'link': (m) => m.link = '/manga/2',
        'itemType': (m) => m.itemType = ItemType.anime,
        'smartUpdateDays': (m) => m.smartUpdateDays = 3,
      };
      for (final entry in cases.entries) {
        final m = manga();
        final before = MangaUpdateSnapshot.of(m);
        entry.value(m);
        expect(before.differsFrom(m), isTrue, reason: entry.key);
      }
    });

    test(
      'final write is needed when chapters changed even if metadata did not',
      () {
        final m = manga();
        final before = MangaUpdateSnapshot.of(m);
        final chapter = Chapter(name: 'c', mangaId: 1);

        expect(
          before.shouldWriteAfterChapters(
            m,
            newChapters: const [],
            chaptersToUpdate: const [],
            duplicateIds: const {},
          ),
          isFalse,
        );
        expect(
          before.shouldWriteAfterChapters(
            m,
            newChapters: [chapter],
            chaptersToUpdate: const [],
            duplicateIds: const {},
          ),
          isTrue,
        );
        expect(
          before.shouldWriteAfterChapters(
            m,
            newChapters: const [],
            chaptersToUpdate: [chapter],
            duplicateIds: const {},
          ),
          isTrue,
        );
        expect(
          before.shouldWriteAfterChapters(
            m,
            newChapters: const [],
            chaptersToUpdate: const [],
            duplicateIds: const {5},
          ),
          isTrue,
        );
      },
    );
  });

  group('glitchChapterUnchanged', () {
    Chapter existing() => Chapter(
      name: 'Chapter 1',
      url: '/c/1',
      scanlator: 'Group',
      mangaId: 1,
      isFiller: false,
      thumbnailUrl: 't',
      description: 'd',
      downloadSize: '10MB',
      duration: '24:00',
    );
    MChapter incoming() => MChapter(
      name: 'Chapter 1',
      url: '/c/1',
      scanlator: 'Group',
      isFiller: false,
      thumbnailUrl: 't',
      description: 'd',
      downloadSize: '10MB',
      duration: '24:00',
    );

    test('same fields -> unchanged', () {
      expect(glitchChapterUnchanged(existing(), incoming(), '/c/1'), isTrue);
    });

    test('read state and dates are not part of the comparison', () {
      final e = existing()
        ..isRead = true
        ..lastPageRead = '12'
        ..dateUpload = '123';
      expect(glitchChapterUnchanged(e, incoming(), '/c/1'), isTrue);
    });

    test('each copied field is compared', () {
      final cases = <String, MChapter Function()>{
        'name': () => incoming()..name = 'Chapter 1 (fixed)',
        'scanlator': () => incoming()..scanlator = 'Other',
        'isFiller': () => incoming()..isFiller = true,
        'thumbnailUrl': () => incoming()..thumbnailUrl = 'u',
        'description': () => incoming()..description = 'x',
        'downloadSize': () => incoming()..downloadSize = '11MB',
        'duration': () => incoming()..duration = '23:00',
      };
      for (final entry in cases.entries) {
        expect(
          glitchChapterUnchanged(existing(), entry.value(), '/c/1'),
          isFalse,
          reason: entry.key,
        );
      }
      expect(
        glitchChapterUnchanged(existing(), incoming(), '/c/1b'),
        isFalse,
        reason: 'url',
      );
    });
  });
}

void _claimedUrls() {
  test('claimed url keys ignore blanks and strip the domain', () {
    final chaps = [
      MChapter(name: '54 - 48.5화', url: 'https://site/bbs/board.php?wr_id=3'),
      MChapter(name: '55 - 54화', url: '/bbs/board.php?wr_id=1'),
      MChapter(name: 'blank', url: ' '),
      MChapter(name: 'none'),
    ];
    expect(claimedUrlKeysGlitch(chaps), {
      '/bbs/board.php?wr_id=3',
      '/bbs/board.php?wr_id=1',
    });
  });
}
