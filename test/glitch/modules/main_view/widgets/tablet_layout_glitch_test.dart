import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/utils/duo_glitch.dart';
import 'package:mangayomi/modules/main_view/widgets/tablet_layout.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

void main() {
  testWidgets(
    'folded Duo skips the old rail and preserves content on unfolding',
    (tester) async {
      DuoGlitch.current = true;
      addTearDown(() => DuoGlitch.current = false);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(466, 678);
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: [GoRoute(path: '/', builder: (_, _) => const SizedBox())],
      );
      addTearDown(router.dispose);
      var builtDestinations = 0;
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
            home: Consumer(
              builder: (context, ref, _) => MainTabletLayout(
                isLongPressed: false,
                location: '/MangaLibrary',
                dest: const ['/MangaLibrary', '/more'],
                currentIndex: 0,
                route: router,
                ref: ref,
                buildNavigationWidgetsDesktop: (_, _, _) {
                  builtDestinations++;
                  return const [
                    NavigationRailDestination(
                      icon: Icon(Symbols.book_rounded),
                      label: Text('old library'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Symbols.more_horiz_rounded),
                      label: Text('old more'),
                    ),
                  ];
                },
                child: PageView(
                  children: const [Text('first'), Text('second')],
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(NavigationRail), findsNothing);
      expect(builtDestinations, 0);
      final state = tester.state(find.byType(PageView));
      await tester.drag(find.byType(PageView), const Offset(-350, 0));
      await tester.pumpAndSettle();
      expect(find.text('second').hitTestable(), findsOneWidget);
      expect(find.text('old library'), findsNothing);
      tester.view.physicalSize = const Size(678, 932);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(tester.state(find.byType(PageView)), same(state));
      expect(find.text('second').hitTestable(), findsOneWidget);
      tester.view.physicalSize = const Size(466, 678);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationRail), findsNothing);
      expect(tester.state(find.byType(PageView)), same(state));
      expect(tester.takeException(), isNull);
    },
  );
}
