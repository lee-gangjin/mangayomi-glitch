import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_curl_glitch.dart';

void main() {
  for (final reverse in [false, true]) {
    for (final previous in [false, true]) {
      for (final spread in [false, true]) {
        testWidgets(
          'first curl frame stays anchored: rtl=$reverse previous=$previous spread=$spread',
          (tester) async {
            const size = Size(504, 772);
            await tester.binding.setSurfaceSize(size);
            addTearDown(() => tester.binding.setSurfaceSize(null));
            await tester.runAsync(PageCurlGlitch.load);
            final controller = PageController(initialPage: 2);
            await tester.pumpWidget(
              MaterialApp(
                home: RepaintBoundary(
                  key: const ValueKey('screen'),
                  child: PageView.builder(
                    controller: controller,
                    reverse: reverse,
                    itemCount: 5,
                    itemBuilder: (_, index) => PageCurlItemGlitch(
                      controller: controller,
                      index: index,
                      on: true,
                      spread: spread,
                      child: const ColoredBox(
                        color: Colors.white,
                        child: Stack(
                          children: [
                            Positioned(
                              left: 80,
                              top: 80,
                              width: 20,
                              height: 600,
                              child: ColoredBox(color: Colors.red),
                            ),
                            Positioned(
                              right: 80,
                              top: 80,
                              width: 20,
                              height: 600,
                              child: ColoredBox(color: Colors.red),
                            ),
                            Positioned(
                              left: 20,
                              top: 20,
                              width: 40,
                              height: 40,
                              child: PageCurlOverlayGlitch(
                                child: ColoredBox(color: Colors.purple),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            final x = reverse != previous ? 90 : 414;
            Future<List<int>> pixels() async {
              final boundary = tester.renderObject<RenderRepaintBoundary>(
                find.byKey(const ValueKey('screen')),
              );
              return (await tester.runAsync(() async {
                final image = await boundary.toImage();
                final bytes = (await image.toByteData(
                  format: ui.ImageByteFormat.rawRgba,
                ))!.buffer.asUint8List();
                final marker = (200 * image.width + x) * 4;
                final overlay = (30 * image.width + 30) * 4;
                final result = [
                  ...bytes.sublist(marker, marker + 4),
                  ...bytes.sublist(overlay, overlay + 4),
                ];
                image.dispose();
                return result;
              }))!;
            }

            final original = await pixels();
            for (var attempt = 0; attempt < 3; attempt++) {
              controller.jumpTo(
                controller.position.viewportDimension *
                    (2 + (previous ? -.08 : .08)),
              );
              await tester.pump(const Duration(milliseconds: 8));
              expect(
                await pixels(),
                original,
                reason: 'the current page and HUD stay fixed while the other snapshot is being painted',
              );
              await tester.pump(const Duration(milliseconds: 8));
              expect(await pixels(), original);
              controller.jumpToPage(2);
              await tester.pump(const Duration(milliseconds: 8));
            }
            await tester.pumpWidget(const SizedBox());
            controller.dispose();
          },
        );
      }
    }
  }
}
