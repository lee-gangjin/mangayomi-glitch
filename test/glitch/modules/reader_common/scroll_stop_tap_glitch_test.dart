import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_gesture_handler.dart';
import 'package:mangayomi/modules/reader_common/scroll_stop_tap_glitch.dart';

void main() {
  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets(
      'stop touch is suppressed; mouse and next tap still work: $kind',
      (tester) async {
        final controller = ScrollController();
        var turns = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: ReaderScrollStopScopeGlitch(
              controller: controller,
              child: Stack(
                children: [
                  ListView.builder(
                    controller: controller,
                    itemExtent: 100,
                    itemCount: 100,
                    itemBuilder: (_, i) => Text('$i'),
                  ),
                  ReaderGestureHandler(
                    usePageTapZones: true,
                    isRTL: false,
                    hasImageError: false,
                    isContinuousMode: true,
                    navigationLayout: 4,
                    onToggleUI: () {},
                    onPreviousPage: () => turns++,
                    onNextPage: () => turns++,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.fling(
          find.byType(Stack).last,
          const Offset(0, -400),
          1800,
        );
        await tester.pump(const Duration(milliseconds: 40));
        expect(controller.position.isScrollingNotifier.value, isTrue);
        final touch = await tester.startGesture(
          const Offset(700, 300),
          kind: kind,
        );
        await tester.pump(const Duration(milliseconds: 30));
        await touch.up();
        await tester.pumpAndSettle();
        expect(turns, kind == PointerDeviceKind.touch ? 0 : 1);
        final stopped = controller.offset;
        await tester.pump(const Duration(milliseconds: 100));
        expect(controller.offset, stopped);
        await tester.tapAt(const Offset(700, 300));
        await tester.pumpAndSettle();
        expect(turns, kind == PointerDeviceKind.touch ? 1 : 2);
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      },
    );
  }
}
