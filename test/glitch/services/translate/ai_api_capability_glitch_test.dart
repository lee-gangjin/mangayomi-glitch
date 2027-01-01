import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/translate/ai_api_glitch.dart';

import 'serve_glitch.dart';

void main() {
  final originalClock = aiApiCapabilityNowGlitch;
  late DateTime now;
  setUp(() {
    now = DateTime.utc(2026);
    aiApiCapabilityNowGlitch = () => now;
  });
  tearDown(() => aiApiCapabilityNowGlitch = originalClock);
  const supported = {
    'local_api': {
      'response_formats': ['json_object'],
    },
  };
  const unsupported = {
    'local_api': {'response_formats': []},
  };

  for (final (status, body) in [
    (200, unsupported),
    (200, {}),
    (
      200,
      {
        'local_api': {'response_formats': 'json_object'},
      },
    ),
    (200, {'local_api': true}),
    (200, [supported]),
    (404, supported),
    (401, supported),
    (500, supported),
  ]) {
    test('capability fails closed for $status $body', () async {
      final server = await serveGlitch((request) async {
        await request.drain<void>();
        request.response.statusCode = status;
        request.response.write(jsonEncode(body));
        await request.response.close();
      });
      expect(
        await aiApiJsonObjectGlitch(
          Uri.parse('http://127.0.0.1:${server.port}/v1/'),
          'key',
        ),
        false,
      );
    });
  }
  for (final body in ['not JSON', 'x' * (64 * 1024 + 1)]) {
    test(
      'malformed or oversized discovery is optional (${body.length})',
      () async {
        final server = await serveGlitch((request) async {
          request.response.write(body);
          await request.response.close();
        });
        expect(
          await aiApiJsonObjectGlitch(
            Uri.parse('http://127.0.0.1:${server.port}/v1/'),
            '',
          ),
          false,
        );
      },
    );
  }
  test('connection errors preserve unsupported behavior', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close();
    expect(
      await aiApiJsonObjectGlitch(Uri.parse('http://127.0.0.1:$port/v1/'), ''),
      false,
    );
  });
  test('concurrent probes share work and both negative and positive results expire', () async {
    var calls = 0;
    var enabled = false;
    final server = await serveGlitch((request) async {
      calls++;
      expect(request.uri.path, '/v1/capabilities');
      expect(request.headers.value('authorization'), 'Bearer key');
      request.response.write(jsonEncode(enabled ? supported : unsupported));
      await request.response.close();
    });
    final base = Uri.parse('http://127.0.0.1:${server.port}/v1');
    expect(
      await Future.wait(
        List.generate(3, (_) => aiApiJsonObjectGlitch(base, 'key')),
      ),
      [false, false, false],
    );
    expect(calls, 1);
    enabled = true;
    expect(await aiApiJsonObjectGlitch(base, 'key'), false);
    now = now.add(const Duration(seconds: 61));
    expect(await aiApiJsonObjectGlitch(base, 'key'), true);
    enabled = false;
    now = now.add(const Duration(seconds: 61));
    expect(await aiApiJsonObjectGlitch(base, 'key'), false);
    expect(calls, 3);
  });
  test(
    'endpoint and token changes never reuse another credential result',
    () async {
      final seen = <String?>[];
      final gate = Completer<void>();
      final server = await serveGlitch((request) async {
        final auth = request.headers.value('authorization');
        seen.add(auth);
        if (auth == 'Bearer first') await gate.future;
        request.response.write(
          jsonEncode(auth == 'Bearer first' ? supported : unsupported),
        );
        await request.response.close();
      });
      final other = await serveGlitch((request) async {
        expect(request.headers.value('authorization'), 'Bearer first');
        request.response.write(jsonEncode(unsupported));
        await request.response.close();
      });
      final base = Uri.parse('http://127.0.0.1:${server.port}/v1/');
      final first = aiApiJsonObjectGlitch(base, 'first');
      expect(await aiApiJsonObjectGlitch(base, 'second'), false);
      gate.complete();
      expect(await first, true);
      expect(await aiApiJsonObjectGlitch(base, 'second'), false);
      expect(seen, containsAll(['Bearer first', 'Bearer second']));
      expect(
        await aiApiJsonObjectGlitch(
          Uri.parse('http://127.0.0.1:${other.port}/v1/'),
          'first',
        ),
        false,
      );
    },
  );
  test(
    'discovery does not follow redirects or forward credentials elsewhere',
    () async {
      var leaked = false;
      final other = await serveGlitch((request) async {
        leaked = true;
        await request.response.close();
      });
      final server = await serveGlitch((request) async {
        request.response.statusCode = 307;
        request.response.headers.set(
          'location',
          'http://127.0.0.1:${other.port}/v1/capabilities',
        );
        await request.response.close();
      });
      expect(
        await aiApiJsonObjectGlitch(
          Uri.parse('http://127.0.0.1:${server.port}/v1/'),
          'private-key',
        ),
        false,
      );
      expect(leaked, false);
    },
  );
  test('verified compatibility adds JSON mode but never repairs malformed or incomplete segments', () async {
    var probes = 0;
    var content = '{"segments":[{"id":0,"text":"synthetic"}]}';
    final ids = <String>[];
    final server = await serveGlitch((request) async {
      expect(request.headers.value('authorization'), 'Bearer key');
      if (request.uri.path == '/v1/capabilities') {
        probes++;
        expect(request.method, 'GET');
        request.response.write(jsonEncode(supported));
      } else {
        expect(request.uri.path, '/v1/chat/completions');
        ids.add(request.headers.value('x-request-id')!);
        final body = jsonDecode(await utf8.decoder.bind(request).join());
        expect(body['response_format'], {'type': 'json_object'});
        expect(body.keys.toSet(), {
          'model',
          'messages',
          'max_tokens',
          'response_format',
        });
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'finish_reason': 'stop',
                'message': {'content': content},
              },
            ],
          }),
        );
      }
      await request.response.close();
    });
    Future<List<String>> run() => aiApiTranslateGlitch(
      aiApiCompatibleGlitch,
      ['source'],
      key: 'key',
      model: 'synthetic-model',
      source: 'en',
      target: 'ko',
      instructions: '',
      base: Uri.parse('http://127.0.0.1:${server.port}/v1'),
    );
    expect(await run(), ['synthetic']);
    for (final invalid in [
      '{"segments":[{"id":0,"text":"synthetic""}]}',
      '{"segments":[]}',
      '{"segments":[{"id":0,"text":"a"},{"id":0,"text":"b"}]}',
    ]) {
      content = invalid;
      await expectLater(
        run(),
        throwsA(
          isA<HttpException>().having(
            (e) => e.message,
            'error',
            'ai_api_bad_reply',
          ),
        ),
      );
    }
    expect(probes, 1);
    expect(ids.toSet(), hasLength(4));
  });
}
