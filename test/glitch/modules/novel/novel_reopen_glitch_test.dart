import 'dart:async';
import 'dart:ui' as ui;

import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:mangayomi/glitch/modules/novel/utils/novel_scroll_chunks_glitch.dart';
import 'package:mangayomi/glitch/modules/novel/widgets/novel_remote_image_glitch.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/glitch/modules/novel/novel_route_glitch.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';

import 'package:mangayomi/modules/novel/widgets/novel_bottom_bar.dart';
import 'package:mangayomi/modules/novel/widgets/novel_html_content.dart';

import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/glitch/modules/novel/novel_chapter_boundary_glitch.dart';

import 'dart:io';

import 'package:mangayomi/src/rust/api/epub.dart';

import 'package:mangayomi/services/get_html_content.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/novel/novel_reader_view.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  late Directory directory;
  late Isar db;
  late Chapter chapter;
  late List<Chapter> chapters;
  final calls = <String>[];
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = previous;
    }
  });
  setUp(() async {
    calls.clear();
    directory = Directory.systemTemp.createTempSync('novel-bars-');
    db = await StorageProvider().initDB(directory.path);
    app.isar = db;
    final manga = Manga(
      source: 'source',
      author: '',
      artist: '',
      genre: [],
      imageUrl: '',
      lang: 'ko',
      link: '/novel',
      name: 'Novel',
      status: Status.ongoing,
      description: '',
      sourceId: 1,
      itemType: ItemType.novel,
    );
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      chapter = Chapter(
        mangaId: manga.id,
        name: 'Chapter',
        url: '/novel/1',
        lastPageRead: '0',
      )..manga.value = manga;
      db.chapters.putSync(chapter);
      chapter.manga.saveSync();
      chapters = [chapter];
      chapter.name = "Chapter 1";
      db.chapters.putSync(chapter);
      for (var i = 2; i <= 4; i++) {
        final next = Chapter(
          mangaId: manga.id,
          name: "Chapter $i",
          url: "/novel/$i",
          lastPageRead: "0",
        )..manga.value = manga;
        db.chapters.putSync(next);
        next.manga.saveSync();
        chapters.add(next);
      }
      manga.chapters.addAll(chapters);
      manga.chapters.saveSync();

      db.settings.putSync(
        Settings(fullScreenReader: true, keepScreenOnReader: false)
          ..personalReaderModeList = [
            PersonalReaderMode()
              ..mangaId = manga.id
              ..readerMode = ReaderMode.ltr,
          ]
          ..sortChapterList = []
          ..chapterFilterDownloadedList = []
          ..chapterFilterUnreadList = []
          ..chapterFilterBookmarkedList = []
          ..filterScanlatorList = [],
      );
    });
    final previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    addTearDown(() => PathProviderPlatform.instance = previousPaths);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in ['window_manager', 'flutter_tts']) {
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (_) async => false,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(MethodChannel(name), null),
      );
    }
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage([null]),
    );
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method.startsWith('SystemChrome.setEnabledSystemUI')) {
        calls.add(call.method);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  });
  tearDown(() async {
    NovelDefaultsGlitch.current = NovelDefaultsConfigGlitch.defaults;
    await db.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });

  testWidgets(
    'UI close and cold reopen preserve body and indicators in every mode',
    (tester) async {
      for (final mode in [
        ReaderMode.ltr,
        ReaderMode.rtl,
        ReaderMode.verticalContinuous,
      ]) {
        db.writeTxnSync(() {
          final settings = db.settings.where().findFirstSync()!;
          settings.personalReaderModeList!.first.readerMode = mode;
          db.settings.putSync(settings);
          final saved = db.chapters.getSync(chapter.id!)!
            ..lastPageRead = '0.2'
            ..isRead = false;
          db.chapters.putSync(saved);
        });
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final id = chapter.id!;
        var html = List.generate(
          80,
          (i) => '<p>Paragraph $i with enough text to fill many pages.</p>',
        ).join();
        Future<void> drainWrites() async {
          var drained = false;
          dbWriteQueue
              .run(() {})
              .then((_) => dbWriteQueue.run(() {}))
              .then((_) => drained = true);
          for (var i = 0; i < 500 && !drained; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          expect(drained, isTrue);
        }

        Future<void> settle() async {
          for (var i = 0; i < 60; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 1)),
            );
            await tester.pump(const Duration(milliseconds: 16));
          }
          await drainWrites();
        }

        Widget application() {
          final router = GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (context, _) => Scaffold(
                  body: TextButton(
                    onPressed: () =>
                        context.pushNamed('novelReaderView', extra: id),
                    child: const Text('Open chapter'),
                  ),
                ),
              ),
              novelReaderRouteGlitch(
                (id) => NovelReaderView(
                  key: ValueKey('novelReader-$id'),
                  chapterId: id,
                ),
              ),
            ],
          );
          addTearDown(router.dispose);
          return ProviderScope(
            overrides: [
              getHtmlContentProvider.overrideWith(
                (ref, chapter) async => (html, null),
              ),
            ],
            child: MaterialApp.router(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              ),
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              routerConfig: router,
            ),
          );
        }

        Finder slider() => find.descendant(
          of: find.byType(NovelBottomBar),
          matching: find.byType(Slider),
        );
        Future<void> open() async {
          await tester.tap(find.text('Open chapter'));
          await settle();
        }

        Future<void> close() async {
          final bar = tester.widget<NovelBottomBar>(
            find.byType(NovelBottomBar),
          );
          if (!bar.isVisible) {
            await tester.tapAt(const Offset(195, 400));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
          }
          await tester.tap(find.byType(BackButton));
          await tester.pump();
          await tester.pumpAndSettle(const Duration(milliseconds: 50));
          for (var i = 0; i < 20; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 1)),
            );
            await tester.pump();
          }
          expect(find.byType(NovelWebView), findsNothing);
          await drainWrites();
        }

        void check(double expected) {
          final dynamic state = tester.state(find.byType(NovelWebView));
          expect(
            state.offset / state.maxOffset,
            closeTo(expected, 0.09),
            reason: 'reader progress state',
          );
          expect(
            tester.widget<Slider>(slider()).value,
            closeTo(expected, 0.09),
            reason: 'bottom slider',
          );
          final label = mode.isContinuous
              ? '${((state.offset / state.maxOffset) * 100).toInt()} %'
              : state.cachedPagination.pageLabelForIndex(
                  state.currentSpreadIndex,
                );
          expect(
            find.descendant(
              of: find.byType(NovelScrollProgressBanner),
              matching: find.text(label),
            ),
            findsOneWidget,
          );
          if (!mode.isContinuous) {
            expect(
              tester.getRect(find.byType(PageView)),
              tester.getRect(find.byType(NovelWebView)),
              reason: 'a turned sheet is the whole screen',
            );
            expect(
              find.descendant(
                of: find.byType(PageView),
                matching: find.text(label),
              ),
              findsOneWidget,
              reason: 'the page number turns with its page',
            );
          }
        }

        await tester.pumpWidget(application());
        await open();
        check(0.2);
        final firstState = tester.state(find.byType(NovelWebView));
        tester.widget<Slider>(slider()).onChanged!(0.6);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        check(0.6);
        await close();
        expect(
          double.parse(db.chapters.getSync(id)!.lastPageRead!),
          closeTo(0.6, 0.09),
          reason: 'durable close flush before two second timer',
        );
        await open();
        expect(
          tester.state(find.byType(NovelWebView)),
          isNot(same(firstState)),
        );
        check(0.6);
        tester.widget<Slider>(slider()).onChanged!(0.35);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        check(0.35);
        await close();
        await tester.pumpWidget(const SizedBox());
        await settle();
        await tester.runAsync(() async {
          await db.close();
          db = await StorageProvider().initDB(directory.path);
          app.isar = db;
        });
        await tester.pumpWidget(application());
        await open();
        check(0.35);
        final dynamic moving = tester.state(find.byType(NovelWebView));
        final before = moving.offset / moving.maxOffset;
        await tester.dragFrom(
          const Offset(195, 400),
          mode.isContinuous
              ? const Offset(0, -280)
              : Offset(mode.isRTL ? 300 : -300, 0),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        final after = moving.offset / moving.maxOffset;
        expect(
          after,
          greaterThan(before),
          reason: 'actual swipe updates body progress',
        );
        check(after);
        await close();
        await open();
        check(after);
        tester.widget<Slider>(slider()).onChanged!(1);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        check(1);
        await close();
        expect(db.chapters.getSync(id)!.isRead, true);
        await open();
        check(1);
        await close();
        db.writeTxnSync(
          () => db.chapters.putSync(
            db.chapters.getSync(id)!
              ..lastPageRead = '0'
              ..isRead = false,
          ),
        );
        await open();
        check(0);
        db.writeTxnSync(
          () => db.sources.putSync(
            Source(
              id: 1,
              name: 'source',
              lang: 'ko',
              repo: Repo(jsonUrl: 'https://example.com/fixture'),
            ),
          ),
        );
        final journal = LiveSyncJournalGlitch(db, 'synthetic-reopen');
        final apply = LiveSyncApplyGlitch(journal);
        db.writeTxnSync(() {
          apply.remember(db.sources.getSync(1)!);
          apply.remember(db.mangas.getSync(chapter.mangaId!)!);
          apply.remember(db.chapters.getSync(id)!);
        });
        final sourceKey = LiveSyncCodecGlitch(journal).identity(
          'work/${chapter.mangaId}',
          LiveSyncJournalGlitch.value(db.mangas.getSync(chapter.mangaId!)!),
        )['source_key'];
        final entity = <String, dynamic>{
          'kind': 'chapter',
          'source_key': sourceKey,
          'work_url': '/novel',
          'url': '/novel/1',
        };
        final remote = <String, dynamic>{
          'id': 'remote-chapter',
          'entity': entity,
          'fields': {
            'progress': {
              'value': {'kind': 'text', 'position': 550000},
            },
            'read_state': {
              'value': {'read': false},
            },
          },
        };
        db.writeTxnSync(() {
          apply.map({
            'kind': 'work',
            'source_key': sourceKey,
            'url': '/novel',
          }, 'work/${chapter.mangaId}');
          apply.map(entity, 'chapter/$id');
          expect(apply.apply(remote, reading: true), false);
          expect(apply.deferredReason, 'reading');
        });
        check(0);
        await close();
        db.writeTxnSync(
          () => expect(
            apply.apply(remote, reading: false),
            true,
            reason: apply.deferredReason,
          ),
        );
        await open();
        check(0.55);
        await close();
        if (mode.isContinuous) {
          await open();
          tester.widget<Slider>(slider()).onChanged!(1);
          await settle();
          final dynamic reader = tester.state(find.byType(NovelWebView));
          final ScrollController scroll = reader.scrollController;
          scroll.jumpTo(scroll.offset + 400);
          await tester.pump();
          await tester.pump();
          final boundary = find.byType(NovelChapterBoundaryPageGlitch).first;
          scroll.jumpTo(scroll.offset + tester.getTopLeft(boundary).dy + 100);
          await tester.pump();
          await tester.pump();
          final gesture = await tester.startGesture(const Offset(195, 400));
          await gesture.moveBy(const Offset(0, -25));
          await tester.pump();
          await gesture.moveBy(const Offset(0, -10));
          await tester.pump();
          await tester.pump();
          var readerBuilds = 0;
          final previousRebuild = debugOnRebuildDirtyWidget;
          debugOnRebuildDirtyWidget = (element, builtOnce) {
            previousRebuild?.call(element, builtOnce);
            if (element.widget is NovelWebView) readerBuilds++;
          };
          try {
            for (var i = 0; i < 12; i++) {
              final before = tester.getTopLeft(boundary).dy;
              await gesture.moveBy(const Offset(0, -8));
              await tester.pump(const Duration(milliseconds: 16));
              expect(
                tester.getTopLeft(boundary).dy,
                closeTo(before - 8, 1),
                reason: 'ready boundary follows the held pointer',
              );
            }
          } finally {
            debugOnRebuildDirtyWidget = previousRebuild;
            await gesture.up();
          }
          expect(
            readerBuilds,
            0,
            reason:
                'moving within a prepared boundary must not rebuild all HTML',
          );
          scroll.jumpTo(scroll.offset - 900);
          await settle();
          await close();
          await tester.pumpWidget(const SizedBox());
          await settle();
          const imageUrl = 'https://reader.invalid/late.png';
          final image = await tester.runAsync(() async {
            final recorder = ui.PictureRecorder();
            ui.Canvas(recorder);
            final picture = recorder.endRecording();
            final image = await picture.toImage(300, 2400);
            picture.dispose();
            return image;
          });
          final ready = Completer<ImageInfo>();
          final provider = novelRemoteImageProviderGlitch(imageUrl, {})!;
          final imageKey = await provider.obtainKey(ImageConfiguration.empty);
          ImageStreamCompleter loadImage() {
            final result = ready.future.then((image) => image.clone());
            final stream = OneFrameImageStreamCompleter(result);
            final handle = stream.keepAlive();
            unawaited(result.whenComplete(handle.dispose));
            return stream;
          }

          PaintingBinding.instance.imageCache.putIfAbsent(imageKey, loadImage);
          html = List.generate(
            80,
            (i) =>
                '<p>Paragraph $i with enough text to fill many pages.</p>${i == 25 ? '<img src="$imageUrl"/>' : ''}',
          ).join();
          db.writeTxnSync(
            () => db.chapters.putSync(
              db.chapters.getSync(id)!
                ..lastPageRead = '0.05'
                ..isRead = false,
            ),
          );
          await tester.pumpWidget(application());
          await open();
          await close();
          expect(
            PaintingBinding.instance.imageCache.containsKey(imageKey),
            false,
          );
          PaintingBinding.instance.imageCache.putIfAbsent(imageKey, loadImage);
          await open();
          final dynamic reopened = tester.state(find.byType(NovelWebView));
          final ScrollController lateScroll = reopened.scrollController;
          final bodyOffset = lateScroll.offset;
          final paragraph = find.byWidgetPredicate(
            (widget) =>
                widget is RichText &&
                widget.text.toPlainText().contains('Paragraph 0 with'),
          );
          final paragraphTop = tester.getTopLeft(paragraph.first).dy;
          final sourceImage = ImageInfo(image: image!);
          ready.complete(sourceImage);
          await settle();
          sourceImage.dispose();
          expect(
            lateScroll.offset,
            closeTo(bodyOffset, 1),
            reason: 'late image below the viewport keeps the restored body position',
          );
          expect(
            tester.getTopLeft(paragraph.first).dy,
            closeTo(paragraphTop, 1),
          );
          final list = tester
              .widget<SuperSliverList>(find.byType(SuperSliverList))
              .listController!;
          final count = novelScrollChunksGlitch(html).length;
          final chapterExtent =
              List.generate(
                count,
                (i) => list.extentForIndex(i).$1,
              ).fold<double>(0, (a, b) => a + b) -
              lateScroll.position.viewportDimension;
          final actualProgress = lateScroll.offset / chapterExtent;
          expect(
            tester.widget<Slider>(slider()).value,
            closeTo(actualProgress, 0.011),
            reason: 'display follows settled content metrics after reopen',
          );
          expect(
            find.descendant(
              of: find.byType(NovelScrollProgressBanner),
              matching: find.text('${(actualProgress * 100).toInt()} %'),
            ),
            findsOneWidget,
          );
          await close();
          await tester.pumpWidget(const SizedBox());
          await settle();
          PaintingBinding.instance.imageCache.evict(imageKey);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await settle();
      }
    },
  );

  testWidgets('a picture of a local book is a page of its own', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final picture = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder);
      final image = await recorder.endRecording().toImage(300, 420);
      return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
          .asUint8List();
    });
    final book = EpubNovel(
      name: 'Book',
      chapters: const [],
      images: [EpubResource(name: 'images/pic.png', content: picture!)],
      stylesheets: const [],
    );
    final html = List.generate(
      30,
      (i) =>
          '<p>Paragraph $i.</p>${i == 2 ? '<p><img src="images/pic.png"/></p>' : ''}',
    ).join();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          getHtmlContentProvider.overrideWith(
            (ref, chapter) async => (html, book),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NovelReaderView(chapterId: chapter.id!),
        ),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    final dynamic state = tester.state(find.byType(NovelWebView));
    final List<String> pages = state.cachedPagination.pages;
    final page = pages.singleWhere((page) => page.contains('<img'));
    expect(page, isNot(contains('Paragraph')));
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  });
}
