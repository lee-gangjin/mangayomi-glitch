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

  for (final edge in [0, 2]) {
    testWidgets(
      'a reader leaving on the Duo is not laid out again (edge $edge)',
      (tester) async {
        DuoGlitch.current = true;
        tester.view.physicalSize = const Size(466, 678);
        tester.view.devicePixelRatio = 1;
        tester.view.padding = const FakeViewPadding(right: 84);
        addTearDown(tester.view.reset);
        for (final channel in [
          DuoReservedRegionsGlitch.channel,
          DuoSystemBarGlitch.channel,
        ]) {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(
                channel,
                (call) async => call.method == 'supported' ? edge : null,
              );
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
              routerConfig: router,
              builder: (_, child) => DuoChromeGlitch(child: child!),
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
            ),
          ),
        );
        await tester.pumpAndSettle();
        router.push('/mangaReaderView');
        await tester.pumpAndSettle();
        final reading = log.lastWhere((line) => line.startsWith('reader '));
        expect(reading, startsWith('reader 466.0 '));
        log.clear();
        router.pop();
        for (
          var i = 0;
          i < 40 && find.text('reader').evaluate().isNotEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
        expect(find.text('reader'), findsNothing);
        expect(log.where((line) => line.startsWith('reader ')), isEmpty);
        expect(log.where((line) => line.endsWith(' moved')), isEmpty);
        expect(
          log.lastWhere((line) => line.startsWith('library ')),
          startsWith('library 382.0 '),
        );
      },
    );
  }
}
