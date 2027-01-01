import 'package:mangayomi/l10n/l10n_delegates.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/modules/browse/sources/source_layout_glitch.dart';
import 'package:mangayomi/modules/browse/sources/widgets/source_latest_glitch.dart';
import 'package:mangayomi/providers/browse_layout_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/sources/sources_screen.dart';
import 'package:mangayomi/modules/browse/sources/sources_filter_screen.dart';
import 'package:mangayomi/providers/storage_provider.dart';

void main() {
  late Directory directory;
  late Isar db;
  late ProviderContainer container;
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
    directory = Directory.systemTemp.createTempSync('browse-layout-ui-');
    db = await StorageProvider().initDB(directory.path);
    app.isar = db;
    db.writeTxnSync(
      () => db.sources.putAllSync([
        Source(
          id: 1,
          name: 'Alpha',
          lang: 'en',
          sourceCode: 'installed',
          isActive: true,
          isAdded: true,
        ),
        Source(
          id: 2,
          name: 'Beta',
          lang: 'en',
          sourceCode: 'installed',
          isActive: true,
          isAdded: true,
          lastUsed: true,
        ),
      ]),
    );
    container = ProviderContainer(
      overrides: [
        browseLayoutProviderGlitch.overrideWith(
          () => BrowseLayoutGlitch(directory: () async => directory),
        ),
      ],
    );
    await container.read(browseLayoutProviderGlitch.future);
  });
  tearDown(() async {
    container.dispose();
    await db.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });
  testWidgets('swapped sources open latest first and offer popular', (
    tester,
  ) async {
    final browse = container.read(browseLayoutProviderGlitch.notifier);
    await tester.runAsync(() => browse.setSwapPopularLatest(true));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SourcesScreen(
              tabIndex: (_) {},
              itemType: ItemType.manga,
              tabs: const [],
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 100 && find.text('Alpha').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Popular'), findsWidgets);
    expect(find.text('Latest'), findsNothing);
    final context = tester.element(find.text('Alpha').first);
    expect(swapPopularLatestGlitch(context), isTrue);
    await tester.runAsync(() => browse.setSwapPopularLatest(false));
    await tester.pump();
    expect(find.text('Latest'), findsWidgets);
    expect(find.text('Popular'), findsNothing);
    expect(swapPopularLatestGlitch(context), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'recent switch, integrated visibility, drag order and reset work',
    (tester) async {
      Future<void> settle([bool Function()? ready]) async {
        for (var i = 0; i < 500; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 50));
          if (i >= 11 && (ready == null || ready())) break;
        }
        expect(ready?.call() ?? true, isTrue);
        expect(tester.takeException(), isNull);
      }

      final recentSwitch = find.descendant(
        of: find.byType(BrowseRecentTileGlitch),
        matching: find.byType(SwitchListTile),
      );
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navigator,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Column(
                children: [
                  const BrowseRecentTileGlitch(),
                  Expanded(
                    child: SourcesScreen(
                      tabIndex: (_) {},
                      itemType: ItemType.manga,
                      tabs: const [],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await settle(() => find.text('Beta').evaluate().length == 2);
      expect(find.text('Beta'), findsNWidgets(2));
      await tester.tap(recentSwitch);
      await settle(() => find.text('Beta').evaluate().length == 1);
      expect(find.text('Beta'), findsOneWidget);
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const SourcesFilterScreen(itemType: ItemType.manga),
        ),
      );
      await tester.pump();
      await settle(
        () => find.byType(ReorderableDragStartListener).evaluate().length == 2,
      );
      expect(tester.widget<SwitchListTile>(recentSwitch).value, isTrue);
      expect(
        tester.getTopLeft(find.byType(BrowseRecentTileGlitch)).dy,
        lessThan(
          tester.getTopLeft(find.text('Source visibility and order')).dy,
        ),
      );
      await tester.tap(recentSwitch);
      await settle(
        () =>
            container
                .read(browseLayoutProviderGlitch)
                .requireValue['hideRecent'] ==
            false,
      );
      final handles = find.byType(ReorderableDragStartListener);
      expect(handles, findsNWidgets(2));
      final start = tester.getCenter(handles.at(1));
      final target = tester.getCenter(handles.at(0));
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
      await gesture.moveTo(target + const Offset(0, 10));
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pump();
      await settle(
        () =>
            (container.read(browseLayoutProviderGlitch).requireValue['manga']
                    as List)
                .isNotEmpty,
      );
      final layout = container.read(browseLayoutProviderGlitch).requireValue;
      expect(
        (layout['manga'] as List).first,
        browseSourceKeyGlitch(db.sources.getSync(2)!),
      );
      expect(
        tester.getTopLeft(find.text('Beta')).dy,
        lessThan(tester.getTopLeft(find.text('Alpha')).dy),
      );
      navigator.currentState!.pop();
      await tester.pump();
      await settle(() => find.text('Beta').evaluate().length == 1);
      expect(tester.widget<SwitchListTile>(recentSwitch).value, isFalse);
      expect(find.text('LAST USED'), findsNothing);
      await tester.tap(recentSwitch);
      await settle(
        () =>
            container
                .read(browseLayoutProviderGlitch)
                .requireValue['hideRecent'] ==
            true,
      );
      expect(find.text('Beta'), findsOneWidget);
      await tester.tap(recentSwitch);
      await settle(
        () =>
            container
                .read(browseLayoutProviderGlitch)
                .requireValue['hideRecent'] ==
            false,
      );
      expect(find.text('Beta'), findsOneWidget);
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const SourcesFilterScreen(itemType: ItemType.manga),
        ),
      );
      await tester.pump();
      await settle(
        () => find.byType(ReorderableDragStartListener).evaluate().length == 2,
      );
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Beta'));
      await settle(() => db.sources.getSync(2)!.isAdded == false);
      expect(db.sources.getSync(2)!.isAdded, false);
      await tester.tap(find.text('Reset order'));
      await settle(
        () =>
            (container.read(browseLayoutProviderGlitch).requireValue['manga']
                    as List)
                .isEmpty,
      );
      expect(
        container.read(browseLayoutProviderGlitch).requireValue['manga'],
        isEmpty,
      );
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Beta'));
      await settle(() => db.sources.getSync(2)!.isAdded == true);
      navigator.currentState!.pop();
      await tester.pump();
      await settle(() => find.text('Beta').evaluate().length == 2);
      expect(tester.widget<SwitchListTile>(recentSwitch).value, isFalse);
      await tester.tap(recentSwitch);
      await settle(() => find.text('Beta').evaluate().length == 1);
      await tester.pumpWidget(const SizedBox());
      await settle();
    },
  );
}
