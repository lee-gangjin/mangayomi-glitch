import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/glitch/services/library_update_runner_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';

void main() {
  const dayMs = 86400000;
  final baseNow = DateTime(2026, 12, 29).millisecondsSinceEpoch;

  Manga buildManga({
    Status status = Status.ongoing,
    int? lastUpdate,
    int? smartUpdateDays,
  }) => Manga(
    name: 'Test',
    link: '/test',
    source: 'test',
    lang: 'ko',
    author: '',
    artist: '',
    description: '',
    genre: const [],
    imageUrl: '',
    sourceId: 1,
    status: status,
    lastUpdate: lastUpdate,
    smartUpdateDays: smartUpdateDays,
  );

  Chapter buildChapter(String dateUpload) => Chapter(
    mangaId: 1,
    name: 'Ch',
    dateUpload: dateUpload,
  );

  test('skips finished/cancelled series when smartSkipFinished is enabled', () {
    for (final status in [
      Status.completed,
      Status.publishingFinished,
      Status.canceled,
    ]) {
      final manga = buildManga(status: status, lastUpdate: baseNow - dayMs);
      expect(
        shouldSmartSkipMangaGlitch(
          manga,
          smartUpdate: false,
          smartSkipFinished: true,
          nowMs: baseNow,
          chaptersOverride: const [],
        ),
        isTrue,
      );
      expect(
        shouldSmartSkipMangaGlitch(
          manga,
          smartUpdate: false,
          smartSkipFinished: false,
          nowMs: baseNow,
          chaptersOverride: const [],
        ),
        isFalse,
      );
    }
  });

  test('honours explicit smartUpdateDays when positive', () {
    final manga = buildManga(
      lastUpdate: baseNow - 3 * dayMs,
      smartUpdateDays: 7,
    );
    expect(
      shouldSmartSkipMangaGlitch(
        manga,
        smartUpdate: true,
        smartSkipFinished: false,
        nowMs: baseNow,
        chaptersOverride: const [],
      ),
      isTrue,
    );
    expect(
      shouldSmartSkipMangaGlitch(
        buildManga(lastUpdate: baseNow - 8 * dayMs, smartUpdateDays: 7),
        smartUpdate: true,
        smartSkipFinished: false,
        nowMs: baseNow,
        chaptersOverride: const [],
      ),
      isFalse,
    );
  });

  test('waits 80% of recent median interval when timestamps are available', () {
    // 10-day cadence -> 80% = 8 days wait
    final chapters = [
      buildChapter('${baseNow - 40 * dayMs}'),
      buildChapter('${baseNow - 30 * dayMs}'),
      buildChapter('${baseNow - 20 * dayMs}'),
      buildChapter('${baseNow - 10 * dayMs}'),
    ];
    expect(
      shouldSmartSkipMangaGlitch(
        buildManga(lastUpdate: baseNow - 7 * dayMs),
        smartUpdate: true,
        smartSkipFinished: false,
        nowMs: baseNow,
        chaptersOverride: chapters,
      ),
      isTrue,
    );
    expect(
      shouldSmartSkipMangaGlitch(
        buildManga(lastUpdate: baseNow - 9 * dayMs),
        smartUpdate: true,
        smartSkipFinished: false,
        nowMs: baseNow,
        chaptersOverride: chapters,
      ),
      isFalse,
    );
  });

  test('uses 80% median predictor over default smartUpdateDays of 7', () {
    // 10-day cadence -> 80% = 8 days wait (not bypassed by default 7)
    final chapters = [
      buildChapter('${baseNow - 40 * dayMs}'),
      buildChapter('${baseNow - 30 * dayMs}'),
      buildChapter('${baseNow - 20 * dayMs}'),
      buildChapter('${baseNow - 10 * dayMs}'),
    ];
    expect(
      shouldSmartSkipMangaGlitch(
        buildManga(lastUpdate: baseNow - 7 * dayMs, smartUpdateDays: 7),
        smartUpdate: true,
        smartSkipFinished: false,
        nowMs: baseNow,
        chaptersOverride: chapters,
      ),
      isTrue,
    );
  });

  test('does not skip when fewer than 3 dated chapters exist', () {
    final chapters = [
      buildChapter('${baseNow - 10 * dayMs}'),
      buildChapter('${baseNow - 3 * dayMs}'),
    ];
    expect(
      shouldSmartSkipMangaGlitch(
        buildManga(lastUpdate: baseNow - dayMs),
        smartUpdate: true,
        smartSkipFinished: false,
        nowMs: baseNow,
        chaptersOverride: chapters,
      ),
      isFalse,
    );
  });

  test('smart update flags default to false for full updates', () {
    expect(LibraryUpdateConfigGlitch.defaults.smartUpdate, isFalse);
    expect(LibraryUpdateConfigGlitch.defaults.smartSkipFinished, isFalse);
    final decoded = LibraryUpdateConfigGlitch.fromJson(const {});
    expect(decoded.smartUpdate, isFalse);
    expect(decoded.smartSkipFinished, isFalse);
    final enabled = LibraryUpdateConfigGlitch.fromJson(const {
      'smart_update': true,
      'smart_skip_finished': true,
    });
    expect(enabled.smartUpdate, isTrue);
    expect(enabled.smartSkipFinished, isTrue);
  });
}
