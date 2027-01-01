import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/services/translate/assistant_context_glitch.dart';

import 'serve_glitch.dart';

void main() {
  for (final mode in ['ok', 'large', 'invalid', 'redirect', '401', 'stall']) {
    test('bounded health $mode', () async {
      var calls = 0;
      final server = await serveGlitch((request) async {
        calls++;
        expect(request.headers.value('authorization'), 'Bearer token');
        final response = request.response;
        switch (mode) {
          case 'redirect':
            response.statusCode = 302;
            response.headers.set('location', '/redirected');
          case '401':
            response.statusCode = 401;
          case 'large':
            response.write(jsonEncode({'text': 'x' * 65536}));
          case 'invalid':
            response.write('not json');
          case 'stall':
            response.bufferOutput = false;
            response.write('{');
            await response.flush();
            return;
          default:
            response.write('{"ok":true}');
        }
        await response.close();
      });
      final result =
          assistantHealthGlitch(
            'http://127.0.0.1:${server.port}',
            'token',
            timeout: const Duration(milliseconds: 200),
          ).timeout(
            const Duration(seconds: 2),
            onTimeout: () => throw StateError('health deadline missed'),
          );
      if (mode == 'ok') {
        expect(await result, {'ok': true});
      } else {
        await expectLater(result, throwsA(isA<Exception>()));
      }
      expect(calls, 1);
    });
  }

  test('provider context preserves JSON bytes and separates every field', () {
    final health = <String, dynamic>{'translate_model': 'm'};
    final original = assistantProviderContextGlitch(
      ' url ',
      'token',
      health,
      null,
    );
    expect(
      original,
      '["url","3c469e9d6c5875d37a43f353d4f88e61fcf812c66eee3457465a40b0da4153e0","m",null,false]',
    );
    for (final value in [
      assistantProviderContextGlitch('other', 'token', health, null),
      assistantProviderContextGlitch('url', 'other', health, null),
      assistantProviderContextGlitch('url', 'token', {
        'translate_model': 'n',
      }, null),
      assistantProviderContextGlitch('url', 'token', health, 'series'),
      assistantProviderContextGlitch('url', 'token', {
        ...health,
        'translate_context_policies': ['explicit_previous_v1'],
      }, null),
    ]) {
      expect(value, isNot(original));
    }
  });
}
