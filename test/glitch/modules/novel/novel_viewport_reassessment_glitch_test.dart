import 'package:mangayomi/glitch/modules/novel/novel_translate_view_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/reader_chapter_turn_glitch.dart';

import 'package:go_router/go_router.dart';
import 'package:mangayomi/glitch/modules/novel/novel_route_glitch.dart';

import 'package:mangayomi/modules/novel/widgets/novel_bottom_bar.dart';
import 'package:mangayomi/modules/novel/widgets/novel_html_content.dart';

import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';

import 'dart:io';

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
import 'package:mangayomi/providers/reader_state_provider.dart';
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
      for (var i = 2; i <= 6; i++) {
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
    'distinct middle chapters retain body, live indicators and reopen ownership',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final mode in [
        ReaderMode.ltr,
        ReaderMode.rtl,
        ReaderMode.verticalContinuous,
      ]) {
        final id = chapters[1].id!;
        db.writeTxnSync(() {
          final settings = db.settings.where().findFirstSync()!;
          settings.personalReaderModeList!.first.readerMode = mode;
          db.settings.putSync(settings);
          for (final c in chapters) {
            db.chapters.putSync(
              db.chapters.getSync(c.id!)!
                ..lastPageRead = c.id == id ? '0.2' : '0'
                ..isRead = false,
            );
          }
        });
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, _) => Scaffold(
                body: TextButton(
                  onPressed: () =>
                      context.pushNamed('novelReaderView', extra: id),
                  child: const Text('Open'),
                ),
              ),
            ),
            novelReaderRouteGlitch(
              (id) => NovelReaderView(key: ValueKey(id), chapterId: id),
            ),
          ],
        );
        addTearDown(router.dispose);
        String html(int id) => List.generate(
          180,
          (i) =>
              '<p>Chapter$id Paragraph$i has distinct text for the actual viewport anchor and progress.</p>',
        ).join();
        final subscribed = <int>{};
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              getHtmlContentProvider.overrideWith((ref, chapter) async {
                subscribed.add(chapter.id!);
                ref.onDispose(() => subscribed.remove(chapter.id));
                return (html(chapter.id!), null);
              }),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
            ),
          ),
        );
        Future<void> drain() async {
          var done = false;
          dbWriteQueue
              .run(() {})
              .then((_) => dbWriteQueue.run(() {}))
              .then((_) => done = true);
          for (var i = 0; i < 500 && !done; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          expect(done, isTrue);
        }

        Future<void> settle() async {
          for (var i = 0; i < 100; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 1)),
            );
            await tester.pump(const Duration(milliseconds: 16));
          }
          await drain();
        }

        String visible() => tester
            .widgetList<RichText>(find.byType(RichText))
            .where((w) {
              if (!w.text.toPlainText().contains(' Paragraph')) return false;
              final rect = tester.getRect(find.byWidget(w));
              return rect.bottom > 50 &&
                  rect.top < 750 &&
                  rect.right > 0 &&
                  rect.left < 390;
            })
            .map((w) => w.text.toPlainText())
            .join(' | ');
        dynamic state() => tester.state(find.byType(NovelWebView));
        final slider = find.descendant(
          of: find.byType(NovelBottomBar),
          matching: find.byType(Slider),
        );
        void check(int chapterId, double progress) {
          expect(
            visible(),
            contains('Chapter$chapterId Paragraph'),
            reason: 'physical body identifies the chapter independently of progress state',
          );
          expect(state().chapter.id, chapterId);
          expect(
            tester
                .widget<NovelBottomBar>(find.byType(NovelBottomBar))
                .chapter
                .id,
            chapterId,
          );
          expect(tester.widget<Slider>(slider).value, closeTo(progress, .03));
          final dynamic reader = state();
          final label = mode.isContinuous
              ? '${(reader.offset * 100).toInt()} %'
              : reader.cachedPagination.pageLabelForIndex(
                  reader.currentSpreadIndex,
                );
          expect(
            find.descendant(
              of: find.byType(NovelScrollProgressBanner),
              matching: find.text(label),
            ),
            findsOneWidget,
          );
        }

        Future<void> close() async {
          if (!tester
              .widget<NovelBottomBar>(find.byType(NovelBottomBar))
              .isVisible) {
            await tester.tapAt(const Offset(195, 400));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
          }
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          await drain();
          expect(find.byType(NovelWebView), findsNothing);
        }

        await tester.tap(find.text('Open'));
        await settle();
        check(id, .2);
        final firstState = state();
        tester.widget<Slider>(slider).onChanged!(.65);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final saved = state().offset as double;
        check(id, saved);
        await close();
        expect(
          double.parse(db.chapters.getSync(id)!.lastPageRead!),
          closeTo(saved, .001),
        );
        await tester.tap(find.text('Open'));
        await settle();
        expect(identical(firstState, state()), isFalse);
        check(id, saved);
        for (final next in [
          mode.isContinuous ? ReaderMode.ltr : ReaderMode.verticalContinuous,
          mode,
        ]) {
          List<int> shown() => [
            for (final match in RegExp(
              'Chapter$id Paragraph(\\d+) ',
            ).allMatches(visible()))
              int.parse(match.group(1)!),
          ];
          final reading = shown().first;
          tester
              .widget<NovelBottomBar>(find.byType(NovelBottomBar))
              .onLayoutModeCycled(next, PageMode.onePage);
          for (var i = 0; i < 4; i++) {
            await tester.pump(const Duration(milliseconds: 16));
            expect(
              tester.takeException(),
              isNull,
              reason: 'a layout of the other view kind is never read as pages',
            );
          }
          await settle();
          expect(state().chapter.id, id);
          expect(state().offset, closeTo(saved, .08));
          expect(
            shown().first,
            inInclusiveRange(reading - 12, reading),
            reason: 'the other view opens on the paragraph being read',
          );
          expect(shown().last, greaterThanOrEqualTo(reading - 1));
        }
        if (mode.isContinuous) {
          tester.widget<Slider>(slider).onChanged!(0);
          await settle();
          final backward = await tester.startGesture(const Offset(195, 400));
          for (var i = 0; i < 8; i++) {
            await backward.moveBy(const Offset(0, 200));
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(
            state().chapter.id,
            id,
            reason: 'the chapter under a held finger takes over once it lifts',
          );
          final generating = tester
              .widgetList<NovelTranslateViewGlitch>(
                find.byType(NovelTranslateViewGlitch),
              )
              .where((w) => !w.cacheOnly)
              .map((w) => w.chapter.id);
          expect(
            generating,
            [id],
            reason: 'drag changes display ownership without enabling adjacent paid work',
          );
          await backward.up();
          await settle();
          check(chapters.first.id!, 1);
          expect(
            subscribed,
            isNot(contains(chapters[2].id)),
            reason: 'the two-away source is released once the reader settles',
          );
          expect(
            tester
                .widgetList<NovelTranslateViewGlitch>(
                  find.byType(NovelTranslateViewGlitch),
                )
                .where((w) => !w.cacheOnly)
                .single
                .chapter
                .id,
            chapters.first.id,
          );
          tester
              .widget<ReaderChapterTurnGlitch>(
                find.byType(ReaderChapterTurnGlitch),
              )
              .select(chapters[1]);
          await settle();
          for (var round = 0; round < 4; round++) {
            final forward = round.isEven;
            tester.widget<Slider>(slider).onChanged!(forward ? 1 : 0);
            await settle();
            expect(
              state().chapter.id,
              forward ? chapters[1].id : chapters[2].id,
              reason:
                  'seek stays in its requested middle chapter on round $round',
            );
            final gesture = await tester.createGesture();
            await gesture.down(
              const Offset(195, 400),
              timeStamp: Duration(milliseconds: round * 4000),
            );
            for (var step = 1; step <= 60; step++) {
              await gesture.moveBy(
                Offset(0, forward ? -30 : 30),
                timeStamp: Duration(milliseconds: round * 4000 + step * 16),
              );
              await tester.pump(const Duration(milliseconds: 16));
            }
            await gesture.up(
              timeStamp: Duration(milliseconds: round * 4000 + 61 * 16),
            );
            // The chapter under the reader takes over when the inertia has run out.
            for (var i = 0; i < 400 && state().isUserDragging; i++) {
              await tester.pump(const Duration(milliseconds: 16));
            }
            await settle();
            expect(
              state().chapter.id,
              forward ? chapters[2].id : chapters[1].id,
            );
            final progress = state().offset as double;
            expect(
              progress,
              forward ? lessThan(.25) : greaterThan(.75),
              reason:
                  'same bounded drag and inertia must not jump deep into the chapter on round $round',
            );
          }
        }
        tester
            .widget<ReaderChapterTurnGlitch>(
              find.byType(ReaderChapterTurnGlitch),
            )
            .select(chapters.last);
        await settle();
        check(chapters.last.id!, 0);
        expect(
          subscribed.every(
            (id) => [chapters[4].id, chapters[5].id].contains(id),
          ),
          isTrue,
          reason: 'far navigation releases old source subscriptions',
        );
        tester
            .widget<ReaderChapterTurnGlitch>(
              find.byType(ReaderChapterTurnGlitch),
            )
            .select(chapters[1]);
        await settle();
        check(
          chapters[1].id!,
          double.parse(db.chapters.getSync(chapters[1].id!)!.lastPageRead!),
        );
        expect(
          subscribed.every(
            (id) => chapters.take(3).any((chapter) => chapter.id == id),
          ),
          isTrue,
        );
        if (mode.isContinuous) {
          // Font changes and a rotation that overlap their layouts keep the paragraph on top.
          String top() => visible().split(' has distinct').first;
          final fonts = ProviderScope.containerOf(
            tester.element(find.byType(NovelWebView)),
          ).read(novelFontSizeStateProvider.notifier);
          final size = state().fontSize as int;
          final before = top();
          for (final step in <void Function()>[
            () => fonts.set(size + 8),
            () => fonts.set(size),
            () => tester.view.physicalSize = const Size(844, 390),
            () => tester.view.physicalSize = const Size(390, 844),
          ]) {
            step();
            for (var i = 0; i < 30; i++) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 1)),
              );
              await tester.pump(const Duration(milliseconds: 16));
            }
          }
          await settle();
          await settle();
          expect(top(), before);
          tester
              .widget<NovelBottomBar>(find.byType(NovelBottomBar))
              .onProgress(1);
          await settle();
          expect(visible(), contains('Paragraph179 '));
        }
        await close();
        await tester.pumpWidget(const SizedBox());
        await settle();
        expect(subscribed, isEmpty);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
