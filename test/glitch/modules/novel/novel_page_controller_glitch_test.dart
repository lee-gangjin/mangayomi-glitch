import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/reader_common/engine/reader_page_controller.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_curl_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/reader_motion_glitch.dart';
import 'package:mangayomi/glitch/services/page_turn_glitch.dart';

void main() {
  tearDown(() => PageTurnGlitch.skipLtr = false);

  testWidgets(
    'right tap advances to the page on the right and left tap returns',
    (tester) async {
      final controller = ReaderPageController()..lead = 1;
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: [
              PageView(
                controller: controller,
                children: [
                  for (var i = 0; i < 4; i++) SizedBox.expand(key: ValueKey(i)),
                ],
              ),
              LayoutBuilder(
                builder: (_, box) => GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTapUp: (tap) => GlitchReaderMotion.turnPage(
                    controller,
                    controller.page!.round() +
                        (tap.localPosition.dx > box.maxWidth / 2 ? 1 : -1),
                    animate: true,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      final bounds = tester.getRect(find.byType(PageView));
      await tester.tapAt(Offset(bounds.right - 20, bounds.center.dy));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        tester.getTopLeft(find.byKey(const ValueKey(1))).dx,
        lessThan(bounds.left),
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey(2))).dx,
        greaterThan(bounds.left),
      );
      await tester.pumpAndSettle();
      expect(controller.page, 1);
      await tester.tapAt(Offset(bounds.left + 20, bounds.center.dy));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        tester.getTopLeft(find.byKey(const ValueKey(2))).dx,
        greaterThan(bounds.left),
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey(1))).dx,
        lessThan(bounds.left),
      );
      await tester.pumpAndSettle();
      expect(controller.page, 0);
    },
  );

  testWidgets('content indexes hide the leading boundary page', (tester) async {
    final controller = ReaderPageController()..lead = 1;
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: PageView(
          controller: controller,
          children: [
            for (var i = 0; i < 4; i++) SizedBox.expand(key: ValueKey(i)),
          ],
        ),
      ),
    );
    expect(controller.initialPage, 1);
    expect(controller.page, 0);
    expect(find.byKey(const ValueKey(1)), findsOneWidget);
    controller.jumpToPage(2);
    await tester.pump();
    expect(controller.page, 2);
    expect(find.byKey(const ValueKey(3)), findsOneWidget);
    GlitchReaderMotion.turnPage(controller, -1, animate: false);
    await tester.pump();
    expect(controller.page, -1, reason: 'the lead page is one step before 0');
    expect(find.byKey(const ValueKey(0)), findsOneWidget);
    unawaited(
      controller.animateToPage(
        1,
        duration: const Duration(milliseconds: 50),
        curve: Curves.linear,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey(2)), findsOneWidget);
  });

  testWidgets('the flipbook reads raw pages behind a lead offset', (
    tester,
  ) async {
    final controller = ReaderPageController()..lead = 1;
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: PageView.builder(
          controller: controller,
          itemCount: 4,
          itemBuilder: (_, index) => PageCurlItemGlitch(
            controller: controller,
            index: index,
            on: true,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    controller.jumpToPage(1);
    await tester.pump();
    unawaited(
      controller.animateToPage(
        0,
        duration: const Duration(milliseconds: 100),
        curve: Curves.linear,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final frame = PageCurlGlitch.of(controller).frame!;
    expect((frame.sheet, frame.under), (2, 1));
    await tester.pumpAndSettle();
  });
}
