import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/reader_common/reader_motion_glitch.dart';

void main() {
  test('default physics, finite turn, easeOutCubic', () {
    expect(
      GlitchReaderMotion.pagePhysics(zoomed: false),
      isA<GlitchSmoothPagePhysics>(),
    );
    expect(
      GlitchReaderMotion.pageTurnDuration,
      const Duration(milliseconds: 180),
    );
    expect(GlitchReaderMotion.pageTurnCurve, Curves.easeOutCubic);
  });

  test('a zoomed page never scrolls', () {
    expect(
      GlitchReaderMotion.pagePhysics(zoomed: true),
      isA<NeverScrollableScrollPhysics>(),
    );
  });

  test('custom page physics retains its fling thresholds when attached', () {
    final wrapped = const GlitchSmoothPagePhysics().applyTo(
      const ClampingScrollPhysics(),
    );
    expect(wrapped.maxFlingVelocity, GlitchSmoothPagePhysics.flingVelocityCap);
    expect(wrapped.minFlingVelocity, 400);
    expect(wrapped.minFlingDistance, 25);
    expect(
      wrapped.maxFlingVelocity,
      equals(const PageScrollPhysics().maxFlingVelocity),
    );
  });

  test('Tsumiru timing: 70-180 ms by remaining distance, cubic ease-out', () {
    expect(GlitchSmoothPagePhysics.settleDuration(400, 400), .18);
    expect(GlitchSmoothPagePhysics.settleDuration(400, 200), .125);
    expect(GlitchSmoothPagePhysics.settleDuration(400, 0), .07);
    expect(GlitchSmoothPagePhysics.settleDuration(400, 4000), .18);
    expect(
      GlitchSmoothPagePhysics.settleDuration(400, 200, turn: true),
      closeTo(.1, 1e-9),
    );
    final simulation = const GlitchSmoothPagePhysics()
        .createBallisticSimulation(
          PageMetrics(
            minScrollExtent: 0,
            maxScrollExtent: 1200,
            pixels: 200,
            viewportDimension: 400,
            viewportFraction: 1,
            axisDirection: AxisDirection.right,
            devicePixelRatio: 1,
          ),
          4000,
        )!;
    expect(simulation.x(0), 200);
    const d = .1;
    expect(simulation.x(d / 2), closeTo(300 + 4000 * d / 8, .0001));
    expect(simulation.dx(0), closeTo(4000, .0001));
    expect(simulation.isDone(d - .001), isFalse);
    expect(simulation.isDone(d), isTrue);
    expect(simulation.x(d), 400);
    expect(simulation.dx(d), 0);
    expect(simulation.x(1), 400);
  });

  test('settle starts at the release velocity, capped and never reversed', () {
    Simulation sim(double velocity) =>
        const GlitchSmoothPagePhysics().createBallisticSimulation(
          PageMetrics(
            minScrollExtent: 0,
            maxScrollExtent: 1200,
            pixels: 200,
            viewportDimension: 400,
            viewportFraction: 1,
            axisDirection: AxisDirection.right,
            devicePixelRatio: 1,
          ),
          velocity,
        )!;
    expect(sim(0).dx(0), 0);
    expect(sim(0).x(.0625), closeTo(300, .0001));
    expect(sim(8000).dx(0), closeTo(3 * 200 / .1, .0001));
    for (var t = 0.0; t <= .1; t += .005) {
      expect(sim(8000).x(t), lessThanOrEqualTo(400.0001));
    }
    expect(sim(-300).dx(0), 0);
    expect(sim(-300).x(.125), 400);
  });

  test('enabled: fast snaps never pass the target in either direction', () {
    const width = 1248 / (420 / 160);
    final physics = GlitchReaderMotion.pagePhysics(zoomed: false);
    for (final fraction in [.01, .2, .5, .8, .99]) {
      for (final velocity in [-4000.0, -500.0, 500.0, 4000.0]) {
        final start = width * (10 + fraction);
        final target = width * (velocity > 0 ? 11 : 10);
        final metrics = PageMetrics(
          minScrollExtent: 0,
          maxScrollExtent: width * 20,
          pixels: start,
          viewportDimension: width,
          viewportFraction: 1,
          axisDirection: AxisDirection.right,
          devicePixelRatio: 420 / 160,
        );
        final simulation = physics.createBallisticSimulation(
          metrics,
          velocity,
        )!;
        for (var i = 0; i <= 200; i++) {
          expect(
            simulation.x(i / 100),
            inInclusiveRange(
              math.min(start, target) - .001,
              math.max(start, target) + .001,
            ),
            reason: 'fraction=$fraction velocity=$velocity time=${i / 100}',
          );
        }
        expect(simulation.x(2), closeTo(target, .001));
      }
    }
  });

  testWidgets('enabled PageView fast fling stays on its target page', (
    tester,
  ) async {
    final controller = PageController(initialPage: 10);
    addTearDown(controller.dispose);
    final positions = <double>[];
    controller.addListener(() => positions.add(controller.page!));
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 1248 / (420 / 160),
            height: 600,
            child: PageView.builder(
              controller: controller,
              pageSnapping: false,
              allowImplicitScrolling: true,
              physics: GlitchReaderMotion.pagePhysics(zoomed: false),
              itemCount: 20,
              itemBuilder: (_, index) => Text('Page $index'),
            ),
          ),
        ),
      ),
    );
    await tester.fling(find.byType(PageView), const Offset(-380, 0), 4000);
    await tester.pumpAndSettle(const Duration(milliseconds: 8));
    expect(positions.reduce(math.max), lessThanOrEqualTo(11.001));
    expect(controller.page, closeTo(11, .001));
    positions.clear();
    await tester.fling(find.byType(PageView), const Offset(380, 0), 4000);
    await tester.pumpAndSettle(const Duration(milliseconds: 8));
    expect(positions.reduce(math.min), greaterThanOrEqualTo(9.999));
    expect(controller.page, closeTo(10, .001));
  });

  testWidgets('always prepares only one adjacent page on each side', (
    tester,
  ) async {
    final controller = PageController(initialPage: 10);
    await tester.pumpWidget(
      MaterialApp(
        home: PageView.builder(
          controller: controller,
          pageSnapping: false,
          allowImplicitScrolling: true,
          physics: GlitchReaderMotion.pagePhysics(zoomed: false),
          itemCount: 20,
          itemBuilder: (_, index) => Text('Page $index'),
        ),
      ),
    );
    await tester.pump();
    for (final index in [9, 11]) {
      expect(find.text('Page $index', skipOffstage: false), findsOneWidget);
    }
    expect(find.text('Page 8', skipOffstage: false), findsNothing);
    expect(find.text('Page 12', skipOffstage: false), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}
