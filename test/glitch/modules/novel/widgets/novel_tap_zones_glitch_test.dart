import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/modules/manga/reader/widgets/navigation_overlay.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/glitch/modules/novel/widgets/novel_tap_zones_glitch.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';

class _Config extends NovelDefaultsNotifierGlitch {
  _Config(this.config);
  final NovelDefaultsConfigGlitch config;
  @override
  NovelDefaultsConfigGlitch build() => config;
}

void main() {
  Future<List<double?>> mount(
    WidgetTester tester, {
    int layout = 0,
    int inversion = 0,
    bool rtl = false,
    bool continuous = false,
    bool tapToScroll = false,
    bool overlay = false,
  }) async {
    final actions = <double?>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          novelDefaultsGlitchProvider.overrideWith(
            () => _Config(
              NovelDefaultsConfigGlitch(
                navigationLayout: layout,
                tappingInversion: inversion,
                showNavigationOverlayOnStart: overlay,
              ),
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Center(
            child: SizedBox(
              width: 300,
              height: 450,
              child: NovelTapZonesGlitch(
                isRTL: rtl,
                isContinuousMode: continuous,
                usePageTapZones: tapToScroll,
                onPageStep: actions.add,
                onToggleUi: () => actions.add(null),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return actions;
  }

  Future<void> tap(WidgetTester tester, double x, double y) async {
    final rect = tester.getRect(find.byType(NovelTapZonesGlitch));
    await tester.tapAt(rect.topLeft + Offset(rect.width * x, rect.height * y));
    await tester.pump();
  }

  testWidgets('default uses the manga side and vertical tap zones', (
    tester,
  ) async {
    final actions = await mount(tester);
    await tap(tester, .1, .5);
    await tap(tester, .9, .5);
    await tap(tester, .5, .1);
    await tap(tester, .5, .9);
    expect(actions, [-100, 100, -100, 100]);
  });

  for (final layout in [0, 1, 6]) {
    testWidgets('layout $layout uses the manga zones for novel actions', (
      tester,
    ) async {
      final actions = await mount(tester, layout: layout);
      await tap(tester, .05, layout == 1 ? .1 : .5);
      await tap(tester, .95, layout == 1 ? .9 : .5);
      expect(actions, layout == 6 ? [100, 100] : [-100, 100]);
    });
  }

  for (final rtl in [false, true]) {
    testWidgets(
      'RTL=$rtl and both-axis inversion preserve previous/next callbacks',
      (tester) async {
        final actions = await mount(tester, layout: 0, inversion: 3, rtl: rtl);
        await tap(tester, .1, .5);
        await tap(tester, .9, .5);
        await tap(tester, .5, .1);
        await tap(tester, .5, .9);
        expect(actions, [rtl ? -100 : 100, rtl ? 100 : -100, 100, -100]);
      },
    );
  }

  for (final enabled in [false, true]) {
    testWidgets('continuous tap-to-scroll=$enabled is respected', (
      tester,
    ) async {
      final actions = await mount(
        tester,
        layout: 3,
        continuous: true,
        tapToScroll: enabled,
      );
      await tap(tester, .05, .5);
      await tap(tester, .95, .5);
      await tap(tester, .5, .5);
      expect(actions, enabled ? [-100, 100, null] : [null, null, null]);
    });
  }
  for (final rtl in [false, true]) {
    for (final inversion in [0, 3]) {
      testWidgets(
        'L-shaped overlay matches actual taps RTL=$rtl inversion=$inversion',
        (tester) async {
          final actions = await mount(
            tester,
            layout: 1,
            rtl: rtl,
            inversion: inversion,
            overlay: true,
          );
          expect(find.byType(ReaderNavigationOverlay), findsOneWidget);
          final bounds = tester.getRect(find.byType(NovelTapZonesGlitch));
          final labels = <(Offset, double)>[
            (tester.getCenter(find.text('Previous')), -100),
            (tester.getCenter(find.text('Next')), 100),
          ];
          final leadingNext = rtl ^ (inversion == 1 || inversion == 2);
          expect(
            labels[leadingNext ? 1 : 0].$1.dx,
            lessThan(bounds.left + bounds.width / 3),
          );
          expect(
            labels[leadingNext ? 1 : 0].$1.dy,
            lessThan(bounds.top + bounds.height / 4),
          );
          await tap(tester, .1, .1);
          expect(actions, isEmpty);
          expect(find.byType(ReaderNavigationOverlay), findsNothing);
          for (final (position, expected) in labels) {
            await tester.tapAt(position);
            await tester.pump();
            expect(actions.last, expected);
          }
          for (final point in [
            const Offset(.8, .1),
            const Offset(.1, .5),
            const Offset(.9, .5),
            const Offset(.1, .9),
          ]) {
            await tap(tester, point.dx, point.dy);
            expect(actions.last, isNull);
          }
          expect(find.byType(ReaderNavigationOverlay), findsNothing);
        },
      );
    }
  }

  testWidgets('disabled continuous taps show only the menu zone', (
    tester,
  ) async {
    final actions = await mount(
      tester,
      layout: 1,
      continuous: true,
      overlay: true,
    );
    expect(find.text('Previous'), findsNothing);
    expect(find.text('Next'), findsNothing);
    expect(find.text('Menu'), findsOneWidget);
    await tap(tester, .1, .1);
    expect(actions, isEmpty);
    await tap(tester, .1, .1);
    expect(actions, [null]);
  });
}
