import 'dart:convert';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

import 'package:go_router/go_router.dart';

import 'package:mangayomi/glitch/modules/reader_common/reader_chapter_turn_glitch.dart';
import 'package:mangayomi/glitch/providers/page_curl_glitch.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_page_content.dart';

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
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String> getApplicationSupportPath() async => path;
  @override
  Future<String> getTemporaryPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late PathProviderPlatform oldPaths;
  late ProviderContainer container;
  late ExtensionReadingStoreGlitch store;
  late List<Chapter> chapters;
  var requests = 0;
  Completer<void>? delayed;
  final testImage = img.encodePng(img.Image(width: 600, height: 900));
  final narrowImage = img.encodePng(img.Image(width: 100, height: 900));
  var firstEntry = false;
  var shortMiddle = false;
  var previousDownloaded = false;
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
      (i) =>
          UChapDataPreload(
              chapter,
              firstEntry ? directory : null,
              null,
              true,
              firstEntry && previousDownloaded && chapter == chapters.first
                  ? null
                  : firstEntry
                  ? shortMiddle && chapter == chapters.last
                        ? narrowImage
                        : testImage
                  : base64Decode(
                      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGP4DwQACfsD/fteaysAAAAASUVORK5CYII=',
                    ),
              i,
              null,
              i,
            )
            ..localImagePath =
                firstEntry && previousDownloaded && chapter == chapters.first
                ? '${directory.path}/previous.png'
                : null,
    ),
  );

  Future<void> open() async {
    isar = await StorageProvider().initDB(directory.path);
    container = ProviderContainer(
      overrides: [
        getChapterPagesProvider.overrideWith((ref, arg) async {
          requests++;
          await delayed?.future;
          return pages(arg.chapter);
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
    firstEntry = false;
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
    var saved = false;
    dbWriteQueue
        .run(() {})
        .then((_) => dbWriteQueue.run(() {}))
        .then((_) => saved = true);
    for (var i = 0; i < 200 && !saved; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(saved, isTrue);
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  testWidgets('first page backward drag opens preparation', (tester) async {
    firstEntry = true;
    await tester.runAsync(
      () => File('${directory.path}/previous.png').writeAsBytes(testImage),
    );
    for (final mode in [
      ReaderMode.ltr,
      ReaderMode.rtl,
      ReaderMode.vertical,
      ...ReaderMode.values.where((m) => m.isContinuous),
    ]) {
      for (final curl in [false, true]) {
        for (final spread in [false, if (!mode.isHorizontalContinuous) true]) {
          for (final input in [
            'drag',
            if (!spread && mode.isHorizontalPaged) ...['fling', 'tap', 'key'],
            if (!spread && !curl && !mode.isHorizontalPaged) ...['tap', 'key'],
            if (!spread && mode == ReaderMode.ltr) ...['one-page', 'ready'],
            if (mode.isHorizontalContinuous) 'short-middle',
          ]) {
            shortMiddle = input == 'short-middle';
            currentPageCount = input == 'one-page' || shortMiddle ? 1 : 3;
            previousDownloaded = curl;
            container.invalidate(getChapterPagesProvider);
            container.invalidate(readerControllerProvider);
            chapters.last.isRead = false;
            chapters.last.lastPageRead = input == 'drag' ? null : '1';
            await tester.runAsync(
              () => container
                  .read(extensionReadingGlitchProvider.notifier)
                  .setMode(42, mode),
            );
            await tester.runAsync(
              () => container.read(pageCurlProviderGlitch.notifier).set(curl),
            );
            isar.writeTxnSync(() {
              isar.chapters.deleteSync(3);
              if (shortMiddle) {
                final next = Chapter(
                  id: 3,
                  mangaId: 1,
                  name: 'Chapter 3',
                  url: '/3',
                )..manga.value = chapters.last.manga.value;
                isar.chapters.putSync(next);
                next.manga.saveSync();
              }
              final settings = isar.settings.getSync(227)!;
              settings.chapterPageIndexList = input == 'drag'
                  ? []
                  : [
                      ChapterPageIndex()
                        ..chapterId = chapters.last.id
                        ..index = 0,
                    ];
              isar.chapters.putSync(chapters.last);
              settings.personalPageModeList = [
                PersonalPageMode(
                  mangaId: 1,
                  pageMode: spread ? PageMode.doublePage : PageMode.onePage,
                ),
              ];
              isar.settings.putSync(settings);
            });
            Future<void> wait({bool initial = false}) async {
              for (var i = 0; i < 60; i++) {
                await tester.runAsync(
                  () => Future<void>.delayed(const Duration(milliseconds: 10)),
                );
                await tester.pump(const Duration(milliseconds: 20));
                if (initial &&
                    find.byType(ReaderPageContent).evaluate().isNotEmpty) {
                  final shown = tester.widget<ReaderPageContent>(
                    find.byType(ReaderPageContent),
                  );
                  final first = shown.pages.indexWhere(
                    (page) =>
                        !page.isTransitionPage &&
                        page.chapter?.id == chapters.last.id,
                  );
                  final detail =
                      '$mode curl=$curl spread=$spread input=$input initial frame=$i';
                  expect(
                    shown.currentPageViewIndex.value,
                    first,
                    reason: detail,
                  );
                  if (mode.isContinuous) {
                    expect(
                      shown.listController.visibleRange?.$1,
                      first,
                      reason: detail,
                    );
                  } else {
                    expect(
                      shown.extendedController.page,
                      first,
                      reason: detail,
                    );
                  }
                }
              }
            }

            delayed = Completer<void>();
            container
                .read(pagePreloadAmountStateProvider.notifier)
                .set(input == 'ready' ? 6 : 0);
            if (input == 'ready') delayed!.complete();
            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp(
                  theme: ThemeData(platform: TargetPlatform.iOS),
                  localizationsDelegates: appLocalizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  home: MangaChapterPageGallery(
                    chapter: chapters.last,
                    chapterUrlModel: pages(chapters.last),
                  ),
                ),
              ),
            );
            await wait(initial: true);
            ReaderPageContent content() => tester.widget<ReaderPageContent>(
              find.byType(ReaderPageContent),
            );
            expect(
              content().pages[content().currentPageViewIndex.value!].index,
              0,
            );
            expect(content().chapter.id, chapters.last.id);
            final direction = mode.isVertical
                ? const Offset(0, 1)
                : Offset(mode.isRTL ? -1 : 1, 0);
            final area = tester.getRect(find.byType(ReaderPageContent));
            if (input == 'drag' ||
                input == 'one-page' ||
                input == 'ready' ||
                shortMiddle) {
              final gesture = await tester.startGesture(
                Offset(
                  mode.isRTL ? area.right - 30 : area.left + 30,
                  mode.isVertical ? area.top + 30 : area.bottom - 80,
                ),
              );
              for (var i = 0; i < 8; i++) {
                await gesture.moveBy(direction * 30);
                await tester.pump(const Duration(milliseconds: 16));
              }
              final boundaries = find.byType(ShioriReaderBoundary);
              expect(
                boundaries,
                findsWidgets,
                reason: '$mode curl=$curl spread=$spread during first drag',
              );
              expect(
                tester
                    .getRect(boundaries.first)
                    .overlaps(tester.getRect(find.byType(ReaderPageContent))),
                isTrue,
              );
              await gesture.moveBy(direction * 300);
              await tester.pump(const Duration(milliseconds: 16));
              await gesture.up();
            } else if (input == 'fling') {
              await tester.fling(
                find.byType(ReaderPageContent),
                direction * 500,
                2000,
              );
            } else if (input == 'tap') {
              await tester.tapAt(
                Offset(
                  mode.isRTL ? area.right - 40 : area.left + 40,
                  area.center.dy,
                ),
              );
            } else {
              await tester.sendKeyEvent(
                mode.isRTL
                    ? LogicalKeyboardKey.arrowRight
                    : LogicalKeyboardKey.arrowLeft,
              );
            }
            await wait();
            if (input != 'ready') {
              expect(
                find.byWidgetPredicate(
                  (widget) =>
                      widget is ShioriReaderBoundary &&
                      widget.label == chapters.first.name,
                ),
                findsOneWidget,
                reason: '$mode curl=$curl spread=$spread input=$input',
              );
              expect(content().currentPageViewIndex.value, 0);
            }
            if (!delayed!.isCompleted) delayed!.complete();
            await wait();
            final dynamic state = tester.state(
              find.byType(MangaChapterPageGallery),
            );
            expect(state.chapter.id, chapters.first.id);
            await tester.pumpWidget(const SizedBox());
            await settle(tester);
          }
        }
      }
    }
    firstEntry = false;
    await tester.runAsync(() => dbWriteQueue.run(() {}));
  });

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
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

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
    expect(state.isChapterLoaded(chapters.last), true);
    old.complete();
    await wait();
    expect(state.chapter.id, 5);
    expect(state.isChapterLoaded(chapters[1]), false);
    final content = tester.widget<ReaderPageContent>(
      find.byType(ReaderPageContent),
    );
    expect(
      content.pages
          .where((page) => !page.isTransitionPage)
          .every((page) => [4, 5, 6].contains(page.chapter?.id)),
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
      ReaderMode.rtl,
      ReaderMode.vertical,
      ReaderMode.verticalContinuous,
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
        expect(requests, 0);
        final leading = ending == 'last' ? 1 : 0;
        expect(content().pages.length, 4 + leading);
        expect(content().pages.last.isLastChapter, isTrue);
        expect(content().pages.last.nextChapter, isNull);

        Future<void> reveal(int index) async {
          final reader = content();
          if (mode.isContinuous) {
            reader.listController.jumpToItem(
              index: index,
              scrollController: reader.continuousScrollController,
              alignment: 0,
            );
          } else {
            reader.extendedController.jumpToPage(index);
          }
          await settle(tester);
          if (mode.isContinuous) {
            expect(reader.listController.visibleRange, (index, index));
          }
        }

        if (ending != 'last') {
          tester
              .widget<ReaderChapterTurnGlitch>(
                find.byType(ReaderChapterTurnGlitch),
              )
              .turn(false);
          await settle(tester);
          expect(content().pages.length, 4);
          expect(requests, 0);
        }
        await reveal(2 + leading);
        await reveal(3 + leading);
        expect(find.byType(ShioriReaderBoundary), findsNothing);
        expect(find.byType(ShioriLoading), findsNothing);
        final context = tester.element(find.byType(ReaderPageContent));
        expect(
          find.text(AppLocalizations.of(context)!.back_to_series),
          findsOneWidget,
        );
        expect(isar.chapters.getSync(current.id!)!.isRead, isTrue);
        expect(controller.getPageIndex(), 2);
        await reveal(2 + leading);
        await reveal(3 + leading);
        expect(controller.getPageIndex(), 2);
        expect(content().chapter.id, current.id);
        expect(content().pages.length, 4 + leading);
        expect(requests, 0);
        await tester.pumpWidget(const SizedBox());
        await settle(tester);
      }
    }
  }

  testWidgets(
    'chapter preparation, retry, memory and terminal boundaries in every reader mode',
    (tester) async {
      Future<void> wait() async {
        for (var i = 0; i < 60; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      for (final (mode, curl) in [
        (ReaderMode.ltr, false),
        (ReaderMode.ltr, true),
        (ReaderMode.rtl, false),
        (ReaderMode.rtl, true),
        (ReaderMode.vertical, false),
        (ReaderMode.verticalContinuous, false),
      ]) {
        for (final scenario in [0, 1, if (mode == ReaderMode.ltr && curl) 2]) {
          final returnToCurrent = scenario > 0;
          container.invalidate(getChapterPagesProvider);
          requests = 0;
          await tester.runAsync(() async {
            await container
                .read(extensionReadingGlitchProvider.notifier)
                .setMode(42, mode);
            await PageCurlSettingGlitch.store.reload();
            await container.read(pageCurlProviderGlitch.notifier).set(curl);
          });
          container
              .read(readerControllerProvider(chapter: chapters.last).notifier)
              .setPageIndex(0, true, List.filled(3, 'page'));
          await settle(tester);
          delayed = Completer<void>();
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: MangaChapterPageGallery(
                  chapter: chapters.last,
                  chapterUrlModel: pages(chapters.last),
                ),
              ),
            ),
          );
          await wait();
          ReaderPageContent content() =>
              tester.widget<ReaderPageContent>(find.byType(ReaderPageContent));
          final element = tester.element(find.byType(ReaderPageContent));
          final detail = '$mode curl=$curl scenario=$scenario';
          tester
              .widget<ReaderChapterTurnGlitch>(
                find.byType(ReaderChapterTurnGlitch),
              )
              .turn(false);
          if (scenario == 2) {
            for (var frame = 0; frame < 5; frame++) {
              await tester.pump(const Duration(milliseconds: 10));
            }
            expect(content().extendedController.page, greaterThan(0));
            expect(content().extendedController.page, lessThan(1));
          } else {
            await wait();
            expect(content().currentPageViewIndex.value, 0, reason: detail);
          }
          expect(content().chapter.id, chapters.last.id, reason: detail);
          if (returnToCurrent) {
            if (mode.isContinuous) {
              content().listController.jumpToItem(
                index: 2,
                scrollController: content().continuousScrollController,
                alignment: 0,
              );
              await tester.pump();
              content().continuousScrollController.jumpTo(
                content().continuousScrollController.offset + 80,
              );
            } else {
              content().extendedController.jumpToPage(2);
            }
            await wait();
            expect(content().currentPageViewIndex.value, 2, reason: detail);
          }
          delayed!.complete();
          await wait();
          final target = returnToCurrent ? 5 : 2;
          expect(content().currentPageViewIndex.value, target, reason: detail);
          final visible = content().pages[target];
          expect(visible.isTransitionPage, isFalse, reason: detail);
          expect(
            visible.chapter!.id,
            returnToCurrent ? chapters.last.id : chapters.first.id,
            reason: detail,
          );
          final dynamic state = tester.state(
            find.byType(MangaChapterPageGallery),
          );
          expect(state.chapter.id, visible.chapter!.id, reason: detail);
          if (mode.isContinuous) {
            if (returnToCurrent) {
              final prefix = List.generate(
                target,
                (i) => content().listController.extentForIndex(i).$1,
              ).fold<double>(0, (a, b) => a + b);
              expect(
                content().continuousScrollController.offset - prefix,
                closeTo(80, 1),
                reason: detail,
              );
            }
          } else {
            expect(content().extendedController.page, target, reason: detail);
          }
          expect(
            container
                .read(
                  readerControllerProvider(chapter: visible.chapter!).notifier,
                )
                .getPageIndex(),
            returnToCurrent ? 1 : 2,
            reason: detail,
          );
          expect(requests, 1, reason: detail);
          expect(
            tester.element(find.byType(ReaderPageContent)),
            same(element),
            reason: detail,
          );
          await tester.pumpWidget(const SizedBox());
          await settle(tester);
        }
      }
      await tester.runAsync(
        () => container.read(pageCurlProviderGlitch.notifier).set(false),
      );

      for (final mode in [
        ReaderMode.ltr,
        ReaderMode.rtl,
        ReaderMode.verticalContinuous,
      ]) {
        container.invalidate(getChapterPagesProvider);
        requests = 0;
        await tester.runAsync(
          () => container
              .read(extensionReadingGlitchProvider.notifier)
              .setMode(42, mode),
        );
        delayed = Completer<void>();
        isar.writeTxnSync(() {
          final settings = isar.settings.getSync(227)!;
          settings.defaultReaderMode = mode;
          isar.settings.putSync(settings);
        });
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: MangaChapterPageGallery(
                chapter: chapters.last,
                chapterUrlModel: pages(chapters.last),
              ),
            ),
          ),
        );
        await wait();
        final element = tester.element(find.byType(ReaderPageContent));
        final dynamic state = tester.state(
          find.byType(MangaChapterPageGallery),
        );
        void previous() => tester
            .widget<ReaderChapterTurnGlitch>(
              find.byType(ReaderChapterTurnGlitch),
            )
            .turn(false);
        previous();
        previous();
        await wait();
        expect(state.chapter.id, chapters.last.id);
        expect(requests, 1);
        expect(tester.element(find.byType(ReaderPageContent)), same(element));
        if (mode.isContinuous) {
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -180),
          );
          await wait();
          final content = tester.widget<ReaderPageContent>(
            find.byType(ReaderPageContent),
          );
          content.listController.jumpToItem(
            index: 1,
            scrollController: content.continuousScrollController,
            alignment: 0,
          );
          await tester.pump();
          content.continuousScrollController.jumpTo(
            content.continuousScrollController.offset + 80,
          );
          await tester.pump();
        }
        delayed!.complete();
        await wait();
        expect(
          state.isChapterLoaded(chapters.first),
          isTrue,
          reason: 'completed preparation replaces the loading boundary without another input',
        );
        if (!mode.isContinuous) {
          previous();
          await tester.pump(const Duration(milliseconds: 40));
          final content = tester.widget<ReaderPageContent>(
            find.byType(ReaderPageContent),
          );
          final offset = content.extendedController.offset;
          final background = container.read(backgroundColorStateProvider);
          container
              .read(backgroundColorStateProvider.notifier)
              .set(
                background == BackgroundColor.white
                    ? BackgroundColor.black
                    : BackgroundColor.white,
              );
          await tester.pump();
          expect(content.extendedController.offset, closeTo(offset, 0.001));
          await wait();
        }
        if (mode.isContinuous) {
          expect(state.chapter.id, chapters.last.id);
          final content = tester.widget<ReaderPageContent>(
            find.byType(ReaderPageContent),
          );
          final before = content.continuousScrollController.offset;
          final first = content.pages.indexWhere(
            (page) =>
                !page.isTransitionPage && page.chapter?.id == chapters.last.id,
          );
          final prefix = List.generate(
            first,
            (i) => content.listController.extentForIndex(i).$1,
          ).fold<double>(0, (a, b) => a + b);
          expect(before - prefix, closeTo(80, 1));
          content.onPageImageLoaded(0);
          content.onPageImageLoaded(1);
          await tester.pump();
          await tester.pump();
          expect(content.continuousScrollController.offset, closeTo(before, 1));
          previous();
          await wait();
        }
        expect(state.chapter.id, chapters.first.id);
        expect(requests, 1);
        expect(tester.element(find.byType(ReaderPageContent)), same(element));
        container
            .read(readerControllerProvider(chapter: chapters.last).notifier)
            .setPageIndex(2, true, List.filled(3, 'page'));
        await settle(tester);
        tester
            .widget<ReaderChapterTurnGlitch>(
              find.byType(ReaderChapterTurnGlitch),
            )
            .select(chapters.last);
        await wait();
        final selected = tester.widget<ReaderPageContent>(
          find.byType(ReaderPageContent),
        );
        expect(state.chapter.id, chapters.last.id);
        expect(selected.pages[selected.currentPageViewIndex.value!].index, 2);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await settle(tester);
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
      tester
          .widget<ReaderChapterTurnGlitch>(find.byType(ReaderChapterTurnGlitch))
          .turn(true);
      await wait();
      expect(state.chapter.id, chapters.last.id);
      expect(tester.element(find.byType(ReaderPageContent)), same(element));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      await farSelection(tester);
      await endScreens(tester);
    },
  );
}
