import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/library_update_activity_glitch.dart';

void main() {
  test('reports are throttled and a new run always shows its start', () async {
    final calls = <String>[];
    final previous = LibraryUpdateActivityGlitch.activity;
    LibraryUpdateActivityGlitch.activity = (method, [arguments]) async =>
        calls.add('$method ${arguments ?? ''}');
    addTearDown(() => LibraryUpdateActivityGlitch.activity = previous);
    final start = DateTime(2026);
    DateTime at(int ms) => start.add(Duration(milliseconds: ms));

    LibraryUpdateActivityGlitch.report(0, 0, 0, now: at(0));
    LibraryUpdateActivityGlitch.report(0, 0, 3, now: at(0));
    LibraryUpdateActivityGlitch.report(1, 0, 3, now: at(100));
    LibraryUpdateActivityGlitch.report(2, 1, 3, now: at(1100));
    LibraryUpdateActivityGlitch.report(3, 1, 3, now: at(1200));
    LibraryUpdateActivityGlitch.end();
    LibraryUpdateActivityGlitch.report(0, 0, 2, now: at(1210));
    LibraryUpdateActivityGlitch.report(1, 0, 2, now: at(1220));
    LibraryUpdateActivityGlitch.report(0, 0, 5, now: at(1230));
    await Future<void>.delayed(Duration.zero);
    expect(calls, [
      'update {done: 0, failed: 0, total: 3}',
      'update {done: 2, failed: 1, total: 3}',
      'end ',
      'update {done: 0, failed: 0, total: 2}',
      'update {done: 0, failed: 0, total: 5}',
    ]);
  });
}
