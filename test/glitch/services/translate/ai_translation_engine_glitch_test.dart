import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';

import 'serve_glitch.dart';

void main() {
  test('identical consumers share HTTP and cancel independently', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    var posts = 0;
    final server = await serveAiApiGlitch((request) async {
      await request.drain<void>();
      if (request.method == 'GET') {
        request.response.statusCode = 404;
      } else {
        posts++;
        if (!entered.isCompleted) entered.complete();
        await release.future;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'finish_reason': 'stop',
                'message': {
                  'content': jsonEncode({
                    'segments': [
                      {'id': 0, 'text': '번역'},
                    ],
                  }),
                },
              },
            ],
          }),
        );
      }
      await request.response.close();
    });
    Future<List<String>> translate(GlitchRequestCancellation? cancel) =>
        aiApiTranslateGlitch(
          aiApiCompatibleGlitch,
          ['original'],
          key: '',
          model: 'mock',
          source: 'en',
          target: 'ko',
          instructions: '',
          base: Uri.parse('http://127.0.0.1:${server.port}/v1/'),
          cancellation: cancel,
        );
    final cancel = GlitchRequestCancellation();
    final a = translate(cancel);
    final b = translate(null);
    final rejected = expectLater(a, throwsA(isA<GlitchRequestCancelled>()));
    await entered.future;
    cancel.cancel();
    await rejected;
    release.complete();
    expect(await b, ['번역']);
    expect(posts, 1);
    expect(await translate(null), ['번역']);
    expect(posts, 2);
  });

  test(
    'provider redirect is returned without forwarding credentials',
    () async {
      var reached = false;
      final destination = await serveAiApiGlitch((request) async {
        reached = true;
        await request.drain<void>();
        request.response.write('{}');
        await request.response.close();
      });
      final source = await serveAiApiGlitch((request) async {
        await request.drain<void>();
        request.response.statusCode = HttpStatus.temporaryRedirect;
        request.response.headers.set(
          HttpHeaders.locationHeader,
          'http://127.0.0.1:${destination.port}/models',
        );
        await request.response.close();
      });
      final result = await aiApiRequestGlitch(
        'openai',
        'mock-secret',
        'GET',
        'models',
        base: Uri.parse('http://127.0.0.1:${source.port}/'),
      );
      expect(result.$1, HttpStatus.temporaryRedirect);
      expect(reached, false);
    },
  );
}
