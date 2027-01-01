import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/http/cloudflare_resolution_glitch.dart';

void main() {
  test(
    'timed out startup disposes the WebView when it eventually starts',
    () async {
      final started = Completer<void>();
      var disposals = 0;
      await expectLater(
        startCloudflareWebviewGlitch(
          start: () => started.future,
          dispose: () async {
            disposals++;
          },
          timeout: const Duration(milliseconds: 5),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(disposals, 0);
      started.complete();
      await Future<void>.delayed(Duration.zero);
      expect(disposals, 1);
    },
  );

  test(
    'successful startup leaves the WebView alive for the challenge',
    () async {
      var disposals = 0;
      await startCloudflareWebviewGlitch(
        start: () async {},
        dispose: () async {
          disposals++;
        },
      );
      expect(disposals, 0);
    },
  );

  test('same origin shares one solve and can retry after completion', () async {
    final resolver = CloudflareResolutionGlitch();
    final gate = Completer<bool>();
    var calls = 0;
    Future<bool> solve() {
      calls++;
      return gate.future;
    }

    final first = resolver.resolve(Uri.parse('https://toki37.com/a'), solve);
    final second = resolver.resolve(Uri.parse('https://toki37.com/b'), solve);
    expect(calls, 1);
    gate.complete(true);
    expect(await first, isTrue);
    expect(await second, isTrue);
    expect(
      await resolver.resolve(Uri.parse('https://toki37.com/c'), solve),
      isTrue,
    );
    expect(calls, 2);
  });

  test(
    'different origins solve independently and failures release the slot',
    () async {
      final resolver = CloudflareResolutionGlitch();
      final gate = Completer<bool>();
      final first = resolver.resolve(
        Uri.parse('https://one.example'),
        () => gate.future,
      );
      expect(
        await resolver.resolve(
          Uri.parse('https://two.example'),
          () async => true,
        ),
        isTrue,
      );
      gate.complete(false);
      expect(await first, isFalse);
      await expectLater(
        resolver.resolve(
          Uri.parse('https://one.example'),
          () async => throw StateError('failed'),
        ),
        throwsStateError,
      );
      expect(
        await resolver.resolve(
          Uri.parse('https://one.example'),
          () async => true,
        ),
        isTrue,
      );
    },
  );

  test(
    'old clearance is ignored and success waits for persisted cookies',
    () async {
      final saved = Completer<void>();
      var reads = 0;
      var saving = false;
      var completed = false;
      final result =
          waitForClearanceGlitch(
            previous: 'old',
            read: () async => ++reads == 1 ? 'old' : 'fresh',
            save: () {
              saving = true;
              return saved.future;
            },
            interval: Duration.zero,
          ).then((value) {
            completed = true;
            return value;
          });
      while (!saving) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(completed, isFalse);
      expect(reads, 2);
      saved.complete();
      expect(await result, isTrue);
    },
  );

  test('no new cookie times out without saving', () async {
    for (final cookie in [null, '', 'old']) {
      var saves = 0;
      expect(
        await waitForClearanceGlitch(
          previous: 'old',
          read: () async => cookie,
          save: () async {
            saves++;
          },
          timeout: const Duration(milliseconds: 5),
          interval: const Duration(milliseconds: 1),
        ),
        isFalse,
      );
      expect(saves, 0);
    }
  });

  test(
    'failed persistence and a stuck cookie reader cannot report success',
    () async {
      await expectLater(
        waitForClearanceGlitch(
          previous: null,
          read: () async => 'new',
          save: () async => throw StateError('save failed'),
        ),
        throwsStateError,
      );
      await expectLater(
        waitForClearanceGlitch(
          previous: null,
          read: () => Completer<String?>().future,
          save: () async {},
          timeout: const Duration(milliseconds: 5),
        ),
        throwsA(isA<TimeoutException>()),
      );
    },
  );
}
