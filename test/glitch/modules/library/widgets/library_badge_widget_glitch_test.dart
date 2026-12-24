@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/glitch/modules/library/providers/library_counts_glitch.dart';
import 'package:mangayomi/glitch/modules/library/widgets/library_badge_widget_glitch.dart';
import 'package:mangayomi/modules/library/widgets/library_entry_utils.dart';

import '../../../repositories/settle_database_glitch.dart';

void main() {
  late Isar database;
  late Directory databaseDirectory;
  late ProviderContainer container;

  setUpAll(() async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
  });

  setUp(() async {
    clearLibraryBadgeCountCache();
    libraryCountsComputationsGlitch = 0;
    databaseDirectory = await Directory.systemTemp.createTemp(
      'mangayomi-library-badge-',
    );
    database = await Isar.open(
      [MangaSchema, ChapterSchema, DownloadSchema],
      directory: databaseDirectory.path,
      name: 'library_badge_glitch_test',
    );
    app.isar = database;
    container = ProviderContainer();
  });

  tearDown(() async {
    container.dispose();
    await database.close(deleteFromDisk: true);
    if (await databaseDirectory.exists()) {
      await databaseDirectory.delete(recursive: true);
    }
  });

  Future<Manga> seedManga({required int unread, required int read}) async {
    final manga = Manga(
      source: 'Source',
      author: '',
      artist: '',
      genre: const [],
      imageUrl: null,
      lang: 'en',
      link: '/manga',
      name: 'Series',
      status: Status.ongoing,
      description: '',
      sourceId: 1,
      favorite: true,
    );
    await database.writeTxn(() => database.mangas.put(manga));
    for (var i = 0; i < unread + read; i++) {
      final chapter = Chapter(
        mangaId: manga.id,
        name: 'Chapter ${i + 1}',
        isRead: i >= unread,
      )..manga.value = manga;
      await database.writeTxn(() async {
        await database.chapters.put(chapter);
        await chapter.manga.save();
      });
    }
    return (await database.mangas.get(manga.id!))!;
  }

  Future<Manga> refetch(Manga manga) async =>
      (await database.mangas.get(manga.id!))!;

  Widget host(
    Manga entry, {
    bool viaUpstreamHook = false,
    Settings? options,
    bool visible = true,
    bool downloaded = true,
  }) {
    final Widget badge = viaUpstreamHook
        ? LibraryBadgeWidget(
            entry: entry,
            showLocal: false,
            showDownloaded: downloaded,
            settings: options ?? Settings(),
          )
        : LibraryBadgeWidgetGlitch(
            entry: entry,
            showLocal: false,
            showDownloaded: downloaded,
            settings: options ?? Settings(),
          );
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(body: visible ? badge : const SizedBox()),
      ),
    );
  }

  Future<void> settleIsar(WidgetTester tester) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump(const Duration(milliseconds: 50));
      }
    });
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await settleDatabaseGlitch(tester);
  }

  testWidgets('never loads chapter links, not even after the count shows', (
    tester,
  ) async {
    final entry = await tester.runAsync(() => seedManga(unread: 2, read: 1));
    expect(entry!.chapters.isLoaded, isFalse);

    await tester.pumpWidget(host(entry));
    expect(entry.chapters.isLoaded, isFalse);
    expect(find.text('2'), findsNothing);

    await settleIsar(tester);
    expect(find.text('2'), findsOneWidget);
    expect(entry.chapters.isLoaded, isFalse);
    expect(libraryCountsComputationsGlitch, 1);

    await dispose(tester);
  });

  testWidgets(
    'keeps showing the last count for a fresh unloaded instance of the same '
    'manga while the aggregate is being rebuilt',
    (tester) async {
      final first = await tester.runAsync(() => seedManga(unread: 2, read: 1));
      await tester.pumpWidget(host(first!));
      await settleIsar(tester);
      expect(find.text('2'), findsOneWidget);

      final second = await tester.runAsync(() => refetch(first));
      expect(second!.chapters.isLoaded, isFalse);
      container.dispose();
      container = ProviderContainer();

      await tester.pumpWidget(host(second));

      expect(second.chapters.isLoaded, isFalse);
      expect(find.text('2'), findsOneWidget);

      await dispose(tester);
    },
  );

  testWidgets('upstream LibraryBadgeWidget routes through the override', (
    tester,
  ) async {
    final entry = await tester.runAsync(() => seedManga(unread: 4, read: 0));
    expect(entry!.chapters.isLoaded, isFalse);

    await tester.pumpWidget(host(entry, viaUpstreamHook: true));

    expect(find.byType(LibraryBadgeWidgetGlitch), findsOneWidget);
    expect(entry.chapters.isLoaded, isFalse);

    await settleIsar(tester);
    expect(find.text('4'), findsOneWidget);

    await dispose(tester);
  });

  testWidgets('rebuilds reuse the aggregate and remounts refresh it; DB writes recompute once; '
      'scanlator filters apply without recomputing', (tester) async {
    final entry = (await tester.runAsync(() => seedManga(unread: 3, read: 0)))!;
    final options = Settings();
    await tester.pumpWidget(host(entry, options: options, downloaded: false));
    await settleIsar(tester);
    expect(find.text('3'), findsOneWidget);
    var computations = libraryCountsComputationsGlitch;
    expect(computations, 1);
    for (var i = 0; i < 20; i++) {
      await tester.pumpWidget(host(entry, options: options, downloaded: false));
    }
    expect(libraryCountsComputationsGlitch, computations);
    await tester.pumpWidget(host(entry, visible: false, downloaded: false));
    await tester.pumpWidget(host(entry, options: options, downloaded: false));
    await settleIsar(tester);
    expect(libraryCountsComputationsGlitch, computations + 1);
    computations = libraryCountsComputationsGlitch;
    expect(find.text('3'), findsOneWidget);
    expect(entry.chapters.isLoaded, isFalse);

    await tester.runAsync(
      () => database.writeTxn(() async {
        final chapters = await database.chapters.where().findAll();
        chapters[0].isRead = true;
        chapters[1].scanlator = 'hidden';
        await database.chapters.putAll(chapters);
      }),
    );
    await settleIsar(tester);
    expect(find.text('2'), findsOneWidget);
    expect(libraryCountsComputationsGlitch, computations + 1);

    options.filterScanlatorList = [
      FilterScanlator(mangaId: entry.id, scanlators: ['hidden']),
    ];
    await tester.pumpWidget(host(entry, options: options, downloaded: false));
    expect(find.text('1'), findsOneWidget);
    options.filterScanlatorList!.first.scanlators!.clear();
    await tester.pumpWidget(host(entry, options: options, downloaded: false));
    expect(find.text('2'), findsOneWidget);
    expect(libraryCountsComputationsGlitch, computations + 1);

    await tester.pumpWidget(host(entry, visible: false, downloaded: false));
    await tester.runAsync(
      () => database.writeTxn(() async {
        await database.chapters.where().deleteAll();
      }),
    );
    await settleIsar(tester);
    await tester.pumpWidget(host(entry, options: options, downloaded: false));
    await settleIsar(tester);
    expect(find.text('2'), findsNothing);
    await dispose(tester);
  });

  testWidgets('a burst of chapter writes recomputes the aggregate once', (
    tester,
  ) async {
    final entry = (await tester.runAsync(() => seedManga(unread: 5, read: 0)))!;
    await tester.pumpWidget(host(entry, downloaded: false));
    await settleIsar(tester);
    final computations = libraryCountsComputationsGlitch;
    await tester.runAsync(() async {
      final chapters = await database.chapters.where().findAll();
      for (final chapter in chapters.take(4)) {
        await database.writeTxn(() async {
          chapter.isRead = true;
          await database.chapters.put(chapter);
        });
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await settleIsar(tester);
    expect(find.text('1'), findsOneWidget);
    expect(libraryCountsComputationsGlitch, computations + 1);
    await dispose(tester);
  });

  testWidgets('download completion and removal invalidate cached counts', (
    tester,
  ) async {
    final entry = (await tester.runAsync(() => seedManga(unread: 0, read: 3)))!;
    await tester.pumpWidget(host(entry));
    await settleIsar(tester);
    final id = (await tester.runAsync(
      () => database.chapters.where().idProperty().findFirst(),
    ))!;
    await tester.runAsync(
      () => database.writeTxn(() async {
        await database.downloads.put(
          Download(
            id: id,
            succeeded: 1,
            failed: 0,
            total: 1,
            isDownload: true,
            isStartDownload: false,
          ),
        );
      }),
    );
    await settleIsar(tester);
    expect(find.text('1'), findsOneWidget);
    await tester.runAsync(
      () => database.writeTxn(() async {
        await database.downloads.delete(id);
      }),
    );
    await settleIsar(tester);
    expect(find.text('1'), findsNothing);
    expect(entry.chapters.isLoaded, isFalse);
    await dispose(tester);
  });
}
