part of '../../../modules/reader_common/reader_sequence_test.dart';

void _singlePageGlitch(Future<_Sequence> Function(WidgetTester) open) {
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
