import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/glitch/modules/main_view/tv_back_glitch.dart';

void main() {
  for (final keys in [true, false]) {
    for (final keyboard in [keys]) {
      testWidgets(
        'back returns a root tab to library: keys=$keys keyboard=$keyboard',
        (tester) async {
          final router = GoRouter(
            initialLocation: '/Browse',
            routes: [
              StatefulShellRoute(
                builder: (_, _, child) => TvBackGlitch(
                  library: '/AnimeLibrary',
                  keys: keys,
                  child: child,
                ),
                navigatorContainerBuilder: (_, shell, children) =>
                    children[shell.currentIndex],
                branches: [
                  for (final path in [
                    '/Browse',
                    '/AnimeLibrary',
                    '/MangaLibrary',
                  ])
                    StatefulShellBranch(
                      routes: [
                        GoRoute(
                          path: path,
                          builder: (_, _) => Scaffold(
                            body: Focus(autofocus: true, child: Text(path)),
                          ),
                        ),
                      ],
                    ),
                  StatefulShellBranch(
                    routes: [
                      GoRoute(
                        path: '/detail',
                        builder: (_, _) => const Scaffold(body: Text('detail')),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          );
          addTearDown(router.dispose);
          await tester.pumpWidget(MaterialApp.router(routerConfig: router));
          await tester.pumpAndSettle();
          if (keyboard) {
            await tester.sendKeyEvent(
              LogicalKeyboardKey.goBack,
              physicalKey: PhysicalKeyboardKey.escape,
            );
            if (!keys) {
              await tester.pumpAndSettle();
              expect(find.text('/Browse'), findsOneWidget);
              await tester.binding.handlePopRoute();
            }
          } else {
            await tester.binding.handlePopRoute();
          }
          await tester.pumpAndSettle();
          expect(find.text('/AnimeLibrary'), findsOneWidget);
          router.push('/detail');
          await tester.pumpAndSettle();
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text('/AnimeLibrary'), findsOneWidget);
          expect(find.text('detail'), findsNothing);
          router.go('/MangaLibrary');
          await tester.pumpAndSettle();
          expect(await tester.binding.handlePopRoute(), isTrue);
          await tester.pumpAndSettle();
          expect(find.text('/AnimeLibrary'), findsOneWidget);
          expect(await tester.binding.handlePopRoute(), isFalse);
        },
      );
    }
  }
}
