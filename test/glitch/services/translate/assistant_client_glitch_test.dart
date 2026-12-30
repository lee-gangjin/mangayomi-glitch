import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'serve_glitch.dart';

import 'package:mangayomi/utils/extension_request.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';

void main() {
  test('sequential requests reuse one connection', () async {
    final ports = <int>{};
    final server = await serveGlitch((request) async {
      ports.add(request.connectionInfo!.remotePort);
      await request.drain<void>();
      request.response.write(jsonEncode({'n': ports.length}));
      await request.response.close();
    });
    final url = 'http://127.0.0.1:${server.port}';
    for (var i = 0; i < 3; i++) {
      expect(await assistantPostGlitch(url, '', 'v1/x', {}), {'n': 1});
    }
    expect(ports, hasLength(1));
  });

  test('large bodies decode off the calling isolate', () async {
    final text = 'x' * (200 * 1024);
    final server = await serveGlitch((request) async {
      await request.drain<void>();
      request.response.write(jsonEncode({'text': text}));
      await request.response.close();
    });
    expect(
      await assistantPostGlitch('http://127.0.0.1:${server.port}', '', 'p', {}),
      {'text': text},
    );
  });

  test(
    'cancel and timeout while the body streams abandon that connection',
    () async {
      final ports = <String, int>{};
      final server = await serveGlitch((request) async {
        await request.drain<void>();
        ports[request.uri.path] = request.connectionInfo!.remotePort;
        request.response.bufferOutput = false;
        request.response.write('{"partial":');
        await request.response.flush();
        if (request.uri.path.startsWith('/hang')) return;
        request.response.write('1}');
        await request.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}';
      final cancellation = GlitchRequestCancellation();
      final cancelled = assistantPostGlitch(
        url,
        '',
        'hang1',
        {},
        cancellation: cancellation,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      cancellation.cancel();
      await expectLater(cancelled, throwsA(isA<GlitchRequestCancelled>()));
      await expectLater(
        assistantPostGlitch(
          url,
          '',
          'hang2',
          {},
          timeout: const Duration(milliseconds: 200),
        ),
        throwsA(
          isA<HttpException>().having((e) => e.message, 'code', 'timeout'),
        ),
      );
      expect(await assistantPostGlitch(url, '', 'ok', {}), {'partial': 1});
      expect(ports['/ok'], isNot(anyOf(ports['/hang1'], ports['/hang2'])));
    },
  );

  test('oversized bodies fail without poisoning later requests', () async {
    final server = await serveGlitch((request) async {
      await request.drain<void>();
      request.response.write(
        jsonEncode({'big': request.uri.path == '/big' ? 'y' * 2048 : 'n'}),
      );
      await request.response.close();
    });
    final url = 'http://127.0.0.1:${server.port}';
    await expectLater(
      assistantPostGlitch(url, '', 'big', {}, maxBytes: 1024),
      throwsA(
        isA<HttpException>().having((e) => e.message, 'code', 'bad_response'),
      ),
    );
    expect(await assistantPostGlitch(url, '', 'small', {}, maxBytes: 1024), {
      'big': 'n',
    });
  });
}
