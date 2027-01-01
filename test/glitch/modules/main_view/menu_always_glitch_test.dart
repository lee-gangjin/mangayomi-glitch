import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/providers/chrome_options_glitch.dart';
import 'package:mangayomi/utils/duo_glitch.dart';
import 'package:mangayomi/utils/toast_leading_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/modules/main_view/providers/tv_mode_provider.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/floating_navigation_bar_state_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/router/router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart' show Symbols;

class _Order extends NavigationOrderState {
  @override
  List<String> build() => ['/MangaLibrary', '/more'];
}

class _Hidden extends HideItemsState {
  @override
  List<String> build() => const [];
}

class _Off extends NavGroupingState {
  @override
  bool build() => false;
}

class _Tooltip extends ShowNavDoubleTapTooltipState {
  @override
  bool build() => false;
}

class _Merge extends MergeLibraryNavMobileState {
  @override
  bool build() => false;
}

class _Floating extends FloatingNavigationBarState {
  @override
  bool build() => false;
}

class _Tv extends AnimeOnlyTvMode {
  @override
  bool build() => false;
}

class _Last extends LastNavMemberState {
  @override
  Map<String, String> build() => const {};
}

class _Location extends RouterCurrentLocationState {
  @override
  String? build() => '/MangaLibrary';
  void set(String value) => state = value;
}

void main() {
  tearDown(() {
    ChromeOptionGlitch.menuAlways.store.current = false;
    DuoGlitch.current = false;
  });

  Future<(ProviderContainer, GoRouter)> pump(
    WidgetTester tester, {
    Size size = const Size(400, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    final router = GoRouter(
      navigatorKey: navigatorKey,
      initialLocation: '/MangaLibrary',
      routes: [
        for (final path in [
          '/MangaLibrary',
          '/more',
          '/detail',
          '/deeper',
          '/mangaReaderView',
          '/animePlayerView',
        ])
          GoRoute(
            path: path,
            pageBuilder: (context, state) => transitionPage(
              key: state.pageKey,
              child: Scaffold(
                body: SizedBox.expand(key: ValueKey(path), child: Text(path)),
              ),
            ),
          ),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        routerProvider.overrideWith((_) => router),
        routerCurrentLocationStateProvider.overrideWith(_Location.new),
        navigationOrderStateProvider.overrideWith(_Order.new),
        hideItemsStateProvider.overrideWith(_Hidden.new),
        navGroupingProvider.overrideWith(_Off.new),
        showNavDoubleTapTooltipStateProvider.overrideWith(_Tooltip.new),
        mergeLibraryNavMobileStateProvider.overrideWith(_Merge.new),
        floatingNavigationBarStateProvider.overrideWith(_Floating.new),
        animeOnlyTvModeProvider.overrideWith(_Tv.new),
        lastNavMemberProvider.overrideWith(_Last.new),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (container, router);
  }

  Future<void> go(
    WidgetTester tester,
    (ProviderContainer, GoRouter) app,
    String path,
  ) async {
    app.$2.push(path);
    (app.$1.read(routerCurrentLocationStateProvider.notifier) as _Location).set(
      path,
    );
    await tester.pumpAndSettle();
  }

  double height(WidgetTester tester, String path) =>
      tester.getSize(find.byKey(ValueKey(path))).height;

  testWidgets('deep pages keep the bottom menu and a tab leaves them', (
    tester,
  ) async {
    ChromeOptionGlitch.menuAlways.store.current = true;
    final app = await pump(tester);
    expect(find.byType(NavigationBar), findsNothing);
    await go(tester, app, '/detail');
    final bar = find.byType(NavigationBar);
    expect(bar, findsOneWidget);
    expect(tester.getBottomLeft(bar).dy, 800);
    expect(tester.getSize(bar).height, 80 + 34);
    expect(height(tester, '/detail'), 800 - tester.getSize(bar).height);
    expect(bottomMenuHeightGlitch.value, tester.getSize(bar).height);

    await go(tester, app, '/deeper');
    expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);
    expect(height(tester, '/deeper'), 800 - tester.getSize(bar.last).height);

    showDialog<void>(
      context: navigatorKey.currentContext!,
      builder: (_) => const AlertDialog(content: Text('dialog')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar).hitTestable(), findsNothing);
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Symbols.more_horiz_rounded).hitTestable());
    await tester.pumpAndSettle();
    expect(app.$2.routerDelegate.currentConfiguration.uri.path, '/more');
    expect(find.text('/deeper'), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('readers, the player and the off state get no menu', (
    tester,
  ) async {
    ChromeOptionGlitch.menuAlways.store.current = true;
    final app = await pump(tester);
    await go(tester, app, '/detail');
    expect(bottomMenuHeightGlitch.value, greaterThan(0));
    for (final path in ['/mangaReaderView', '/animePlayerView']) {
      await go(tester, app, path);
      expect(find.byType(NavigationBar).hitTestable(), findsNothing);
      expect(height(tester, path), 800);
      expect(bottomMenuHeightGlitch.value, 0);
    }
    ChromeOptionGlitch.menuAlways.store.current = false;
    ChromeOptionGlitch.changes.value++;
    await go(tester, app, '/deeper');
    expect(find.byType(NavigationBar), findsNothing);
    expect(height(tester, '/deeper'), 800);
  });

  testWidgets('a rail-shaped screen is left as it is', (tester) async {
    ChromeOptionGlitch.menuAlways.store.current = true;
    final app = await pump(tester, size: const Size(900, 1200));
    await go(tester, app, '/detail');
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(NavigationRail), findsNothing);
    expect(height(tester, '/detail'), 1200);
    expect(bottomMenuHeightGlitch.value, 0);
  });

  testWidgets('the folded Duo keeps its own rail', (tester) async {
    ChromeOptionGlitch.menuAlways.store.current = true;
    DuoGlitch.current = true;
    final app = await pump(tester, size: const Size(466, 678));
    await go(tester, app, '/detail');
    expect(find.byType(NavigationBar), findsNothing);
  });
}
