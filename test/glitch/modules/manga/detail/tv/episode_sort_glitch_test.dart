import 'package:mangayomi/l10n/l10n_delegates.dart';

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
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/modules/manga/detail/providers/state_providers.dart';
import 'package:mangayomi/modules/manga/detail/tv/episode_sort_glitch.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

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
    directory = Directory.systemTemp.createTempSync('tv_sort_');
    app.isar = await StorageProvider().initDB(directory.path);
    app.isar.writeTxnSync(() => app.isar.settings.putSync(Settings()));
  });
  tearDown(() async {
    await dbWriteQueue.run(() {});
    await app.isar.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });
  testWidgets('remote toggles episode order immediately and saves per title', (
    tester,
  ) async {
    final manga = Manga(
      id: 41,
      name: 'Running Man',
      itemType: ItemType.anime,
      source: 'test',
      author: '',
      artist: '',
      genre: [],
      imageUrl: '',
      lang: 'en',
      link: '/series',
      status: Status.ongoing,
      description: '',
      sourceId: 1,
    );
    final chapters = [
      for (final i in [1, 30, 700])
        Chapter(id: i, mangaId: 41, name: 'Episode $i', url: '/$i'),
    ];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                final sort = ref.watch(sortChapterStateProvider(mangaId: 41));
                final sorted = manga.getSortedFilteredChapters(
                  chaptersOverride: chapters,
                  sortOverrideGlitch: sort,
                );
                return Column(
                  children: [
                    const EpisodeSortGlitch(mangaId: 41),
                    Text(sorted.map((c) => c.id).join(',')),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('700,30,1'), findsOneWidget);
    final button = find.byType(TextButton);
    Focus.of(tester.element(find.byType(Icon))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('1,30,700'), findsOneWidget);
    await tester.runAsync(() => dbWriteQueue.run(() {}));
    expect(settingsRepository.current.sortChapterList!.single.reverse, isTrue);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('700,30,1'), findsOneWidget);
    await tester.runAsync(() => dbWriteQueue.run(() {}));
    expect(settingsRepository.current.sortChapterList!.single.mangaId, 41);
    expect(settingsRepository.current.sortChapterList!.single.reverse, isFalse);
  });
}
