import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/reader_common/reader_motion_glitch.dart';
import 'package:mangayomi/glitch/services/page_turn_glitch.dart';
import 'package:mangayomi/models/settings.dart';

void main() {
  tearDown(() => PageTurnGlitch.skipLtr = false);

  test('ltr skip only cuts left to right', () {
    for (final mode in ReaderMode.values) {
      expect(pageTurnAnimatedGlitch(mode), isTrue);
    }
    PageTurnGlitch.skipLtr = true;
    expect(pageTurnAnimatedGlitch(ReaderMode.ltr), isFalse);
    expect(pageTurnAnimatedGlitch(ReaderMode.rtl), isTrue);
    expect(pageTurnAnimatedGlitch(ReaderMode.vertical), isTrue);
  });

  test('instant page physics settle within a millisecond', () {
    final metrics = PageMetrics(
      minScrollExtent: 0,
      maxScrollExtent: 2000,
      pixels: 120,
      viewportDimension: 400,
      axisDirection: AxisDirection.right,
      viewportFraction: 1,
      devicePixelRatio: 1,
    );
    final slow = const GlitchSmoothPagePhysics().createBallisticSimulation(
      metrics,
      0,
    )!;
    expect(slow.isDone(0.05), isFalse);
    final cut = const GlitchSmoothPagePhysics(instant: true)
        .createBallisticSimulation(metrics, 0)!;
    expect(cut.isDone(GlitchSmoothPagePhysics.instantDuration), isTrue);
    expect(cut.x(1), 0);
    expect(
      const GlitchSmoothPagePhysics(instant: true).applyTo(null).instant,
      isTrue,
    );
  });

  testWidgets('a tapped page turn slides, or jumps when the animation is off', (
    tester,
  ) async {
    final controller = PageController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: PageView(
          controller: controller,
          children: [
            for (var i = 0; i < 3; i++) SizedBox.expand(key: ValueKey(i)),
          ],
        ),
      ),
    );
    void turn(bool forward) {
      final index = controller.page!.round() + (forward ? 1 : -1);
      if (index < 0) return;
      GlitchReaderMotion.turnPage(
        controller,
        index,
        animate: pageTurnAnimatedGlitch(ReaderMode.ltr),
      );
    }

    turn(true);
    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.page, lessThan(1));
    await tester.pumpAndSettle();
    expect(controller.page, 1);
    PageTurnGlitch.skipLtr = true;
    turn(true);
    await tester.pump();
    expect(controller.page, 2);
    turn(false);
    turn(false);
    turn(false);
    await tester.pump();
    expect(controller.page, 0);
  });

  test('store survives a missing or broken file', () async {
    final dir = Directory.systemTemp.createTempSync('page-turn');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = PageTurnStoreGlitch(() async => dir);
    expect(await store.load(), isFalse);
    await store.save(true);
    expect(await store.load(), isTrue);
    final file = File('${dir.path}/${PageTurnStoreGlitch.fileName}');
    file.writeAsStringSync('{"skip_ltr": 1}');
    expect(await store.load(), isFalse);
    file.writeAsStringSync('{');
    expect(await store.load(), isFalse);
  });
}
