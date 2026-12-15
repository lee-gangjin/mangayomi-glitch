import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/live_sync/remote_progress_glitch.dart';

void main() {
  Map<String, dynamic> state({
    bool? read,
    num? position,
    bool deleted = false,
  }) => {
    'id': 'e1',
    'deleted': deleted,
    'fields': {
      if (read != null)
        'read_state': {
          'value': {'read': read},
        },
      if (position != null)
        'progress': {
          'value': {'kind': 'page', 'position': position, 'total': 40},
        },
    },
  };

  test('server progress decides jump, finish or nothing', () {
    final ahead = RemoteChapterProgressGlitch.fromState(state(position: 15))!;
    expect(ahead.position, 14);
    expect(ahead.decide(9), 14);
    expect(ahead.decide(14), isNull);
    expect(ahead.decide(20), isNull);
    expect(ahead.decide(null), 14);
    final done = RemoteChapterProgressGlitch.fromState(
      state(read: true, position: 1),
    )!;
    expect(done.decide(9), 'finish');
    expect(done.decide(9, localRead: true), isNull);
    expect(done.decide(null, localRead: true), isNull);
    final unread = RemoteChapterProgressGlitch.fromState(state(read: false))!;
    expect(unread.position, isNull);
    expect(unread.decide(9), isNull);
    expect(
      RemoteChapterProgressGlitch.fromState(state(position: 15, deleted: true)),
      isNull,
    );
    final text = RemoteChapterProgressGlitch.fromState({
      'fields': {
        'progress': {
          'value': {'kind': 'text', 'position': 500000, 'total': 0},
        },
      },
    })!;
    expect(text.position, .5);
    expect(text.decide(.2), .5);
    expect(text.decide(.7), isNull);
  });
}
