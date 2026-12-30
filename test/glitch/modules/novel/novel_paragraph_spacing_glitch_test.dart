import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/novel/novel_reader_view.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../../repositories/settle_database_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _MemoryStore extends NovelDefaultsStoreGlitch {
  _MemoryStore() : super(() async => Directory.systemTemp);
  @override
  Future<NovelDefaultsConfigGlitch> load() async =>
      NovelDefaultsConfigGlitch.defaults;
  @override
  Future<void> save(NovelDefaultsConfigGlitch config) async {}
}

void main() {
  tearDown(
    () => NovelDefaultsGlitch.current = NovelDefaultsConfigGlitch.defaults,
  );

  test(
    'legacy compact spacing seeds only missing values across restarts',
    () async {
      final dir = await Directory.systemTemp.createTemp('novel-compact-');
      addTearDown(() => dir.delete(recursive: true));
      NovelDefaultsStoreGlitch store(bool compact) => NovelDefaultsStoreGlitch(
        () async => dir,
        legacyCompact: () => compact,
      );
      expect((await store(false).load()).paragraphSpacing, 8);
      expect((await store(true).load()).paragraphSpacing, 4);
      final file = File('${dir.path}/${NovelDefaultsStoreGlitch.fileName}');
      await file.writeAsString('{"ltr_by_default":true}');
      final old = await store(true).load();
      expect(old.ltrByDefault, isTrue);
      expect(old.paragraphSpacing, 4);
      for (final spacing in [0, 8, 20, 39]) {
        await store(true).save(old.copyWith(paragraphSpacing: spacing));
        for (final compact in [false, true]) {
          final saved = await store(compact).load();
          expect(saved.paragraphSpacing, spacing);
          expect(saved.ltrByDefault, isTrue);
        }
      }
    },
  );

  test(
    'a synced numeric default survives a conflicting old switch and restart',
    () async {
      final dir = await Directory.systemTemp.createTemp('novel-spacing-sync-');
      addTearDown(() => dir.delete(recursive: true));
      final store = NovelDefaultsStoreGlitch(() async => dir);
      final container = ProviderContainer(
        overrides: [
          novelDefaultsGlitchProvider.overrideWith(
            () => NovelDefaultsNotifierGlitch(store),
          ),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(novelDefaultsGlitchProvider.notifier);
      await notifier.applyParagraphSpacing(null, true);
      expect(container.read(novelDefaultsGlitchProvider).paragraphSpacing, 4);
      await notifier.applyParagraphSpacing(null, false);
      expect(container.read(novelDefaultsGlitchProvider).paragraphSpacing, 8);
      await notifier.applyParagraphSpacing(8, true);
      await notifier.applyParagraphSpacing(null, true);
      expect(container.read(novelDefaultsGlitchProvider).paragraphSpacing, 8);
      final restarted = NovelDefaultsStoreGlitch(
        () async => dir,
        legacyCompact: () => true,
      );
      expect((await restarted.load()).paragraphSpacing, 8);
    },
  );

  test('live sync shares the spacing with the novel reader settings', () {
    const key = 'client.novel_paragraph_spacing';
    expect(liveSyncSettingGroupGlitch(key), 'novel_reader_settings');
    expect(liveSyncSettingKeysGlitch, contains('novel_reader_settings'));
    for (final value in [0, 8, 40]) {
      expect(validLiveSyncSettingGlitch(key, value), isTrue);
    }
    for (final value in [null, -1, 41, 8.0, '8', {}, []]) {
      expect(validLiveSyncSettingGlitch(key, value), isFalse);
    }
  });

  group('paged reader', () {
    late Directory directory;
    late Isar db;
    late Chapter chapter;
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final previous = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        await Isar.initializeIsarCore(download: true);
      } finally {
        HttpOverrides.global = previous;
      }
    });
    setUp(() async {
      directory = Directory.systemTemp.createTempSync('novel-spacing-');
      db = await StorageProvider().initDB(directory.path);
      app.isar = db;
      final manga = Manga(
        source: 'source',
        author: '',
        artist: '',
        genre: [],
        imageUrl: '',
        lang: 'ko',
        link: '/novel',
        name: 'Novel',
        status: Status.ongoing,
        description: '',
        sourceId: 1,
        itemType: ItemType.novel,
      );
      db.writeTxnSync(() {
        db.mangas.putSync(manga);
        chapter = Chapter(
          mangaId: manga.id,
          name: 'Chapter',
          url: '/novel/1',
          lastPageRead: '0.5',
        )..manga.value = manga;
        db.chapters.putSync(chapter);
        chapter.manga.saveSync();
        db.settings.putSync(
          Settings(fullScreenReader: false, keepScreenOnReader: false)
            ..personalReaderModeList = [
              PersonalReaderMode()
                ..mangaId = manga.id
                ..readerMode = ReaderMode.ltr,
            ]
            ..sortChapterList = []
            ..chapterFilterDownloadedList = []
            ..chapterFilterUnreadList = []
            ..chapterFilterBookmarkedList = []
            ..filterScanlatorList = [],
        );
      });
      final previousPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(directory.path);
      addTearDown(() => PathProviderPlatform.instance = previousPaths);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final name in ['window_manager', 'flutter_tts']) {
        messenger.setMockMethodCallHandler(
          MethodChannel(name),
          (_) async => false,
        );
        addTearDown(
          () => messenger.setMockMethodCallHandler(MethodChannel(name), null),
        );
      }
      messenger.setMockMessageHandler(
        'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
        (_) async => const StandardMessageCodec().encodeMessage([null]),
      );
    });
    tearDown(() async {
      await db.close(deleteFromDisk: true);
      directory.deleteSync(recursive: true);
    });

    testWidgets('spacing change re-paginates and keeps the position', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final html = List.generate(
        80,
        (i) => '<p>Paragraph $i: enough text to fill a few pages.</p>',
      ).join();
      final container = ProviderContainer(
        overrides: [
          novelDefaultsGlitchProvider.overrideWith(
            () => NovelDefaultsNotifierGlitch(_MemoryStore()),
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
            home: NovelWebView(
              chapter: chapter,
              result: AsyncData((html, null)),
            ),
          ),
        ),
      );
      final dynamic state = tester.state(find.byType(NovelWebView));
      Future<void> settle() async {
        for (var i = 0; i < 200 && !state.scrolled; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(state.scrolled, true);
      }

      await settle();
      final before = state.cachedPagination;
      final int pages = before.pageCount;
      final double progress = before.progressForPage(state.currentSpreadIndex);
      expect(pages, greaterThan(2));

      await container
          .read(novelDefaultsGlitchProvider.notifier)
          .setParagraphSpacing(40);
      await tester.pump();
      expect(state.scrolled, true);
      for (
        var i = 0;
        i < 200 && identical(state.cachedPagination, before);
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(state.cachedPagination, isNot(same(before)));
      expect(state.cachedPagination.pageCount, greaterThan(pages));
      expect(
        state.cachedPagination.progressForPage(state.currentSpreadIndex),
        closeTo(progress, 1 / pages),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settleDatabaseGlitch(tester);
    });
  });
}
