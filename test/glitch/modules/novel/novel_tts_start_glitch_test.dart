import 'package:flutter/rendering.dart';
import 'package:mangayomi/glitch/modules/reader_common/reader_chapter_turn_glitch.dart';
import 'package:mangayomi/modules/novel/tts/novel_tts_service.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';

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
  final spoken = <String>[];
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
    spoken.clear();
    directory = Directory.systemTemp.createTempSync('novel-tts-');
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
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        if (call.method == 'speak') {
          final text = call.arguments;
          spoken.add(text is Map ? text['text'] as String : text as String);
        }
        return name == 'flutter_tts' ? 1 : false;
      });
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
    'background playback reads on without frames and the reader follows',
    (tester) async {
      File('${directory.path}/${NovelDefaultsStoreGlitch.fileName}')
          .writeAsStringSync('{"tts_auto_next":true,"tts_background":true}');
      NovelDefaultsGlitch.current = const NovelDefaultsConfigGlitch(
        ttsAutoNext: true,
        ttsBackground: true,
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      void lifecycle(Iterable<AppLifecycleState> states) =>
          states.forEach(tester.binding.handleAppLifecycleStateChanged);
      const background = [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ];
      var away = false;
      addTearDown(() {
        if (away) lifecycle(background.reversed);
        lifecycle([AppLifecycleState.resumed]);
      });
      Future<void> settle() async {
        for (var i = 0; i < 40; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      Future<void> complete() =>
          tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            'flutter_tts',
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall('speak.onComplete'),
            ),
            (_) {},
          );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            novelChapterContentProviderGlitch.overrideWith(
              (ref, id) async => ('<p>Text of $id.</p>', null),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NovelReaderView(chapterId: chapter.id!),
          ),
        ),
      );
      await settle();
      final dynamic state = tester.state(find.byType(NovelWebView));
      state.setState(() => state.showTts = true);
      await settle();
      expect(spoken, ['Text of ${chapter.id}.']);

      lifecycle(background);
      away = true;
      expect(tester.binding.framesEnabled, isFalse);
      await complete();
      await settle();
      expect(spoken.last, 'Text of ${chapters[1].id}.');
      await complete();
      await settle();
      expect(spoken, [for (final c in chapters.take(3)) 'Text of ${c.id}.']);
      expect(NovelTtsService.instance.state, TtsState.playing);
      expect(state.chapter.id, chapter.id);
      expect(novelTtsElsewhereGlitch, isTrue);
      expect(db.chapters.getSync(chapter.id!)!.isRead, isTrue);
      expect(db.chapters.getSync(chapters[1].id!)!.isRead, isTrue);
      expect(db.chapters.getSync(chapters[2].id!)!.isRead, isNot(true));

      lifecycle([...background.reversed.skip(1), AppLifecycleState.resumed]);
      away = false;
      await settle();
      expect(state.chapter.id, chapters[2].id);
      expect(novelTtsElsewhereGlitch, isFalse);
      expect(NovelTtsService.instance.state, TtsState.playing);
      expect(spoken, hasLength(3));
      expect(db.chapters.getSync(chapter.id!)!.isRead, isTrue);
      expect(db.chapters.getSync(chapters[1].id!)!.isRead, isTrue);

      await complete();
      await settle();
      expect(spoken.last, 'Text of ${chapters[3].id}.');
      expect(state.chapter.id, chapters[3].id);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle();
    },
    skip: Platform.isLinux,
  );

  for (final (mode, action) in [
    (ReaderMode.verticalContinuous, 'continue'),
    (ReaderMode.ltr, 'continue'),
    (ReaderMode.ltr, 'stop'),
    (ReaderMode.ltr, 'pause'),
    (ReaderMode.ltr, 'skip'),
    (ReaderMode.ltr, 'manual'),
    (ReaderMode.ltr, 'exit'),
    (ReaderMode.ltr, 'load failure'),
  ]) {
    testWidgets('natural completion $action through the reader in $mode', (
      tester,
    ) async {
      db.writeTxnSync(() {
        final settings = db.settings.where().findFirstSync()!;
        settings.personalReaderModeList!.first.readerMode = mode;
        db.settings.putSync(settings);
      });
      File(
        '${directory.path}/${NovelDefaultsStoreGlitch.fileName}',
      ).writeAsStringSync('{"tts_auto_next":true,"tts_next_delay_seconds":1}');
      NovelDefaultsGlitch.current = const NovelDefaultsConfigGlitch(
        ttsAutoNext: true,
        ttsNextDelaySeconds: 1,
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Future<void> settle() async {
        for (var i = 0; i < 40; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            novelChapterContentProviderGlitch.overrideWith((ref, id) async {
              if (id != chapter.id && action == 'load failure') {
                throw StateError('load failed');
              }
              return (
                id == chapter.id
                    ? '<p>First chapter.</p>'
                    : '<p>Next chapter starts.</p><p>Next chapter ends.</p>',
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
      await settle();
      final dynamic state = tester.state(find.byType(NovelWebView));
      if (Platform.isLinux) {
        expect(novelTtsCompletedGlitch!(), isTrue);
      } else {
        state.setState(() => state.showTts = true);
        await settle();
        expect(spoken, ['First chapter.']);
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter_tts',
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('speak.onComplete'),
          ),
          (_) {},
        );
      }
      if (action == 'stop') await NovelTtsService.instance.stop();
      if (action == 'pause') await NovelTtsService.instance.pause();
      if (action == 'skip') await NovelTtsService.instance.skipNext();
      if (action == 'manual') {
        tester
            .widget<ReaderChapterTurnGlitch>(
              find.byType(ReaderChapterTurnGlitch),
            )
            .select(chapters[2]);
      }
      if (action == 'exit') await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 999));
      if (action != 'manual') expect(state.chapter.id, chapter.id);
      await tester.pump(const Duration(milliseconds: 1));
      await settle();
      expect(
        state.chapter.id,
        action == 'continue'
            ? chapters[1].id
            : action == 'manual'
            ? chapters[2].id
            : chapter.id,
      );
      if (action != 'continue' && !Platform.isLinux) {
        expect(spoken, ['First chapter.']);
        expect(
          NovelTtsService.instance.state,
          action == 'pause' ? TtsState.paused : TtsState.stopped,
        );
      }
      if (action == 'continue' && !Platform.isLinux) {
        expect(spoken, ['First chapter.', 'Next chapter starts.']);
        expect(NovelTtsService.instance.state, TtsState.playing);
        expect(NovelTtsService.instance.currentIndex, 0);
        expect(state.showTts, isTrue);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle();
      expect(novelTtsCompletedGlitch, isNull);
      expect(novelTtsCancelGlitch, isNull);
    });
  }

  for (final mode in [ReaderMode.verticalContinuous, ReaderMode.ltr]) {
    testWidgets('reading aloud starts and resumes at the screen in $mode', (
      tester,
    ) async {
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
        200,
        (i) =>
            '<p>${List.filled(i.isEven ? 12 : 30, 'P$i word').join(' ')}</p>',
      ).join();
      Future<void> settle() async {
        for (var i = 0; i < 60; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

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
            home: NovelReaderView(chapterId: chapter.id!),
          ),
        ),
      );
      await settle();
      final dynamic state = tester.state(find.byType(NovelWebView));
      final ScrollController controller = mode.isContinuous
          ? state.scrollController
          : state.spreadController;
      final screen = tester.getRect(find.byType(Scrollable).first);
      int block(String text) =>
          int.parse(RegExp(r'P(\d+) ').firstMatch(text)!.group(1)!);
      Rect rect(RenderParagraph p) => p.localToGlobal(Offset.zero) & p.size;
      List<RenderParagraph> shown() =>
          tester
              .renderObjectList<RenderParagraph>(
                find.byWidgetPredicate(
                  (w) =>
                      w is RichText &&
                      RegExp(r'P\d+ word').hasMatch(w.text.toPlainText()),
                ),
              )
              .where(
                (p) =>
                    rect(p).bottom > screen.top + 1 &&
                    rect(p).top < screen.bottom &&
                    rect(p).right > screen.left + 1 &&
                    rect(p).left < screen.right,
              )
              .toList()
            ..sort((a, b) => rect(a).top.compareTo(rect(b).top));
      int top() => block(shown().first.text.toPlainText());
      Future<void> move(double scroll, int page) async {
        mode.isContinuous
            ? controller.jumpTo(scroll)
            : (controller as PageController).jumpToPage(page);
        await settle();
      }

      await move(6100, 4);
      final first = top();
      final place = controller.offset;
      expect(first, greaterThan(3));
      state.setState(() => state.showTts = true);
      await settle();
      expect(block(spoken.single), first);
      expect((controller.offset - place).abs(), lessThan(400));
      if (mode.isContinuous) {
        expect(rect(shown().first).top, closeTo(screen.top, 1));
      } else {
        expect(controller.offset, place);
        expect(
          spoken.single,
          startsWith(shown().first.text.toPlainText().trim()),
        );
      }

      await NovelTtsService.instance.pause();
      await settle();
      await tester.tap(find.byTooltip('Play'));
      await settle();
      expect(block(spoken.last), first);
      expect(spoken.length, 2);
      expect(top(), first);

      await NovelTtsService.instance.pause();
      await move(15300, 9);
      final second = top();
      expect(second, greaterThan(first));
      await tester.tap(find.byTooltip('Play'));
      await settle();
      expect(block(spoken.last), second);
      expect(top(), second);
      expect(NovelTtsService.instance.currentIndex, second);

      await NovelTtsService.instance.skipNext();
      await settle();
      expect(block(spoken.last), second + 1);
      expect(
        shown().map((p) => block(p.text.toPlainText())),
        contains(second + 1),
      );
      if (mode.isContinuous) {
        expect(rect(shown().first).top, closeTo(screen.top, 1));
        expect(top(), second + 1);
      }
      expect(state.chapter.id, chapter.id);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle();
    }, skip: Platform.isLinux);
  }
}
