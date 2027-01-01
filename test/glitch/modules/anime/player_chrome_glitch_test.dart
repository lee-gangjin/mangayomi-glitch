import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/duo_glitch.dart';
import 'package:mangayomi/utils/duo_reserved_regions_glitch.dart';
import 'package:mangayomi/modules/anime/widgets/mobile_player_controls_layout.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() {
    DuoGlitch.current = false;
    DuoReservedRegionsGlitch.regions.value = const [];
  });

  Widget bar(Size size) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        padding: const EdgeInsets.only(top: 82),
        viewPadding: const EdgeInsets.only(top: 82),
      ),
      child: const Align(
        alignment: Alignment.topCenter,
        child: MobilePlayerTopSafeArea(isDesktop: false, child: SizedBox()),
      ),
    ),
  );

  EdgeInsetsGeometry padding(WidgetTester tester) => tester
      .widget<Padding>(
        find.byKey(const ValueKey('mobile-player-top-safe-area')),
      )
      .padding;

  testWidgets('the unfolded Duo player bar follows the status cluster', (
    tester,
  ) async {
    const size = Size(669, 951);
    DuoGlitch.current = true;
    DuoReservedRegionsGlitch.regions.value = const [
      Rect.fromLTRB(525, 0, 669, 82),
    ];
    await tester.pumpWidget(bar(size));
    expect(padding(tester), const EdgeInsets.only(right: 144));
    DuoReservedRegionsGlitch.regions.value = const [
      Rect.fromLTRB(477, 0, 669, 82),
    ];
    await tester.pump();
    expect(padding(tester), const EdgeInsets.only(right: 192));
    DuoReservedRegionsGlitch.regions.value = const [
      Rect.fromLTRB(525, 0, 669, 90),
    ];
    await tester.pump();
    expect(padding(tester), const EdgeInsets.only(right: 144));
    expect(
      tester
          .getSize(
            find
                .ancestor(
                  of: find.byKey(const ValueKey('mobile-player-top-safe-area')),
                  matching: find.byType(SizedBox),
                )
                .first,
          )
          .height,
      102,
    );
  });

  testWidgets('the folded Duo and other devices keep their player bar', (
    tester,
  ) async {
    await tester.pumpWidget(bar(const Size(390, 844)));
    expect(padding(tester), const EdgeInsets.only(top: 82));
    DuoReservedRegionsGlitch.regions.value = const [
      Rect.fromLTRB(300, 0, 390, 82),
    ];
    await tester.pump();
    expect(padding(tester), const EdgeInsets.only(top: 82));
    DuoGlitch.current = true;
    DuoReservedRegionsGlitch.regions.value = const [
      Rect.fromLTRB(382, 0, 466, 174),
    ];
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(bar(const Size(466, 678)));
    expect(padding(tester), const EdgeInsets.only(right: 84));
  });
}
