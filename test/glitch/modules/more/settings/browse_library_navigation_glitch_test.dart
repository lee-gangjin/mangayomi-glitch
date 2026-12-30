import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:mangayomi/glitch/modules/more/settings/detail_visibility_glitch.dart';
import 'package:mangayomi/glitch/providers/browse_layout_glitch.dart';
import 'package:mangayomi/glitch/providers/chapter_number_notice_glitch.dart';
import 'package:mangayomi/glitch/providers/chrome_options_glitch.dart';
import 'package:mangayomi/glitch/providers/grid_extent_glitch.dart';
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/modules/more/settings/browse/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/router/router.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => Isar.initializeIsarCore(download: true));
  late Directory dir;
  late ProviderContainer container;
  late PathProviderPlatform previousPaths;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('native-settings-');
    previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir.path);
    app.isar = await StorageProvider().initDB(dir.path);
    settingsRepository.forget();
    File('${dir.path}/glitch_browse_layout.json').writeAsStringSync(
      jsonEncode({
        ...defaultBrowseLayoutGlitch,
        'hideRecent': true,
        swapPopularLatestKeyGlitch: true,
      }),
    );
    File('${dir.path}/glitch_detail_visibility.json')
        .writeAsStringSync('{"hideRecommendationsAndRelated":true}');
    File('${dir.path}/glitch_chapter_number_notice.json')
        .writeAsStringSync('true');
    File('${dir.path}/glitch_grid_extent').writeAsStringSync('260');
    for (final option in ChromeOptionGlitch.values) {
      File('${dir.path}/${option.file}').writeAsStringSync('true');
      await option.store.reload();
    }
    await GridExtentGlitch.reload();
    await LibraryUpdateConfigStoreGlitch(() async => dir).save(
      const LibraryUpdateConfigGlitch(
        concurrency: 4,
        perSource: 7,
        hideToast: true,
        refreshOnOpen: true,
      ),
    );
    container = ProviderContainer();
    await container.read(browseLayoutProviderGlitch.future);
    await container.read(hideDetailDiscoveryGlitchProvider.future);
    await container.read(hideChapterNumberNoticeProviderGlitch.future);
    await container.read(libraryUpdateConfigGlitchProvider.notifier).ready;
    for (final option in ChromeOptionGlitch.values) {
      await container.read(chromeOptionProviderGlitch(option).future);
    }
  });

  tearDown(() async {
    container.dispose();
    settingsRepository.forget();
    await app.isar.close(deleteFromDisk: true);
    PathProviderPlatform.instance = previousPaths;
    DuoGlitch.current = false;
    for (final option in ChromeOptionGlitch.values) {
      option.store.current = false;
    }
    GridExtentGlitch.value.value = GridExtentGlitch.fallback;
    await dir.delete(recursive: true);
  });

  for (final size in [const Size(390, 844), const Size(1280, 900)]) {
    testWidgets(
      'native options preserve values and legacy back paths at $size',
      (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final router = container.read(routerProvider);
        addTearDown(router.dispose);
        router.go('/settings');
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: GridExtentScopeGlitch(
              load: false,
              child: MaterialApp.router(
                routerConfig: router,
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('en'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        Future<void> open(String route, {Object? extra}) async {
          router.push(route, extra: extra);
          await tester.pumpAndSettle();
        }

        Future<void> back() async {
          await tester.pageBack();
          await tester.pumpAndSettle();
          expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);
        }

        Future<void> toggle(String title) async {
          final finder = find.widgetWithText(ShioriSwitchRow, title);
          await tester.scrollUntilVisible(
            finder,
            200,
            scrollable: find
                .byWidgetPredicate(
                  (widget) =>
                      widget is Scrollable &&
                      widget.axisDirection == AxisDirection.down,
                )
                .first,
          );
          await tester.pumpAndSettle();
          final row = tester.widget<ShioriSwitchRow>(finder);
          expect(row.value, isTrue, reason: title);
          expect(row.subtitle, isNull, reason: title);
          await tester.tap(
            find.descendant(of: finder, matching: find.byType(Switch)),
          );
          for (
            var i = 0;
            i < 500 && tester.widget<ShioriSwitchRow>(finder).value;
            i++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          expect(
            tester.widget<ShioriSwitchRow>(finder).value,
            isFalse,
            reason: title,
          );
        }

        await open('/browseS');
        await toggle('Hide recently used sources');
        await toggle('Swap popular and latest');
        expect(
          container.read(browseLayoutProviderGlitch).requireValue['hideRecent'],
          false,
        );
        expect(
          container
              .read(browseLayoutProviderGlitch)
              .requireValue[swapPopularLatestKeyGlitch],
          false,
        );
        expect(container.read(onlyIncludePinnedSourceStateProvider), false);
        await back();
        await open('/general');
        for (final title in [
          'Hide library update toast',
          'Refresh when opening a series',
          'Hide recommendations and related titles',
          'Hide chapter numbering notice',
        ]) {
          await toggle(title);
        }
        for (final (title, expected, changed) in [
          ('Parallel library updates', 4.0, 5.0),
          ('Parallel updates per source', 7.0, 8.0),
          ('Auto grid cover max width', 260.0, 270.0),
        ]) {
          final finder = find.widgetWithText(ShioriSliderRow, title);
          await tester.ensureVisible(finder);
          final row = tester.widget<ShioriSliderRow>(finder);
          expect(row.value, expected);
          await tester.runAsync(() async {
            row.onChanged!(changed);
            row.onChangeEnd?.call(changed);
          });
          for (
            var i = 0;
            i < 100 && tester.widget<ShioriSliderRow>(finder).value != changed;
            i++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          await tester.pumpAndSettle();
          expect(tester.widget<ShioriSliderRow>(finder).value, changed);
        }
        expect(find.text('Reset per-series Glitch settings'), findsOneWidget);
        await tester.ensureVisible(
          find.text('Reset per-series Glitch settings'),
        );
        await tester.tap(find.text('Reset per-series Glitch settings'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'Global settings and reading progress are preserved.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await back();
        await open('/appearance');
        expect(find.text('Duo reader right rail'), findsNothing);
        await toggle('Always show bottom menu');
        await back();
        DuoGlitch.current = true;
        await open('/appearance');
        await toggle('Duo reader right rail');
        await back();
        for (final (id, title) in [
          ('browse', 'Browse'),
          ('library', 'General'),
          ('navigation', 'Appearance'),
        ]) {
          await open('/glitchSection', extra: id);
          expect(find.widgetWithText(AppBar, title), findsOneWidget);
          await back();
        }
        await open('/glitch');
        expect(find.widgetWithText(AppBar, 'General'), findsOneWidget);
        expect(find.text('Reset per-series Glitch settings'), findsOneWidget);
        await back();
        final saved = await tester.runAsync(
          () => LibraryUpdateConfigStoreGlitch(() async => dir).load(),
        );
        expect(
          saved,
          const LibraryUpdateConfigGlitch(concurrency: 5, perSource: 8),
        );
        expect(
          File('${dir.path}/glitch_grid_extent').readAsStringSync(),
          '270.0',
        );
        expect(
          File('${dir.path}/glitch_menu_always').readAsStringSync(),
          'false',
        );
        expect(
          File('${dir.path}/glitch_duo_reader_rail').readAsStringSync(),
          'false',
        );
        expect(
          jsonDecode(
            File('${dir.path}/glitch_browse_layout.json').readAsStringSync(),
          ),
          defaultBrowseLayoutGlitch,
        );
        expect(
          jsonDecode(
            File('${dir.path}/glitch_detail_visibility.json')
                .readAsStringSync(),
          ),
          {'hideRecommendationsAndRelated': false},
        );
        expect(
          File('${dir.path}/glitch_chapter_number_notice.json')
              .readAsStringSync(),
          'false',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
