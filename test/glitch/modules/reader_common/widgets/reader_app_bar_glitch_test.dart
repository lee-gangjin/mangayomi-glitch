import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_app_bar.dart';
import 'package:mangayomi/utils/duo_glitch.dart';
import 'package:mangayomi/utils/duo_reserved_regions_glitch.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() {
    DuoGlitch.current = false;
    DuoReservedRegionsGlitch.regions.value = const [];
  });

  testWidgets(
    'the bar clears the status cluster and keeps its insets while hidden',
    (tester) async {
      EdgeInsets? insets;
      Future<void> pump(EdgeInsets padding, bool visible) => tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(size: const Size(466, 678), padding: padding),
          child: Builder(
            builder: (context) {
              insets = readerBarInsetsGlitch(
                context,
                isVisible: visible,
                fullScreen: true,
              );
              return const SizedBox();
            },
          ),
        ),
      );
      await pump(const EdgeInsets.only(top: 50, right: 84), true);
      expect(insets, const EdgeInsets.only(top: 50));
      DuoGlitch.current = true;
      await pump(const EdgeInsets.only(top: 50, right: 84), true);
      expect(insets, const EdgeInsets.only(top: 50, right: 84));
      DuoReservedRegionsGlitch.regions.value = const [
        Rect.fromLTRB(316, 0, 466, 60),
      ];
      await pump(const EdgeInsets.only(top: 50), true);
      expect(insets, const EdgeInsets.only(right: 150));
      await pump(EdgeInsets.zero, false);
      expect(insets, const EdgeInsets.only(right: 150));
      DuoReservedRegionsGlitch.regions.value = const [
        Rect.fromLTRB(390, 40, 440, 240),
      ];
      await pump(const EdgeInsets.only(right: 84), true);
      expect(insets, const EdgeInsets.only(right: 84));
      DuoGlitch.current = false;
      await pump(const EdgeInsets.only(top: 24), true);
      expect(insets, const EdgeInsets.only(top: 24));
      await pump(EdgeInsets.zero, false);
      expect(insets, const EdgeInsets.only(top: 24));
      await pump(EdgeInsets.zero, true);
      expect(insets, EdgeInsets.zero);
    },
  );
  testWidgets('expanded portrait shares a row with the live reserved region', (
    tester,
  ) async {
    DuoGlitch.current = true;
    Future<void> pump(Size size) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(
          size: size,
          padding: const EdgeInsets.only(top: 82),
          viewPadding: const EdgeInsets.only(top: 82),
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: ReaderBarPaddingGlitch(
              isVisible: true,
              fullScreen: false,
              child: Builder(
                builder: (context) {
                  expect(
                    readerPageTopSafeGlitch(context, false),
                    !duoExpandedPortraitGlitch(size),
                  );
                  return const SizedBox(width: 100, height: kToolbarHeight);
                },
              ),
            ),
          ),
        ),
      ),
    );
    EdgeInsets insets() =>
        tester
                .widget<Padding>(
                  find.descendant(
                    of: find.byType(ReaderBarPaddingGlitch),
                    matching: find.byType(Padding),
                  ),
                )
                .padding
            as EdgeInsets;
    await pump(const Size(800, 1100));
    expect(insets().top, 82);
    DuoReservedRegionsGlitch.regions.value = const [
      Rect.fromLTRB(650, 20, 790, 76),
    ];
    await tester.pump();
    expect(readerBarHeightGlitch(tester.element(find.byType(SizedBox))), 88);
    expect(insets(), const EdgeInsets.only(right: 150));
    DuoReservedRegionsGlitch.regions.value = const [
      Rect.fromLTRB(630, 10, 790, 66),
    ];
    await tester.pump();
    expect(readerBarHeightGlitch(tester.element(find.byType(SizedBox))), 78);
    expect(insets(), const EdgeInsets.only(right: 170));
    DuoReservedRegionsGlitch.regions.value = const [];
    await tester.pump();
    expect(readerBarHeightGlitch(tester.element(find.byType(SizedBox))), 78);
    expect(insets(), const EdgeInsets.only(right: 170));
    await pump(const Size(1100, 800));
    expect(insets().top, 0);
    await pump(const Size(466, 678));
    expect(insets().top, 0);
    DuoGlitch.current = false;
    await pump(const Size(800, 1100));
    expect(insets(), EdgeInsets.zero);
  });

  testWidgets('off Duo the bar keeps its status inset while it hides', (
    tester,
  ) async {
    Future<void> pump(double top, bool visible) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(padding: EdgeInsets.only(top: top)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ReaderBarPaddingGlitch(
            isVisible: visible,
            fullScreen: top > 0,
            child: const SizedBox(width: 100, height: kToolbarHeight),
          ),
        ),
      ),
    );
    EdgeInsets insets() =>
        tester
                .widget<Padding>(
                  find.descendant(
                    of: find.byType(ReaderBarPaddingGlitch),
                    matching: find.byType(Padding),
                  ),
                )
                .padding
            as EdgeInsets;
    await pump(24, true);
    expect(insets().top, 24);
    await pump(0, false);
    expect(insets().top, 24);
    await pump(0, true);
    expect(insets().top, 0);
  });
}
