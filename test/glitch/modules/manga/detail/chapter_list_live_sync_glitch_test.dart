import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:shiori/shiori.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/modules/manga/widgets/manga_image_card_widget.dart';
import 'package:mangayomi/glitch/repositories/browse_identity_glitch.dart';
import 'package:mangayomi/modules/manga/reader/providers/reader_controller_provider.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/modules/manga/detail/manga_detail_view.dart';
import 'package:mangayomi/modules/manga/detail/providers/state_providers.dart';
import 'package:mangayomi/modules/manga/detail/widgets/chapter_list_tile_widget.dart';
import 'package:mangayomi/providers/storage_provider.dart';

import '../../../repositories/settle_database_glitch.dart';

void main() {
  late Directory directory;
  late Isar database;
  late Manga manga;
  late int chapterId;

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
    directory = await Directory.systemTemp.createTemp(
      'chapter_list_live_sync_',
    );
    database = await StorageProvider().initDB(directory.path);
    app.isar = database;
    manga = Manga(
      source: 'src',
      author: '',
      artist: '',
      genre: [],
      imageUrl: '',
      lang: 'en',
      link: '/series',
      name: 'Series',
      status: Status.ongoing,
      description: '',
      sourceId: 1,
      customCoverImage: base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGP4DwQACfsD/fteaysAAAAASUVORK5CYII=',
      ),
    );
    await database.writeTxn(() async {
      await database.settings.put(
        Settings()
          ..sortChapterList = []
          ..chapterFilterDownloadedList = []
          ..chapterFilterUnreadList = []
          ..chapterFilterBookmarkedList = []
          ..filterScanlatorList = [],
      );
      await database.mangas.put(manga);
      final chapter = Chapter(mangaId: manga.id, name: 'Chapter 1', url: '/1')
        ..manga.value = manga;
      chapterId = await database.chapters.put(chapter);
      await chapter.manga.save();
    });
    manga = (await database.mangas.get(manga.id!))!;
    await manga.chapters.load();
  });

  tearDown(() async {
    await database.close(deleteFromDisk: true);
    await directory.delete(recursive: true);
  });

  test(
    'browse identity keeps source, language and media type separate',
    () async {
      final candidates = [
        Manga.fromJson(manga.toJson())..sourceId = 2,
        Manga.fromJson(manga.toJson())..lang = 'ko',
        Manga.fromJson(manga.toJson())..itemType = ItemType.anime,
      ];
      await database.writeTxn(() async {
        for (final candidate in candidates) {
          candidate.id = Isar.autoIncrement;
          candidate.lastRead = 100;
          await database.mangas.put(candidate);
        }
      });
      for (final candidate in [manga, ...candidates]) {
        expect((await browseIdentityGlitch(candidate))?.id, candidate.id);
      }
    },
  );

  test(
    'completed manga keeps its local resume page across controllers',
    () async {
      final chapter = database.chapters.getSync(chapterId)!;
      final container = ProviderContainer();
      final controller = container.read(
        readerControllerProvider(chapter: chapter).notifier,
      );
      controller.setPageIndex(8, true, List.filled(10, 'page'));
      await dbWriteQueue.run(() {});
      expect(database.chapters.getSync(chapterId)!.isRead, true);
      expect(controller.getPageIndex(), 8);
      controller.setPageIndex(9, true, List.filled(10, 'page'));
      await dbWriteQueue.run(() {});
      container.dispose();
      final reopened = ProviderContainer();
      addTearDown(reopened.dispose);
      final resume = reopened.read(
        readerControllerProvider(chapter: database.chapters.getSync(chapterId)!)
            .notifier,
      );
      expect(resume.getPageIndex(), 9);
      expect(database.chapters.getSync(chapterId)!.lastPageRead, '1');
      resume.setPageIndex(3, true, List.filled(10, 'page'));
      await dbWriteQueue.run(() {});
      expect(resume.getPageIndex(), 3);
      expect(database.chapters.getSync(chapterId)!.isRead, true);
      resume.chapter
        ..isRead = false
        ..lastPageRead = '1';
      expect(resume.getPageIndex(), 0);
    },
  );

  for (final (renamed, duplicate) in [
    (false, false),
    (true, false),
    (true, true),
  ]) {
    testWidgets(
      'non-library single chapter survives reopen, renamed=$renamed duplicate=$duplicate',
      (tester) async {
        await tester.runAsync(
          () => database.writeTxn(() async {
            await database.sources.put(
              Source(
                id: 1,
                name: 'src',
                lang: 'en',
                isAdded: true,
                sourceCode: 'test',
              ),
            );
          }),
        );
        late WidgetRef browseRef;
        late BuildContext browseContext;
        int? selected;
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => Consumer(
                builder: (context, ref, _) {
                  browseRef = ref;
                  browseContext = context;
                  return const SizedBox();
                },
              ),
            ),
            GoRoute(
              path: '/manga-reader/detail',
              builder: (context, state) {
                selected = state.extra as int;
                return const SizedBox();
              },
            ),
          ],
        );
        final container = ProviderContainer(
          overrides: [
            getDetailProvider.overrideWith(
              (ref, args) => MManga(
                name: renamed ? 'Series (full title)' : 'Series',
                link: '/series',
                chapters: [MChapter(name: 'Chapter 1', url: '/1')],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(router.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        Future<void>? navigation;
        Future<void> open() async {
          selected = null;
          navigation = pushToMangaReaderDetail(
            getManga: MManga(name: 'Series', link: '/series'),
            ref: browseRef,
            context: browseContext,
            lang: 'en',
            source: 'src',
            sourceId: 1,
          );
          for (var i = 0; i < 1000 && selected == null; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          expect(selected, isNotNull);
          final loading = container.read(
            updateMangaDetailProvider(
              mangaId: selected,
              isInit: true,
              showToast: false,
            ).future,
          );
          var loaded = false;
          unawaited(loading.then((_) => loaded = true));
          for (var i = 0; i < 1000 && !loaded; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          expect(loaded, true);
          await loading;
        }

        await open();
        final firstId = selected;
        final chapter = database.mangas.getSync(firstId!)!.chapters.single;
        final controller = container.read(
          readerControllerProvider(chapter: chapter).notifier,
        );
        await tester.runAsync(() async {
          await controller.setHistoryUpdate();
          controller.setPageIndex(9, false, List.filled(10, 'page'));
          await Future<void>.delayed(Duration.zero);
          await dbWriteQueue.run(() {});
          expect(database.chapters.getSync(chapter.id!)!.isRead, true);
          await controller.setHistoryUpdate(elapsedSeconds: 10);
          controller.setPageIndex(9, true, List.filled(10, 'page'));
          await dbWriteQueue.run(() {});
        });
        controller.keepAliveLink?.close();
        router.pop();
        await tester.pumpAndSettle();
        await navigation;
        if (duplicate) {
          await tester.runAsync(
            () => database.writeTxn(() async {
              final empty = Manga.fromJson(manga.toJson())
                ..id = Isar.autoIncrement
                ..lastRead = 0;
              await database.mangas.put(empty);
            }),
          );
        }
        await open();
        final reopened = database.mangas.getSync(selected!)!;
        expect(reopened.favorite, false);
        expect(
          reopened.chapters.single.isRead,
          true,
          reason:
              'completed chapter appears unread after reopening from browse',
        );
        expect(selected, firstId);
        expect(database.mangas.countSync(), duplicate ? 2 : 1);
        expect(
          database.historys.filter().mangaIdEqualTo(selected).countSync(),
          1,
        );
        router.pop();
        await tester.pumpAndSettle();
        await navigation;
        await tester.pumpWidget(const SizedBox());
        container.dispose();
        await tester.pump();
        await settleDatabaseGlitch(tester);
      },
    );
  }

  testWidgets(
    'open list reflects received bookmark and read changes both ways',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            builder: BotToastInit(),
            navigatorObservers: [BotToastNavigatorObserver()],
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Consumer(
              builder: (_, ref, child) {
                ref.watch(chaptersListttStateProvider);
                return child!;
              },
              child: MangaDetailView(
                manga: manga,
                sourceExist: false,
                itemType: ItemType.manga,
                titleDescription: const SizedBox(),
                action: const SizedBox(),
                checkForUpdate: (_) {},
              ),
            ),
          ),
        ),
      );

      Future<void> receive(bool value) async {
        await settleDatabaseGlitch(tester);
        await tester.runAsync(() async {
          await database.writeTxn(() async {
            final chapter = (await database.chapters.get(chapterId))!
              ..isBookmarked = value
              ..isRead = value;
            await database.chapters.put(chapter);
          });
          for (var i = 0; i < 20; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump();
          }
        });
        await settleDatabaseGlitch(tester);
      }

      for (final value in [false, true, false]) {
        await receive(value);
        final tile = tester.widget<ChapterListTileWidget>(
          find.byType(ChapterListTileWidget).first,
        );
        expect(tile.chapter.isBookmarked, value);
        expect(tile.chapter.isRead, value);
        expect(
          find.byIcon(Symbols.bookmark_rounded),
          value ? findsOneWidget : findsNothing,
        );
      }

      final container = ProviderScope.containerOf(
        tester.element(find.byType(MangaDetailView)),
      );
      final bookmarkFilter = container.read(
        chapterFilterBookmarkedStateProvider(mangaId: manga.id!).notifier,
      );
      Future<void> filter(void Function() update) async {
        await tester.runAsync(() async {
          update();
          await dbWriteQueue.run(() {});
        });
        await tester.pump();
      }

      await filter(() => bookmarkFilter.setType(1));
      await receive(false);
      expect(find.byType(ChapterListTileWidget), findsNothing);
      await receive(true);
      expect(find.byType(ChapterListTileWidget), findsOneWidget);
      await receive(false);
      expect(find.byType(ChapterListTileWidget), findsNothing);

      await filter(() => bookmarkFilter.setType(0));
      await receive(false);
      await filter(
        () => container
            .read(chapterFilterUnreadStateProvider(mangaId: manga.id!).notifier)
            .setType(1),
      );
      await receive(true);
      expect(find.byType(ChapterListTileWidget), findsNothing);
      await receive(false);
      expect(find.byType(ChapterListTileWidget), findsOneWidget);
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await settleDatabaseGlitch(tester);
    },
  );
}
