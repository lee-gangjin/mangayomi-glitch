import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/glitch/modules/reader_common/reader_chapter_turn_glitch.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';
import 'package:shiori/shiori.dart';

import 'dart:io';

import 'package:mangayomi/glitch/modules/novel/utils/novel_prepared_chapter_glitch.dart';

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

  for (final mode in [
    ReaderMode.ltr,
    ReaderMode.rtl,
    ReaderMode.verticalContinuous,
  ]) {
    testWidgets('preparation does not stop a held drag or its inertia in $mode', (
      tester,
    ) async {
      File('${directory.path}/${NovelDefaultsStoreGlitch.fileName}')
          .writeAsStringSync('{"skip_chapter_page":true}');
      db.writeTxnSync(() {
        final settings = db.settings.where().findFirstSync()!;
        settings.personalReaderModeList!.first.readerMode = mode;
        db.settings.putSync(settings);
      });
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final slow = Completer<void>();
      final html = List.generate(
        40,
        (i) =>
            '<p>Chapter text paragraph $i with enough words to fill pages.</p>',
      ).join();
      var requests = 0;
      Future<void> settle() async {
        for (var i = 0; i < 60; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 1)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            novelChapterContentProviderGlitch.overrideWith((ref, id) async {
              if (id == chapter.id) {
                requests++;
                await slow.future;
              }
              return (html, null);
            }),
          ],
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NovelReaderView(chapterId: chapters[1].id!),
          ),
        ),
      );
      await settle();
      final dynamic state = tester.state(find.byType(NovelWebView));
      final ScrollController controller = mode.isContinuous
          ? state.scrollController
          : state.spreadController;
      final viewport = tester.element(find.byType(Scrollable).first);
      final direction = mode.isContinuous
          ? const Offset(0, 1)
          : Offset(mode.isRTL ? -1 : 1, 0);
      final gesture = await tester.startGesture(const Offset(195, 400));
      await gesture.moveBy(
        direction * 180,
        timeStamp: const Duration(milliseconds: 100),
      );
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveBy(
        direction * 160,
        timeStamp: const Duration(milliseconds: 116),
      );
      await tester.pump(const Duration(milliseconds: 16));
      // Pages joining before the reader renumber the paged view; the page under the finger is what must stay.
      double place() => mode.isContinuous
          ? controller.offset
          : (controller as PageController).page!;
      final held = place();
      final start = controller.offset;
      expect(state.isUserDragging, true);
      final preparing = tester.getRect(find.byType(ShioriReaderBoundary).first);
      expect(preparing.overlaps(const Rect.fromLTWH(0, 0, 390, 844)), true);
      slow.complete();
      await settle();
      expect(place(), closeTo(held, 0.01));
      final moved = controller.offset - start;
      await gesture.moveBy(
        direction * 20,
        timeStamp: const Duration(milliseconds: 1400),
      );
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveBy(
        direction * 40,
        timeStamp: const Duration(milliseconds: 1416),
      );
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveBy(
        direction * 40,
        timeStamp: const Duration(milliseconds: 1432),
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.offset - moved, lessThan(start - 20));
      await gesture.up(timeStamp: const Duration(milliseconds: 1433));
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.position.isScrollingNotifier.value, true);
      final ballistic = controller.offset;
      await tester.pump(const Duration(milliseconds: 16));
      expect((controller.offset - ballistic).abs(), greaterThan(0));
      expect(
        (controller.offset - ballistic).abs(),
        lessThan(controller.position.viewportDimension / 2),
      );
      await settle();
      expect(requests, 1);
      expect(tester.element(find.byType(Scrollable).first), same(viewport));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle();
    });

    testWidgets(
      'completed and partial resume survive list and previous in $mode',
      (tester) async {
        db.writeTxnSync(() {
          final settings = db.settings.where().findFirstSync()!;
          settings.personalReaderModeList!.first.readerMode = mode;
          db.settings.putSync(settings);
          chapter
            ..lastPageRead = '1'
            ..isRead = true;
          db.chapters.putSync(chapter);
          chapters[1].lastPageRead = '0.45';
          db.chapters.putSync(chapters[1]);
        });
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final html = List.generate(
          80,
          (i) => '<p>Paragraph $i: enough text to fill many pages.</p>',
        ).join();
        Future<void> settle() async {
          for (var i = 0; i < 70; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 1)),
            );
            await tester.pump(const Duration(milliseconds: 20));
          }
        }

        Widget reader() => ProviderScope(
          overrides: [
            novelChapterContentProviderGlitch.overrideWith(
              (ref, id) async => (html, null),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NovelReaderView(chapterId: chapter.id!),
          ),
        );
        await tester.pumpWidget(reader());
        await settle();
        dynamic state = tester.state(find.byType(NovelWebView));
        ReaderChapterTurnGlitch turn() =>
            tester.widget(find.byType(ReaderChapterTurnGlitch));
        expect(state.chapter.id, chapter.id);
        expect(state.offset, greaterThan(0.9));
        turn().select(db.chapters.getSync(chapters[1].id!)!);
        await settle();
        expect(state.chapter.id, chapters[1].id);
        expect(state.offset, closeTo(0.45, 0.12));
        turn().turn(false);
        await settle();
        expect(state.chapter.id, chapter.id);
        expect(state.offset, greaterThan(0.9));
        turn().select(chapters.last);
        await settle();
        expect(state.chapter.id, chapters.last.id);
        turn().select(db.chapters.getSync(chapter.id!)!);
        await settle();
        expect(state.chapter.id, chapter.id);
        expect(state.offset, greaterThan(0.9));
        await tester.pumpWidget(const SizedBox());
        await settle();
        await tester.pumpWidget(reader());
        await settle();
        state = tester.state(find.byType(NovelWebView));
        expect(state.chapter.id, chapter.id);
        expect(state.offset, greaterThan(0.9));
        await tester.pumpWidget(const SizedBox());
        await settle();
      },
    );

    testWidgets("one viewport crosses chapters in $mode", (tester) async {
      db.writeTxnSync(() {
        final settings = db.settings.where().findFirstSync()!;
        settings.personalReaderModeList!.first.readerMode = mode;
        db.settings.putSync(settings);
      });
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final html = List.generate(
        30,
        (i) => "<p>Paragraph $i: enough text to fill a few pages.</p>",
      ).join();
      final requests = <int>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            novelChapterContentProviderGlitch.overrideWith((ref, id) async {
              requests.add(id);
              return (
                html.replaceAll("Paragraph", "Chapter $id paragraph"),
                null,
              );
            }),
          ],
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NovelReaderView(chapterId: chapter.id!),
          ),
        ),
      );
      final dynamic state = tester.state(find.byType(NovelWebView));
      Future<void> settle() async {
        for (var i = 0; i < 60; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 1)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      await settle();
      expect(state.scrolled, true);
      final viewport = tester.element(find.byType(Scrollable).first);
      // Opened on its first page: no neighbour is asked for until the page between the two is on show.
      expect(requests, [chapter.id]);
      Object? preparedPages() => mode.isContinuous
          ? null
          : ProviderScope.containerOf(tester.element(find.byType(NovelWebView)))
                .read(novelPreparedChapterProviderGlitch)
                .paginations
                .entries
                .firstWhere(
                  (entry) => (entry.key as dynamic).$1 == chapters[1].id,
                )
                .value;
      expect(
        chapters
            .skip(1)
            .every((c) => db.chapters.getSync(c.id!)!.lastPageRead == "0"),
        true,
      );
      if (mode.isContinuous) {
        final ScrollController scroll = state.scrollController;
        scroll.jumpTo(400);
        await settle();
        final paragraphs = find
            .byType(RichText)
            .evaluate()
            .map((e) => e.renderObject)
            .whereType<RenderParagraph>();
        final shown = paragraphs.firstWhere(
          (p) =>
              p.text.toPlainText().contains('paragraph') &&
              p.localToGlobal(Offset.zero).dy <= 1 &&
              p.localToGlobal(Offset.zero).dy + p.size.height > 1,
        );
        final text = shown.text.toPlainText();
        final y = shown.localToGlobal(Offset.zero).dy;
        ProviderScope.containerOf(tester.element(find.byType(NovelWebView)))
            .read(novelFontSizeStateProvider.notifier)
            .set(22);
        await settle();
        final restored = find
            .byType(RichText)
            .evaluate()
            .map((e) => e.renderObject)
            .whereType<RenderParagraph>()
            .firstWhere((p) => p.text.toPlainText() == text);
        expect(restored.localToGlobal(Offset.zero).dy, closeTo(y, 1));
        expect(state.chapter.id, chapter.id);
      }
      for (var i = 0; i < 30 && state.chapter.id == chapter.id; i++) {
        if (mode.isContinuous) {
          final ScrollController scroll = state.scrollController;
          scroll.jumpTo(
            (scroll.offset + 300).clamp(0, scroll.position.maxScrollExtent),
          );
        } else {
          await tester.drag(
            find.byType(PageView),
            Offset(mode.isRTL ? 330 : -330, 0),
          );
        }
        await tester.pump();
        await settle();
      }
      expect(state.chapter.id, chapters[1].id);
      if (!mode.isContinuous) {
        expect(state.cachedPagination, same(preparedPages()));
      }
      expect(tester.element(find.byType(Scrollable).first), same(viewport));
      expect(requests.where((id) => id == chapters[1].id).length, 1);
      for (var i = 0; i < 30 && state.chapter.id != chapter.id; i++) {
        if (mode.isContinuous) {
          final ScrollController scroll = state.scrollController;
          scroll.jumpTo(
            (scroll.offset - 300).clamp(0, scroll.position.maxScrollExtent),
          );
        } else {
          await tester.drag(
            find.byType(PageView),
            Offset(mode.isRTL ? -330 : 330, 0),
          );
        }
        await tester.pump();
        await settle();
      }
      expect(state.chapter.id, chapter.id);
      expect(tester.element(find.byType(Scrollable).first), same(viewport));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle();
    });
  }
  testWidgets(
    'the chapter page turns on a tap like any page, and its button still works',
    (tester) async {
      db.writeTxnSync(() {
        final settings = db.settings.where().findFirstSync()!;
        settings.personalReaderModeList!.first.readerMode = ReaderMode.ltr;
        db.settings.putSync(settings);
      });
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final html = List.generate(6, (i) => '<p>Short paragraph $i.</p>').join();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            novelChapterContentProviderGlitch.overrideWith(
              (ref, id) async => (html, null),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NovelReaderView(chapterId: chapters[1].id!),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 60; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 1)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      await settle();
      final dynamic state = tester.state(find.byType(NovelWebView));
      final button = find.widgetWithText(ShioriButton, 'Next chapter');
      // One page of text, then the chapter page; a tap on the right edge turns both.
      await tester.tapAt(const Offset(370, 420));
      await settle();
      expect(button.hitTestable(), findsOneWidget);
      expect(state.chapter.id, chapters[1].id);
      await tester.tapAt(const Offset(370, 420));
      await settle();
      expect(state.chapter.id, chapters[2].id);
      await tester.tapAt(const Offset(20, 420));
      await settle();
      expect(button.hitTestable(), findsOneWidget);
      await tester.tap(button.hitTestable());
      await settle();
      expect(state.chapter.id, chapters[2].id);
      expect(button.hitTestable(), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle();
    },
  );

  testWidgets(
    "pending keeps the current page, retries once, and ignores a canceled destination",
    (tester) async {
      final slow = Completer<(String, dynamic)>();
      final late = Completer<(String, dynamic)>();
      var attempts = 0;
      final html = List.generate(20, (i) => "<p>Text paragraph $i.</p>").join();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            novelChapterContentProviderGlitch.overrideWith((ref, id) async {
              if (id == chapters[1].id && ++attempts == 1) {
                await slow.future;
              }
              if (id == chapters[2].id) {
                await late.future;
              }
              return (html, null);
            }),
          ],
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NovelWebView(
              chapter: chapter,
              result: AsyncData((html, null)),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 80; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 1)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      await settle();
      final dynamic state = tester.state(find.byType(NovelWebView));
      final viewport = tester.element(find.byType(PageView));
      void turn(bool next) => tester
          .widget<ReaderChapterTurnGlitch>(find.byType(ReaderChapterTurnGlitch))
          .turn(next);
      turn(true);
      turn(true);
      await settle();
      expect(state.chapter.id, chapter.id);
      expect(attempts, 1);
      slow.completeError(StateError("synthetic source failure"));
      await settle();
      expect(state.chapter.id, chapter.id);
      expect(find.textContaining("synthetic source failure"), findsWidgets);
      await tester.tap(find.text("Retry").last);
      await settle();
      expect(attempts, 2);
      expect(state.chapter.id, chapters[1].id);
      expect(tester.element(find.byType(PageView)), same(viewport));
      turn(true);
      await tester.pump();
      turn(false);
      await settle();
      expect(state.chapter.id, chapter.id);
      late.complete((html, null));
      await settle();
      expect(state.chapter.id, chapter.id);
      expect(db.chapters.getSync(chapters[2].id!)!.lastPageRead, "0");
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle();
    },
  );
}
