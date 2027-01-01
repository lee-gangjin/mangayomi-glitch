import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/providers/grid_extent_glitch.dart';
import 'package:mangayomi/modules/widgets/gridview_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

void main() {
  tearDown(() => GridExtentGlitch.value.value = GridExtentGlitch.fallback);

  test('stored widths are clamped and columns follow the width', () {
    expect(GridExtentGlitch.decode('180.0'), 180);
    expect(GridExtentGlitch.decode('20'), GridExtentGlitch.min);
    expect(GridExtentGlitch.decode('900'), GridExtentGlitch.max);
    expect(GridExtentGlitch.decode('x'), GridExtentGlitch.fallback);
    expect(GridExtentGlitch.columns(440, 220), 2);
    expect(GridExtentGlitch.columns(441, 220), 3);
    expect(GridExtentGlitch.columns(402, 150), 3);
    expect(GridExtentGlitch.columns(0, 150), 1);
  });

  testWidgets('the automatic grid follows the width and updates live', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildShioriTheme(
          brightness: Brightness.dark,
          colors: FlexColor.schemesList[2].dark,
          tintSurfaces: false,
          blendLevel: 10,
          density: ShioriDensity.phone,
        ),
        builder: (context, child) =>
            GridExtentScopeGlitch(load: false, child: child!),
        home: GridViewWidget(
          itemCount: 6,
          itemBuilder: (context, index) => SizedBox(key: ValueKey(index)),
        ),
      ),
    );
    double left(int i) => tester.getTopLeft(find.byKey(ValueKey(i))).dx;
    expect(left(3), 0);
    GridExtentGlitch.value.value = 150;
    await tester.pump();
    expect(left(3), 450);
    expect(left(4), 0);
  });
}
