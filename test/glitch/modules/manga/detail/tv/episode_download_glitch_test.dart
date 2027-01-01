import 'package:mangayomi/l10n/l10n_delegates.dart';

import 'dart:async';

import 'package:mangayomi/repositories/download_status_glitch.dart';
import 'package:mangayomi/modules/manga/detail/tv/episode_download_glitch.dart';
import 'package:mangayomi/modules/manga/detail/tv/widgets/tv_detail_episodes_panel.dart';
import 'package:mangayomi/providers/novel_translation_queue_glitch.dart';
import 'package:mangayomi/repositories/novel_translation_store_glitch.dart';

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
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/modules/manga/detail/widgets/download_quick_menu.dart';
import 'package:mangayomi/modules/manga/download/tv_download_menu_glitch.dart';
import 'package:shiori/shiori.dart';

class _NoTranslations extends NovelTranslationQueueGlitch {
  @override
  Future<List<NovelTranslationJobGlitch>> build() async => [];
}

void main() {
  late Directory directory;
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
    debugIsTvOverride = true;
    directory = Directory.systemTemp.createTempSync('tv_sort_');
    app.isar = await StorageProvider().initDB(directory.path);
    app.isar.writeTxnSync(() => app.isar.settings.putSync(Settings()));
  });
  tearDown(() async {
    debugIsTvOverride = null;
    await dbWriteQueue.run(() {});
    if (app.isar.isOpen) await app.isar.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });
  testWidgets(
    'remote opens episode download actions without starting playback',
    (tester) async {
      final episode = Chapter(id: 9, mangaId: 41, name: 'Episode 9');
      app.isar.writeTxnSync(
        () => app.isar.downloads.putSync(
          Download(
            id: 9,
            succeeded: 1,
            failed: 0,
            total: 1,
            isDownload: true,
            isStartDownload: false,
          ),
        ),
      );
      final subscription = await tester.runAsync(() async {
        final ready = Completer<void>();
        final subscription = watchDownloadByChapterIdGlitch(9).listen((_) {
          if (!ready.isCompleted) ready.complete();
        });
        await ready.future;
        return subscription;
      });
      var opened = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            novelTranslationQueueProviderGlitch.overrideWith(
              _NoTranslations.new,
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: TvEpisodeDownloadRowGlitch(
                chapter: episode,
                enabled: true,
                child: TvDetailEpisodeRow(
                  accent: Colors.blue,
                  episode: episode,
                  index: 0,
                  isResume: false,
                  onOpen: () => opened = true,
                  onExitLeft: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(opened, isFalse);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      await tester.sendKeyEvent(
        LogicalKeyboardKey.goBack,
        physicalKey: PhysicalKeyboardKey.escape,
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => subscription!.cancel());
      await tester.pump();
    },
  );

  testWidgets('TV next five downloads skip read and queued episodes', (
    tester,
  ) async {
    final manga = Manga(
      id: 41,
      name: 'Episodes',
      itemType: ItemType.anime,
      source: 'test',
      sourceId: 1,
      lang: 'en',
      link: '/series',
      author: null,
      artist: null,
      genre: null,
      imageUrl: null,
      status: Status.unknown,
      description: null,
    );
    final chapters = [
      for (var i = 1; i <= 8; i++)
        Chapter(
          id: i,
          mangaId: 41,
          name: 'Episode $i',
          url: '/$i',
          isRead: i == 1,
        ),
    ];
    app.isar.writeTxnSync(() {
      app.isar.mangas.putSync(manga);
      app.isar.chapters.putAllSync(chapters);
      manga.chapters.addAll(chapters);
      manga.chapters.saveSync();
      app.isar.downloads.putAllSync([
        Download(
          id: 2,
          isDownload: true,
          isStartDownload: false,
          succeeded: 0,
          failed: 0,
          total: 0,
        ),
        Download(
          id: 3,
          isDownload: false,
          isStartDownload: true,
          succeeded: 0,
          failed: 0,
          total: 0,
        ),
      ]);
    });
    List<int?>? picked;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DownloadQuickMenu(
              itemType: ItemType.anime,
              manga: manga,
              onDownload: (_, chapters) async =>
                  picked = chapters.map((c) => c.id).toList(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Download'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picked, [4, 5, 6, 7, 8]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'TV download menu handles remote cancel and Back without action',
    (tester) async {
      var cancelled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => tvDownloadMenuGlitch(
                context,
                tooltip: 'Download',
                icon: const Icon(Icons.downloading),
                items: [
                  ShioriMenuItem(label: 'Resume', onSelected: () {}),
                  ShioriMenuItem(
                    label: 'Cancel',
                    onSelected: () => cancelled = true,
                  ),
                ],
              )!,
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Download'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(
        LogicalKeyboardKey.goBack,
        physicalKey: PhysicalKeyboardKey.escape,
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(cancelled, isFalse);
      await tester.tap(find.byTooltip('Download'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(cancelled, isTrue);
    },
  );
}
