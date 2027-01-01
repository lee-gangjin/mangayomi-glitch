import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/toast_leading_glitch.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    double? menu,
    bool shown = true,
    bool bottom = true,
  }) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      SafeArea(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: [
              if (menu != null)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: BottomMenuSizeGlitch(
                    shown: shown,
                    child: SizedBox(height: menu, width: 100),
                  ),
                ),
              Align(
                alignment: Alignment.bottomCenter,
                child: ToastLiftGlitch(
                  bottom: bottom,
                  child: const SizedBox(key: ValueKey('toast'), height: 40),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  double gap(WidgetTester tester) =>
      600 - 34 - tester.getBottomLeft(find.byKey(const ValueKey('toast'))).dy;

  testWidgets('a bottom toast sits just above the visible bottom menu', (
    tester,
  ) async {
    await pump(tester, menu: 114);
    expect(bottomMenuHeightGlitch.value, 114);
    expect(gap(tester), 114 - 34 + ShioriSpace.s8);
    await pump(tester, menu: 60);
    expect(gap(tester), 60 - 34 + ShioriSpace.s8);
  });

  testWidgets('without a bottom menu the toast keeps the safe-area gap', (
    tester,
  ) async {
    await pump(tester);
    expect(bottomMenuHeightGlitch.value, 0);
    expect(gap(tester), ShioriSpace.s8);
    await pump(tester, menu: 114, shown: false);
    expect(gap(tester), ShioriSpace.s8);
    await pump(tester, menu: 114);
    expect(gap(tester), 114 - 34 + ShioriSpace.s8);
    await pump(tester);
    expect(gap(tester), ShioriSpace.s8);
  });

  testWidgets('a top toast is left where it is', (tester) async {
    await pump(tester, menu: 114, bottom: false);
    expect(gap(tester), 0);
    expect(const Alignment(0, -0.99).toastGlitch, const Alignment(0, -0.99));
    expect(const Alignment(0.2, 0.85).toastGlitch, const Alignment(0.2, 1));
    expect(const Alignment(0, 0.99).toastGlitch, const Alignment(0, 1));
  });
}
