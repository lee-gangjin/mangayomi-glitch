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
import 'package:mangayomi/modules/manga/detail/tv/tv_anime_detail_view.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../../../repositories/settle_database_glitch.dart';

void main() {
  late Directory dir;
  late Isar db;
  late Manga manga;

  Chapter episode(int number) =>
      Chapter(mangaId: manga.id, name: 'Episode $number', isRead: false)
        ..manga.value = manga;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
    dir = await Directory.systemTemp.createTemp('tv-episodes-');
    db = await StorageProvider().initDB(dir.path);
    app.isar = db;
    manga = Manga(
      source: 'Demo',
      author: '',
      artist: '',
      genre: const [],
      imageUrl: null,
      lang: 'en',
      link: '/series',
      name: 'Series',
      status: Status.ongoing,
      description: '',
      sourceId: null,
      favorite: true,
      itemType: ItemType.anime,
    );
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      db.chapters.putSync(episode(1));
    });
  });

  tearDownAll(() async {
    settingsRepository.forget();
    await db.close(deleteFromDisk: true);
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  testWidgets('the TV detail lists an episode added while it is open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
          home: TvAnimeDetailView(manga: db.mangas.getSync(manga.id!)!),
        ),
      ),
    );
    await settle();
    expect(find.textContaining('Episode 1'), findsWidgets);
    expect(find.textContaining('Episode 2'), findsNothing);

    await tester.runAsync(
      () async => db.writeTxnSync(() => db.chapters.putSync(episode(2))),
    );
    await settle();
    expect(find.textContaining('Episode 2'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await settle();
  });
}
