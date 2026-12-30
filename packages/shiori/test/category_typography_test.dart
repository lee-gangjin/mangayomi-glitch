import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

void main() {
  test('category typography preserves custom fonts and the global row', () {
    final defaults = ShioriType.scaled(1);
    expect(defaults.row.fontFamily, shioriFontFamily);
    {
      final category = defaults.categoryRow;
      expect(category.fontSize, defaults.row.fontSize);
      expect(category.height, defaults.row.height);
      expect(category.letterSpacing, defaults.row.letterSpacing);
      final custom = ShioriType.scaled(1, fontFamily: 'Reader font');
      expect(custom.categoryRow, same(custom.row));
    }
    expect(defaults.row.fontFamily, shioriFontFamily);
  });

  for (final scale in [1.0, 2.0]) {
    for (final direction in TextDirection.values) {
      testWidgets('category tabs at $scale and $direction', (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final theme = buildShioriTheme(
          brightness: Brightness.light,
          colors: FlexColor.schemesList[2].light,
          tintSurfaces: false,
          blendLevel: 0,
          density: ShioriDensity.phone,
        );
        for (final selected in [0, 1]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Builder(
                builder: (context) {
                  final style = context.shiori.text.categoryRow;
                  return MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: Directionality(
                      textDirection: direction,
                      child: Scaffold(
                        body: DefaultTabController(
                          key: ValueKey(selected),
                          length: 4,
                          initialIndex: selected,
                          child: TabBar(
                            isScrollable: true,
                            labelStyle: style.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                            unselectedLabelStyle: style.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                            tabs: [
                              for (final label in [
                                '기본값',
                                'H',
                                '日本語',
                                'العربية',
                              ])
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Tab(text: label),
                                    const ShioriBadge(123),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final first = tester.getRect(find.text('기본값'));
          final second = tester.getRect(find.text('H'));
          expect(first.center.dy, second.center.dy);
          expect(first.top, greaterThanOrEqualTo(0));
          expect(
            first.bottom,
            lessThanOrEqualTo(tester.getSize(find.byType(TabBar)).height),
          );
          final labels = tester.widget<TabBar>(find.byType(TabBar));
          expect(
            labels.labelStyle!.fontFamily,
            labels.unselectedLabelStyle!.fontFamily,
          );
          expect(labels.tabAlignment, isNull);
          expect(labels.padding, isNull);
        }
      });
    }
  }
}
