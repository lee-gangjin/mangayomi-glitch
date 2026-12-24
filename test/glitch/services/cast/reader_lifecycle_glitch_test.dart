import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/reader/reader_view.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/glitch/modules/widgets/cast_glitch.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/glitch/services/cast/controller_glitch.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';

import '../../repositories/settle_database_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _CastController extends CastControllerGlitch {
  final stopped = <String>[];
  bool connection = false;
  int loads = 0;
  @override
  bool get connected => connection;
  @override
  Future<void> load(CastContentGlitch value) async {
    loads++;
    show(value);
  }

  @override
  Future<void> sendComicCommand(Map<String, dynamic> message) async {}
  @override
  bool get loaded => content != null;

  void show(CastContentGlitch? value) {
    content = value;
    notifyListeners();
  }

  @override
  void stopOwner(String owner) {
    stopped.add(owner);
    super.stopOwner(owner);
  }
}

void main() {
  late Directory directory;
  late Isar database;
  late Chapter chapter;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('cast-reader-dispose-');
    database = await StorageProvider().initDB(directory.path);
    app.isar = database;
    final manga = Manga(
      source: 'src',
      author: '',
      artist: '',
      genre: [],
      imageUrl: '',
      lang: 'en',
      link: '/reader',
      name: 'Reader lifecycle',
      status: Status.ongoing,
      description: '',
      sourceId: 1,
    );
    await database.writeTxn(() async {
      await database.mangas.put(manga);
      chapter = Chapter(mangaId: manga.id, name: 'Chapter 1', url: '/1')
        ..manga.value = manga;
      await database.chapters.put(chapter);
      await chapter.manga.save();
      await database.settings.put(
        Settings(
            fullScreenReader: false,
            keepScreenOnReader: false,
            pagePreloadAmount: 0,
            chapterPageIndexList: [
              ChapterPageIndex()
                ..chapterId = chapter.id
                ..index = 4,
            ],
          )
          ..sortChapterList = []
          ..chapterFilterDownloadedList = []
          ..chapterFilterUnreadList = []
          ..chapterFilterBookmarkedList = []
          ..filterScanlatorList = [],
      );
    });
  });

  tearDown(() async {
    await database.close(deleteFromDisk: true);
    await directory.delete(recursive: true);
  });

  testWidgets(
    'closing the real reader stops its cast owner and saves progress',
    (tester) async {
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
      final previousPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(directory.path);
      addTearDown(() => PathProviderPlatform.instance = previousPaths);
      final cast = _CastController();
      final container = ProviderContainer(
        overrides: [castControllerProviderGlitch.overrideWithValue(cast)],
      );
      addTearDown(container.dispose);
      addTearDown(cast.dispose);
      await tester.runAsync(() async {
        await container.read(mangaUpscaleProviderGlitch.future);
        await container.read(extensionMangaUpscaleProviderGlitch.future);
        await container.read(
          mangaUpscaleOverrideProviderGlitch(chapter.mangaId!).future,
        );
      });
      final model = GetChapterPagesModel(
        path: null,
        pageUrls: List.generate(20, (i) => PageUrl('https://example.test/$i')),
        isLocaleList: [],
        archiveImages: [],
        localImagePaths: [],
        uChapDataPreload: List.generate(
          20,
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
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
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
      for (var visit = 0; visit < 4; visit++) {
        if (visit == 3) cast.connection = true;
        navigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => MangaChapterPageGallery(
              chapter: chapter,
              chapterUrlModel: model,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.takeException(), isNull);
        if (visit == 3) {
          await tester.pump();
          expect(cast.error, isNull);
          expect(cast.loads, 1);
          expect(cast.content!.pages.length, 20);
          expect(cast.content!.previousChapter, isNull);
          expect(cast.content!.nextChapter, isNull);
          expect(find.byType(CastPanelGlitch), findsOneWidget);
        }
        if (visit == 2) {
          final button = tester.widget<CastMangaButtonGlitch>(
            find.byType(CastMangaButtonGlitch),
          );
          cast.show(
            CastContentGlitch.comic(
              owner: button.owner,
              title: 'Hidden title',
              pages: List.generate(
                20,
                (_) =>
                    () async => File('unused'),
              ),
              page: 4,
              onPage: button.onPage,
            ),
          );
          await tester.pump();
          expect(find.byType(CastPanelGlitch), findsOneWidget);
          cast.content!.onPage!(11);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          cast.show(null);
          await tester.pump();
          expect(find.byType(CastPanelGlitch), findsNothing);
          expect(tester.takeException(), isNull);
        }
        navigator.currentState!.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      await settleDatabaseGlitch(tester);
      expect(tester.takeException(), isNull);
      expect(cast.stopped.length, 4);
      expect(cast.stopped.toSet().length, 4);
      expect(
        cast.stopped.every(
          (owner) =>
              owner.startsWith('manga/') && owner.endsWith('/${chapter.id}'),
        ),
        true,
      );
      expect(cast.connected, true);
      expect(database.chapters.getSync(chapter.id!)!.lastPageRead, '12');
    },
  );
}
