import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

void main() {
  setUpAll(() async {
    for (final family in ['Figtree', 'DroidSansFallback']) {
      final file = family == 'Figtree' ? 'Figtree-Variable' : family;
      await (FontLoader('packages/shiori/$family')..addFont(
            rootBundle.load('packages/shiori/assets/fonts/$family/$file.ttf'),
          ))
          .load();
    }
    await (FontLoader('packages/material_symbols_icons/MaterialSymbolsRounded')
          ..addFont(
            rootBundle.load(
              'packages/material_symbols_icons/lib/fonts/MaterialSymbolsRounded.ttf',
            ),
          ))
        .load();
  });

  for (final font in [shioriFontFamily, 'packages/shiori/DroidSansFallback']) {
    for (final scale in [1.0, 2.0]) {
      for (final width in [240.0, 320.0, 560.0]) {
        for (final leading in ['app', 'tone', 'none']) {
          testWidgets('$font $scale $width $leading centers the message', (
            tester,
          ) async {
            const message = '보관함 업데이트 중 (31 / 52) - 실패: 0';
            await tester.pumpWidget(
              MaterialApp(
                theme: buildShioriTheme(
                  brightness: Brightness.dark,
                  colors: FlexColor.schemesList[2].dark,
                  tintSurfaces: false,
                  blendLevel: 0,
                  density: ShioriDensity.phone,
                  fontFamily: font,
                ),
                home: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: Scaffold(
                    body: Center(
                      child: SizedBox(
                        width: width,
                        child: ShioriToastCard(
                          message: message,
                          fontSize: 13,
                          showIcon: leading != 'none',
                          leading: leading == 'app'
                              ? const SizedBox.square(
                                  key: ValueKey('app-icon'),
                                  dimension: ShioriSpace.s24,
                                  child: Icon(
                                    Symbols.book_rounded,
                                    size: ShioriSpace.s24,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            final text = find.text(message);
            final card = tester.getRect(find.byType(ShioriToastCard));
            final paragraph = tester.renderObject<RenderParagraph>(text);
            expect(tester.takeException(), isNull);
            expect(paragraph.didExceedMaxLines, isFalse);
            final lines = paragraph
                .getBoxesForSelection(
                  const TextSelection(
                    baseOffset: 0,
                    extentOffset: message.length,
                  ),
                )
                .map((box) => box.top)
                .toSet();
            if (scale == 1 && width == 560) expect(lines, hasLength(1));
            if (scale == 1 && width == 240 && leading != 'none') {
              expect(lines, hasLength(2));
            }
            expect(tester.getCenter(text).dy, closeTo(card.center.dy, 0.01));
            expect(
              tester.getTopLeft(text).dy,
              greaterThanOrEqualTo(card.top + ShioriSpace.s12),
            );
            expect(
              tester.getBottomLeft(text).dy,
              lessThanOrEqualTo(card.bottom - ShioriSpace.s12),
            );
            if (leading != 'none') {
              final icon = leading == 'app'
                  ? find.byKey(const ValueKey('app-icon'))
                  : find.byType(Icon);
              expect(tester.getCenter(icon).dy, closeTo(card.center.dy, 0.01));
            }
          });
        }
      }
    }
  }
}
