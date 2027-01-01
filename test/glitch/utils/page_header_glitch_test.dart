import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/shiori.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/anime/player_chrome_glitch.dart';
import 'package:mangayomi/utils/duo_glitch.dart';
import 'package:mangayomi/utils/duo_reserved_regions_glitch.dart';
import 'package:mangayomi/utils/page_header_glitch.dart';

void main() {
  tearDown(() {
    DuoGlitch.current = false;
    DuoReservedRegionsGlitch.regions.value = const [];
  });

  testWidgets('a custom page header is the same app bar as every other tab', (
    tester,
  ) async {
    List<Widget>? header;
    Future<void> pump({double top = 24, double toolbar = kToolbarHeight}) =>
        tester.pumpWidget(
          MaterialApp(
            theme: buildShioriTheme(
              brightness: Brightness.light,
              colors: FlexColor.schemesList[2].light,
              tintSurfaces: false,
              blendLevel: 10,
              density: ShioriDensity.phone,
            ).copyWith(appBarTheme: AppBarTheme(toolbarHeight: toolbar)),
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(744, 1133),
                padding: EdgeInsets.only(top: top),
              ),
              child: Builder(
                builder: (context) {
                  header = pageHeaderGlitch(context, 'More');
                  return Column(children: header!);
                },
              ),
            ),
          ),
        );
    await pump();
    expect(header!.first, isA<SizedBox>());
    expect(header!.last, isA<ShioriPageHeader>());
    expect(tester.getTopLeft(find.byType(AppBar)).dy, 24);
    expect(tester.getSize(find.byType(AppBar)).height, kToolbarHeight);
    expect(tester.getTopLeft(find.text('More')).dx, 16);
    DuoGlitch.current = true;
    DuoReservedRegionsGlitch.regions.value = const [
      Rect.fromLTRB(525, 0, 669, 82),
    ];
    await tester.pumpWidget(const SizedBox());
    await pump(top: 0, toolbar: 94);
    expect(tester.getTopLeft(find.byType(AppBar)).dy, 0);
    expect(tester.getSize(find.byType(AppBar)).height, 94);
    expect(
      playerTopInsetsGlitch(tester.element(find.byType(AppBar)), false),
      const EdgeInsets.only(right: 744 - 525),
    );
  });
}
