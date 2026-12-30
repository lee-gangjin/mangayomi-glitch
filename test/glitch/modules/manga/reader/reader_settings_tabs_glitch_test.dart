import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/reader_common/widgets/page_transition_row_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/extended_app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/client_settings_glitch.dart';
import 'package:mangayomi/glitch/services/page_turn_glitch.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_translate_settings_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/translation_summary_glitch.dart';
import 'package:mangayomi/glitch/providers/page_curl_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_settings_modal.dart';
import 'package:mangayomi/glitch/modules/manga/reader/widgets/reader_settings_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  late Isar db;
  late ProviderContainer container;
  late bool previousCurl;
  late bool previousSkip;
  late Directory directory;
  late PathProviderPlatform oldPaths;
  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
  });
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('reader-tabs-glitch-');
    db = await StorageProvider().initDB(directory.path);
    app.isar = db;
    db.writeTxnSync(() => db.settings.putSync(Settings()));
    oldPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    previousSkip = PageTurnGlitch.skipLtr;
    previousCurl = PageCurlSettingGlitch.store.current;
    await PageCurlSettingGlitch.store.reload();
    container = ProviderContainer();
    await container.read(pageCurlProviderGlitch.future);
    await container.read(pageTurnGlitchProvider.notifier).ready;
  });
  tearDown(() async {
    PageTurnGlitch.skipLtr = previousSkip;
    PageCurlSettingGlitch.store.current = previousCurl;
    container.dispose();
    PathProviderPlatform.instance = oldPaths;
    await db.close(deleteFromDisk: true);
    await directory.delete(recursive: true);
  });
  test(
    'legacy flags, shared flipbook and reader-specific motion round-trip',
    () async {
      const mode = ReaderMode.ltr;
      final manga = readerTransitionGlitch(mode);
      final novel = readerTransitionGlitch(mode, novel: true);
      final handle = container.read(pageCurlProviderGlitch.notifier);
      final turns = container.read(pageTurnGlitchProvider.notifier);
      for (final enabled in [false, true]) {
        for (final curl in [false, true]) {
          await container
              .read(animatePageTransitionsStateProvider.notifier)
              .set(enabled);
          await turns.setSkipLtr(!enabled);
          await handle.set(curl);
          final expected = !enabled
              ? PageTransitionGlitch.off
              : curl
              ? PageTransitionGlitch.flipbook
              : PageTransitionGlitch.animation;
          expect(container.read(manga), expected);
          expect(container.read(novel), expected);
          expect(
            container.read(readerTransitionGlitch(ReaderMode.rtl)),
            expected,
          );
          for (final other in ReaderMode.values.where(
            (m) => !m.isHorizontalPaged,
          )) {
            expect(
              container.read(readerTransitionGlitch(other)),
              enabled
                  ? PageTransitionGlitch.animation
                  : PageTransitionGlitch.off,
            );
          }
        }
      }
      await handle.select(PageTransitionGlitch.off, mode: mode, novel: true);
      expect(container.read(manga), PageTransitionGlitch.animation);
      expect(container.read(novel), PageTransitionGlitch.off);
      for (final choice in PageTransitionGlitch.values) {
        await turns.setSkipLtr(true);
        await handle.select(choice, mode: mode, novel: false);
        expect(container.read(manga), choice);
        expect(container.read(novel), PageTransitionGlitch.off);
        await handle.select(choice, mode: mode, novel: true);
        expect(container.read(novel), choice);
        expect(
          await PageCurlSettingGlitch.store.read(),
          choice == PageTransitionGlitch.flipbook,
        );
        expect(
          await PageTurnStoreGlitch(() async => directory).load(),
          !choice.animated,
        );
        final stored = db.settings.where().findFirstSync()!;
        expect(
          liveSyncExtendedAppSettingsGlitch(
            stored,
          )['reader.animatePageTransitions'],
          choice.animated,
        );
        expect(
          liveSyncClientSettingsGlitch['client.reader_page_curl']!.valid(
            choice == PageTransitionGlitch.flipbook,
          ),
          isTrue,
        );
        expect(
          liveSyncClientSettingsGlitch['client.novel_skip_ltr_animation']!
              .valid(!choice.animated),
          isTrue,
        );
      }
      container.dispose();
      await PageCurlSettingGlitch.store.reload();
      container = ProviderContainer();
      await container.read(pageCurlProviderGlitch.future);
      await container.read(pageTurnGlitchProvider.notifier).ready;
      expect(container.read(manga), PageTransitionGlitch.flipbook);
      expect(container.read(novel), PageTransitionGlitch.flipbook);
      await container
          .read(pageCurlProviderGlitch.notifier)
          .select(
            PageTransitionGlitch.off,
            mode: ReaderMode.verticalContinuous,
            novel: true,
          );
      expect(container.read(novel), PageTransitionGlitch.flipbook);
    },
  );

  testWidgets('transition choices follow reading mode and reduced motion', (
    tester,
  ) async {
    Future<List<PageTransitionGlitch>> choices(
      ReaderMode mode, {
      bool novel = false,
      bool reduced = false,
    }) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: PageTransitionRowGlitch(mode: mode, novel: novel),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester
          .widgetList<ShioriValueRow<PageTransitionGlitch>>(
            find.byType(ShioriValueRow<PageTransitionGlitch>),
          )
          .expand((row) => row.options.map((option) => option.value))
          .toList();
    }

    const basic = [PageTransitionGlitch.off, PageTransitionGlitch.animation];
    for (final mode in ReaderMode.values) {
      expect(
        await choices(mode),
        mode.isHorizontalPaged ? PageTransitionGlitch.values : basic,
      );
      expect(
        await choices(mode, novel: true),
        mode == ReaderMode.ltr ? PageTransitionGlitch.values : isEmpty,
      );
    }
    expect(await choices(ReaderMode.ltr, reduced: true), basic);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reader keeps filter index and appends upscale then translation',
    (tester) async {
      tester.view.physicalSize = const Size(360, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final chapter = Chapter(mangaId: 42, id: 5, name: 'Sample');
      final autoPage = ValueNotifier(false);
      final autoScroll = ValueNotifier(false);
      final offset = ValueNotifier(1.0);
      addTearDown(autoPage.dispose);
      addTearDown(autoScroll.dispose);
      addTearDown(offset.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => ReaderSettingsModal.show(
                    mangaIdGlitch: 42,
                    summaryChapterGlitch: chapter,
                    summaryPageGlitch: 7,
                    context: context,
                    vsync: tester,
                    currentReaderModeProvider: Provider<ReaderMode?>(
                      (ref) => ReaderMode.ltr,
                    ),
                    autoScrollPage: autoPage,
                    autoScroll: autoScroll,
                    pageOffset: offset,
                    onReaderModeChanged: (_, _) {},
                    onAutoScrollSave: (_, _) {},
                    onFullScreenToggle: () {},
                    onAutoPageScroll: () {},
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.widgetList<Tab>(find.byType(Tab)).map((t) => t.text), [
        '읽기 모드',
        '리더',
        '사용자 정의 필터',
        '업스케일',
        '번역',
      ]);
      expect(find.text('글리치'), findsNothing);
      Future<void> openTab(int index) async {
        final tab = find.byType(Tab).at(index);
        await tester.ensureVisible(tab);
        await tester.pumpAndSettle();
        await tester.tap(tab);
        await tester.pumpAndSettle();
        expect(
          tester.widget<TabBar>(find.byType(TabBar)).controller!.index,
          index,
        );
      }

      await openTab(1);
      expect(find.byType(MangaUpscaleTileGlitch), findsNothing);
      expect(find.byType(PageTranslateTilesGlitch), findsNothing);
      final transition = find.byType(PageTransitionRowGlitch);
      expect(transition, findsOneWidget);
      expect(find.text('페이지 전환 애니메이션'), findsNothing);
      expect(find.text('플립북 스타일 페이지 넘김'), findsNothing);
      expect(container.read(pageCurlProviderGlitch).value, isFalse);
      await tester.ensureVisible(transition);
      await tester.pumpAndSettle();
      await tester.tap(find.text('페이지 전환 방식'));
      await tester.pumpAndSettle();
      expect(find.text('끄기'), findsOneWidget);
      await tester.tap(find.text('플립북'));
      for (
        var i = 0;
        i < 100 && container.read(pageCurlProviderGlitch).value != true;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      expect(await tester.runAsync(PageCurlSettingGlitch.store.read), isTrue);
      await tester.pumpAndSettle();
      expect(container.read(pageCurlProviderGlitch).value, isTrue);
      expect(find.text('플립북'), findsOneWidget);
      await openTab(2);
      await openTab(3);
      expect(
        tester
            .widget<MangaUpscaleTileGlitch>(find.byType(MangaUpscaleTileGlitch))
            .mangaId,
        42,
      );
      expect(find.byType(PageTranslateTilesGlitch), findsNothing);
      await openTab(4);
      expect(find.byType(MangaUpscaleTileGlitch), findsNothing);
      expect(
        tester
            .widget<PageTranslateTilesGlitch>(
              find.byType(PageTranslateTilesGlitch),
            )
            .mangaId,
        42,
      );
      final summary = tester.widget<TranslationSummaryTileGlitch>(
        find.byType(TranslationSummaryTileGlitch),
      );
      expect(summary.chapter, same(chapter));
      expect(summary.page, 7);
      expect(find.byType(TranslatePrefetchAmountTileGlitch), findsOneWidget);
      expect(find.byType(MangaReaderSettingsGlitch), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
