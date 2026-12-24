import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/glitch/modules/main_view/duo_chrome_glitch.dart';
import 'package:mangayomi/glitch/modules/main_view/duo_system_bar_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_reserved_regions_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/router/router.dart';
import 'package:material_ui/material_ui.dart';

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

class _Probe extends StatefulWidget {
  const _Probe(this.name, this.log);
  final String name;
  final List<String> log;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void activate() {
    super.activate();
    widget.log.add('${widget.name} moved');
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      widget.log.add(
        '${widget.name} ${constraints.maxWidth} ${MediaQuery.paddingOf(context)}',
      );
      return Scaffold(body: Text(widget.name));
    },
  );
}

void main() {
  tearDown(() {
    DuoGlitch.current = false;
    DuoSystemBarGlitch.edge.value = 0;
    DuoReservedRegionsGlitch.regions.value = const [];
  });

  for (final edge in [0, 1, 2]) {
    for (final swipe in [false, true]) {
      testWidgets(
        'a reader leaving on the Duo is not laid out again (edge $edge, swipe $swipe)',
        (tester) async {
          DuoGlitch.current = true;
          tester.view.physicalSize = const Size(599, 760);
          tester.view.devicePixelRatio = 1;
          tester.view.padding = const FakeViewPadding(right: 91);
          addTearDown(tester.view.reset);
          DuoSystemBarGlitch.reset();
          final updates = <Map>[];
          for (final channel in [
            DuoReservedRegionsGlitch.channel,
            DuoSystemBarGlitch.channel,
          ]) {
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(channel, (call) async {
                  if (call.method == 'update' && call.arguments is Map) {
                    updates.add(call.arguments as Map);
                  }
                  return call.method == 'supported' ? edge : null;
                });
            addTearDown(
              () => TestDefaultBinaryMessengerBinding
                  .instance
                  .defaultBinaryMessenger
                  .setMockMethodCallHandler(channel, null),
            );
          }
          final log = <String>[];
          final router = GoRouter(
            navigatorKey: navigatorKey,
            initialLocation: '/MangaLibrary',
            routes: [
              for (final (path, name) in [
                ('/MangaLibrary', 'library'),
                ('/detail', 'detail'),
                ('/mangaReaderView', 'reader'),
              ])
                GoRoute(
                  path: path,
                  pageBuilder: (context, state) => transitionPage(
                    key: state.pageKey,
                    child: _Probe(name, log),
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
                theme: ThemeData(platform: TargetPlatform.iOS),
                routerConfig: router,
                builder: (_, child) => DuoChromeGlitch(child: child!),
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
              ),
            ),
          );
          await tester.pumpAndSettle();
          router.push('/detail');
          await tester.pumpAndSettle();
          double width(String name) => tester
              .getSize(
                find.ancestor(
                  of: find.text(name),
                  matching: find.byType(Scaffold),
                ),
              )
              .width;
          final original = width('detail');
          expect(original, 508);
          router.push('/mangaReaderView');
          await tester.pumpAndSettle();
          if (swipe) tester.view.padding = FakeViewPadding.zero;
          await tester.pumpAndSettle();
          final reader = find.text('reader');
          final route = ModalRoute.of(tester.element(reader))!;
          if (!swipe) {
            readerChromeVisibleGlitch.value = true;
            await tester.pumpAndSettle();
          }
          updates.clear();
          log.clear();
          void checkFrame() {
            expect(tester.getSize(find.byType(Navigator)).width, 599);
            expect(tester.getSize(find.byType(Overlay).last).width, 599);
            expect(width('reader'), 599);
            if (find.text('detail').evaluate().isNotEmpty) {
              expect(width('detail'), original);
            }
            expect(find.byKey(const ValueKey('duo-tabs')), findsNothing);
            expect(
              updates.where((state) => (state['items'] as List).isNotEmpty),
              isEmpty,
            );
          }

          Future<void> drag(int steps) async {
            final finger = await tester.startGesture(const Offset(1, 320));
            for (var i = 0; i < steps; i++) {
              await finger.moveBy(const Offset(22, 0));
              await tester.pump(const Duration(milliseconds: 48));
              checkFrame();
            }
            expect(route.popGestureInProgress, isTrue);
            await finger.up();
          }

          if (swipe) {
            await drag(6);
            while (route.popGestureInProgress) {
              await tester.pump(const Duration(milliseconds: 16));
              checkFrame();
            }
            expect(route.isCurrent, isTrue);
            checkFrame();
            await drag(19);
          } else {
            if (edge == 0) {
              await tester.tap(find.byKey(const ValueKey('duo-back')));
            } else {
              DuoSystemBarGlitch.onBack!();
            }
          }
          expect(route.isActive, isFalse);
          var frames = 0;
          while (reader.evaluate().isNotEmpty) {
            checkFrame();
            await tester.pump(const Duration(milliseconds: 16));
            expect(++frames, lessThan(60));
          }
          expect(frames, greaterThan(2));
          await tester.pumpAndSettle();
          expect(width('detail'), original);
          tester.view.padding = const FakeViewPadding(right: 91);
          await tester.pumpAndSettle();
          expect(width('detail'), original);
          if (edge != 0) {
            expect(updates.single['restore'], true);
            expect(
              updates
                  .where((state) => (state['items'] as List).isNotEmpty)
                  .single['back'],
              true,
            );
          } else {
            expect(find.byKey(const ValueKey('duo-back')), findsOneWidget);
          }
          expect(log.where((line) => line.startsWith('reader ')), isEmpty);
          expect(log.where((line) => line.endsWith(' moved')), isEmpty);
          if (!swipe) return;
          router.push('/mangaReaderView');
          await tester.pumpAndSettle();
          router.pop();
          await tester.pump();
          router.push('/mangaReaderView');
          await tester.pumpAndSettle();
          expect(width('reader'), 599);
          router.pop();
          await tester.pump();
          tester.view.physicalSize = const Size(760, 600);
          tester.view.padding = const FakeViewPadding(right: 98);
          await tester.pumpAndSettle();
          expect(width('detail'), 662);
          expect(updates.lastOrNull?['restore'], isNull);
          router.push('/mangaReaderView');
          await tester.pumpAndSettle();
          updates.clear();
          router.pop();
          while (reader.evaluate().isNotEmpty) {
            expect(width('reader'), 760);
            expect(
              tester.getSize(find.byType(Navigator)).width,
              anyOf(760, 662),
            );
            expect(updates.lastOrNull?['restore'], isNull);
            await tester.pump(const Duration(milliseconds: 16));
          }
          await tester.pumpAndSettle();
          expect(width('detail'), 662);
        },
      );
    }
  }
}
