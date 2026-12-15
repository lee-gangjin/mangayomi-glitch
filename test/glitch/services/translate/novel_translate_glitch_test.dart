import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'serve_glitch.dart';

import 'package:html/parser.dart' as parser;
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/novel_translate_glitch.dart';

void main() {
  test('novel endpoint keeps HTML, images, links and escapes model output', () async {
    final seen = <String>[];
    final batches = <int>[];
    final keys = <String>[];
    final server = await serveGlitch((request) async {
      if (request.method == 'GET') {
        request.response.write(
          '{"ok":true,"translate_context_policies":["explicit_previous_v1"]}',
        );
        await request.response.close();
        return;
      }
      expect(request.uri.path, '/v1/translate/novel/chapter');
      expect(request.headers.value('authorization'), 'Bearer token');
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      expect(body['source'], 'ja');
      expect(body['target'], 'ko');
      expect(body['series'], 'src/name');
      expect(body['chapter'], 'Ch 1');
      final texts = (body['texts'] as List).cast<String>();
      seen.addAll(texts);
      batches.add(texts.length);
      request.response.write(
        jsonEncode({'texts': texts.map((t) => '<b>$t 번역</b>').toList()}),
      );
      await request.response.close();
    });
    const html =
        '<html><head><style>p{color:red}</style></head><body><h1>title</h1><p>first <em>second</em> third</p><img src="page.png"><a href="#note">link</a><p id="note">last</p></body></html>';
    final translated = await translateNovelHtmlGlitch(
      series: 'src/name',
      chapter: 'Ch 1',
      html,
      url: 'http://127.0.0.1:${server.port}',
      token: 'token',
      source: 'ja',
      target: 'ko',
      consistencySummary: true,
      onContext: keys.add,
      cancellation: GlitchRequestCancellation(),
    );
    expect(
      (await novelContextGlitch(
        null,
        'assistant',
        'ja',
        'ko',
        'http://127.0.0.1:${server.port}',
        'token',
        true,
      )).context,
      isNull,
    );
    expect(jsonDecode(keys.single), contains(false));
    expect(seen, ['title', 'first ', 'second', ' third', 'link', 'last']);
    expect(batches, [6]);
    final document = parser.parse(translated);
    expect(document.querySelector('img')!.attributes['src'], 'page.png');
    expect(document.querySelector('a')!.attributes['href'], '#note');
    expect(document.querySelector('em')!.text, '<b>second 번역</b>');
    expect(document.querySelectorAll('b'), isEmpty);
    expect(document.querySelector('style')!.text, 'p{color:red}');
  });

  test('long text is bounded without splitting surrogate pairs', () async {
    final seen = <String>[];
    final server = await serveGlitch((request) async {
      if (request.method == 'GET') {
        request.response.write(
          '{"ok":true,"translate_context_policies":["explicit_previous_v1"]}',
        );
        await request.response.close();
        return;
      }
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      final texts = (body['texts'] as List).cast<String>();
      expect(texts.length, equals(5));
      for (final text in texts) {
        expect(text.runes.length, lessThanOrEqualTo(1200));
        expect(text, isNot(contains('\uFFFD')));
      }
      seen.addAll(texts);
      request.response.write(jsonEncode({'texts': texts}));
      await request.response.close();
    });
    final original = '😀あ' * 3000;
    final translated = await translateNovelHtmlGlitch(
      '<p>$original</p>',
      url: 'http://127.0.0.1:${server.port}',
      token: '',
      source: 'ja',
      target: 'ko',
      cancellation: GlitchRequestCancellation(),
    );
    expect(seen.join(), original);
    expect(parser.parse(translated).querySelector('p')!.text, original);
  });

  test('cancel aborts active request and prevents remaining batches', () async {
    final entered = Completer<void>();
    var requests = 0;
    final server = await serveGlitch((request) async {
      if (request.method == 'GET') {
        request.response.write(
          '{"ok":true,"translate_context_policies":["explicit_previous_v1"]}',
        );
        await request.response.close();
        return;
      }
      await request.drain<void>();
      requests++;
      entered.complete();
    });
    final cancellation = GlitchRequestCancellation();
    final result = translateNovelHtmlGlitch(
      '<p>text</p>' * 10,
      url: 'http://127.0.0.1:${server.port}',
      token: '',
      source: 'ja',
      target: 'ko',
      cancellation: cancellation,
    );
    final check = expectLater(result, throwsA(isA<GlitchRequestCancelled>()));
    await entered.future;
    cancellation.cancel();
    await check;
    expect(requests, 1);
  });

  test('failure cannot publish a partially translated document', () async {
    var requests = 0;
    final server = await serveGlitch((request) async {
      if (request.method == 'GET') {
        request.response.write(
          '{"ok":true,"translate_context_policies":["explicit_previous_v1"]}',
        );
        await request.response.close();
        return;
      }
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      requests++;
      request.response.statusCode = 503;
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
      translateNovelHtmlGlitch(
        '<p>text</p>' * 10,
        url: 'http://127.0.0.1:${server.port}',
        token: '',
        source: 'ja',
        target: 'ko',
        cancellation: GlitchRequestCancellation(),
      ),
      throwsA(isA<HttpException>()),
    );
    expect(requests, 1);
  });

  test('same-language and image-only chapters need no request', () async {
    for (final (html, source) in [
      ('<p>text</p>', 'ko'),
      ('<img src="a">', 'ja'),
    ]) {
      expect(
        await translateNovelHtmlGlitch(
          html,
          url: 'invalid',
          token: '',
          source: source,
          target: 'ko',
          cancellation: GlitchRequestCancellation(),
        ),
        html,
      );
    }
  });
}
