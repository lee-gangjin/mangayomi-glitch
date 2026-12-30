import 'package:mangayomi/glitch/modules/reader_common/page_physics_glitch.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/modules/reader_common/engine/reader_page_controller.dart';
import 'package:mangayomi/glitch/modules/manga/reader/spread_status_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_curl_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/glitch/providers/page_curl_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/reader/reader_view.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../../../repositories/settle_database_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String> getApplicationSupportPath() async => path;
  @override
  Future<String> getTemporaryPath() async => path;
}

final _captureDir = Platform.environment['PAGE_CURL_CAPTURE_DIR'];
final _pagesDir = Platform.environment['PAGE_CURL_PAGES_DIR'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Chapter chapter;

  final blank = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGP4DwQACfsD/fteaysAAAAASUVORK5CYII=',
  );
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

  Future<ProviderContainer> start(
    ReaderMode mode, {
    required bool spread,
  }) async {
    await Isar.initializeIsarCore(download: false);
    final directory = await Directory.systemTemp.createTemp(
      'page-curl-reader-',
    );
    addTearDown(() => directory.delete(recursive: true));
    File('${directory.path}/glitch_page_curl').writeAsStringSync('true');
    final oldPaths = PathProviderPlatform.instance;
    addTearDown(() {
      PathProviderPlatform.instance = oldPaths;
      PageCurlSettingGlitch.store.current = false;
      ReaderChapterNavigation.reset();
    });
    PathProviderPlatform.instance = _Paths(directory.path);
    await PageCurlSettingGlitch.store.reload();
    final db = await StorageProvider().initDB(directory.path);
    isar = db;
    addTearDown(
      () => db.close(deleteFromDisk: true).timeout(const Duration(seconds: 20)),
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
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
    return container;
  }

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

  for (final (name, mode, spread, size) in [
    ('reader_single_ltr', ReaderMode.ltr, false, const Size(430, 900)),
    ('reader_spread_rtl', ReaderMode.rtl, true, const Size(1100, 800)),
  ]) {
    testWidgets('$name curls in both directions and lands on the target page', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final container = await tester.runAsync(
        () => start(mode, spread: spread),
      );
      expect(container, isNotNull);
      await tester.runAsync(PageCurlGlitch.load);
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('capture'),
          child: UncontrolledProviderScope(
            container: container!,
            child: MaterialApp(
              theme: ThemeData(platform: TargetPlatform.iOS),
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
      final controller =
          tester.widget<PageView>(find.byType(PageView)).controller
              as ReaderPageController;
      final curl = PageCurlGlitch.of(controller);
      if (spread) {
        for (final style in PageTransitionGlitch.values) {
          var saved = false;
          final write = container
              .read(pageCurlProviderGlitch.notifier)
              .select(style, mode: mode, novel: false)
              .then((_) => saved = true);
          for (var tick = 0; tick < 100 && !saved; tick++) {
            await wait(tester, 1);
          }
          expect(saved, isTrue);
          await write;
          await tester.pump();
          final page = tester.widget<PageView>(find.byType(PageView));
          final physics = page.physics! as GlitchSmoothPagePhysics;
          expect(page.controller, same(controller));
          expect(controller.page, 0);
          expect(physics.instant, !style.animated);
          expect(physics.curl, style == PageTransitionGlitch.flipbook);
          expect(curl.on, physics.curl);
        }
      }
      expect(curl.on, true);
      expect(find.byType(PageCurlItemGlitch), findsWidgets);

      final rtl = mode == ReaderMode.rtl;
      List<int?> shown() => [
        for (final page
            in tester
                .widget<SpreadStatusGlitch>(find.byType(SpreadStatusGlitch))
                .pages)
          page.index,
      ];
      expect(
        shown(),
        spread
            ? rtl
                  ? [1, 0]
                  : [0, 1]
            : [0],
      );
      expect(find.byType(MangaUpscaleGlitch), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(SpreadStatusScopeGlitch),
          matching: find.byType(MangaUpscaleGlitch),
        ),
        findsNWidgets(find.byType(MangaUpscaleGlitch).evaluate().length),
      );
      final origin = Offset(rtl ? 30 : size.width - 30, size.height - 80);
      final startPages = shown();
      final cancel = await tester.startGesture(origin);
      await cancel.moveBy(Offset(rtl ? 30 : -30, 0));
      await tester.pump();
      await cancel.moveBy(Offset((rtl ? 1 : -1) * size.width / 6, -10));
      await tester.pump();
      expect(curl.pair, isNotNull);
      await cancel.cancel();
      await wait(tester, 24);
      expect(controller.page, 0);
      expect(shown(), startPages);
      expect(curl.images, isEmpty);
      expect(curl.shader, isNull);
      final gesture = await tester.startGesture(origin);
      await gesture.moveBy(Offset(rtl ? 30 : -30, 0));
      await tester.pump();
      final step = Offset((rtl ? 1 : -1) * size.width / 8, -15);
      for (var i = 0; i < 5; i++) {
        await gesture.moveBy(step);
        await tester.pump();
        await tester.pump();
        await capture(tester, '${name}_drag_$i');
      }
      expect(curl.pair!.$1, 0);
      expect(curl.composited, 0);
      expect(curl.mirror, rtl);
      expect(
        tester
            .widgetList<PageCurlItemGlitch>(find.byType(PageCurlItemGlitch))
            .firstWhere((item) => item.index == 1)
            .printed
            ?.call(!rtl),
        spread ? true : null,
      );
      expect(tester.takeException(), isNull);
      await gesture.up();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 60));
        await capture(tester, '${name}_settle_$i');
      }
      await wait(tester, 30);
      expect(controller.page, 1);
      expect(curl.pair, isNull);
      expect(curl.images, isEmpty);
      expect(
        shown(),
        spread
            ? rtl
                  ? [3, 2]
                  : [2, 3]
            : [1],
      );

      final dynamic state = tester.state(find.byType(MangaChapterPageGallery));
      state.handlePageNavigation(forward: true);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 80));
        await capture(tester, '${name}_tap_$i');
      }
      expect(controller.page, greaterThan(1));
      await wait(tester, 30);
      expect(controller.page, 2);

      await tester.sendKeyEvent(
        rtl ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowLeft,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      expect(curl.frame!.sheet, 2);
      expect(curl.frame!.under, 1);
      expect(curl.frame!.mirror, !rtl);
      await capture(tester, '${name}_back_key');
      await wait(tester, 30);
      expect(controller.page, 1);

      final back = await tester.startGesture(
        Offset(rtl ? size.width - 30 : 30, size.height - 80),
      );
      await back.moveBy(Offset(rtl ? -30 : 30, 0));
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await back.moveBy(Offset(-step.dx, step.dy));
        await tester.pump();
        await tester.pump();
        await capture(tester, '${name}_back_drag_$i');
      }
      expect(curl.frame!.sheet, 1);
      expect(curl.frame!.under, 0);
      expect(curl.frame!.mirror, !rtl);
      await back.up();
      await wait(tester, 30);
      expect(controller.page, 0);
      expect(curl.pair, isNull);
      expect(curl.images, isEmpty);
      expect(tester.takeException(), isNull);
      if (!spread) {
        controller.jumpToPage(3);
        await wait(tester);
        var sequence = 0;
        for (final previous in [false, true]) {
          final direction = rtl != previous ? 1.0 : -1.0;
          for (final distance in [30.0, 60.0, 80.0]) {
            controller.jumpToPage(3);
            await wait(tester, 3);
            var lastPage = controller.page!;
            void checkProgress() {
              final page = controller.page!;
              expect(
                (page - lastPage) * (previous ? -1 : 1),
                greaterThanOrEqualTo(-1e-6),
              );
              lastPage = page;
            }

            for (var attempt = 0; attempt < 3; attempt++) {
              final origin = Offset(
                direction > 0 ? 12 : size.width - 12,
                size.height - 80,
              );
              final base = ++sequence * 2000;
              final finger = await tester.createGesture();
              await finger.down(
                origin,
                timeStamp: Duration(milliseconds: base),
              );
              for (var i = 1; i <= 4; i++) {
                await finger.moveTo(
                  origin + Offset(direction * distance * i / 4, 0),
                  timeStamp: Duration(milliseconds: base + i * 8),
                );
                await tester.pump(const Duration(milliseconds: 8));
                checkProgress();
              }
              await finger.up(timeStamp: Duration(milliseconds: base + 33));
              await tester.pump();
              for (var frame = 0; frame < 5; frame++) {
                await tester.pump(const Duration(milliseconds: 8));
                checkProgress();
              }
            }
            for (var frame = 0; frame < 90; frame++) {
              await tester.pump(const Duration(milliseconds: 8));
              checkProgress();
            }
            expect(controller.page, previous ? lessThan(3) : greaterThan(3));
            expect(curl.pair, isNull);
            expect(tester.takeException(), isNull);
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
      await settleDatabaseGlitch(tester);
      expect(historyRepository.findFirstByMangaId(1)?.chapterId, chapter.id);
      expect(tester.takeException(), isNull);
    });
  }
}
