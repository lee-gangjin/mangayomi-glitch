import 'package:mangayomi/l10n/l10n_delegates.dart';

import 'dart:io';

import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/modules/browse/extension/extension_reading_tile_glitch.dart';
import 'package:mangayomi/glitch/services/extension_reading_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/manga/reader/providers/reader_controller_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:shiori/shiori.dart';

class _FailingStore extends ExtensionReadingStoreGlitch {
  _FailingStore() : super(() async => Directory.systemTemp);
  @override
  Future<void> save(Map<int, ReaderMode> modes) async =>
      throw const FileSystemException('failed');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late ExtensionReadingStoreGlitch store;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('extension-reading');
    store = ExtensionReadingStoreGlitch(() async => directory);
    ExtensionReadingGlitch.current = const {};
  });
  tearDown(() async {
    ExtensionReadingGlitch.current = const {};
    await directory.delete(recursive: true);
  });

  test('modes persist per extension, reset inherits, concurrent writes retain both', () async {
    final container = ProviderContainer(
      overrides: [
        extensionReadingGlitchProvider.overrideWith(
          () => ExtensionReadingNotifierGlitch(store),
        ),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(extensionReadingGlitchProvider.notifier);
    await Future.wait([
      notifier.setMode(42, ReaderMode.rtl),
      notifier.setMode(43, ReaderMode.webtoon),
    ]);
    await ExtensionReadingGlitch.load(store);
    expect(ExtensionReadingGlitch.current, {
      42: ReaderMode.rtl,
      43: ReaderMode.webtoon,
    });
    await notifier.setMode(42, null);
    expect(await store.load(), {43: ReaderMode.webtoon});
    await File('${directory.path}/${ExtensionReadingStoreGlitch.fileName}')
        .writeAsString('{"42":"unknown","43":"ltr","bad":"rtl"}');
    expect(await store.load(), {43: ReaderMode.ltr});
    await File('${directory.path}/${ExtensionReadingStoreGlitch.fileName}')
        .writeAsString('{');
    expect(await store.load(), isEmpty);
  });

  test('failed save preserves active setting', () async {
    ExtensionReadingGlitch.current = {42: ReaderMode.rtl};
    final container = ProviderContainer(
      overrides: [
        extensionReadingGlitchProvider.overrideWith(
          () => ExtensionReadingNotifierGlitch(_FailingStore()),
        ),
      ],
    );
    addTearDown(container.dispose);
    await expectLater(
      container
          .read(extensionReadingGlitchProvider.notifier)
          .setMode(42, ReaderMode.ltr),
      throwsA(isA<FileSystemException>()),
    );
    expect(container.read(extensionReadingGlitchProvider)[42], ReaderMode.rtl);
    expect(ExtensionReadingGlitch.current[42], ReaderMode.rtl);
  });

  test(
    'actual reader prioritizes personal mode, extension mode, global mode',
    () async {
      await Isar.initializeIsarCore(download: false);
      isar = await Isar.open(
        [SettingsSchema, SourceSchema, MangaSchema, ChapterSchema],
        directory: directory.path,
        name: 'extension_reading',
      );
      addTearDown(() => isar.close(deleteFromDisk: true));
      isar.writeTxnSync(
        () => isar.settings.putSync(
          Settings()..defaultReaderMode = ReaderMode.vertical,
        ),
      );
      final manga = Manga(
        id: 12,
        source: 'test',
        author: null,
        artist: null,
        genre: null,
        imageUrl: null,
        lang: 'en',
        link: '/m',
        name: 'Test',
        status: Status.unknown,
        description: null,
        sourceId: 42,
      );
      final chapter = Chapter(id: 13, mangaId: 12, name: '1')
        ..manga.value = manga;
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final reader = container.read(
        readerControllerProvider(chapter: chapter).notifier,
      );
      expect(reader.getReaderMode(), ReaderMode.vertical);
      ExtensionReadingGlitch.current = {42: ReaderMode.rtl, 99: ReaderMode.ltr};
      expect(reader.getReaderMode(), ReaderMode.rtl);
      isar.writeTxnSync(
        () => isar.settings.putSync(
          isar.settings.getSync(227)!
            ..personalReaderModeList = [
              PersonalReaderMode()
                ..mangaId = 12
                ..readerMode = ReaderMode.webtoon,
            ],
        ),
      );
      settingsRepository.invalidate();
      expect(reader.getReaderMode(), ReaderMode.webtoon);
    },
  );

  testWidgets('extension row offers viewer default and saves selected mode', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        extensionReadingGlitchProvider.overrideWith(
          () => ExtensionReadingNotifierGlitch(store),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          theme: buildShioriTheme(
            brightness: Brightness.dark,
            colors: FlexColor.schemesList[2].dark,
            tintSurfaces: false,
            blendLevel: 10,
            density: ShioriDensity.phone,
          ),
          home: Scaffold(
            body: ExtensionReadingTileGlitch(
              source: Source(id: 42)..itemType = ItemType.manga,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Divider), findsOneWidget);
    expect(find.text('Viewer default'), findsOneWidget);
    final row = tester.widget<ShioriValueRow<int>>(
      find.byType(ShioriValueRow<int>),
    );
    expect(row.options.length, ReaderMode.values.length + 1);
    await tester.runAsync(() async {
      row.onChanged!(ReaderMode.rtl.index);
      for (
        var i = 0;
        i < 1000 &&
            container.read(extensionReadingGlitchProvider)[42] !=
                ReaderMode.rtl;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pumpAndSettle();
    expect(container.read(extensionReadingGlitchProvider)[42], ReaderMode.rtl);
    await tester.runAsync(() async {
      row.onChanged!(-1);
      for (
        var i = 0;
        i < 1000 &&
            container.read(extensionReadingGlitchProvider).containsKey(42);
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('Viewer default'), findsOneWidget);
  });
}
