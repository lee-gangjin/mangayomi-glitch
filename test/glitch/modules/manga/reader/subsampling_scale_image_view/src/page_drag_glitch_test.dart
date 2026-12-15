import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/reader_common/reader_motion_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/subsampling_scale_image_view/src/page_drag_glitch.dart';

void main() {
  for (final axis in Axis.values) {
    for (final reverse in [false, true]) {
      testWidgets(
        'forwarded $axis reverse=$reverse drag stays under the finger',
        (tester) async {
          final controller = PageController(initialPage: 1);
          final drag = ReaderPageDragGlitch();
          addTearDown(controller.dispose);
          var starts = 0, ends = 0;
          await tester.pumpWidget(
            MaterialApp(
              home: NotificationListener<ScrollNotification>(
                onNotification: (event) {
                  if (event is ScrollStartNotification) starts++;
                  if (event is ScrollEndNotification) ends++;
                  return false;
                },
                child: PageView(
                  controller: controller,
                  scrollDirection: axis,
                  reverse: reverse,
                  pageSnapping: false,
                  physics: const GlitchSmoothPagePhysics(),
                  children: List.generate(4, (_) => const SizedBox()),
                ),
              ),
            ),
          );
          final direction = reverse ? 1.0 : -1.0;
          Offset offset(double value) => axis == Axis.horizontal
              ? Offset(value * direction, 0)
              : Offset(0, value * direction);
          final start = controller.position.pixels;
          expect(
            drag.update(
              controller.position,
              offset(100),
              const Offset(300, 300),
            ),
            isTrue,
          );
          expect(controller.position.pixels, start + 100);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 32));
          expect(controller.position.pixels, start + 100);
          expect(controller.position.isScrollingNotifier.value, isTrue);
          expect(starts, 1);
          expect(ends, 0);
          drag.update(controller.position, offset(40), const Offset(260, 300));
          expect(controller.position.pixels, start + 140);
          expect(starts, 1);
          expect(drag.end(Velocity(pixelsPerSecond: offset(800))), isTrue);
          expect(drag.end(Velocity.zero), isFalse);
          await tester.pumpAndSettle();
          expect(controller.page, closeTo(2, .001));
          expect(starts, 1);
          expect(ends, 1);
          drag.update(controller.position, offset(40), const Offset(260, 300));
          drag.cancel();
          await tester.pumpAndSettle();
          expect(controller.page, closeTo(2, .001));
          drag.update(controller.position, offset(40), const Offset(260, 300));
          await tester.pumpWidget(const SizedBox());
          drag.cancel();
        },
      );
    }
  }
  testWidgets('image scale recognizer forwards a diagonal swipe', (
    tester,
  ) async {
    final controller = PageController(initialPage: 1);
    final drag = ReaderPageDragGlitch();
    addTearDown(controller.dispose);
    var updates = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PageView(
          controller: controller,
          pageSnapping: false,
          physics: const GlitchSmoothPagePhysics(),
          children: List.generate(
            4,
            (_) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: (_) => drag.cancel(),
              onScaleUpdate: (details) {
                updates++;
                drag.update(
                  controller.position,
                  details.focalPointDelta,
                  details.focalPoint,
                );
              },
              onScaleEnd: (details) => drag.end(details.velocity),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    final finger = await tester.startGesture(const Offset(600, 300));
    await finger.moveBy(const Offset(-10, -30));
    await tester.pump();
    await finger.moveBy(const Offset(-100, 0));
    await tester.pump();
    expect(updates, greaterThan(0));
    final position = controller.position.pixels;
    await tester.pump(const Duration(milliseconds: 32));
    expect(controller.position.pixels, position);
    await finger.up();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    drag.cancel();
  });
}
