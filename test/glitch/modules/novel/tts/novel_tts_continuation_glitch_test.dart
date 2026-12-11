import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/novel/tts/novel_tts_continuation_glitch.dart';

void main() {
  for (final delay in [0, 3, 10]) {
    test('natural completion waits $delay seconds and then for ready text', () {
      fakeAsync((time) {
        var moves = 0;
        final spoken = <String>[];
        final next = NovelTtsContinuationGlitch(
          advance: () async {
            moves++;
            return true;
          },
          play: spoken.add,
          stop: () => fail('unexpected stop'),
        );
        expect(
          next.completed(enabled: true, hasNext: true, delaySeconds: delay),
          isTrue,
        );
        expect(moves, 0);
        if (delay > 0) {
          time.elapse(Duration(milliseconds: delay * 1000 - 1));
          expect(moves, 0);
          time.elapse(const Duration(milliseconds: 1));
        } else {
          time.elapse(Duration.zero);
        }
        expect(moves, 1);
        expect(spoken, isEmpty);
        next.ready('<p>Translated next chapter</p>');
        expect(spoken, ['<p>Translated next chapter</p>']);
        expect(next.pending, isFalse);
        expect(time.nonPeriodicTimerCount, 0);
      });
    });
  }

  for (final reason in ['stop', 'pause', 'manual navigation', 'reader exit']) {
    test('$reason cancels the delay and late preparation', () {
      fakeAsync((time) {
        final next = NovelTtsContinuationGlitch(
          advance: () async => fail('unexpected move'),
          play: (_) => fail('unexpected playback'),
          stop: () => fail('unexpected stop'),
        );
        next.completed(enabled: true, hasNext: true, delaySeconds: 3);
        time.elapse(const Duration(seconds: 1));
        reason == 'reader exit' ? next.dispose() : next.cancel();
        time.elapse(const Duration(seconds: 20));
        next.ready('late content');
        expect(next.pending, isFalse);
        expect(time.nonPeriodicTimerCount, 0);
      });
    });
  }

  test('disabled and final chapter do not schedule a move', () {
    fakeAsync((time) {
      final next = NovelTtsContinuationGlitch(
        advance: () async => fail('unexpected move'),
        play: (_) => fail('unexpected playback'),
        stop: () => fail('service handles the ordinary stopped state'),
      );
      expect(
        next.completed(enabled: false, hasNext: true, delaySeconds: 0),
        isFalse,
      );
      expect(
        next.completed(enabled: true, hasNext: false, delaySeconds: 0),
        isFalse,
      );
      expect(time.nonPeriodicTimerCount, 0);
    });
  });

  for (final failure in ['loading', 'navigation', 'exception', 'empty']) {
    test('$failure stops without playing', () {
      fakeAsync((time) {
        var stops = 0;
        final next = NovelTtsContinuationGlitch(
          advance: () async {
            if (failure == 'exception') throw StateError('load failed');
            return failure != 'navigation';
          },
          play: (_) => fail('unexpected playback'),
          stop: () => stops++,
        );
        next.completed(enabled: true, hasNext: true, delaySeconds: 0);
        time.elapse(Duration.zero);
        if (failure == 'loading') next.failed();
        if (failure == 'empty') next.ready('');
        next.failed();
        expect(stops, 1);
        expect(next.pending, isFalse);
      });
    });
  }

  test('late failure from cancelled move cannot stop new playback', () {
    fakeAsync((time) {
      final result = Completer<bool>();
      final next = NovelTtsContinuationGlitch(
        advance: () => result.future,
        play: (_) {},
        stop: () => fail('stale failure stopped a later session'),
      );
      next.completed(enabled: true, hasNext: true, delaySeconds: 0);
      time.elapse(Duration.zero);
      next.cancel();
      result.complete(false);
      time.flushMicrotasks();
      next.ready('late');
      expect(next.pending, isFalse);
    });
  });
}
