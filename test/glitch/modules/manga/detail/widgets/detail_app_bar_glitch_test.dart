import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/repositories/title_settings_files_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/detail/manga_detail_main.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/shiori.dart';

import '../../../../repositories/settle_database_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _TranslationSetting extends PageTranslateNotifierGlitch {
  @override
  Future<PageTranslateSettingGlitch> build() async =>
      const PageTranslateSettingGlitch();
}

Manga _work(ItemType type) => Manga.fromJson({
  'name': '${type.name} series',
  'genre': <String>[],
  'author': '',
  'artist': '',
  'description': '',
  'favorite': true,
  'isLocalArchive': false,
  'status': 0,
  'itemType': type.index,
  'source': 'Demo',
  'lang': 'ja',
  'link': '/${type.name}',
});

Future<ProviderContainer> _openDetail(
  WidgetTester tester,
  Isar db,
  Manga work,
) async {
  await tester.runAsync(() => db.writeTxn(() => db.mangas.put(work)));
  final container = ProviderContainer(
    overrides: [
      pageTranslateSupportedProviderGlitch.overrideWith((_) async => true),
      pageTranslateProviderGlitch.overrideWith(_TranslationSetting.new),
    ],
  );
  addTearDown(container.dispose);
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MangaReaderDetail(mangaId: work.id!),
      ),
    ),
  );
  for (var i = 0; i < 15; i++) {
    await _tick(tester);
  }
  await tester.tap(find.byTooltip('More'));
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tick(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 20)),
  );
  await tester.pump(const Duration(milliseconds: 20));
}

void main() {
  late Directory dir;
  late Isar db;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
    dir = await Directory.systemTemp.createTemp('mangayomi-detail-glitch-');
    db = await StorageProvider().initDB(dir.path);
    app.isar = db;
  });

  tearDownAll(() async {
    await db.close(deleteFromDisk: true);
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  testWidgets(
    'novel overflow opens Shiori translation settings saved for this series',
    (tester) async {
      final paths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(dir.path);
      addTearDown(() => PathProviderPlatform.instance = paths);
      final novel = _work(ItemType.novel);
      final container = await _openDetail(tester, db, novel);
      await tester.tap(find.text('Translation settings'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 15; i++) {
        await _tick(tester);
      }
      expect(find.byType(ShioriSwitchRow), findsOneWidget);
      expect(find.text('Translation consistency summary'), findsNothing);
      expect(find.text('Source language'), findsOneWidget);
      expect(find.text('Translation language'), findsOneWidget);
      await tester.tap(find.text('Translation'));
      final enabledBy = DateTime.now().add(const Duration(seconds: 20));
      while (DateTime.now().isBefore(enabledBy) &&
          container
                  .read(pageTranslateOverrideProviderGlitch(novel.id!))
                  .asData
                  ?.value
                  ?.enabled !=
              true) {
        await _tick(tester);
      }
      expect(
        container
            .read(pageTranslateOverrideProviderGlitch(novel.id!))
            .requireValue!
            .enabled,
        isTrue,
      );
      expect(
        container.read(pageTranslateProviderGlitch).requireValue.enabled,
        isFalse,
      );
      await tester.tap(find.text('Translation language'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Korean').hitTestable());
      await tester.pumpAndSettle();
      final targetBy = DateTime.now().add(const Duration(seconds: 20));
      while (DateTime.now().isBefore(targetBy) &&
          container
                  .read(pageTranslateOverrideProviderGlitch(novel.id!))
                  .asData
                  ?.value
                  ?.target !=
              'ko') {
        await _tick(tester);
      }
      final reopened = ProviderContainer(
        overrides: [
          pageTranslateProviderGlitch.overrideWith(_TranslationSetting.new),
        ],
      );
      try {
        final saved = await tester.runAsync(
          () => reopened.read(
            pageTranslateOverrideProviderGlitch(novel.id!).future,
          ),
        );
        expect(saved!.enabled, isTrue);
        expect(
          saved.translator,
          Platform.isIOS || Platform.isMacOS
              ? PageTranslateSettingGlitch.translatorPlatform
              : PageTranslateSettingGlitch.translatorAssistant,
        );
        expect(saved.target, 'ko');
      } finally {
        reopened.dispose();
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 5));
      await tester.pumpAndSettle();
      await tester.runAsync(() => pageTranslateWritesGlitch.run(() {}));
      await settleDatabaseGlitch(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'manga overflow opens the reader translation sheet and a fresh reader '
    'sees the saved series setting',
    (tester) async {
      final paths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(dir.path);
      addTearDown(() => PathProviderPlatform.instance = paths);
      final manga = _work(ItemType.manga);
      final container = await _openDetail(tester, db, manga);
      await tester.tap(find.text('Translation settings'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 15; i++) {
        await _tick(tester);
      }
      final titles = tester
          .widgetList<ShioriSettingRow>(find.byType(ShioriSettingRow))
          .map((row) => row.title)
          .toList();
      expect(find.text('Overlay translation'), findsOneWidget);
      expect(find.text('Translation'), findsNothing);
      expect(
        titles,
        containsAllInOrder([
          'Translator',
          'AI API',
          'Source language',
          'Translation language',
        ]),
      );
      expect(find.text('Translate ahead'), findsNothing);
      await tester.tap(find.text('Overlay translation'));
      final enabledBy = DateTime.now().add(const Duration(seconds: 20));
      while (DateTime.now().isBefore(enabledBy) &&
          container
                  .read(pageTranslateOverrideProviderGlitch(manga.id!))
                  .asData
                  ?.value
                  ?.enabled !=
              true) {
        await _tick(tester);
      }
      final reader = ProviderContainer(
        overrides: [
          pageTranslateProviderGlitch.overrideWith(_TranslationSetting.new),
        ],
      );
      try {
        await tester.runAsync(
          () => reader.read(
            pageTranslateOverrideProviderGlitch(manga.id!).future,
          ),
        );
        expect(
          reader
              .read(effectivePageTranslateProviderGlitch(manga.id))
              .requireValue
              .enabled,
          isTrue,
        );
      } finally {
        reader.dispose();
      }
      expect(
        container.read(pageTranslateProviderGlitch).requireValue.enabled,
        isFalse,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 5));
      await tester.pumpAndSettle();
      await tester.runAsync(() => pageTranslateWritesGlitch.run(() {}));
      await settleDatabaseGlitch(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('anime overflow has no translation settings', (tester) async {
    final paths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir.path);
    addTearDown(() => PathProviderPlatform.instance = paths);
    await _openDetail(tester, db, _work(ItemType.anime));
    expect(find.text('Translation settings'), findsNothing);
    expect(find.text('Migrate'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await settleDatabaseGlitch(tester);
    expect(tester.takeException(), isNull);
  });
}
