import 'serve_glitch.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/translate/assistant_admin_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';

void main() {
  for (final status in [400, 409, 404]) {
    test('model deletion reports wrapped $status without retry', () async {
      var calls = 0;
      final server = await serveGlitch((request) async {
        calls++;
        expect(request.headers.value('authorization'), 'Bearer test');
        expect(jsonDecode(await utf8.decoder.bind(request).join()), {
          'path': '/api/tools/delete',
          'body': {'name': 'model', 'confirm': true},
        });
        request.response.write(
          jsonEncode({
            'status': status,
            'body': jsonEncode({'error': 'blocked'}),
          }),
        );
        await request.response.close();
      });
      await expectLater(
        assistantAdminGlitch(
          RemoteUpscaleConfigGlitch(
            url: 'http://127.0.0.1:${server.port}',
            token: 'test',
          ),
          '/api/tools/delete',
          {'name': 'model', 'confirm': true},
        ),
        throwsA(
          isA<HttpException>().having(
            (e) => e.message,
            'message',
            status == 404 ? 'assistant_update_required' : 'blocked',
          ),
        ),
      );
      expect(calls, 1);
    });
  }
  test(
    'management authenticates and preserves secret omission or deletion',
    () async {
      final seen = <Map<String, dynamic>>[];
      final server = await serveGlitch((request) async {
        expect(request.uri.path, '/v1/admin/request');
        expect(request.headers.value('authorization'), 'Bearer server-token');
        seen.add(
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>,
        );
        request.response.write(jsonEncode({'status': 202, 'body': '{}'}));
        await request.response.close();
      });
      final config = RemoteUpscaleConfigGlitch(
        url: 'http://127.0.0.1:${server.port}',
        token: 'server-token',
      );
      await assistantAdminGlitch(config, '/api/settings', {
        'OpenaiModel': 'model',
      });
      await assistantAdminGlitch(config, '/api/settings', {'OpenaiApiKey': ''});
      expect((seen[0]['body'] as Map).containsKey('OpenaiApiKey'), false);
      expect(seen[1]['body']['OpenaiApiKey'], '');
    },
  );
  test('management reports server errors', () async {
    final server = await serveGlitch((request) async {
      await request.drain<void>();
      request.response.write(
        jsonEncode({
          'status': 400,
          'body': jsonEncode({'error': 'invalid settings limits'}),
        }),
      );
      await request.response.close();
    });
    await expectLater(
      assistantAdminGlitch(
        RemoteUpscaleConfigGlitch(url: 'http://127.0.0.1:${server.port}'),
        '/api/settings',
        {'Concurrency': 0},
      ),
      throwsA(isA<HttpException>()),
    );
  });
}
