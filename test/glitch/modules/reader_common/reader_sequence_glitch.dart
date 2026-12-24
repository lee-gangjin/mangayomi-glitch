part of '../../../modules/reader_common/reader_sequence_test.dart';

void _singlePageGlitch(Future<_Sequence> Function(WidgetTester) open) {
  testWidgets('a queued restore finishes without another user event', (
    tester,
  ) async {
    final sequence = await open(tester);
    sequence.progress = -1;
    sequence.restoreAfterBuild(null);
    sequence.restoreAfterBuild(null);
    tester.binding.scheduleFrame();
    await tester.pumpAndSettle();
    expect(sequence.restoring, isFalse);
    expect(sequence.progress, 0);
  });

  testWidgets('single-page neighbour prepares next after settling', (
    tester,
  ) async {
    final sequence = await open(tester);
    sequence.jump(3, 3);
    await tester.pumpAndSettle();
    expect(sequence.prepared.toSet(), {3, 4});
    sequence.lay(4, 1);
    await tester.pumpAndSettle();
    sequence.turn(true);
    await tester.pumpAndSettle();
    expect(sequence.at, 4);
    expect(sequence.prepared.toSet(), {3, 4, 5});
  });
}

void _settledGlitch(Future<_Sequence> Function(WidgetTester) open) {
  testWidgets('a scroll that ends where nothing changed draws no page again', (
    tester,
  ) async {
    final sequence = await open(tester);
    sequence.scroll.jumpTo(40);
    await tester.pumpAndSettle();
    final built = sequence.built;
    sequence.scroll.jumpTo(80);
    sequence.settled();
    await tester.pumpAndSettle();
    expect(sequence.built, built);
  });

  testWidgets('a chapter left behind is let go when the scroll ends', (
    tester,
  ) async {
    final sequence = await open(tester);
    for (final id in [4, 5]) {
      sequence.lay(id, 3);
      await tester.pump();
      final let = sequence.let.toList();
      final finger = await tester.startGesture(const Offset(200, 300));
      for (var i = 0; i < 80 && find.text('c$id p1').evaluate().isEmpty; i++) {
        await finger.moveBy(const Offset(0, -200));
        await tester.pump();
      }
      expect(sequence.dragging, isTrue);
      expect(sequence.let, let);
      await finger.up();
      await tester.pumpAndSettle();
      expect(sequence.at, id);
    }
    expect(sequence.let, [2, 3]);
    expect(sequence.entries.keys.toSet(), {4, 5});
  });

  testWidgets(
    'a chapter no longer headed for is let go when the finger lifts',
    (tester) async {
      final sequence = await open(tester);
      sequence.dragging = true;
      sequence.go(sequence.list[4]);
      await tester.pump();
      await tester.pump();
      sequence.cancelNavigation();
      expect(sequence.entries.keys, contains(5));
      sequence.dragging = false;
      sequence.settled();
      await tester.pumpAndSettle();
      expect(sequence.let, [5]);
      expect(sequence.entries.keys.toSet(), {2, 3, 4});
    },
  );
}
