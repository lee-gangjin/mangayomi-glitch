import 'dart:io';

import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/detail/manga_detail_main.dart';
import 'package:mangayomi/modules/manga/detail/providers/state_providers.dart';
import 'package:mangayomi/modules/manga/detail/widgets/chapter_list_tile_widget.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../../repositories/settle_database_glitch.dart';

void main() {
  late Directory dir;
  late Isar db;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
    dir = await Directory.systemTemp.createTemp('selection-rebuild-');
    db = await StorageProvider().initDB(dir.path);
    app.isar = db;
    final manga = Manga(
      source: 'Demo',
      author: 'Author',
      artist: '',
      genre: const ['Drama'],
      imageUrl: null,
      lang: 'en',
      link: '/series',
      name: 'Series',
      status: Status.ongoing,
      description: 'A description.',
      sourceId: null,
      favorite: true,
    );
    await db.writeTxn(() async {
      await db.mangas.put(manga);
      for (var i = 40; i >= 1; i--) {
        final chapter = Chapter(
          mangaId: manga.id,
          name: 'Chapter $i',
          isRead: i > 38,
        );
        await db.chapters.put(chapter);
        chapter.manga.value = manga;
        await chapter.manga.save();
      }
    });
  });

  tearDownAll(() async {
    settingsRepository.forget();
    await db.close(deleteFromDisk: true);
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  testWidgets('selecting a chapter redraws its row and the action bar, not '
      'every row', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final manga = await tester.runAsync(() => db.mangas.where().findFirst());
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await settleDatabaseGlitch(tester);
    }

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildShioriTheme(
            brightness: Brightness.dark,
            colors: FlexColor.schemesList[2].dark,
            tintSurfaces: false,
            blendLevel: 10,
            density: ShioriDensity.phone,
          ),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MangaReaderDetail(mangaId: manga!.id!),
        ),
      ),
    );
    await settle();
    final rows = find.byType(ChapterListTileWidget);
    final container = ProviderScope.containerOf(tester.element(rows.first));
    final first = tester.widget<ChapterListTileWidget>(rows.first).chapter;
    final third = tester.widget<ChapterListTileWidget>(rows.at(2)).chapter;
    expect(first.isRead, isTrue);
    expect(third.isRead, isFalse);
    final l10n = AppLocalizations.of(tester.element(rows.first))!;

    container.read(isLongPressedStateProvider.notifier).update(true);
    container.read(chaptersListStateProvider.notifier).update(first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip(l10n.mark_as_unread), findsOneWidget);

    final rebuilt = <int?>[];
    debugOnRebuildDirtyWidget = (element, _) {
      final widget = element.widget;
      if (widget is ChapterListTileWidget) rebuilt.add(widget.chapter.id);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    container.read(chaptersListStateProvider.notifier).update(third);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    debugOnRebuildDirtyWidget = null;
    expect(rebuilt, [third.id]);
    expect(find.byTooltip(l10n.mark_as_read), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await settle();
  });
}
