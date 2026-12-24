import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/widgets/floating_nav_bar.dart';

const _destinations = [
  NavigationDestination(
    icon: Icon(Icons.collections_bookmark_outlined),
    selectedIcon: Icon(Icons.collections_bookmark_rounded),
    label: 'Manga',
  ),
  NavigationDestination(
    icon: Icon(Icons.video_library_outlined),
    selectedIcon: Icon(Icons.video_library_rounded),
    label: 'Anime',
  ),
  NavigationDestination(
    icon: Icon(Icons.explore_outlined),
    selectedIcon: Icon(Icons.explore_rounded),
    label: 'Browse',
  ),
];

Widget _host({
  required int index,
  List<NavigationDestination> destinations = _destinations,
  ValueChanged<int>? onSelected,
  double shrink = 0,
  VoidCallback? onWake,
  int? swipeTarget,
}) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.bottomCenter,
      // Width only. Scaffold gives its bottomNavigationBar loose height, so
      // pinning one here would force the bar to fill it and mask the very
      // thing several of these tests measure.
      child: SizedBox(
        width: 360,
        child: FloatingNavBar(
          destinations: destinations,
          currentIndex: index,
          onSelected: onSelected ?? (_) {},
          shrink: shrink,
          onWake: onWake,
          swipeTarget: swipeTarget,
        ),
      ),
    ),
  ),
);

/// The painted pill. The positioned box around it spans the bar's full height
/// (the gap lives in a padding inside, so it can animate while the horizontal
/// tracking stays instant), so measuring that box would not measure the pill.
Rect _pillRect(WidgetTester tester) => tester.getRect(
  find.descendant(
    of: find.byType(AnimatedPositioned),
    matching: find.byType(AnimatedContainer),
  ),
);

Rect _barRect(WidgetTester tester) => tester.getRect(
  find.descendant(
    of: find.byType(FloatingNavBar),
    matching: find.byType(ClipRRect),
  ),
);

void main() {
  group("shrink", _shrinkTests);
  group("wake", _wakeTests);

  testWidgets('the highlight sits under the selected destination', (
    tester,
  ) async {
    await tester.pumpWidget(_host(index: 1));
    await tester.pumpAndSettle();

    final pill = _pillRect(tester);
    final icon = tester.getRect(find.byIcon(Icons.video_library_rounded).first);
    expect(
      pill.center.dx,
      moreOrLessEquals(icon.center.dx, epsilon: 1),
      reason: 'the pill should be centred on the icon it highlights',
    );
  });

  List<NavigationDestination> manyTabs(int n) => [
    for (var i = 0; i < n; i++)
      NavigationDestination(
        icon: const Icon(Icons.circle_outlined),
        selectedIcon: const Icon(Icons.circle),
        label: 'Tab $i',
      ),
  ];

  testWidgets('it never shrinks away, however many destinations', (
    tester,
  ) async {
    // A tab bar that keeps shrinking would eventually be unusable, so the
    // floor matters more than the ratio here.
    expect(FloatingNavBar.heightFor(30), greaterThanOrEqualTo(44.0));
    await tester.pumpWidget(_host(index: 0, destinations: manyTabs(12)));
    await tester.pumpAndSettle();
    expect(_barRect(tester).height, greaterThanOrEqualTo(44.0));
  });

  testWidgets('tapping a destination reports its index', (tester) async {
    final taps = <int>[];
    await tester.pumpWidget(_host(index: 0, onSelected: taps.add));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.explore_outlined));
    expect(taps, [2]);
  });

  testWidgets('labels survive for screen readers even though they are hidden', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host(index: 1));
    await tester.pumpAndSettle();

    expect(find.text('Anime'), findsNothing);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Anime')),
      isSemantics(
        label: 'Anime',
        isSelected: true,
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Browse')),
      isSemantics(
        label: 'Browse',
        isSelected: false,
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('the tab only changes once the pill is let go', (tester) async {
    final taps = <int>[];
    await tester.pumpWidget(_host(index: 0, onSelected: taps.add));
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(_pillRect(tester).center);
    await gesture.moveBy(const Offset(240, 0));
    await tester.pump();
    expect(taps, isEmpty, reason: 'dragging alone must not navigate');

    await gesture.up();
    await tester.pumpAndSettle();
    expect(taps, [2]);
  });

  testWidgets('a drag returned to its own slot changes nothing', (
    tester,
  ) async {
    final taps = <int>[];
    await tester.pumpWidget(_host(index: 1, onSelected: taps.add));
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(_pillRect(tester).center);
    await gesture.moveBy(const Offset(90, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-90, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(taps, isEmpty);
  });

  /// WCAG contrast ratio between two opaque colours.

  /// The bar's fill. Its glass-edge overlay is also a DecoratedBox and sits
  /// outside it, but only the fill carries a colour.

  test('a selected icon stays legible on the pill in any scheme', () {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
    }

    final seeds = [
      const Color(0xFF6750A4),
      const Color(0xFF0061A4),
      const Color(0xFF006E1C),
      const Color(0xFFBA1A1A),
      const Color(0xFFFFD600),
      const Color(0xFF00696E),
      const Color(0xFF8F4C38),
      const Color(0xFF4A4458),
    ];
    for (final seed in seeds) {
      for (final brightness in Brightness.values) {
        final s = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
        final pill = brightness == Brightness.light
            ? s.primaryContainer
            : s.secondaryContainer;
        final icon = brightness == Brightness.light
            ? s.onPrimaryContainer
            : s.onSecondaryContainer;
        expect(
          contrast(icon, pill),
          greaterThan(4.5),
          reason: 'seed $seed in $brightness fails the pairing',
        );
      }
    }
  });

  testWidgets('the bar is laid out from the viewport it is actually in', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1560, 720);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_host(index: 0));
    await tester.pumpAndSettle();
    final wide = _barRect(tester).height;

    tester.view.physicalSize = const Size(780, 1690);
    await tester.pumpWidget(_host(index: 0));
    await tester.pumpAndSettle();
    final tall = _barRect(tester).height;

    expect(
      wide,
      lessThan(tall),
      reason: 'landscape has less height to give the bar',
    );
  });
}

void _shrinkTests() {
  testWidgets('the slot it sits in keeps its size, so pages do not reflow', (
    tester,
  ) async {
    Size slot(WidgetTester tester) =>
        tester.getSize(find.byType(FloatingNavBar));

    await tester.pumpWidget(_host(index: 0));
    await tester.pumpAndSettle();
    final rest = slot(tester);

    await tester.pumpWidget(_host(index: 0, shrink: 1));
    await tester.pumpAndSettle();
    expect(slot(tester), rest);
  });

  testWidgets('still tappable while shrunk', (tester) async {
    final taps = <int>[];
    await tester.pumpWidget(_host(index: 0, onSelected: taps.add, shrink: 1));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.pumpAndSettle();
    expect(taps, isNotEmpty);
  });
}

void _wakeTests() {
  testWidgets('tapping a tab wakes it as well as selecting', (tester) async {
    var wakes = 0;
    await tester.pumpWidget(_host(index: 0, shrink: 1, onWake: () => wakes++));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.pumpAndSettle();
    expect(wakes, greaterThan(0));
  });

  testWidgets('a rebuild on the same tab does not wake it', (tester) async {
    var wakes = 0;
    await tester.pumpWidget(_host(index: 1, shrink: 1, onWake: () => wakes++));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_host(index: 1, shrink: 1, onWake: () => wakes++));
    await tester.pumpAndSettle();
    expect(wakes, 0);
  });
}
