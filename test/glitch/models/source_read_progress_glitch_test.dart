import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/glitch/models/source_read_progress_glitch.dart';
import 'package:mangayomi/models/chapter.dart';

void main() {
  test('stale reader and metadata objects cannot roll back the read clock', () {
    final current = Chapter(
      mangaId: 1,
      name: '1',
      lastPageRead: '4',
      readUpdatedAtGlitch: 200,
    );
    final reader = Chapter(
      mangaId: 1,
      name: '1',
      lastPageRead: '5',
      readUpdatedAtGlitch: 100,
      updatedAt: 300,
    );
    stampChapterReadGlitch(reader, current);
    expect(reader.readUpdatedAtGlitch, 300);
    final metadata = Chapter(
      mangaId: 1,
      name: 'new',
      lastPageRead: '4',
      readUpdatedAtGlitch: 100,
      updatedAt: 500,
    );
    stampChapterReadGlitch(metadata, current);
    expect(metadata.readUpdatedAtGlitch, 200);
  });
  test(
    'second precision timestamps never overwrite equal or later local reading',
    () {
      for (final localTime in [1798524000000, 1798524000500, 1798524001000]) {
        final chapter = Chapter(
          mangaId: 1,
          name: '1',
          readUpdatedAtGlitch: localTime,
          lastPageRead: '4',
        );
        expect(
          applySourceReadProgressGlitch(
            chapter,
            MChapter(isRead: false, lastPageRead: '2', readAt: '1798524000000'),
          ),
          false,
        );
        expect(chapter.lastPageRead, '4');
      }
    },
  );
  Chapter local() => Chapter(
    mangaId: 1,
    name: '1',
    updatedAt: 900,
    readUpdatedAtGlitch: 100,
    lastPageRead: '2',
  );
  test(
    'strict newer read time ignores metadata time, ties and reverse arrival',
    () {
      final chapter = local();
      expect(
        applySourceReadProgressGlitch(
          chapter,
          MChapter(isRead: false, lastPageRead: '3', readAt: '101'),
        ),
        isTrue,
      );
      expect(chapter.lastPageRead, '3');
      for (final at in ['101', '100', null]) {
        expect(
          applySourceReadProgressGlitch(
            chapter,
            MChapter(isRead: true, readAt: at),
          ),
          isFalse,
        );
      }
      expect(chapter.isRead, isFalse);
    },
  );
  test('new states accept missing clocks; existing deletion without clock does not', () {
    final chapter = local();
    expect(
      applySourceReadProgressGlitch(
        chapter,
        MChapter(isRead: false, lastPageRead: '0'),
      ),
      isFalse,
    );
    expect(
      applySourceReadProgressGlitch(
        chapter,
        MChapter(isRead: false, lastPageRead: '0'),
        isNew: true,
      ),
      isTrue,
    );
    expect(chapter.lastPageRead, '');
    expect(chapter.readUpdatedAtGlitch, 0);
  });
  test(
    'invalid fields never alter valid local state and omitted fields are inert',
    () {
      for (final values in <Map<String, dynamic>>[
        {},
        {'isRead': 'false'},
        {'isRead': false, 'lastPageRead': 3, 'readAt': '1000'},
        {'isRead': false, 'lastPageRead': '-1', 'readAt': '1000'},
        {'isRead': false, 'lastPageRead': '1.5', 'readAt': '1000'},
        {'isRead': false, 'readAt': '0'},
        {'isRead': false, 'readAt': 1000},
        {'isRead': false, 'readAt': '9007199254740992'},
      ]) {
        final chapter = local();
        expect(
          applySourceReadProgressGlitch(chapter, MChapter.fromJson(values)),
          isFalse,
          reason: '$values',
        );
        expect(chapter.lastPageRead, '2');
      }
    },
  );
  test('legacy timestamp freezes on metadata writes and advances for actual reading', () {
    final legacy = local()..readUpdatedAtGlitch = null;
    final updated = Chapter.fromJson(legacy.toJson())..updatedAt = 1000;
    stampChapterReadGlitch(updated, legacy);
    expect(updated.readUpdatedAtGlitch, 900);
    final next = Chapter.fromJson(updated.toJson())
      ..lastPageRead = '4'
      ..updatedAt = 1100;
    stampChapterReadGlitch(next, updated);
    expect(next.readUpdatedAtGlitch, 1100);
    expect(Chapter.fromJson(next.toJson()).readUpdatedAtGlitch, 1100);
  });
}
