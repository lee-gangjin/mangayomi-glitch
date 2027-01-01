import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/anime/widgets/tv_seek_glitch.dart';
import 'package:material_ui/material_ui.dart';

KeyEvent _down(LogicalKeyboardKey k) => KeyDownEvent(
  physicalKey: PhysicalKeyboardKey.arrowRight,
  logicalKey: k,
  timeStamp: Duration.zero,
);

KeyEvent _repeat(LogicalKeyboardKey k) => KeyRepeatEvent(
  physicalKey: PhysicalKeyboardKey.arrowRight,
  logicalKey: k,
  timeStamp: Duration.zero,
);

void main() {
  late List<Duration> seeks;
  late TvSeekGlitch seek;

  setUp(() {
    seeks = [];
    seek = TvSeekGlitch(
      position: () => const Duration(seconds: 60),
      duration: () => const Duration(seconds: 600),
      seek: (d) async => seeks.add(d),
      linger: const Duration(milliseconds: 300),
    );
  });

  test('right and left keys seek by the configured step and accumulate', () {
    expect(seek.handleKey(_down(LogicalKeyboardKey.arrowRight)), isTrue);
    expect(seek.handleKey(_repeat(LogicalKeyboardKey.arrowRight)), isTrue);
    expect(seeks, [const Duration(seconds: 65), const Duration(seconds: 70)]);
    expect(seek.accumulated.value, 10);
    expect(seek.handleKey(_down(LogicalKeyboardKey.arrowLeft)), isTrue);
    expect(seeks.last, const Duration(seconds: 65));
    expect(seek.accumulated.value, -5);
    expect(seek.handleKey(_down(LogicalKeyboardKey.arrowUp)), isFalse);
    expect(seek.handleKey(_down(LogicalKeyboardKey.select)), isFalse);
  });

  test('a seek stops at the ends and counts only what moved', () {
    final nearEnd = TvSeekGlitch(
      position: () => const Duration(seconds: 598),
      duration: () => const Duration(seconds: 600),
      seek: (d) async => seeks.add(d),
    );
    nearEnd.handleKey(_down(LogicalKeyboardKey.arrowRight));
    expect(seeks, [const Duration(seconds: 600)]);
    expect(nearEnd.accumulated.value, 2);
  });

  testWidgets('the badge shows the running total and fades after the hold', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: TvSeekIndicatorGlitch(controller: seek)),
    );
    expect(
      tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
      0,
    );
    seek.handleKey(_down(LogicalKeyboardKey.arrowRight));
    await tester.pump();
    expect(find.text('+5s'), findsOneWidget);
    expect(
      tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
      1,
    );
    seek.handleKey(_repeat(LogicalKeyboardKey.arrowRight));
    await tester.pump();
    expect(find.text('+10s'), findsOneWidget);
    seek.handleKey(_down(LogicalKeyboardKey.arrowLeft));
    await tester.pump();
    expect(find.text('−5s'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
      0,
    );
    expect(seek.accumulated.value, 0);
  });
}
