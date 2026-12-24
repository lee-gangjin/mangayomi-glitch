import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/modules/library/providers/library_activity_glitch.dart';

import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/glitch/modules/library/providers/library_stream_glitch.dart';

void main() {
  Manga manga(int id, {String name = 'n', int? lastRead, List<int>? bytes}) =>
      Manga(
          source: 's',
          author: '',
          artist: '',
          genre: const ['a'],
          imageUrl: 'u',
          lang: 'ko',
          link: '/$id',
          name: name,
          status: Status.ongoing,
          description: '',
          sourceId: 1,
          favorite: true,
          lastRead: lastRead,
        )
        ..id = id
        ..customCoverImage = bytes;

  const wait = Duration(milliseconds: 150);

  void stabilized(
    void Function(
      FakeAsync async,
      StreamController<List<Manga>> source,
      List<List<Manga>> emissions,
    )
    body,
  ) => fakeAsync((async) {
    final source = StreamController<List<Manga>>();
    final emissions = <List<Manga>>[];
    late List<Manga> rows;
    stabilizeLibraryStreamGlitch(
      source.stream.map<void>((event) {
        rows = event;
      }),
      () async => rows,
      debounce: const Duration(milliseconds: 40),
    ).listen(emissions.add);
    body(async, source, emissions);
    source.close();
  });

  group('stabilizeLibraryStreamGlitch', () {
    test('emits the first list at once and reuses unchanged instances', () {
      stabilized((async, source, emissions) {
        final a = manga(1), b = manga(2);
        source.add([a, b]);
        async.flushMicrotasks();
        expect(emissions, hasLength(1));
        expect(emissions.single, [a, b]);

        source.add([manga(1), manga(2)]);
        async.elapse(wait);
        expect(emissions, hasLength(1));

        final b2 = manga(2, lastRead: 5);
        source.add([manga(1), b2]);
        async.elapse(wait);
        expect(emissions, hasLength(2));
        expect(identical(emissions.last[0], a), isTrue);
        expect(identical(emissions.last[1], b2), isTrue);
      });
    });

    test('coalesces a burst into one emission and keeps the latest', () {
      stabilized((async, source, emissions) {
        source.add([manga(1)]);
        async.flushMicrotasks();
        for (var i = 1; i <= 5; i++) {
          source.add([manga(1, lastRead: i)]);
        }
        async.flushMicrotasks();
        expect(emissions, hasLength(1));
        async.elapse(wait);
        expect(emissions, hasLength(2));
        expect(emissions.last.single.lastRead, 5);
      });
    });

    test('reverting a pending list cancels its stale emission', () {
      stabilized((async, source, emissions) {
        source.add([]);
        async.flushMicrotasks();
        source.add([manga(1)]);
        async.flushMicrotasks();
        source.add([]);
        async.elapse(wait);
        expect(emissions, hasLength(1));
        expect(emissions.last, isEmpty);
      });
    });

    test('order, removal and addition are changes', () {
      stabilized((async, source, emissions) {
        source.add([manga(1), manga(2)]);
        async.flushMicrotasks();
        source.add([manga(2), manga(1)]);
        async.elapse(wait);
        expect(emissions, hasLength(2));
        source.add([manga(2)]);
        async.elapse(wait);
        expect(emissions, hasLength(3));
        source.add([manga(2), manga(3)]);
        async.elapse(wait);
        expect(emissions, hasLength(4));
        expect(emissions.last.map((m) => m.id), [2, 3]);
      });
    });

    test('a burst reads no cover bytes to compare', () {
      stabilized((async, source, emissions) {
        source.add([manga(1, bytes: List.filled(10000, 1))]);
        async.flushMicrotasks();
        final covers = List.generate(20, (_) => _CountingBytes(10000));
        for (final cover in covers) {
          source.add([manga(1, bytes: cover)]);
        }
        source.close();
        async.flushMicrotasks();
        expect(covers.every((cover) => cover.reads == 0), isTrue);
        expect(emissions, hasLength(1));
      });
    });

    test('continuous writes cannot postpone comparison indefinitely', () {
      stabilized((async, source, emissions) {
        source.add([manga(1)]);
        for (var i = 1; i < 15; i++) {
          source.add([manga(1, lastRead: i)]);
          async.elapse(const Duration(milliseconds: 10));
        }
        expect(emissions, hasLength(4));
        source.close();
        async.flushMicrotasks();
        expect(emissions.last.single.lastRead, 14);
      });
    });
  });

  test('pause drops in-flight rows and resume reads the latest once', () {
    fakeAsync((async) {
      final changes = StreamController<void>();
      final seen = <List<Manga>>[];
      final gate = Completer<List<Manga>>();
      var reads = 0, id = 0;
      final sub = stabilizeLibraryStreamGlitch(changes.stream, () async {
        if (++reads == 2) return gate.future;
        return [
          manga(id, bytes: [id]),
        ];
      }).listen(seen.add);
      changes.add(null);
      async.flushMicrotasks();
      for (var i = 0; i < 100; i++) {
        changes.add(null);
      }
      async.elapse(wait);
      expect(reads, 2);
      sub.pause();
      for (var i = 0; i < 100; i++) {
        id++;
        changes.add(null);
        async.elapse(wait);
      }
      expect(reads, 2);
      sub.resume();
      async.elapse(wait);
      expect(reads, 2);
      gate.complete([manga(1)]);
      async.flushMicrotasks();
      expect(reads, 3);
      expect(seen.map((rows) => rows.single.id), [0, 100]);
      expect(seen.last.single.customCoverImage, [100]);
      sub.cancel();
      changes.close();
    });
  });

  test(
    'hidden route and last subscriber pause each stop active reads',
    () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final changes = StreamController<void>();
      var reads = 0;
      final provider = StreamProvider<List<Manga>>(
        (ref) => stabilizeLibraryStreamGlitch(
          changes.stream,
          () async => [manga(++reads)],
          ref: ref,
          debounce: Duration.zero,
        ),
      );
      final first = c.listen(provider, (_, _) {});
      final second = c.listen(provider, (_, _) {});
      changes.add(null);
      await c.read(provider.future);
      first.pause();
      changes.add(null);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reads, 2);
      second.pause();
      for (var i = 0; i < 100; i++) {
        changes.add(null);
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reads, 2);
      first.resume();
      await c.pump();
      expect(reads, 3);
      final activity = c.read(libraryActivityGlitchProvider.notifier);
      activity.setLocation('/novelReaderView');
      for (var i = 0; i < 100; i++) {
        changes.add(null);
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reads, 3);
      activity.setLocation('/NovelLibrary');
      await c.pump();
      expect(reads, 4);
      await changes.close();
    },
  );

  test('library signature never serializes reading positions', () {
    final settings = Settings()..chapterPageIndexList = [_ThrowingPosition()];
    expect(
      librarySettingsSignatureGlitch(settings),
      librarySettingsSignatureGlitch(Settings()),
    );
    expect(() => settings.toJson(), throwsStateError);
  });

  test('source completion flushes the final pending list', () async {
    late List<Manga> rows;
    final values = await stabilizeLibraryStreamGlitch(
      Stream.fromIterable([
        <Manga>[],
        [manga(1)],
      ]).map<void>((event) {
        rows = event;
      }),
      () async => rows,
    ).toList();
    expect(values.last.single.id, 1);
  });

  test('a custom cover counts as changed by its length or its stamp', () {
    final bytes = List<int>.generate(50000, (i) => i % 251);
    final a = manga(1, bytes: bytes);
    expect(sameMangaGlitch(a, manga(1, bytes: List.of(bytes))), isTrue);
    final changed = List.of(bytes)..[1] = 7;
    expect(
      sameMangaGlitch(a, manga(1, bytes: changed)..updatedAt = 1),
      isFalse,
    );
    expect(sameMangaGlitch(a, manga(1, bytes: bytes.sublist(1))), isFalse);
    expect(sameMangaGlitch(a, manga(1)), isFalse);
    expect(sameMangaGlitch(manga(1), manga(1, name: 'other')), isFalse);
  });

  test('cancelling the listener cancels the source', () async {
    var cancelled = false;
    final source = StreamController<List<Manga>>(
      onCancel: () => cancelled = true,
    );
    addTearDown(source.close);
    final subscription = stabilizeLibraryStreamGlitch(
      source.stream,
      () async => [],
    ).listen((_) {});
    await Future<void>.delayed(Duration.zero);
    await subscription.cancel();
    expect(cancelled, isTrue);
  });

  group('stabilizeSettingsStreamGlitch', () {
    test('drops emissions that only change churn fields', () async {
      final source = StreamController<Settings>();
      addTearDown(source.close);
      final seen = <Settings>[];
      stabilizeSettingsStreamGlitch(source.stream).listen(seen.add);
      source.add(Settings());
      source.add(
        Settings()
          ..chapterPageIndexList = [ChapterPageIndex(chapterId: 1, index: 3)]
          ..userAgent = 'ua'
          ..updatedAt = 5,
      );
      await Future<void>.delayed(Duration.zero);
      expect(seen, hasLength(1));

      source.add(Settings()..libraryShowLanguage = true);
      await Future<void>.delayed(Duration.zero);
      expect(seen, hasLength(2));
      expect(seen.last.libraryShowLanguage, isTrue);

      source.add(
        Settings()
          ..libraryShowLanguage = true
          ..filterScanlatorList = [
            FilterScanlator(mangaId: 1, scanlators: ['x']),
          ],
      );
      await Future<void>.delayed(Duration.zero);
      expect(seen, hasLength(3));
    });

    test('per-manga lists are left out of the signature', () {
      final settings = Settings()
        ..chapterFilterBookmarkedList = [ChapterFilterBookmarked(mangaId: 1)]
        ..chapterFilterDownloadedList = [ChapterFilterDownloaded(mangaId: 1)]
        ..chapterFilterUnreadList = [ChapterFilterUnread(mangaId: 1)]
        ..chapterPageIndexList = [ChapterPageIndex(chapterId: 1, index: 3)]
        ..sortChapterList = [SortChapter(mangaId: 1)];
      final full = settings.toJson();
      final signed = settings.toJson(includePerMangaListsGlitch: false);
      for (final key in librarySettingsPerMangaKeysGlitch) {
        expect(full[key], isNotNull, reason: key);
        expect(signed[key], isNull, reason: key);
      }
      expect(
        librarySettingsSignatureGlitch(settings),
        librarySettingsSignatureGlitch(Settings()),
      );
    });

    test('the library tree never reads a list left out of the signature', () {
      final sources =
          [
                Directory('lib/modules/library'),
                Directory('lib/glitch/modules/library'),
              ]
              .expand((dir) => dir.listSync(recursive: true))
              .whereType<File>()
              .where(
                (file) =>
                    file.path.endsWith('.dart') &&
                    !file.path.endsWith('library_stream_glitch.dart'),
              );
      expect(sources.length, greaterThan(20));
      final unreadCount =
          RegExp(
            r'int unreadChaptersCount\(Settings settings\) \{.*?\n  \}',
            dotAll: true,
          ).firstMatch(
            File('lib/utils/extensions/manga_extensions.dart')
                .readAsStringSync(),
          );
      expect(unreadCount, isNotNull);
      final text = [
        for (final file in sources) file.readAsStringSync(),
        unreadCount![0]!,
      ].join('\n');
      for (final key in librarySettingsPerMangaKeysGlitch) {
        expect(text, isNot(contains(key)), reason: key);
      }
    });

    test('every churn key exists in the settings JSON', () {
      final json = Settings().toJson();
      for (final key in librarySettingsChurnKeysGlitch) {
        expect(json.containsKey(key), isTrue, reason: key);
      }
    });
  });
}

class _CountingBytes extends ListBase<int> {
  _CountingBytes(this.length);
  int reads = 0;
  @override
  int length;
  @override
  int operator [](int index) {
    reads++;
    return 1;
  }

  @override
  void operator []=(int index, int value) =>
      throw UnsupportedError('read only');
}

class _ThrowingPosition extends ChapterPageIndex {
  @override
  Map<String, dynamic> toJson() => throw StateError('must not serialize');
}
