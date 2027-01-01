import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/main_view/duo_chrome_glitch.dart';
import 'package:mangayomi/modules/main_view/duo_system_bar_glitch.dart';
import 'package:mangayomi/providers/chrome_options_glitch.dart';
import 'package:mangayomi/utils/duo_glitch.dart';
import 'package:mangayomi/utils/duo_reserved_regions_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/modules/main_view/nav_actions.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/router/router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class _Order extends NavigationOrderState {
  @override
  List<String> build() => ['/MangaLibrary', '/more'];
}

class _Hidden extends HideItemsState {
  @override
  List<String> build() => const [];
}

class _Grouping extends NavGroupingState {
  @override
  bool build() => false;
}

class _Tooltip extends ShowNavDoubleTapTooltipState {
  @override
  bool build() => false;
}

void main() {
  tearDown(() {
    DuoGlitch.current = false;
    DuoReservedRegionsGlitch.regions.value = const [];
  });

  testWidgets('ordinary phones bypass Duo layout and router observation', (
    tester,
  ) async {
    DuoGlitch.current = false;
    await tester.pumpWidget(
      const ProviderScope(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: DuoChromeGlitch(child: Text('ordinary phone')),
        ),
      ),
    );
    expect(find.text('ordinary phone'), findsOneWidget);
    expect(find.byType(Overlay), findsNothing);
    expect(find.byKey(const ValueKey('duo-tabs')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets(
      'the folded Duo keeps its rail and readable reader status ($brightness)',
      (tester) async {
        DuoGlitch.current = true;
        tester.view.physicalSize = const Size(466, 678);
        tester.view.devicePixelRatio = 1;
        tester.view.padding = const FakeViewPadding(right: 84);
        double? contentRightInset;
        addTearDown(tester.view.reset);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              DuoReservedRegionsGlitch.channel,
              (_) async => [
                for (final r in DuoReservedRegionsGlitch.regions.value)
                  {
                    'left': r.left,
                    'top': r.top,
                    'right': r.right,
                    'bottom': r.bottom,
                  },
              ],
            );
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(DuoReservedRegionsGlitch.channel, null),
        );
        final router = GoRouter(
          navigatorKey: navigatorKey,
          initialLocation: '/MangaLibrary',
          routes: [
            GoRoute(
              path: '/MangaLibrary',
              builder: (context, _) {
                contentRightInset = MediaQuery.paddingOf(context).right;
                return const Scaffold(body: Text('library'));
              },
            ),
            GoRoute(
              path: '/mangaReaderView',
              builder: (context, _) {
                contentRightInset = MediaQuery.paddingOf(context).right;
                return const Scaffold(body: Text('reader'));
              },
            ),
            GoRoute(
              path: '/detail',
              builder: (_, _) => const Scaffold(body: Text('detail')),
            ),
          ],
        );
        final container = ProviderContainer(
          overrides: [
            routerProvider.overrideWith((_) => router),
            navigationOrderStateProvider.overrideWith(_Order.new),
            hideItemsStateProvider.overrideWith(_Hidden.new),
            navGroupingProvider.overrideWith(_Grouping.new),
            showNavDoubleTapTooltipStateProvider.overrideWith(_Tooltip.new),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: router,
              builder: (_, child) => DuoChromeGlitch(child: child!),
              theme: buildShioriTheme(
                brightness: brightness,
                colors: FlexColor.schemesList[2].light,
                tintSurfaces: false,
                blendLevel: 10,
                density: ShioriDensity.phone,
              ),
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final tabs = find.byKey(const ValueKey('duo-tabs'));
        expect(tabs, findsOneWidget);
        expect(find.byKey(const ValueKey('duo-back')), findsNothing);
        expect(
          tester
              .widget<ColoredBox>(
                find
                    .ancestor(of: tabs, matching: find.byType(ColoredBox))
                    .first,
              )
              .color,
          Theme.of(tester.element(tabs)).scaffoldBackgroundColor,
        );
        expect(
          tester.getCenter(tabs).dx,
          closeTo(466 - ShioriLayout.columnCenter, 0.5),
        );
        expect(
          tester.getBottomLeft(tabs).dy,
          lessThanOrEqualTo(678 - ShioriSpace.s4),
        );
        final library = tester.widget<IconButton>(
          find.ancestor(
            of: find.byIcon(Symbols.book_rounded),
            matching: find.byType(IconButton),
          ),
        );
        expect(
          library.color,
          isNot(
            equals(
              tester
                  .widget<IconButton>(
                    find.ancestor(
                      of: find.byIcon(Symbols.more_horiz_rounded),
                      matching: find.byType(IconButton),
                    ),
                  )
                  .color,
            ),
          ),
        );
        expect(tester.getTopLeft(find.text('library')).dx, lessThan(382));
        expect(
          tester.getCenter(find.byIcon(Symbols.book_rounded)).dx,
          closeTo(466 - ShioriLayout.columnCenter, 0.5),
        );
        expect(contentRightInset, 0);
        expect(tester.getSize(tabs).width, 48 + ShioriSpace.s8);
        expect(
          tester.getSize(tabs).height,
          2 * (48 + ShioriSpace.s8) + ShioriSpace.s8,
        );
        expect(library.iconSize, ShioriIconSize.large.value);
        expect(
          library.style!.backgroundColor!.resolve({}),
          tester.element(tabs).shiori.color.ink0,
        );

        router.push('/detail');
        await tester.pumpAndSettle();
        expect(find.text('detail'), findsOneWidget);
        expect(tabs, findsOneWidget);
        expect(find.byKey(const ValueKey('duo-back')), findsOneWidget);
        expect(
          tester.getTopLeft(find.byKey(const ValueKey('duo-back'))).dy,
          160.0,
        );
        DuoReservedRegionsGlitch.regions.value = const [
          Rect.fromLTRB(390, 40, 440, 220),
          Rect.fromLTRB(0, 0, 100, 400),
        ];
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.byKey(const ValueKey('duo-back'))).dy,
          228,
        );
        DuoReservedRegionsGlitch.regions.value = const [];
        await tester.pumpAndSettle();
        final back = find.ancestor(
          of: find.byKey(const ValueKey('duo-back')),
          matching: find.byType(Material),
        );
        expect(tester.widget<Material>(back.first).shape, const CircleBorder());
        expect(tester.getSize(back.first), const Size(48, 48));
        expect(
          tester.getCenter(back.first).dx,
          closeTo(466 - ShioriLayout.columnCenter, 0.5),
        );

        await tester.tap(find.byKey(const ValueKey('duo-back')));
        await tester.pumpAndSettle();
        expect(find.text('library'), findsOneWidget);
        expect(router.canPop(), isFalse);

        router.push('/mangaReaderView');
        await tester.pumpAndSettle();
        expect(find.text('reader'), findsOneWidget);
        expect(find.byKey(const ValueKey('duo-tabs')), findsNothing);
        expect(contentRightInset, 84);
        expect(tester.getSize(find.byType(Scaffold)).width, 466);
        final readerBack = find.byKey(const ValueKey('duo-back'));
        expect(readerBack, findsNothing);
        final status = find.byKey(const ValueKey('duo-reader-status'));
        expect(status, findsNothing);
        DuoReservedRegionsGlitch.regions.value = const [
          Rect.fromLTRB(390.0, 40.0, 440.0, 240.0),
        ];
        syncReaderChromeGlitch(true);
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.byKey(const ValueKey('duo-back'))).dy,
          240 + ShioriSpace.s8,
        );
        expect(status, findsOneWidget);
        expect(
          tester.getSize(status),
          const Size(56, 240 - ShioriSpace.s8 - kToolbarHeight),
        );
        expect(tester.getTopLeft(status).dy, kToolbarHeight);
        expect(tester.getCenter(status).dx, 466 - ShioriLayout.columnCenter);
        DuoReservedRegionsGlitch.regions.value = const [
          Rect.fromLTRB(360.0, 0.0, 490.0, 240.0),
        ];
        await DuoReservedRegionsGlitch.refresh();
        await tester.pumpAndSettle();
        expect(tester.getSize(status).width, 56);
        expect(tester.getCenter(status).dx, 466 - ShioriLayout.columnCenter);
        expect(tester.getCenter(readerBack).dx, tester.getCenter(status).dx);
        expect(tester.getRect(status).right, lessThan(466));
        expect(tester.getTopLeft(readerBack).dy, 240 + ShioriSpace.s8);
        DuoReservedRegionsGlitch.regions.value = const [
          Rect.fromLTRB(360.0, 0.0, 490.0, 280.0),
        ];
        await DuoReservedRegionsGlitch.refresh();
        await tester.pump();
        expect(tester.getTopLeft(readerBack).dy, 248);
        await tester.pump(const Duration(milliseconds: 80));
        final movingTop = tester.getTopLeft(readerBack).dy;
        expect(movingTop, greaterThan(248));
        expect(movingTop, lessThan(288));
        expect(movingTop - tester.getBottomLeft(status).dy, closeTo(16, .01));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(readerBack).dy, 288);
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await tester.pumpAndSettle();
        DuoReservedRegionsGlitch.regions.value = const [
          Rect.fromLTRB(360.0, 0.0, 490.0, 320.0),
        ];
        await DuoReservedRegionsGlitch.refresh();
        await tester.pump();
        await tester.pump();
        expect(tester.getTopLeft(readerBack).dy, 328);
        final decoration =
            tester.widget<DecoratedBox>(status).decoration as ShapeDecoration;
        expect(
          decoration.shape,
          const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              bottom: Radius.circular(ShioriShape.pill),
            ),
          ),
        );
        final tokens = tester.element(status).shiori;
        expect(decoration.color, tokens.color.ink1);
        final ground = Color.alphaBlend(
          decoration.color!,
          Colors.white,
        ).computeLuminance();
        final ink = tokens.color.fg.computeLuminance();
        final contrast = ink > ground
            ? (ink + 0.05) / (ground + 0.05)
            : (ground + 0.05) / (ink + 0.05);
        expect(contrast, greaterThanOrEqualTo(4.5));
        expect(
          tester
              .widget<IgnorePointer>(
                find
                    .ancestor(of: status, matching: find.byType(IgnorePointer))
                    .first,
              )
              .ignoring,
          isTrue,
        );
        expect(tester.getSize(find.byType(Scaffold)).width, 466);
        tester.view.physicalSize = const Size(800, 800);
        await tester.pumpAndSettle();
        expect(status, findsNothing);
        tester.view.physicalSize = const Size(466, 678);
        await tester.pumpAndSettle();
        expect(status, findsOneWidget);
        DuoReservedRegionsGlitch.regions.value = const [];
        syncReaderChromeGlitch(false);
        await tester.pumpAndSettle();
        syncReaderChromeGlitch(true);
        await tester.pumpAndSettle();
        expect(readerBack, findsOneWidget);
        expect(
          tester.getCenter(readerBack).dx,
          closeTo(466 - ShioriLayout.columnCenter, 0.5),
        );
        syncReaderChromeGlitch(false);
        await tester.pumpAndSettle();
        expect(readerBack, findsNothing);
        expect(status, findsNothing);
        syncReaderChromeGlitch(true);
        await tester.pumpAndSettle();
        await tester.tap(readerBack);
        await tester.pumpAndSettle();
        expect(find.text('library'), findsOneWidget);
        expect(status, findsNothing);
        expect(readerChromeVisibleGlitch.value, isFalse);
        tester.view.physicalSize = const Size(466, 320);
        router.push('/detail');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final scroll = find.byType(SingleChildScrollView);
        expect(tester.getTopLeft(scroll).dy, greaterThanOrEqualTo(224));
        await tester.drag(scroll, const Offset(0, -100));
        await tester.pumpAndSettle();
        expect(
          find.byIcon(Symbols.more_horiz_rounded).hitTestable(),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        tester.view.padding = const FakeViewPadding();
        await tester.pumpAndSettle();
        expect(tester.getSize(tabs).width, 48 + ShioriSpace.s8);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
      },
    );
  }

  testWidgets(
    'the expanded portrait Duo lifts page bars beside the status cluster',
    (tester) async {
      DuoGlitch.current = true;
      tester.view.physicalSize = const Size(678, 932);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 82);
      tester.view.viewPadding = const FakeViewPadding(top: 82);
      addTearDown(tester.view.reset);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            DuoReservedRegionsGlitch.channel,
            (_) async => [
              for (final r in DuoReservedRegionsGlitch.regions.value)
                {
                  'left': r.left,
                  'top': r.top,
                  'right': r.right,
                  'bottom': r.bottom,
                },
            ],
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(DuoReservedRegionsGlitch.channel, null),
      );
      double? pageTop;
      EdgeInsetsGeometry? actionsPadding;
      double? toolbarHeight;
      final router = GoRouter(
        navigatorKey: navigatorKey,
        initialLocation: '/MangaLibrary',
        routes: [
          GoRoute(
            path: '/MangaLibrary',
            builder: (context, _) {
              pageTop = MediaQuery.paddingOf(context).top;
              actionsPadding = Theme.of(context).appBarTheme.actionsPadding;
              toolbarHeight = Theme.of(context).appBarTheme.toolbarHeight;
              return const Scaffold(body: Text('library'));
            },
          ),
          GoRoute(
            path: '/mangaReaderView',
            builder: (context, _) {
              pageTop = MediaQuery.paddingOf(context).top;
              actionsPadding = Theme.of(context).appBarTheme.actionsPadding;
              return const Scaffold(body: Text('reader'));
            },
          ),
        ],
      );
      final container = ProviderContainer(
        overrides: [
          routerProvider.overrideWith((_) => router),
          navigationOrderStateProvider.overrideWith(_Order.new),
          hideItemsStateProvider.overrideWith(_Hidden.new),
          navGroupingProvider.overrideWith(_Grouping.new),
          showNavDoubleTapTooltipStateProvider.overrideWith(_Tooltip.new),
        ],
      );
      addTearDown(container.dispose);
      Future<void> pumpApp() => tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            builder: (_, child) => DuoChromeGlitch(child: child!),
            theme: buildShioriTheme(
              brightness: Brightness.light,
              colors: FlexColor.schemesList[2].light,
              tintSurfaces: false,
              blendLevel: 10,
              density: ShioriDensity.phone,
            ),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await pumpApp();
      await tester.pumpAndSettle();
      expect(pageTop, 82);
      expect(actionsPadding, isNull);
      expect(find.byKey(const ValueKey('duo-tabs')), findsNothing);

      DuoReservedRegionsGlitch.regions.value = const [
        Rect.fromLTRB(518.0, 20.0, 678.0, 80.0),
      ];
      router.push('/mangaReaderView');
      await tester.pumpAndSettle();
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('library'), findsOneWidget);
      expect(pageTop, 0);
      expect(toolbarHeight, 80 + 12);
      expect(actionsPadding, const EdgeInsets.only(right: 678 - 518));

      router.push('/mangaReaderView');
      await tester.pumpAndSettle();
      expect(pageTop, 82);
      expect(actionsPadding, isNull);
      router.pop();
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(932, 678);
      tester.view.padding = const FakeViewPadding(right: 84);
      tester.view.viewPadding = const FakeViewPadding(right: 84);
      DuoReservedRegionsGlitch.regions.value = const [
        Rect.fromLTRB(848, 0, 932, 124),
      ];
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('duo-tabs')), findsOneWidget);
      expect(pageTop, 0);
      expect(actionsPadding, isNull);
      router.push('/mangaReaderView');
      await tester.pumpAndSettle();
      readerChromeVisibleGlitch.value = true;
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('duo-reader-status')), findsOneWidget);
      expect(find.byKey(const ValueKey('duo-back')), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('duo-back'))).dy,
        124 + ShioriSpace.s8,
      );
      expect(
        tester
            .getBottomLeft(find.byKey(const ValueKey('duo-reader-status')))
            .dy,
        124 + ShioriSpace.s8 - ShioriSpace.s16,
      );
      readerChromeVisibleGlitch.value = false;
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('duo-back')), findsNothing);
      router.pop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
    },
  );

  test('a second rail tap inside the window counts as a double tap', () {
    final t0 = DateTime(2026, 11, 23, 12);
    expect(RailTapGlitch.hit('/MangaLibrary', t0), isFalse);
    expect(
      RailTapGlitch.hit('/MangaLibrary', t0.add(navDoubleTapWindow ~/ 2)),
      isTrue,
    );
    expect(
      RailTapGlitch.hit('/MangaLibrary', t0.add(navDoubleTapWindow)),
      isFalse,
    );
    expect(RailTapGlitch.hit('/more', t0.add(navDoubleTapWindow)), isFalse);
    expect(RailTapGlitch.hit('/more', t0.add(navDoubleTapWindow * 2)), isFalse);
  });

  Future<(GoRouter, List<bool>)> pumpReader(
    WidgetTester tester,
    Size size,
    FakeViewPadding padding,
  ) async {
    DuoGlitch.current = true;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = padding;
    addTearDown(tester.view.reset);
    final turned = <bool>[];
    final owner = Object();
    DuoReaderTurnGlitch.attach(owner, turned.add, () => turned.add(true));
    addTearDown(() => DuoReaderTurnGlitch.detach(owner));
    final router = GoRouter(
      navigatorKey: navigatorKey,
      initialLocation: '/MangaLibrary',
      routes: [
        for (final path in [
          '/MangaLibrary',
          '/mangaReaderView',
          '/animePlayerView',
        ])
          GoRoute(
            path: path,
            builder: (_, _) => Scaffold(
              body: SizedBox.expand(key: ValueKey(path), child: Text(path)),
            ),
          ),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        routerProvider.overrideWith((_) => router),
        navigationOrderStateProvider.overrideWith(_Order.new),
        hideItemsStateProvider.overrideWith(_Hidden.new),
        navGroupingProvider.overrideWith(_Grouping.new),
        showNavDoubleTapTooltipStateProvider.overrideWith(_Tooltip.new),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          builder: (_, child) => DuoChromeGlitch(child: child!),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (router, turned);
  }

  testWidgets('the folded Duo reader rail narrows the page and turns pages', (
    tester,
  ) async {
    ChromeOptionGlitch.duoReaderRail.store.current = true;
    addTearDown(() => ChromeOptionGlitch.duoReaderRail.store.current = false);
    final (router, turned) = await pumpReader(
      tester,
      const Size(466, 678),
      const FakeViewPadding(right: 84),
    );
    final libraryWidth = tester
        .getSize(find.byKey(const ValueKey('/MangaLibrary')))
        .width;
    router.push('/mangaReaderView');
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('/mangaReaderView'))).width,
      libraryWidth,
    );
    expect(libraryWidth, lessThan(466));
    expect(find.byKey(const ValueKey('duo-back')), findsOneWidget);
    expect(find.byKey(const ValueKey('duo-reader-status')), findsNothing);
    expect(find.byIcon(Symbols.book_rounded), findsNothing);
    await tester.tap(find.byTooltip('Next page'));
    await tester.tap(find.byTooltip('Previous page'));
    expect(turned, [true, false]);
    await tester.tap(find.byTooltip('Menu'));
    expect(turned, [true, false, true]);
    expect(
      tester.getCenter(find.byTooltip('Menu')).dy,
      greaterThan(tester.getCenter(find.byTooltip('Next page')).dy),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('duo-tabs'))).dy -
          tester.getBottomLeft(find.byKey(const ValueKey('duo-back'))).dy,
      ShioriSpace.s16,
    );

    DuoSystemBarGlitch.edge.value = 2;
    addTearDown(() => DuoSystemBarGlitch.edge.value = 0);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Next page'), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('/mangaReaderView'))).width,
      466 - 84,
    );
    DuoSystemBarGlitch.edge.value = 0;
    await tester.pumpAndSettle();

    router.pop();
    await tester.pumpAndSettle();
    router.push('/animePlayerView');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Next page'), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('/animePlayerView'))).width,
      466,
    );
  });

  for (final (name, size, padding) in [
    ('landscape', Size(951, 669), FakeViewPadding(right: 84)),
    ('portrait', Size(669, 951), FakeViewPadding(top: 82)),
  ]) {
    testWidgets('the unfolded $name Duo reader ignores the rail option', (
      tester,
    ) async {
      Future<(double, bool)> measure(bool on) async {
        ChromeOptionGlitch.duoReaderRail.store.current = on;
        final (router, _) = await pumpReader(tester, size, padding);
        router.push('/mangaReaderView');
        await tester.pumpAndSettle();
        final result = (
          tester.getSize(find.byKey(const ValueKey('/mangaReaderView'))).width,
          find.byTooltip('Next page').evaluate().isNotEmpty,
        );
        await tester.pumpWidget(const SizedBox());
        return result;
      }

      addTearDown(() => ChromeOptionGlitch.duoReaderRail.store.current = false);
      final off = await measure(false);
      final on = await measure(true);
      expect(on, off);
      expect(on.$2, isFalse);
    });
  }

  testWidgets('switching the rail option reaches an open reader at once', (
    tester,
  ) async {
    addTearDown(() => ChromeOptionGlitch.duoReaderRail.store.current = false);
    final (router, _) = await pumpReader(
      tester,
      const Size(466, 678),
      const FakeViewPadding(right: 84),
    );
    router.push('/mangaReaderView');
    await tester.pumpAndSettle();
    final page = find.byKey(const ValueKey('/mangaReaderView'));
    final element = tester.element(page);
    final container = ProviderScope.containerOf(element);
    expect(tester.getSize(page).width, 466);
    for (final on in [true, false]) {
      ChromeOptionGlitch.duoReaderRail.store.current = on;
      container
          .read(
            chromeOptionProviderGlitch(ChromeOptionGlitch.duoReaderRail)
                .notifier,
          )
          // ignore: invalid_use_of_protected_member
          .state = AsyncData(
        on,
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Next page'), on ? findsOneWidget : findsNothing);
      expect(tester.getSize(page).width, on ? lessThan(466) : 466);
      expect(tester.element(page), same(element));
    }
  });
}
