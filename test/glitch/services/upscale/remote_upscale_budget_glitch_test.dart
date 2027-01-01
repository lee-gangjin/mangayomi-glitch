import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/upscale/remote_upscale_budget_glitch.dart';

void main() {
  test(
    'large requests wait, cancelled waiters leave, failure releases memory',
    () async {
      final budget = RemoteUpscaleBudgetGlitch(capacity: 100);
      final never = Completer<void>();
      final held = Completer<int>();
      var secondStarted = false;
      final first = budget.run(
        bytes: 80,
        cancelled: never.future,
        isCancelled: () => false,
        action: () => held.future,
      );
      final cancel = Completer<void>();
      final removed = budget.run(
        bytes: 50,
        cancelled: cancel.future,
        isCancelled: () => cancel.isCompleted,
        action: () async => throw StateError('cancelled request ran'),
      );
      final second = budget.run(
        bytes: 50,
        cancelled: never.future,
        isCancelled: () => false,
        action: () async {
          secondStarted = true;
          return 1;
        },
      );
      await Future<void>.delayed(Duration.zero);
      expect(secondStarted, false);
      cancel.complete();
      expect(await removed, -4);
      held.complete(1);
      expect(await first, 1);
      expect(await second, 1);
      await expectLater(
        budget.run(
          bytes: 200,
          cancelled: never.future,
          isCancelled: () => false,
          action: () async => throw StateError('transport failed'),
        ),
        throwsStateError,
      );
      expect(
        await budget.run(
          bytes: 100,
          cancelled: never.future,
          isCancelled: () => false,
          action: () async => 1,
        ),
        1,
      );
    },
  );

  test('ordinary pages overlap whatever the pixel limit; big lossless results do not', () {
    final small = RemoteUpscaleBudgetGlitch.estimate(512 * 1024, 2000000);
    final highLimit = RemoteUpscaleBudgetGlitch.estimate(512 * 1024, 64000000);
    final unlimited = RemoteUpscaleBudgetGlitch.estimate(512 * 1024, 0);
    final lossy = RemoteUpscaleBudgetGlitch.estimate(
      8 * 1024 * 1024,
      16000000,
      lossless: false,
    );
    final large = RemoteUpscaleBudgetGlitch.estimate(8 * 1024 * 1024, 16000000);
    expect(small * 5, lessThan(128 * 1024 * 1024));
    expect(highLimit * 5, lessThan(128 * 1024 * 1024));
    expect(unlimited * 5, lessThan(128 * 1024 * 1024));
    expect(lossy * 2, lessThan(128 * 1024 * 1024));
    expect(large * 2, greaterThan(128 * 1024 * 1024));
  });
}
