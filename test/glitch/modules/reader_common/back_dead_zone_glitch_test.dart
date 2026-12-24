import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/back_dead_zone_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

void main() {
  tearDown(() {
    BackDeadZoneGlitch.current = BackDeadZoneGlitch.fallback;
  });

  testWidgets('a swipe begun in the dead zone goes back and one begun outside '
      'turns the page', (tester) async {
    late PageController pages;
    late GlobalKey<NavigatorState> navigator;

    Future<void> open(TargetPlatform platform, int width) async {
      debugDefaultTargetPlatformOverride = platform;
      BackDeadZoneGlitch.current = width;
      pages = PageController(initialPage: 1);
      navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          child: MaterialApp(
            theme: buildShioriTheme(
              brightness: Brightness.light,
              colors: FlexColor.schemesList[2].light,
              tintSurfaces: false,
              blendLevel: 10,
              density: ShioriDensity.phone,
            ),
            builder: (context, _) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                systemGestureInsets: const EdgeInsets.symmetric(horizontal: 24),
              ),
              child: Navigator(
                key: navigator,
                onDidRemovePage: (_) {},
                pages: [
                  const MaterialPage(child: SizedBox.expand()),
                  readerPageGlitch(
                    key: const ValueKey('reader'),
                    child: PageView(
                      controller: pages,
                      children: const [
                        SizedBox.expand(),
                        SizedBox.expand(),
                        SizedBox.expand(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<(bool, bool)> swipe(double x, double dx) async {
      final gesture = await tester.startGesture(Offset(x, 300));
      for (var moved = 0; moved < 10; moved++) {
        await gesture.moveBy(Offset(dx / 10, 0));
        await tester.pump();
      }
      final result = (
        navigator.currentState!.userGestureInProgress,
        pages.page != 1,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      return result;
    }

    const back = (true, false), turn = (false, true), nothing = (false, false);

    await open(TargetPlatform.iOS, 40);
    expect(await swipe(30, 200), back);
    expect(await swipe(30, -200), back);
    expect(await swipe(50, 200), turn);
    await open(TargetPlatform.iOS, 0);
    expect(await swipe(5, 200), turn);

    await open(TargetPlatform.android, 40);
    expect(await swipe(30, 200), nothing);
    expect(await swipe(770, -200), nothing);
    expect(await swipe(50, 200), turn);
    await open(TargetPlatform.android, 0);
    expect(await swipe(5, 200), turn);

    await open(TargetPlatform.macOS, 40);
    expect(await swipe(30, 200), turn);
    await open(TargetPlatform.macOS, 0);
    expect(await swipe(10, 200), back);
    debugDefaultTargetPlatformOverride = null;
  });

  test('the dead zone is backed up and synced as one of its widths', () {
    const key = 'client.reader_back_dead_zone';
    expect(glitchBackupFilesGlitch, contains('glitch_back_dead_zone'));
    expect(liveSyncSettingGroupGlitch(key), 'reader_keys');
    for (final width in BackDeadZoneGlitch.values) {
      expect(validLiveSyncSettingGlitch(key, width), isTrue);
    }
    expect(validLiveSyncSettingGlitch(key, 10), isFalse);
    expect(validLiveSyncSettingGlitch(key, '20'), isFalse);
  });
}
