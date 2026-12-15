import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/glitch/modules/novel/novel_chapter_boundary_glitch.dart';
import 'package:mangayomi/services/get_html_content.dart';
import 'package:mangayomi/modules/novel/widgets/novel_html_content.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/novel/utils/novel_prepared_chapter_glitch.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';

import 'dart:convert';

import 'package:mangayomi/src/rust/api/epub.dart';
import 'package:archive/archive.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/novel/novel_reader_view.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  late Directory directory;
  late Isar db;
  late Chapter chapter;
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
    directory = Directory.systemTemp.createTempSync('novel-reader-lifecycle-');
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
        lastPageRead: '0.25',
      )..manga.value = manga;
      db.chapters.putSync(chapter);
      chapter.manga.saveSync();
      db.settings.putSync(
        Settings(fullScreenReader: false, keepScreenOnReader: false)
          ..personalReaderModeList = [
            PersonalReaderMode()
              ..mangaId = manga.id
              ..readerMode = ReaderMode.verticalContinuous,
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
  });
  tearDown(() async {
    await db.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });

  testWidgets(
    'the chapter after is prepared at the chapter page and a replaced reader keeps the window',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late Chapter next, previous;
      db.writeTxnSync(() {
        chapter.name = 'Chapter 2';
        db.chapters.putSync(chapter);
        next = Chapter(
          mangaId: chapter.mangaId,
          name: 'Chapter 3',
          url: '/novel/3',
        )..manga.value = chapter.manga.value;
        db.chapters.putSync(next);
        next.manga.saveSync();
        previous = Chapter(
          mangaId: chapter.mangaId,
          name: 'Chapter 1',
          url: '/novel/1',
        )..manga.value = chapter.manga.value;
        db.chapters.putSync(previous);
        previous.manga.saveSync();
        final settings = db.settings.where().findFirstSync()!;
        settings.personalReaderModeList!.first.readerMode = ReaderMode.ltr;
        db.settings.putSync(settings);
      });
      final html = List.generate(
        30,
        (i) => '<p>Next chapter paragraph $i ${'words ' * 12}</p>',
      ).join();
      final loads = <int, int>{};
      final container = ProviderContainer(
        overrides: [
          getHtmlContentProvider.overrideWith((ref, requested) async {
            loads.update(requested.id!, (n) => n + 1, ifAbsent: () => 1);
            return (html, null as EpubNovel?);
          }),
        ],
      );
      final lease = container.listen(
        novelPreparedChapterProviderGlitch,
        (_, _) {},
      );
      addTearDown(() {
        lease.close();
        container.dispose();
      });
      final fullscreenChanges = <bool>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('window_manager'), (
            call,
          ) async {
            if (call.method == 'setFullScreen') {
              fullscreenChanges.add(call.arguments['isFullScreen'] as bool);
            }
            return false;
          });
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navigator,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NovelWebView(
              chapter: chapter,
              result: AsyncData((html, null)),
            ),
          ),
        ),
      );
      final prepared = container.read(novelPreparedChapterProviderGlitch);
      Object? keyFor(int id) => prepared.paginations.keys
          .where((key) => (key as (int?, String, Object)).$1 == id)
          .firstOrNull;
      Future<void> until(bool Function() done) async {
        for (var i = 0; i < 500 && !done(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      await until(() => db.historys.where().findFirstSync() != null);
      expect(db.historys.where().findFirstSync()?.chapterId, chapter.id);
      final dynamic current = tester.state(find.byType(NovelWebView));
      await until(() => current.scrolled);
      expect(current.scrolled, true);
      expect(loads, isEmpty);
      current.spreadController.jumpToPage(current.cachedPagination.pageCount);
      await tester.pump();
      await until(() => keyFor(next.id!) != null);
      expect(tester.takeException(), isNull);
      expect(loads, {next.id: 1});
      expect(prepared.paginations.length, 2);
      final pages = prepared.pagesFor(keyFor(next.id!)!);
      expect(pages, isNotNull);
      expect(pages!.pageCount, greaterThan(1));
      expect(db.chapters.getSync(next.id!)!.lastPageRead, '');
      final background = parseNovelColor(
        container.read(novelReaderThemeStateProvider),
        fallback: const Color(0xff292832),
      );
      expect(
        tester
            .widgetList<Container>(
              find.descendant(
                of: find.byType(NovelScrollProgressBanner),
                matching: find.byType(Container),
              ),
            )
            .map((widget) => widget.color),
        contains(background),
      );

      bool? direction;
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => NovelChapterBoundaryPageGlitch(
            leading: true,
            chapter: chapter,
            previous: previous,
            next: next,
            mangaName: 'Novel',
            readerMode: ReaderMode.ltr,
            onProceed: (value) => direction = value,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.widgetWithText(ShioriButton, 'Previous chapter'));
      expect(direction, false);
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      navigator.currentState!.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => NovelReaderView(chapterId: next.id!),
        ),
      );
      await tester.pump();
      await tester.pump();
      dynamic state = tester.state(find.byType(NovelWebView).last);
      await until(() => state.scrolled);
      expect(state.scrolled, true);
      expect(state.cachedPagination, same(pages));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(loads[next.id], 1);
      await tester.pump(const Duration(seconds: 1));
      expect(
        fullscreenChanges,
        isEmpty,
        reason: 'Replacing a chapter must not restore the app window',
      );
      navigator.currentState!.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => NovelReaderView(chapterId: chapter.id!),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final dynamic middle = tester.state(find.byType(NovelWebView).last);
      await until(() => middle.scrolled);
      await tester.pumpWidget(const SizedBox());
      expect(fullscreenChanges, [false]);
      lease.close();
      container.dispose();
      await tester.pump(const Duration(seconds: 3));
      var drained = false;
      dbWriteQueue
          .run(() {})
          .then((_) => dbWriteQueue.run(() {}))
          .then((_) => drained = true);
      for (var i = 0; i < 200 && !drained; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(drained, true);
      expect(tester.takeException(), isNull);
    },
  );
  test(
    'EPUB chapters retain only their own text and referenced images',
    () async {
      final archive = Archive();
      void add(String path, String text) {
        final bytes = utf8.encode(text);
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
      }

      add(
        'META-INF/container.xml',
        '<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>',
      );
      add(
        'OPS/book.opf',
        '<opf:package><opf:manifest><opf:item id="first" href="first%20chapter.xhtml"/><opf:item id="next" href="next%20chapter.xhtml"/><opf:item id="far" href="far%20chapter.xhtml"/></opf:manifest></opf:package>',
      );
      for (final name in ['first', 'next', 'far']) {
        add(
          'OPS/$name chapter.xhtml',
          '<p>$name</p><img src="images/$name%20art.png">',
        );
        add('OPS/images/$name art.png', 'synthetic-$name');
      }
      final file = File('${directory.path}/book.epub')
        ..writeAsBytesSync(ZipEncoder().encode(archive));
      final container = ProviderContainer();
      addTearDown(container.dispose);
      chapter
        ..archivePath = file.path
        ..url = 'first';
      final next = Chapter(
        mangaId: chapter.mangaId,
        name: 'Next',
        url: 'next',
        archivePath: file.path,
      )..manga.value = chapter.manga.value;
      final firstProvider = getHtmlContentProvider(chapter: chapter);
      final nextProvider = getHtmlContentProvider(chapter: next);
      container.listen(firstProvider, (_, _) {});
      container.listen(nextProvider, (_, _) {});
      final first = await container.read(firstProvider.future);
      final second = await container.read(nextProvider.future);
      expect(first.$1, contains('<p>first</p>'));
      expect(second.$1, contains('<p>next</p>'));
      expect(first.$2!.chapters.single.path, 'first');
      expect(second.$2!.chapters.single.path, 'next');
      expect(first.$2!.images.single.name, 'OPS/images/first art.png');
      expect(second.$2!.images.single.name, 'OPS/images/next art.png');
      expect(
        first.$2!.images.any((image) => image.name.contains('far')),
        false,
      );
      final again = await container.read(firstProvider.future);
      expect(again.$2, same(first.$2));
      expect(file.existsSync(), true);
    },
  );
}
