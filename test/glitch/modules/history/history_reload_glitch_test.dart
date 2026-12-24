import 'dart:io';

import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/modules/history/history_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

void main() {
  late Directory directory;

  setUp(() async {
    await Isar.initializeIsarCore(download: false);
    directory = Directory.systemTemp.createTempSync('history_reload');
    isar = await Isar.open(
      [
        MangaSchema,
        ChapterSchema,
        UpdateSchema,
        HistorySchema,
        SettingsSchema,
        SourceSchema,
        DownloadSchema,
      ],
      directory: directory.path,
      name: 'history_reload_${directory.path.hashCode}',
    );
    isar.writeTxnSync(() => isar.settings.putSync(Settings()..id = 227));
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  void read(int id) => isar.writeTxnSync(() {
    isar.mangas.putSync(
      Manga(
        id: 1,
        source: 's',
        author: '',
        artist: '',
        genre: [],
        imageUrl: '',
        lang: 'en',
        link: '/m',
        name: 'Series',
        status: Status.ongoing,
        description: '',
        sourceId: 1,
      ),
    );
    final manga = isar.mangas.getSync(1)!;
    final chapter = Chapter(id: id, mangaId: 1, name: 'Chapter $id')
      ..manga.value = manga;
    isar.chapters.putSync(chapter);
    chapter.manga.saveSync();
    final history = History(
      mangaId: 1,
      chapterId: id,
      date: '${id * 1000}',
      itemType: ItemType.manga,
    )..chapter.value = chapter;
    isar.historys.putSync(history);
    history.chapter.saveSync();
  });

  testWidgets('a new entry keeps the list on screen while it reloads', (
    tester,
  ) async {
    read(1);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildShioriTheme(
            brightness: Brightness.light,
            colors: FlexColor.schemesList[2].light,
            tintSurfaces: false,
            blendLevel: 10,
            density: ShioriDensity.phone,
          ),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: HistoryTab(itemType: ItemType.manga, query: ''),
          ),
        ),
      ),
    );
    Future<void> step() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }

    for (var i = 0; i < 20; i++) {
      await step();
    }
    expect(find.textContaining('Chapter 1'), findsOneWidget);

    read(2);
    for (var i = 0; i < 40; i++) {
      await step();
      expect(find.byType(ShioriSkeletonRow), findsNothing);
    }
    expect(find.textContaining('Chapter 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
