import 'serve_glitch.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/translate/assistant_ocr_glitch.dart';

void main() {
  for (final entry in <String, dynamic>{
    'valid': [
      {
        'rect': [.1, .2, .3, .4],
        'text': 'hello',
      },
    ],
    'complex': [
      {
        'rect': [.1, .2, .3, .4],
        'text': 'hello',
        'plain': false,
      },
    ],
    'invalid background': [
      {
        'rect': [.1, .2, .3, .4],
        'text': 'hello',
        'plain': 'false',
      },
    ],
    'empty': [],
    'missing': null,
    'outside': [
      {
        'rect': [.9, .2, .3, .4],
        'text': 'hello',
      },
    ],
    'negative': [
      {
        'rect': [-.1, .2, .3, .4],
        'text': 'hello',
      },
    ],
    'wrong text': [
      {
        'rect': [.1, .2, .3, .4],
        'text': 123,
      },
    ],
  }.entries) {
    test('page response ${entry.key}', () async {
      final server = await serveGlitch((request) async {
        expect(request.uri.path, '/v1/ocr/page');
        expect(request.headers.value('authorization'), 'Bearer token');
        final body = jsonDecode(await utf8.decoder.bind(request).join());
        expect(base64Decode(body['image'] as String), [1, 2, 3]);
        expect(body['lang'], 'ja');
        request.response.write(jsonEncode({'blocks': entry.value}));
        await request.response.close();
      });
      final result = assistantRecognizePageGlitch(
        'http://127.0.0.1:${server.port}',
        'token',
        Uint8List.fromList([1, 2, 3]),
        lang: 'ja',
      );
      if (entry.key == 'valid' || entry.key == 'complex') {
        final block = (await result).blocks.single;
        expect(block.text, 'hello');
        expect(block.plain, entry.key == 'valid');
      } else if (entry.key == 'empty') {
        expect((await result).blocks, isEmpty);
      } else {
        await expectLater(result, throwsA(isA<HttpException>()));
      }
    });
  }
  test('page request carries target, series, chapter and page; cached blocks keep their translation', () async {
    final server = await serveGlitch((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      expect(body['target'], 'ko');
      expect(body['series'], 'src/name');
      expect((body['chapter'] as String).runes.length, 120);
      expect(body['page'], 4);
      request.response.write(
        jsonEncode({
          'page_hash': 'cd' * 32,
          'cached': true,
          'blocks': [
            {
              'rect': [.1, .2, .3, .4],
              'text': 'hello',
              'translation': '안녕',
            },
            {
              'rect': [.5, .2, .3, .4],
              'text': 'bye',
            },
          ],
        }),
      );
      await request.response.close();
    });
    final result = await assistantRecognizePageGlitch(
      'http://127.0.0.1:${server.port}',
      'token',
      Uint8List.fromList([1, 2, 3]),
      lang: 'ja',
      target: 'ko',
      series: 'src/name',
      chapter: '회' * 300,
      page: 4,
    );
    expect(result.pageHash, 'cd' * 32);
    expect(result.cached, isTrue);
    expect(result.blocks.map((b) => b.translation), ['안녕', null]);
  });
  test('old server requires upgrade, never silently falls back', () async {
    final server = await serveGlitch((request) async {
      await request.drain<void>();
      request.response.statusCode = 404;
      request.response.write('not found');
      await request.response.close();
    });
    await expectLater(
      assistantRecognizePageGlitch(
        'http://127.0.0.1:${server.port}',
        '',
        Uint8List(1),
        lang: 'ja',
      ),
      throwsA(
        isA<HttpException>().having(
          (e) => e.message,
          'code',
          'assistant_update_required',
        ),
      ),
    );
  });
}
