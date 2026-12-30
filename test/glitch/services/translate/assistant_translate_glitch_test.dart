import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'serve_glitch.dart';

import 'package:mangayomi/utils/extension_request.dart';
import 'package:mangayomi/glitch/services/translate/assistant_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';

void main() {
  Future<HttpServer> serve(
    int status,
    Object body, {
    void Function(Map<String, dynamic>)? onBody,
  }) async {
    final server = await serveGlitch((request) async {
      expect(request.uri.path, '/v1/translate/manga');
      expect(request.headers.value('authorization'), 'Bearer token');
      final json = jsonDecode(await utf8.decoder.bind(request).join());
      expect((json as Map<String, dynamic>).containsKey('previous'), isFalse);
      onBody?.call(json);
      request.response.statusCode = status;
      request.response.write(jsonEncode(body));
      await request.response.close();
    });
    return server;
  }

  test(
    'sends texts with the series key and returns the translations',
    () async {
      Map<String, dynamic>? seen;
      final server = await serve(200, {
        'texts': ['안녕', '가자'],
      }, onBody: (b) => seen = b);
      final out = await assistantTranslateMangaGlitch(
        'http://127.0.0.1:${server.port}',
        'token',
        ['こんにちは', '行こう'],
        source: 'ja',
        target: 'ko',
        series: 'src/${'작' * 300}',
      );
      expect(out, ['안녕', '가자']);
      expect(seen!['source'], 'ja');
      expect(seen!['target'], 'ko');
      expect((seen!['series'] as String).runes.length, 120);
    },
  );

  test(
    'manga sends chapter, page, page hash and block geometry once',
    () async {
      final bodies = <Map<String, dynamic>>[];
      final server = await serveGlitch((request) async {
        final body = jsonDecode(
          await utf8.decoder.bind(request).join(),
        ) as Map<String, dynamic>;
        bodies.add(body);
        request.response.write(jsonEncode({'texts': body['texts']}));
        await request.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}';
      final blocks = [
        const TextBlockGlitch(Rect.fromLTWH(.1, .2, .3, .4), 'a', true),
        const TextBlockGlitch(
          Rect.fromLTWH(.5, .2, .3, .4),
          'b',
          false,
          plain: false,
        ),
      ];
      await assistantTranslateMangaGlitch(
        url,
        '',
        ['a', 'b'],
        source: 'ja',
        target: 'ko',
        series: 'src/name',
        chapter: 'Ch 1',
        page: 2,
        pageHash: 'ef' * 32,
        blocks: blocks,
      );
      expect(bodies.single['chapter'], 'Ch 1');
      expect(bodies.single['page'], 2);
      expect(bodies.single['page_hash'], 'ef' * 32);
      expect(bodies.single['blocks'], [
        {
          'rect': [.1, .2, .3, .4],
          'plain': true,
        },
        {
          'rect': [.5, .2, .3, .4],
          'plain': false,
        },
      ]);
      bodies.clear();
      await assistantTranslateMangaGlitch(
        url,
        '',
        List.filled(70, 'x'),
        source: 'ja',
        target: 'ko',
        series: 'src/name',
        pageHash: 'ef' * 32,
        blocks: List.filled(
          70,
          const TextBlockGlitch(Rect.fromLTWH(0, 0, .1, .1), 'x', false),
        ),
      );
      expect(bodies, hasLength(2));
      for (final body in bodies) {
        expect(body.containsKey('page_hash'), isFalse);
        expect(body.containsKey('blocks'), isFalse);
        expect(body.containsKey('chapter'), isFalse);
      }
      bodies.clear();
      await assistantTranslateNovelGlitch(
        url,
        '',
        ['one'],
        source: 'ja',
        target: 'ko',
        series: 'src/name',
        chapter: 'Ch 2',
      );
      expect(bodies.single['series'], 'src/name');
      expect(bodies.single['chapter'], 'Ch 2');
      expect(bodies.single.containsKey('page_hash'), isFalse);
    },
  );

  test(
    'novel sends the whole chapter once without cross-request context',
    () async {
      final requests = <Map<String, dynamic>>[];
      final server = await serveGlitch((request) async {
        expect(request.uri.path, '/v1/translate/novel/chapter');
        final body = jsonDecode(
          await utf8.decoder.bind(request).join(),
        ) as Map<String, dynamic>;
        requests.add(body);
        final batch = (body['texts'] as List).cast<String>();
        request.response.write(
          jsonEncode({
            'texts': batch
                .map((text) => text.trim().isEmpty ? '' : '번역:$text')
                .toList(),
          }),
        );
        await request.response.close();
      });
      final texts = ['一', '二', 'ユウマ「待て……！」', ' ', '五'];
      for (var run = 0; run < 2; run++) {
        final output = await assistantTranslateNovelGlitch(
          'http://127.0.0.1:${server.port}',
          '',
          texts,
          source: 'ja',
          target: 'ko',
        );
        expect(output, ['번역:一', '번역:二', '번역:ユウマ「待て……！」', '', '번역:五']);
        expect(requests.length, run + 1);
        expect(requests[run]['texts'], texts);
        expect(requests[run].containsKey('previous'), isFalse);
      }
    },
  );

  test('novel sends more than 64 segments in one request', () async {
    var requests = 0;
    final server = await serveGlitch((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      requests++;
      expect(body.containsKey('previous'), isFalse);
      request.response.write(
        jsonEncode({
          'texts': List.filled((body['texts'] as List).length, '가' * 12000),
        }),
      );
      await request.response.close();
    });
    await assistantTranslateNovelGlitch(
      'http://127.0.0.1:${server.port}',
      '',
      List.filled(130, 'text'),
      source: 'ja',
      target: 'ko',
    );
    expect(requests, 1);
  });

  for (final texts in [
    List.generate(130, (i) => 'text $i'),
    List.filled(10, '가' * 16384),
  ]) {
    test('batches ${texts.length} texts by count and UTF-8 size', () async {
      final batches = <int>[];
      final server = await serveGlitch((request) async {
        final body = jsonDecode(await utf8.decoder.bind(request).join());
        final batch = (body['texts'] as List).cast<String>();
        expect(batch.length, inInclusiveRange(1, 64));
        expect(
          batch.fold<int>(0, (n, text) => n + utf8.encode(text).length),
          lessThanOrEqualTo(256 * 1024),
        );
        expect(body['series'], 'series');
        batches.add(batch.length);
        request.response.write(jsonEncode({'texts': batch}));
        await request.response.close();
      });
      final out = await assistantTranslateMangaGlitch(
        'http://127.0.0.1:${server.port}',
        '',
        texts,
        source: 'ja',
        target: 'ko',
        series: 'series',
      );
      expect(out, texts);
      expect(batches, texts.length == 130 ? [64, 64, 2] : [5, 5]);
    });
  }
  test('cancellation stops remaining translation batches', () async {
    final entered = Completer<void>();
    var requests = 0;
    final server = await serveGlitch((request) async {
      await request.drain<void>();
      requests++;
      if (!entered.isCompleted) entered.complete();
    });
    final cancel = GlitchRequestCancellation();
    final result = assistantTranslateMangaGlitch(
      'http://127.0.0.1:${server.port}',
      '',
      List.filled(130, 'text'),
      source: 'ja',
      target: 'ko',
      cancellation: cancel,
    );
    final check = expectLater(result, throwsA(isA<GlitchRequestCancelled>()));
    await entered.future;
    cancel.cancel();
    await check;
    expect(requests, 1);
  });

  test('failed later batch never returns partial translations', () async {
    var requests = 0;
    final server = await serveGlitch((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      requests++;
      request.response.statusCode = requests == 1 ? 200 : 503;
      request.response.write(
        jsonEncode(
          requests == 1
              ? {'texts': body['texts']}
              : {
                  'error': {'code': 'unavailable'},
                },
        ),
      );
      await request.response.close();
    });
    await expectLater(
      assistantTranslateMangaGlitch(
        'http://127.0.0.1:${server.port}',
        '',
        List.filled(130, 'text'),
        source: 'ja',
        target: 'ko',
      ),
      throwsA(
        isA<HttpException>().having((e) => e.message, 'code', 'unavailable'),
      ),
    );
    expect(requests, 2);
  });

  for (final (status, body, code) in [
    (404, {}, 'assistant_update_required'),
    (
      503,
      {
        'error': {'code': 'unavailable'},
      },
      'unavailable',
    ),
    (
      200,
      {
        'texts': ['only one'],
      },
      'bad_response',
    ),
    (
      200,
      {
        'texts': ['a', 7],
      },
      'bad_response',
    ),
  ]) {
    test('status $status with $body reports $code', () async {
      final server = await serve(status, body);
      await expectLater(
        assistantTranslateMangaGlitch(
          'http://127.0.0.1:${server.port}',
          'token',
          ['a', 'b'],
          source: 'ja',
          target: 'ko',
        ),
        throwsA(isA<HttpException>().having((e) => e.message, 'code', code)),
      );
    });
  }
}
