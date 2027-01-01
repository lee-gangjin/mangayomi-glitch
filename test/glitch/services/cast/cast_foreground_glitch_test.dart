import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/cast/cast_foreground_glitch.dart';

void main() {
  tearDown(() {
    ForegroundHoldGlitch.release('cast');
    ForegroundHoldGlitch.release('work');
  });

  test(
    'the live activity follows the cast and survives a delegated finish',
    () async {
      final calls = <String>[];
      final previous = CastForegroundGlitch.activity;
      CastForegroundGlitch.activity = (method, [arguments]) async =>
          calls.add('$method ${arguments ?? ''}');
      addTearDown(() => CastForegroundGlitch.activity = previous);
      CastForegroundGlitch.start('Episode 1', route: 'assistant');
      CastForegroundGlitch.stop(keepActivity: true);
      CastForegroundGlitch.start('Comic');
      CastForegroundGlitch.stop();
      await Future<void>.delayed(Duration.zero);
      expect(calls, [
        'start {title: Episode 1, route: Assistant relay}',
        'start {title: Comic, route: }',
        'end ',
      ]);
      expect(castRouteLabelGlitch('device', true), '기기 중계');
    },
  );

  test('the service stays up while any holder remains', () {
    ForegroundHoldGlitch.acquire('work');
    ForegroundHoldGlitch.acquire('cast');
    expect(ForegroundHoldGlitch.release('work'), isTrue);
    expect(ForegroundHoldGlitch.held, isTrue);
    expect(ForegroundHoldGlitch.release('cast'), isFalse);
    expect(ForegroundHoldGlitch.held, isFalse);
  });

  test('releasing a holder that never acquired changes nothing', () {
    ForegroundHoldGlitch.acquire('cast');
    expect(ForegroundHoldGlitch.release('work'), isTrue);
    expect(ForegroundHoldGlitch.release('cast'), isFalse);
    expect(ForegroundHoldGlitch.release('cast'), isFalse);
  });
}
