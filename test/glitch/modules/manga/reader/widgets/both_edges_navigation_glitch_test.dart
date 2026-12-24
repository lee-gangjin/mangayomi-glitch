import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/manga/reader/widgets/both_edges_navigation_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/extended_app_settings_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/reader/widgets/navigation_overlay.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_gesture_handler.dart';
import 'package:shiori/shiori.dart';

void main() {
  for (final rtl in [false, true]) {
    for (final inversion in [0, 3]) {
      testWidgets('both edges advance with rtl=$rtl inversion=$inversion', (
        tester,
      ) async {
        final calls = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 600,
                child: ReaderGestureHandler(
                  usePageTapZones: true,
                  isRTL: rtl,
                  hasImageError: false,
                  isContinuousMode: false,
                  navigationLayout: bothEdgesNavigationGlitch,
                  tappingInversion: inversion,
                  onNextPage: () => calls.add('next'),
                  onPreviousPage: () => calls.add('previous'),
                  onToggleUI: () => calls.add('menu'),
                ),
              ),
            ),
          ),
        );
        for (final point in [
          const Offset(50, 50),
          const Offset(250, 550),
          const Offset(150, 50),
          const Offset(150, 550),
        ]) {
          await tester.tapAt(point);
          await tester.pump();
        }
        expect(calls, [
          'next',
          'next',
          inversion >= 2 ? 'previous' : 'menu',
          inversion >= 2 ? 'menu' : 'previous',
        ]);
      });
    }
  }

  testWidgets('disabled page taps open the menu in every zone', (tester) async {
    var menus = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 600,
            child: ReaderGestureHandler(
              usePageTapZones: false,
              isRTL: false,
              hasImageError: false,
              isContinuousMode: true,
              navigationLayout: bothEdgesNavigationGlitch,
              onNextPage: () => fail('next'),
              onPreviousPage: () => fail('previous'),
              onToggleUI: () => menus++,
            ),
          ),
        ),
      ),
    );
    for (final point in [
      const Offset(50, 50),
      const Offset(250, 550),
      const Offset(150, 50),
      const Offset(150, 550),
    ]) {
      await tester.tapAt(point);
      await tester.pump();
    }
    expect(menus, 4);
  });

  testWidgets('overlay uses the same geometry and action labels', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildShioriTheme(
          brightness: Brightness.dark,
          colors: FlexColor.schemesList[2].dark,
          tintSurfaces: false,
          blendLevel: 10,
          density: ShioriDensity.phone,
        ),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 600,
            child: ReaderNavigationOverlay(
              navigationLayout: bothEdgesNavigationGlitch,
              tappingInversion: 0,
              isRTL: true,
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Next'), findsNWidgets(2));
    expect(
      tester.getCenter(find.text('Next').first).dx,
      inExclusiveRange(0, 100),
    );
    expect(
      tester.getCenter(find.text('Next').last).dx,
      inExclusiveRange(200, 300),
    );
    expect(tester.getCenter(find.text('Previous')).dy, greaterThan(400));
    expect(tester.getCenter(find.text('Menu')).dy, lessThan(400));
  });

  test('sync encodes and applies the both-edge preset', () {
    final settings = Settings()
      ..readerNavigationLayout = bothEdgesNavigationGlitch;
    expect(
      liveSyncExtendedAppSettingsGlitch(settings),
      containsPair('reader.readerNavigationLayout', 6),
    );
    applyLiveSyncExtendedSettingGlitch(
      settings,
      'reader.readerNavigationLayout',
      0,
    );
    expect(settings.readerNavigationLayout, 0);
    settings.readerNavigationLayout = 0;
    applyLiveSyncExtendedSettingGlitch(
      settings,
      'reader.readerNavigationLayout',
      4,
    );
    expect(settings.readerNavigationLayout, 4);
    expect(
      liveSyncExtendedAppSettingsGlitch(
        settings,
      )['reader.readerNavigationLayout'],
      4,
    );
  });
}
