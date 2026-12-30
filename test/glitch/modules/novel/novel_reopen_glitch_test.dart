import 'package:mangayomi/glitch/providers/page_curl_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_curl_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/widgets/page_transition_row_glitch.dart';

import 'dart:async';
import 'dart:ui' as ui;

import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:mangayomi/modules/novel/utils/novel_paginator.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/glitch/modules/novel/novel_route_glitch.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';

import 'package:mangayomi/modules/novel/widgets/novel_bottom_bar.dart';
import 'package:mangayomi/modules/novel/widgets/novel_html_content.dart';

import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/glitch/modules/novel/novel_chapter_boundary_glitch.dart';

import 'package:mangayomi/src/rust/api/epub.dart';

import 'package:mangayomi/services/get_html_content.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'novel_reader_harness_glitch.dart';
import '../../repositories/settle_database_glitch.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/novel/novel_reader_controller_provider.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/novel_defaults_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/novel/widgets/novel_settings_glitch.dart';
import 'package:mangayomi/modules/novel/novel_reader_view.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:material_ui/material_ui.dart';

class _CountingController extends NovelReaderController {
  final history = <int>[];
  bool failNext = false;

  @override
  Future<void> setHistoryUpdate({int elapsedSeconds = 0}) async {
    history.add(elapsedSeconds);
    if (failNext) {
      failNext = false;
      throw StateError('synthetic write failure');
    }
    await super.setHistoryUpdate(elapsedSeconds: elapsedSeconds);
  }
}

void main() {
  novelReaderHarnessGlitch(count: 4);
  testWidgets(
    'UI close and cold reopen preserve body and indicators in every mode',
    (tester) async {
      for (final mode in [ReaderMode.ltr, ReaderMode.verticalContinuous]) {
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
        Future<void> settle() async {
          for (var i = 0; i < 60; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 1)),
            );
            await tester.pump(const Duration(milliseconds: 16));
          }
          await settleDatabaseGlitch(tester);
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
              novelReaderControllerProvider.overrideWith2(
                (_) => _CountingController(),
              ),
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
          await settleDatabaseGlitch(tester);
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
        tester
            .widget<NovelBottomBar>(find.byType(NovelBottomBar))
            .onOpenSettings();
        await settle();
        expect(find.text('Glitch'), findsNothing);
        expect(find.byType(NovelDefaultsTilesGlitch), findsOneWidget);
        final transition = find.byType(PageTransitionRowGlitch);
        expect(
          find.descendant(
            of: transition,
            matching: find.text('Page transition'),
          ),
          mode.isContinuous ? findsNothing : findsOneWidget,
        );
        final tabs = find.byType(Tab);
        expect(tester.widget<Tab>(tabs.last).text, 'Translation');
        final bar = tester.widget<NovelBottomBar>(find.byType(NovelBottomBar));
        expect(tabs, findsNWidgets(bar.ttsSupported ? 4 : 3));
        await tester.tap(tabs.at(1));
        await settle();
        expect(find.byType(NovelReaderSettingsGlitch), findsNothing);
        await tester.ensureVisible(tabs.last);
        await tester.tap(tabs.last);
        await settle();
        final translation = tester.widget<NovelReaderSettingsGlitch>(
          find.byType(NovelReaderSettingsGlitch),
        );
        expect(translation.mangaId, chapter.mangaId);
        expect(translation.chapter?.id, chapter.id);
        expect(find.text('AI API'), findsOneWidget);
        expect(find.text('Text recognition'), findsNothing);
        Navigator.of(tester.element(find.byType(Tab).first)).pop();
        await settle();
        check(0.2);
        final firstState = tester.state(find.byType(NovelWebView));
        tester.widget<Slider>(slider()).onChanged!(0.6);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        check(0.6);
        await settleDatabaseGlitch(tester);
        final first =
            (firstState as dynamic).readerController as _CountingController;
        first.history.clear();
        await close();
        expect(
          first.history.length,
          1,
          reason: 'successful pop and dispose share one history write',
        );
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
        await settleDatabaseGlitch(tester);
        final dynamic replaced = tester.state(find.byType(NovelWebView));
        final controller = replaced.readerController as _CountingController;
        controller.history.clear();
        await tester.pumpWidget(const SizedBox());
        await settle();
        expect(
          controller.history.length,
          1,
          reason: 'forced disposal still saves history',
        );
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
        if (!mode.isContinuous) {
          final scope = ProviderScope.containerOf(
            tester.element(find.byType(NovelWebView)),
            listen: false,
          );
          var saved = false;
          unawaited(
            scope
                .read(pageCurlProviderGlitch.notifier)
                .select(PageTransitionGlitch.flipbook, novel: true, mode: mode)
                .then((_) => saved = true),
          );
          await pumpNovelUntilGlitch(tester, () => saved);
          expect(saved, isTrue);
          await tester.pump();
          final page = tester.widget<PageView>(find.byType(PageView));
          final curl = PageCurlGlitch.of(page.controller!);
          expect(curl.on, isTrue);
          final gesture = await tester.startGesture(const Offset(310, 400));
          await gesture.moveBy(const Offset(-32, 0));
          await tester.pump();
          await gesture.moveBy(const Offset(-60, 10));
          await tester.pump();
          expect(curl.pair, isNotNull);
          await gesture.cancel();
          await settle();
          check(before);
          expect(curl.images, isEmpty);
          expect(curl.shader, isNull);
        }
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
        final retry = moving.readerController as _CountingController;
        retry.history.clear();
        retry.failNext = true;
        await close();
        expect(retry.history, hasLength(2));
        expect(retry.history.first, retry.history.last);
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
          final banner = find.byType(NovelScrollProgressBanner);
          final labels = <String>{};
          var bannerBuilds = 0;
          final finger = await tester.startGesture(const Offset(195, 400));
          labels.add('${(reader.offset * 100).clamp(0, 100).toInt()} %');
          debugOnRebuildDirtyWidget = (element, builtOnce) {
            previousRebuild?.call(element, builtOnce);
            if (element.widget is Consumer &&
                element
                        .findAncestorWidgetOfExactType<
                          NovelScrollProgressBanner
                        >() !=
                    null) {
              bannerBuilds++;
            }
          };
          try {
            for (var i = 0; i < 40; i++) {
              await finger.moveBy(const Offset(0, 6));
              await tester.pump(const Duration(milliseconds: 16));
              final label = '${(reader.offset * 100).clamp(0, 100).toInt()} %';
              labels.add(label);
              expect(
                find.descendant(of: banner, matching: find.text(label)),
                findsWidgets,
                reason: 'the banner follows the held pointer',
              );
            }
          } finally {
            debugOnRebuildDirtyWidget = previousRebuild;
            await finger.up();
          }
          expect(labels.length, greaterThan(1));
          expect(
            bannerBuilds,
            lessThanOrEqualTo(labels.length * banner.evaluate().length),
            reason: 'the banner is drawn again only when its label changes',
          );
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
          final provider = ResizeImage(
            novelRemoteImageProviderGlitch(imageUrl, {})!,
            width: 390,
          );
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
    await settleDatabaseGlitch(tester);
  });
}
