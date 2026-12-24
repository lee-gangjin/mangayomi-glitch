import 'dart:convert';

import 'package:archive/archive.dart';

import 'dart:async';
import 'dart:ui' as ui;

import 'package:mangayomi/glitch/providers/skip_chapter_page_glitch.dart';
import 'package:go_router/go_router.dart';

import 'package:mangayomi/modules/manga/reader/widgets/chapter_transition_page.dart';
import 'package:mangayomi/modules/reader_common/engine/reader_page_controller.dart';
import 'package:mangayomi/glitch/modules/reader_common/reader_chapter_turn_glitch.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_bottom_bar.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_page_content.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_app_bar.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/shiori.dart';
import 'package:isar_community/isar.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/glitch/services/extension_reading_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/reader/reader_view.dart';
import 'package:mangayomi/modules/manga/reader/providers/reader_controller_provider.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/providers/storage_provider.dart';

import '../../../repositories/settle_database_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String> getApplicationSupportPath() async => path;
  @override
  Future<String> getTemporaryPath() async => path;
  @override
  Future<String> getApplicationDocumentsPath() async => path;
  @override
  Future<String> getApplicationCachePath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late PathProviderPlatform oldPaths;
  late ProviderContainer container;
  late ExtensionReadingStoreGlitch store;
  late List<Chapter> chapters;
  var requests = 0;
  var archiveRequests = 0;
  final archives = <GetChapterPagesModel>[];
  Completer<void>? delayed;
  var currentPageCount = 3;

  GetChapterPagesModel pages(Chapter chapter) => GetChapterPagesModel(
    path: null,
    pageUrls: List.generate(
      chapter == chapters.last ? currentPageCount : 3,
      (i) => PageUrl('https://example.test/$i'),
    ),
    isLocaleList: [],
    archiveImages: [],
    localImagePaths: [],
    uChapDataPreload: List.generate(
      chapter == chapters.last ? currentPageCount : 3,
      (i) => UChapDataPreload(
        chapter,
        null,
        null,
        true,
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGP4DwQACfsD/fteaysAAAAASUVORK5CYII=',
        ),
        i,
        null,
        i,
      ),
    ),
  );

  Future<void> open() async {
    isar = await StorageProvider().initDB(directory.path);
    container = ProviderContainer(
      overrides: [
        getChapterPagesProvider.overrideWith((ref, arg) async {
          requests++;
          await delayed?.future;
          if ((arg.chapter.archivePath ?? "").isEmpty) {
            return pages(arg.chapter);
          }
          archiveRequests++;
          final model = await getChapterPages(ref, chapter: arg.chapter);
          archives.add(model);
          return model;
        }),
        extensionReadingGlitchProvider.overrideWith(
          () => ExtensionReadingNotifierGlitch(store),
        ),
      ],
    );
    await container.read(mangaUpscaleProviderGlitch.future);
    await container.read(extensionMangaUpscaleProviderGlitch.future);
    await container.read(mangaUpscaleOverrideProviderGlitch(1).future);
  }

  setUp(() async {
    requests = 0;
    delayed = null;
    await Isar.initializeIsarCore(download: false);
    directory = await Directory.systemTemp.createTemp(
      'reader-mode-inheritance-',
    );
    oldPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    store = ExtensionReadingStoreGlitch(() async => directory);
    ExtensionReadingGlitch.current = const {};
    await open();
    isar.writeTxnSync(() {
      final manga = Manga(
        id: 1,
        source: 'synthetic',
        author: '',
        artist: '',
        genre: [],
        imageUrl: '',
        lang: 'en',
        link: '/m',
        name: 'Synthetic',
        status: Status.ongoing,
        description: '',
        sourceId: 42,
      );
      isar.mangas.putSync(manga);
      chapters = List.generate(
        2,
        (i) => Chapter(
          id: i + 1,
          mangaId: 1,
          name: 'Chapter ${i + 1}',
          url: '/${i + 1}',
        )..manga.value = manga,
      );
      for (final chapter in chapters) {
        isar.chapters.putSync(chapter);
        chapter.manga.saveSync();
      }
      isar.settings.putSync(
        Settings(
            fullScreenReader: false,
            keepScreenOnReader: false,
            pagePreloadAmount: 0,
          )
          ..defaultReaderMode = ReaderMode.ltr
          ..sortChapterList = []
          ..chapterFilterDownloadedList = []
          ..chapterFilterUnreadList = []
          ..chapterFilterBookmarkedList = []
          ..filterScanlatorList = []
          ..personalReaderModeList = [
            PersonalReaderMode()
              ..mangaId = 99
              ..readerMode = ReaderMode.webtoon,
          ],
      );
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      (_) async => false,
    );
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage([null]),
    );
  });

  tearDown(() async {
    currentPageCount = 3;
    container.dispose();
    await isar.close(deleteFromDisk: true);
    PathProviderPlatform.instance = oldPaths;
    ExtensionReadingGlitch.current = const {};
    ReaderChapterNavigation.reset();
    await directory.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await settleDatabaseGlitch(tester);
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  // Runs on the six chapters farSelection leaves.
  Future<void> join(WidgetTester tester, ReaderMode mode) async {
    debugPrint('Join: $mode');
    container.invalidate(getChapterPagesProvider);
    container.invalidate(readerControllerProvider);
    requests = 0;
    await tester.runAsync(
      () => container
          .read(extensionReadingGlitchProvider.notifier)
          .setMode(42, mode),
    );
    // The option to leave the chapter pages out, in the last of the modes.
    SkipChapterPageGlitch.current = mode == ReaderMode.horizontalContinuous;
    final middle = chapters[1];
    isar.writeTxnSync(() {
      for (final chapter in chapters.take(3)) {
        isar.chapters.putSync(
          chapter
            ..isRead = false
            ..lastPageRead = '1',
        );
      }
    });
    container
        .read(readerControllerProvider(chapter: middle).notifier)
        .setPageIndex(1, true, List.filled(3, 'page'));
    await settle(tester);
    delayed = Completer<void>();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MangaChapterPageGallery(
            chapter: middle,
            chapterUrlModel: pages(middle),
          ),
        ),
      ),
    );
    await settle(tester);
    final dynamic state = tester.state(find.byType(MangaChapterPageGallery));
    final scroll = tester
        .widget<ReaderPageContent>(find.byType(ReaderPageContent))
        .continuousScrollController;
    ReaderPageController view() =>
        tester.widget<PageView>(find.byType(PageView)).controller
            as ReaderPageController;
    // Where the reader is: the page of the paged view, the pixel of the scrolling one.
    double place() => mode.isContinuous ? scroll.offset : view().page!;
    Future<void> show(int page) async {
      view().jumpToPage(page);
      await settle(tester);
    }

    final opened = place();
    expect(state.chapter.id, 2);
    expect(opened, mode.isContinuous ? greaterThan(0) : 1.0);
    if (!mode.isContinuous) {
      // A neighbour is asked for once the page between the two is on show.
      expect(requests, 0);
      await show(0);
      await show(2);
      expect(requests, 0);
      await show(-1);
      expect(requests, 1);
      await show(3);
      await show(1);
    } else {
      // With the chapter pages left out, the last page on screen already asks for the chapter after.
      expect(requests, SkipChapterPageGlitch.current ? 1 : 0);
      expect(state.isChapterLoaded(chapters[0]), isFalse);
      for (final at in [
        scroll.position.minScrollExtent,
        scroll.position.maxScrollExtent,
        opened,
      ]) {
        scroll.jumpTo(at);
        await settle(tester);
      }
    }
    delayed!.complete();
    delayed = null;
    await settle(tester);
    // Both joined, and what is under the reader is what it was.
    expect(requests, 2);
    expect(state.isChapterLoaded(chapters[0]), isTrue);
    expect(state.isChapterLoaded(chapters[2]), isTrue);
    expect((state.chapter.id, place()), (2, opened));
    expect(find.byType(ShioriReaderBoundary), findsNothing);

    if (mode.isContinuous) {
      // Scrolled on, the next chapter takes over; scrolled back to the start, the one before does.
      for (var i = 0; i < 6 && state.chapter.id == 2; i++) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await settle(tester);
      }
      expect(state.chapter.id, greaterThan(2));
      for (var i = 0; i < 8 && state.chapter.id != 1; i++) {
        scroll.jumpTo(scroll.position.minScrollExtent);
        await settle(tester);
      }
      expect(state.chapter.id, 1);
      if (SkipChapterPageGlitch.current) {
        expect(find.byType(ChapterTransitionPage), findsNothing);
      }
      SkipChapterPageGlitch.current = false;
    } else {
      // Two pages to a screen and back: the page on show stays, wherever an earlier switch was made.
      for (final page in [0, 2]) {
        await show(page);
        for (final spread in [true, false]) {
          tester
              .widget<ReaderBottomBar>(find.byType(ReaderBottomBar))
              .onPageModeToggle!();
          await settle(tester);
          // A spread gives back its first page.
          if (!spread) expect(view().page, anyOf(page, page - 1));
          expect(find.byType(ChapterTransitionPage), findsNothing);
        }
      }
      // The chapter page on either side is a page like any other, and the next chapter starts behind its own.
      await show(-1);
      expect(find.byType(ChapterTransitionPage), findsOneWidget);
      expect(state.chapter.id, 2);
      await show(3);
      expect(find.byType(ChapterTransitionPage), findsOneWidget);
      expect(state.chapter.id, 2);
      await show(4);
      expect((state.chapter.id, view().page), (3, 0.0));
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  }

  Future<void> farSelection(WidgetTester tester) async {
    container.invalidate(getChapterPagesProvider);
    requests = 0;
    isar.writeTxnSync(() {
      for (var id = 3; id <= 6; id++) {
        final chapter = Chapter(
          id: id,
          mangaId: 1,
          name: 'Chapter $id',
          url: '/$id',
        )..manga.value = chapters.first.manga.value;
        isar.chapters.putSync(chapter);
        chapter.manga.saveSync();
        chapters.add(chapter);
      }
    });
    final old = delayed = Completer<void>();
    final initial = pages(chapters.first);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => MangaChapterPageGallery(
            chapter: chapters.first,
            chapterUrlModel: initial,
          ),
        ),
        GoRoute(
          path: '/mangaReaderView',
          builder: (_, state) => MangaReaderView(
            key: ValueKey(state.extra),
            chapterId: state.extra! as int,
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    Future<void> wait() async {
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    await wait();
    expect(requests, 0);
    (tester.widget<PageView>(find.byType(PageView)).controller!).jumpToPage(3);
    await wait();
    expect(requests, 1);
    delayed = null;
    tester
        .widget<ReaderChapterTurnGlitch>(find.byType(ReaderChapterTurnGlitch))
        .select(chapters[4]);
    await wait();
    final dynamic state = tester.state(find.byType(MangaChapterPageGallery));
    expect(state.chapter.id, 5);
    expect(
      initial.uChapDataPreload.every((page) => page.archiveImage == null),
      true,
    );
    // Opened on its first page: neither neighbour is asked for.
    expect(requests, 2);
    expect(state.isChapterLoaded(chapters[3]), false);
    expect(state.isChapterLoaded(chapters.last), false);
    old.complete();
    await wait();
    expect(state.chapter.id, 5);
    expect(state.isChapterLoaded(chapters[1]), false);
    final content = tester.widget<ReaderPageContent>(
      find.byType(ReaderPageContent),
    );
    expect(
      content.pages.every((page) => [4, 5, 6].contains(page.chapter?.id)),
      true,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  }

  Future<void> endScreens(WidgetTester tester) async {
    var caseId = 100;
    for (final mode in [
      ReaderMode.ltr,
      ReaderMode.vertical,
      ReaderMode.webtoon,
    ]) {
      for (final ending in ['last', 'single', 'filtered']) {
        debugPrint('End boundary: $ending $mode');
        container.invalidate(getChapterPagesProvider);
        container.invalidate(readerControllerProvider);
        requests = 0;
        await tester.runAsync(
          () => container
              .read(extensionReadingGlitchProvider.notifier)
              .setMode(42, mode),
        );
        final manga = chapters.first.manga.value!;
        chapters = List.generate(
          2,
          (i) => Chapter(
            id: caseId++,
            mangaId: 1,
            name: 'Chapter ${i + 1}',
            url: '/$caseId',
          )..manga.value = manga,
        );
        isar.writeTxnSync(() {
          isar.chapters.clearSync();
          for (final chapter in chapters) {
            isar.chapters.putSync(chapter);
            chapter.manga.saveSync();
          }
          final settings = isar.settings.getSync(227)!;
          settings.defaultReaderMode = mode;
          settings.skipReadChapters = false;
          if (ending == 'single') {
            isar.chapters.deleteSync(chapters.last.id!);
            chapters.removeLast();
          } else if (ending == 'filtered') {
            chapters.last.isRead = true;
            isar.chapters.putSync(chapters.last);
            settings.skipReadChapters = true;
          }
          isar.settings.putSync(settings);
        });
        final current = ending == 'filtered' ? chapters.first : chapters.last;
        final model = pages(current);
        await tester.runAsync(() async {
          for (final page in model.uChapDataPreload) {
            final codec = await ui.instantiateImageCodec(page.archiveImage!);
            page.decodedImage = (await codec.getNextFrame()).image;
            codec.dispose();
          }
        });
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: MangaChapterPageGallery(
                chapter: current,
                chapterUrlModel: model,
              ),
            ),
          ),
        );
        await settle(tester);
        ReaderPageContent content() =>
            tester.widget<ReaderPageContent>(find.byType(ReaderPageContent));
        final controller = container.read(
          readerControllerProvider(chapter: current).notifier,
        );
        expect(controller.hasNextChapter, isFalse);
        expect(controller.hasPreviousChapter, ending == 'last');
        // Opened on its first page, the chapter before is not asked for.
        expect(requests, 0);
        expect(content().pages.length, 3);

        Future<void> reveal(int index) async {
          final reader = content();
          if (mode.isContinuous) {
            // The end of what is laid out, which grows as its pages are measured.
            for (var i = 0; i < 3; i++) {
              reader.continuousScrollController.jumpTo(
                reader.continuousScrollController.position.maxScrollExtent,
              );
              await settle(tester);
            }
          } else {
            (tester.widget<PageView>(find.byType(PageView)).controller
                    as ReaderPageController)
                .jumpToPage(index);
            await settle(tester);
          }
        }

        if (ending != 'last') {
          tester
              .widget<ReaderChapterTurnGlitch>(
                find.byType(ReaderChapterTurnGlitch),
              )
              .turn(false);
          await settle(tester);
          expect(content().pages.length, 3);
          expect(requests, 0);
        }
        await reveal(2);
        await reveal(3);
        expect(find.byType(ShioriReaderBoundary), findsNothing);
        expect(find.byType(ShioriLoading), findsNothing);
        final context = tester.element(find.byType(ReaderPageContent));
        expect(
          find.text(AppLocalizations.of(context)!.back_to_series),
          findsOneWidget,
        );
        expect(isar.chapters.getSync(current.id!)!.isRead, isTrue);
        expect(controller.getPageIndex(), 2);
        await reveal(2);
        await reveal(3);
        expect(controller.getPageIndex(), 2);
        expect(content().chapter.id, current.id);
        expect(content().pages.length, 3);
        expect(requests, 0);
        await tester.pumpWidget(const SizedBox());
        await settle(tester);
      }
    }
  }

  Future<void> returnToEntry(WidgetTester tester) async {
    container.invalidate(getChapterPagesProvider);
    container.invalidate(readerControllerProvider);
    archiveRequests = 0;
    archives.clear();
    final cbz = File('${directory.path}/entry.cbz');
    final archive = Archive();
    for (final page in pages(chapters.first).uChapDataPreload) {
      archive.addFile(
        ArchiveFile.bytes('${page.index}.png', page.archiveImage!),
      );
    }
    cbz.writeAsBytesSync(ZipEncoder().encode(archive));
    void archiveMode(bool enabled) {
      isar.writeTxnSync(() {
        isar.mangas.putSync(isar.mangas.getSync(1)!..isLocalArchive = enabled);
        isar.chapters.putSync(
          isar.chapters.getSync(1)!..archivePath = enabled ? cbz.path : null,
        );
      });
    }

    archiveMode(true);
    await tester.runAsync(
      () => container
          .read(extensionReadingGlitchProvider.notifier)
          .setMode(42, ReaderMode.ltr),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const MangaReaderView(chapterId: 1),
        ),
      ),
    );
    Future<void> waitFor(int id) async {
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        await tester.pump(const Duration(milliseconds: 20));
        if (find.byType(MangaChapterPageGallery).evaluate().isNotEmpty) {
          final dynamic state = tester.state(
            find.byType(MangaChapterPageGallery),
          );
          if (state.chapter.id == id &&
              find.byType(ReaderChapterTurnGlitch).evaluate().isNotEmpty) {
            break;
          }
        }
      }
      await settle(tester);
      final dynamic state = tester.state(find.byType(MangaChapterPageGallery));
      expect(state.chapter.id, id);
    }

    await waitFor(1);
    final first = archives.single;
    expect(first.archiveImages, hasLength(3));
    for (final (id, forward) in [
      (2, true),
      (3, true),
      (2, false),
      (1, false),
    ]) {
      tester
          .widget<ReaderChapterTurnGlitch>(find.byType(ReaderChapterTurnGlitch))
          .turn(forward);
      await waitFor(id);
      if (id == 3) {
        expect(
          first.uChapDataPreload.every((page) => page.archiveImage == null),
          isTrue,
        );
        expect(archiveRequests, 1);
        expect(first.archiveImages, isEmpty);
      }
    }
    expect(archiveRequests, 2);
    expect(archives.last.uChapDataPreload.first.archiveImage, isNotNull);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    expect(archives.last.uChapDataPreload.first.archiveImage, isNull);
    archiveMode(false);
  }

  testWidgets(
    'chapter preparation, retry, memory and terminal boundaries in every reader mode',
    (tester) async {
      Future<void> wait() async {
        for (var i = 0; i < 60; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 1)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      container.invalidate(getChapterPagesProvider);
      requests = 0;
      await tester.runAsync(
        () => container
            .read(extensionReadingGlitchProvider.notifier)
            .setMode(42, ReaderMode.ltr),
      );
      final failing = delayed = Completer<void>();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MangaChapterPageGallery(
              chapter: chapters.first,
              chapterUrlModel: pages(chapters.first),
            ),
          ),
        ),
      );
      await wait();
      final dynamic state = tester.state(find.byType(MangaChapterPageGallery));
      final element = tester.element(find.byType(ReaderPageContent));
      tester
          .widget<ReaderChapterTurnGlitch>(find.byType(ReaderChapterTurnGlitch))
          .turn(true);
      await wait();
      expect(requests, 1);
      delayed = null;
      failing.completeError(StateError('synthetic chapter failure'));
      await wait();
      expect(state.chapter.id, chapters.first.id);
      expect(find.textContaining('synthetic chapter failure'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await wait();
      expect(requests, 2);
      final rebuilt = <Type>{};
      debugOnRebuildDirtyWidget = (e, _) => rebuilt.add(e.widget.runtimeType);
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      tester
          .widget<ReaderChapterTurnGlitch>(find.byType(ReaderChapterTurnGlitch))
          .turn(true);
      await wait();
      debugOnRebuildDirtyWidget = null;
      expect(state.chapter.id, chapters.last.id);
      expect(
        tester.widget<ReaderAppBar>(find.byType(ReaderAppBar)).chapter.id,
        chapters.last.id,
      );
      expect(rebuilt, isNot(contains(MangaChapterPageGallery)));
      expect(tester.element(find.byType(ReaderPageContent)), same(element));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      await farSelection(tester);
      await returnToEntry(tester);
      for (final mode in [ReaderMode.ltr, ReaderMode.webtoon]) {
        await join(tester, mode);
      }
      await endScreens(tester);
    },
  );
}
