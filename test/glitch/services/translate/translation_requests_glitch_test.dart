import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/translation_requests_glitch.dart';

void main() {
  test('one cancelled owner leaves the shared request running', () async {
    final requests = TranslationRequestsGlitch<String>();
    final reply = Completer<String>();
    final first = GlitchRequestCancellation();
    var calls = 0;
    var aborted = false;
    Future<String> start(GlitchRequestCancellation cancellation) {
      calls++;
      cancellation.listen(() => aborted = true);
      return reply.future;
    }

    final a = requests.run('same', first, start);
    final b = requests.run('same', null, start);
    final rejected = expectLater(a, throwsA(isA<GlitchRequestCancelled>()));
    first.cancel();
    await rejected;
    expect(calls, 1);
    expect(aborted, false);
    reply.complete('translated');
    expect(await b, 'translated');
    expect(aborted, true);
  });

  test('last cancellation detaches old completion from a retry', () async {
    final requests = TranslationRequestsGlitch<String>();
    final old = Completer<String>();
    final cancel = GlitchRequestCancellation();
    final a = requests.run('same', cancel, (_) => old.future);
    final rejected = expectLater(a, throwsA(isA<GlitchRequestCancelled>()));
    cancel.cancel();
    await rejected;
    final fresh = requests.run('same', null, (_) async => 'fresh');
    old.completeError(StateError('old failure'));
    expect(await fresh, 'fresh');
    expect(await requests.run('same', null, (_) async => 'next'), 'next');
  });

  test('failed requests do not poison subsequent retries', () async {
    final requests = TranslationRequestsGlitch<String>();
    await expectLater(
      requests.run('same', null, (_) => throw StateError('failed')),
      throwsStateError,
    );
    expect(
      await requests.run('same', null, (_) async => 'recovered'),
      'recovered',
    );
  });
}
