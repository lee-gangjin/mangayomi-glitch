import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/manga/reader/reader_background_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/reader_chapter_turn_glitch.dart';
import 'package:mangayomi/modules/manga/reader/widgets/chapter_transition_page.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_page_states.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_page_content.dart';
import 'package:mangayomi/modules/novel/novel_reader_view.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_interaction_glitch.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:photo_view/photo_view.dart';
import 'package:shiori/shiori.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/modules/manga/reader/page_curl_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/glitch/providers/page_curl_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/reader/reader_view.dart';
import 'package:mangayomi/modules/manga/reader/image_view_vertical.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String> getApplicationSupportPath() async => path;
  @override
  Future<String> getTemporaryPath() async => path;
}

final _captureDir = Platform.environment['READER_BACKGROUND_CAPTURE_DIR'];
final _pagesDir = Platform.environment['PAGE_CURL_PAGES_DIR'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late PathProviderPlatform oldPaths;
  late ProviderContainer container;
  late Chapter chapter;

  late Uint8List blank;
  final files = _pagesDir == null
      ? <File>[]
      : (Directory(_pagesDir!).listSync().whereType<File>().toList()
          ..sort((a, b) => a.path.compareTo(b.path)));

  GetChapterPagesModel pages() => GetChapterPagesModel(
    path: null,
    pageUrls: List.generate(8, (i) => PageUrl('https://example.test/$i')),
    isLocaleList: [],
    archiveImages: [],
    localImagePaths: [],
    uChapDataPreload: List.generate(
      8,
      (i) => UChapDataPreload(
        chapter,
        null,
        null,
        true,
        files.isEmpty ? blank : files[i % files.length].readAsBytesSync(),
        i,
        null,
        i,
      ),
    ),
  );

  Future<void> start(
    ReaderMode mode, {
    required bool spread,
    bool curl = false,
  }) async {
    await Isar.initializeIsarCore(download: false);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.cyan, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(120, 240);
    blank = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
        .asUint8List();
    image.dispose();
    picture.dispose();
    directory = await Directory.systemTemp.createTemp('reader-background-');
    File('${directory.path}/glitch_page_curl').writeAsStringSync('$curl');
    oldPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    await PageCurlSettingGlitch.store.reload();
    isar = await StorageProvider().initDB(directory.path);
    container = ProviderContainer();
    await container.read(mangaUpscaleProviderGlitch.future);
    await container.read(extensionMangaUpscaleProviderGlitch.future);
    await container.read(mangaUpscaleOverrideProviderGlitch(1).future);
    await container.read(pageCurlProviderGlitch.future);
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
      chapter = Chapter(id: 1, mangaId: 1, name: 'Chapter 1', url: '/1')
        ..manga.value = manga;
      isar.chapters.putSync(chapter);
      chapter.manga.saveSync();
      isar.settings.putSync(
        Settings(
            fullScreenReader: false,
            keepScreenOnReader: false,
            pagePreloadAmount: 0,
          )
          ..defaultReaderMode = mode
          ..webtoonSidePadding = 20
          ..sortChapterList = []
          ..chapterFilterDownloadedList = []
          ..chapterFilterUnreadList = []
          ..chapterFilterBookmarkedList = []
          ..filterScanlatorList = []
          ..personalReaderModeList = []
          ..personalPageModeList = [
            if (spread)
              PersonalPageMode(mangaId: 1, pageMode: PageMode.doublePage),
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
  }

  tearDown(() async {
    DuoGlitch.current = false;
    container.dispose();
    await isar.close(deleteFromDisk: true);
    PathProviderPlatform.instance = oldPaths;
    PageCurlSettingGlitch.store.current = false;
    ReaderChapterNavigation.reset();
    await directory.delete(recursive: true);
  });

  Future<void> wait(WidgetTester tester, [int rounds = 60]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> capture(WidgetTester tester, String name) async {
    final dir = _captureDir;
    if (dir == null) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('capture')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<Color> pixel(WidgetTester tester, Offset point) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('capture')),
    );
    return (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = (await image.toByteData())!;
      final offset = (point.dy.toInt() * image.width + point.dx.toInt()) * 4;
      final color = Color.fromARGB(
        bytes.getUint8(offset + 3),
        bytes.getUint8(offset),
        bytes.getUint8(offset + 1),
        bytes.getUint8(offset + 2),
      );
      image.dispose();
      return color;
    }))!;
  }

  testWidgets('reader rebuilds preserve the theme and scroll position', (
    tester,
  ) async {
    await tester.runAsync(() => start(ReaderMode.ltr, spread: false));
    final controller = PageController();
    addTearDown(controller.dispose);
    var theme = ThemeData.dark();
    Widget reader() => UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: theme,
        themeAnimationDuration: Duration.zero,
        home: ReaderBackgroundGlitch(
          child: PageView(
            controller: controller,
            children: const [SizedBox(), SizedBox()],
          ),
        ),
      ),
    );
    await tester.pumpWidget(reader());
    controller.jumpTo(123);
    await tester.pump();
    final position = controller.position;
    final readerTheme = Theme.of(tester.element(find.byType(PageView)));
    await tester.pumpWidget(reader());
    expect(controller.position, same(position));
    expect(Theme.of(tester.element(find.byType(PageView))), same(readerTheme));
    container
        .read(backgroundColorStateProvider.notifier)
        .set(BackgroundColor.white);
    await tester.pump();
    expect(controller.offset, 123);
    expect(
      Theme.of(tester.element(find.byType(PageView))).colorScheme.surface,
      Colors.white,
    );
    theme = ThemeData.light();
    await tester.pumpWidget(reader());
    expect(controller.offset, 123);
    await tester.pumpWidget(const SizedBox());
  });

  for (final brightness in Brightness.values) {
    for (final (mode, spread, curl, duo) in [
      (ReaderMode.ltr, false, false, false),
      (ReaderMode.rtl, false, false, false),
      (ReaderMode.vertical, false, false, false),
      (ReaderMode.ltr, true, false, false),
      (ReaderMode.rtl, true, false, false),
      (ReaderMode.webtoon, false, false, false),
      (ReaderMode.verticalContinuous, true, false, false),
      (ReaderMode.horizontalContinuous, false, false, false),
      (ReaderMode.ltr, true, true, false),
      (ReaderMode.ltr, false, true, false),
      (ReaderMode.rtl, true, true, false),
      (ReaderMode.rtl, false, true, false),
      (ReaderMode.ltr, true, false, true),
      (ReaderMode.vertical, false, false, true),
    ]) {
      final name =
          '${brightness.name}_${mode.name}_${spread ? "double" : "single"}_${curl ? "curl" : "slide"}_${duo ? "duo" : "normal"}';
      testWidgets('$name paints all four backgrounds', (tester) async {
        final size = duo && mode == ReaderMode.vertical
            ? const Size(550, 900)
            : const Size(1100, 800);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.runAsync(() => start(mode, spread: spread, curl: curl));
        DuoGlitch.current = duo;
        if (curl) await tester.runAsync(PageCurlGlitch.load);
        final theme = ThemeData(brightness: brightness);
        await tester.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('capture'),
            child: UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: theme,
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: MangaChapterPageGallery(
                  chapter: chapter,
                  chapterUrlModel: pages(),
                ),
              ),
            ),
          ),
        );
        await wait(tester);
        expect(find.byType(ReaderPageError), findsNothing);
        final failures = <String>[];
        for (final background in BackgroundColor.values) {
          container.read(backgroundColorStateProvider.notifier).set(background);
          await wait(tester, 30);
          final expected = switch (background) {
            BackgroundColor.black => Colors.black,
            BackgroundColor.grey => Colors.grey,
            BackgroundColor.white => Colors.white,
            BackgroundColor.automatic => theme.colorScheme.surface,
          };
          final context = tester.element(find.byType(MangaChapterPageGallery));
          expect(readerBackgroundColorGlitch(context, background), expected);
          var backgroundPoint = const Offset(1, 400);
          if (mode == ReaderMode.horizontalContinuous) {
            final images = find.byType(ImageViewVertical);
            final first = tester.getRect(images.at(0));
            final second = tester.getRect(images.at(1));
            expect(second.left - first.right, ShioriSpace.s8);
            backgroundPoint = Offset(
              (first.right + second.left) / 2,
              first.center.dy,
            );
          }
          final actual = await pixel(tester, backgroundPoint);
          if (actual.toARGB32() != expected.toARGB32()) {
            failures.add('${background.name}: $actual != $expected');
          }
          await capture(tester, '${name}_${background.name}');
          if (curl) {
            final controller = tester
                .widget<ReaderPageContent>(find.byType(ReaderPageContent))
                .extendedController;
            for (final previous in [false, true]) {
              controller.jumpToPage(1);
              await wait(tester, 10);
              for (final progress in [0.1, 0.4, 0.7, 0.999]) {
                controller.jumpTo(
                  (1 + (previous ? -progress : progress)) *
                      controller.position.viewportDimension,
                );
                await tester.pump();
                await tester.pump();
                await tester.pump();
                final mirror = (mode == ReaderMode.rtl) != previous;
                for (final x
                    in spread
                        ? [1.0, size.width - 2]
                        : [mirror ? 1.0 : size.width - 2]) {
                  expect(
                    (await pixel(tester, Offset(x, 400))).toARGB32(),
                    expected.toARGB32(),
                    reason:
                        '$name ${background.name} back=$previous p=$progress x=$x',
                  );
                }
                await capture(
                  tester,
                  '${name}_${background.name}_${previous ? 'back' : 'next'}_$progress',
                );
              }
            }
            controller.jumpToPage(0);
            await wait(tester, 10);
          }
          if (spread && !mode.isContinuous) {
            final photo = tester.widget<PhotoView>(
              find.byType(PhotoView).first,
            );
            photo.controller!.scale = 0.5;
            await tester.pump();
            final zoomed = await pixel(tester, const Offset(1, 400));
            if (zoomed.toARGB32() != expected.toARGB32()) {
              failures.add('zoom ${background.name}: $zoomed');
            }
            photo.controller!.scale = 1;
            await tester.pump();
          }
        }
        if (!spread && mode == ReaderMode.ltr && !curl) {
          for (final scale in ScaleType.values) {
            container.read(scaleTypeStateProvider.notifier).set(scale);
            await wait(tester, 10);
            final surface = tester.widget<UpscaleReaderSurfaceGlitch>(
              find.byType(UpscaleReaderSurfaceGlitch),
            );
            expect(surface.backgroundColor, theme.colorScheme.surface);
            final actual = (await pixel(
              tester,
              const Offset(1, 400),
            )).toARGB32();
            expect(
              [theme.colorScheme.surface.toARGB32(), Colors.cyan.toARGB32()],
              contains(actual),
              reason: scale.name,
            );
          }
        }
        await tester.pumpWidget(const SizedBox());
        await wait(tester, 5);
        expect(failures, isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('loading, errors and chapter boundaries keep the reader ground', (
    tester,
  ) async {
    await tester.runAsync(() => start(ReaderMode.ltr, spread: false));
    for (final background in BackgroundColor.values) {
      container.read(backgroundColorStateProvider.notifier).set(background);
      for (final state in [
        'loading',
        'error',
        'boundary',
        'preparing',
        'failed',
      ]) {
        await tester.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('capture'),
            child: UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: ThemeData.dark(),
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: Consumer(
                  builder: (context, ref, _) {
                    if (state == 'loading' || state == 'error') {
                      return MangaReaderView(chapterId: chapter.id!)
                          .scaffoldWith(
                            context,
                            ref,
                            chapter,
                            state == 'loading'
                                ? const ReaderPageLoading(progress: 0)
                                : ReaderPageError(onRetry: () {}),
                          );
                    }
                    return ReaderBackgroundGlitch(
                      child: ReaderChapterTurnGlitch(
                        turn: (_) {},
                        select: (_) {},
                        boundary: (_, _) => state == 'boundary'
                            ? null
                            : ShioriReaderBoundary(
                                label: 'Preparing chapter',
                                loading: state == 'preparing',
                                error: state == 'failed'
                                    ? 'Failed to load'
                                    : null,
                                retryLabel: 'Retry',
                                onRetry: () {},
                              ),
                        child: ChapterTransitionPage(
                          currentChapter: chapter,
                          nextChapter: null,
                          mangaName: 'Synthetic',
                          readerMode: ReaderMode.ltr,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        final expected = readerBackgroundColorGlitch(
          tester.element(find.byType(Consumer).first),
          background,
        );
        expect(
          (await pixel(tester, const Offset(1, 300))).toARGB32(),
          expected.toARGB32(),
          reason: '$state $background',
        );
        await capture(tester, 'state_${state}_${background.name}');
        expect(tester.takeException(), isNull);
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  for (final failed in [false, true]) {
    testWidgets(
      'novel ${failed ? "error" : "loading"} uses its selected background',
      (tester) async {
        await tester.runAsync(() => start(ReaderMode.ltr, spread: false));
        await tester.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('capture'),
            child: UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: ThemeData.dark(),
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: NovelWebView(
                  chapter: chapter,
                  result: failed
                      ? AsyncError(StateError('Failed'), StackTrace.empty)
                      : const AsyncLoading(),
                ),
              ),
            ),
          ),
        );
        for (final color in ['#FFFFFF', '#000000', '#292832', '#F5E6D3']) {
          container.read(novelReaderThemeStateProvider.notifier).set(color);
          await wait(tester, 10);
          expect(
            await pixel(tester, const Offset(1, 300)),
            Color(int.parse(color.substring(1), radix: 16) + 0xFF000000),
          );
          await capture(
            tester,
            'novel_${failed ? "error" : "loading"}_${color.substring(1)}',
          );
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox());
        await wait(tester, 5);
      },
    );
  }
}
