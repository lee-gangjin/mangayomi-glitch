import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'package:mangayomi/modules/manga/reader/widgets/reader_bottom_bar.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_overlays.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_page_content.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_app_bar.dart';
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late PathProviderPlatform oldPaths;
  late ProviderContainer container;
  late ExtensionReadingStoreGlitch store;
  late List<Chapter> chapters;

  Future<void> open() async {
    isar = await StorageProvider().initDB(directory.path);
    container = ProviderContainer(
      overrides: [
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
      const MethodChannel('window_manager'),
      (_) async => false,
    );
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage([null]),
    );
  });

  tearDown(() async {
    container.dispose();
    await isar.close(deleteFromDisk: true);
    PathProviderPlatform.instance = oldPaths;
    ExtensionReadingGlitch.current = const {};
    ReaderChapterNavigation.reset();
    await directory.delete(recursive: true);
  });

  GetChapterPagesModel pages(Chapter chapter) => GetChapterPagesModel(
    path: null,
    pageUrls: List.generate(3, (i) => PageUrl('https://example.test/$i')),
    isLocaleList: [],
    archiveImages: [],
    localImagePaths: [],
    uChapDataPreload: List.generate(
      3,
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

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await settleDatabaseGlitch(tester);
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  testWidgets(
    'real reader inherits on entry and chapter replacement, saves only selection, preserves it after restart',
    (tester) async {
      var navigator = GlobalKey<NavigatorState>();
      Future<void> mount() => tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navigator,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: Text('Chapter list')),
          ),
        ),
      );
      MaterialPageRoute<void> route(Chapter chapter) => MaterialPageRoute<void>(
        builder: (_) => MangaChapterPageGallery(
          chapter: chapter,
          chapterUrlModel: pages(chapter),
        ),
      );
      ReaderMode? visibleMode() {
        final bar = tester.widget<ReaderBottomBar>(
          find.byType(ReaderBottomBar),
        );
        return container.read(bar.currentReaderModeProvider);
      }

      List<PersonalReaderMode> personal() =>
          isar.settings.getSync(227)!.personalReaderModeList!;

      await mount();
      navigator.currentState!.push(route(chapters.first));
      await settle(tester);
      expect(visibleMode(), ReaderMode.ltr);
      expect(personal().map((p) => p.mangaId), [99]);
      await tester.runAsync(
        () => container
            .read(extensionReadingGlitchProvider.notifier)
            .setMode(42, ReaderMode.rtl),
      );
      ReaderChapterNavigation.markNavigatingToChapter();
      navigator.currentState!.pushReplacement(route(chapters.last));
      await settle(tester);
      expect(visibleMode(), ReaderMode.rtl);
      expect(personal().map((p) => p.mangaId), [99]);

      final bar = tester.widget<ReaderBottomBar>(find.byType(ReaderBottomBar));
      bar.onReaderModeChanged(
        ReaderMode.ltr,
        tester.element(find.byType(ReaderBottomBar)) as WidgetRef,
      );
      await settle(tester);
      expect(visibleMode(), ReaderMode.ltr);
      expect(
        personal().singleWhere((p) => p.mangaId == 1).readerMode,
        ReaderMode.ltr,
      );
      expect(
        personal().singleWhere((p) => p.mangaId == 99).readerMode,
        ReaderMode.webtoon,
      );
      await tester.runAsync(
        () => container
            .read(extensionReadingGlitchProvider.notifier)
            .setMode(42, ReaderMode.vertical),
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      await settle(tester);
      await tester.runAsync(() async {
        container.dispose();
        await isar.close();
        ExtensionReadingGlitch.current = const {};
        await ExtensionReadingGlitch.load(store);
        await open();
        chapters = isar.chapters.where().findAllSync();
      });
      navigator = GlobalKey<NavigatorState>();
      await mount();
      navigator.currentState!.push(route(chapters.first));
      await settle(tester);
      expect(
        container.read(extensionReadingGlitchProvider)[42],
        ReaderMode.vertical,
      );
      expect(visibleMode(), ReaderMode.ltr);
      expect(
        personal().singleWhere((p) => p.mangaId == 1).readerMode,
        ReaderMode.ltr,
      );
      expect(
        personal().singleWhere((p) => p.mangaId == 99).readerMode,
        ReaderMode.webtoon,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      await settle(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('showing the menu leaves the pages as built', (tester) async {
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
    await settle(tester);
    bool menu() =>
        tester.widget<ReaderAppBar>(find.byType(ReaderAppBar)).isVisible;
    expect(menu(), isFalse);

    final rebuilt = <Type>{};
    debugOnRebuildDirtyWidget = (e, _) => rebuilt.add(e.widget.runtimeType);
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    tester.widget<ReaderOverlays>(find.byType(ReaderOverlays)).onToggleUI();
    await tester.pump();
    debugOnRebuildDirtyWidget = null;

    expect(menu(), isTrue);
    expect(rebuilt, isNot(contains(ReaderPageContent)));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
  });
}
