import 'package:mangayomi/glitch/services/translate/assistant_novel_job_glitch.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_context_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_context_glitch.dart';

import 'serve_glitch.dart';

void main() {
  const snapshot = {
    'character_profiles': 'Mina',
    'speech_style': 'polite',
    'past_story': 'arrived',
  };
  void reply(HttpRequest request, Object body, [int status = 200]) {
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body))
      ..close();
  }

  test('compatible requests use one plain source per HTTP, preserve instructions and do not probe JSON capability', () async {
    final bodies = <Map>[];
    final server = await serveAiApiGlitch((request) async {
      expect(request.uri.path, '/v1/chat/completions');
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      bodies.add(body);
      expect(body.containsKey('response_format'), false);
      final messages = body['messages'] as List;
      expect(
        messages.first['content'],
        contains('Keep MY custom instructions'),
      );
      expect(messages.first['content'], contains('only the translation'));
      expect(messages.first['content'], isNot(contains('"segments"')));
      expect(messages.first['content'], isNot(contains('Mina')));
      expect(messages.last['content'], contains('Mina'));
      reply(request, {
        'choices': [
          {
            'finish_reason': 'stop',
            'message': {'content': 'translated ${bodies.length}'},
          },
        ],
      });
    });
    final output = await aiApiTranslateGlitch(
      aiApiCompatibleGlitch,
      ['first "source"', 'second'],
      key: 'secret',
      model: 'local',
      source: 'ja',
      target: 'ko',
      instructions: 'Keep MY custom instructions',
      compatible: true,
      snapshot: snapshot,
      base: Uri.parse('http://127.0.0.1:${server.port}/v1/'),
    );
    expect(output, ['translated 1', 'translated 2']);
    expect(bodies, hasLength(2));
    expect(
      bodies.first['messages'].last['content'],
      endsWith('first "source"'),
    );
    expect(bodies.last['messages'].last['content'], endsWith('second'));
  });

  test('authenticated health gates exact snapshot contract and managed translation sends separate fields', () async {
    final calls = <String>[];
    final server = await serveGlitch((request) async {
      calls.add(request.uri.path);
      expect(request.headers.value('authorization'), 'Bearer token');
      if (request.uri.path == '/v1/health') {
        reply(request, {
          'ok': true,
          'translate_model': 'gemma4-e4b',
          'translate_context_policies': ['explicit_previous_v1'],
          'translate_context_snapshot_versions': [pageSnapshotVersionGlitch],
          'translate_context_summary': {
            'version': pageSnapshotVersionGlitch,
            'model': 'gemma4-e4b',
            'available': true,
          },
        });
        return;
      }
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      if (request.uri.path.endsWith('context-summary')) {
        expect(body['previous_snapshot'], snapshot);
        expect(body['pairs'], [
          {'text': 'old source', 'translation': 'old target'},
        ]);
        expect(body.containsKey('series'), false);
        reply(request, {
          'model': 'gemma4-e4b',
          'snapshot': snapshot,
          'elapsed_ms': 1,
        });
      } else {
        expect(body['context_policy'], 'explicit_previous_v1');
        expect(body['context_snapshot'], snapshot);
        expect(body['previous'], {
          'text': 'old source',
          'translation': 'old target',
        });
        expect(body['texts'], hasLength(1));
        reply(request, {
          'texts': ['translated'],
          'model': 'gemma4-e4b',
        });
      }
    });
    final url = 'http://127.0.0.1:${server.port}';
    final health = await assistantContextHealthGlitch(url, 'token');
    expect(assistantSummaryModelGlitch(health), 'gemma4-e4b');
    expect(
      assistantSummaryModelGlitch({
        ...health,
        'translate_context_snapshot_versions': [],
      }),
      isNull,
    );
    expect(
      assistantSummaryModelGlitch({...health, 'translate_model': 'other'}),
      isNull,
    );
    expect(assistantSummaryModelGlitch({}), isNull);
    expect(
      await assistantPageSummaryGlitch(
        url,
        'token',
        model: 'gemma4-e4b',
        source: 'ja',
        target: 'ko',
        previous: snapshot,
        pairs: [
          {'text': 'old source', 'translation': 'old target'},
        ],
      ),
      snapshot,
    );
    expect(
      await assistantTranslateMangaGlitch(
        url,
        'token',
        ['a', 'b'],
        source: 'ja',
        target: 'ko',
        compatible: true,
        explicitContext: true,
        snapshot: snapshot,
        previous: (source: 'old source', target: 'old target'),
        expectedModel: 'gemma4-e4b',
      ),
      ['translated', 'translated'],
    );
    expect(calls, [
      '/v1/health',
      '/v1/translate/context-summary',
      '/v1/translate/manga',
      '/v1/translate/manga',
    ]);
  });

  test('managed model mismatch never returns a snapshot', () async {
    final server = await serveGlitch((request) async {
      await request.drain<void>();
      reply(request, {'model': 'changed', 'snapshot': snapshot});
    });
    await expectLater(
      assistantPageSummaryGlitch(
        'http://127.0.0.1:${server.port}',
        '',
        model: 'gemma4-e4b',
        source: 'ja',
        target: 'ko',
        pairs: [
          {'text': 'a', 'translation': 'b'},
        ],
      ),
      throwsA(isA<HttpException>()),
    );
  });

  test('UTF8 and serialized body budgets reject before HTTP without truncating evidence', () async {
    var requests = 0;
    final server = await serveGlitch((request) async {
      requests++;
      await request.drain<void>();
      reply(request, {'model': 'gemma4-e4b', 'snapshot': snapshot});
    });
    Future<Map<String, String>> run(List<Map<String, String>> pairs) =>
        assistantPageSummaryGlitch(
          'http://127.0.0.1:${server.port}',
          '',
          model: 'gemma4-e4b',
          source: 'ja',
          target: 'ko',
          pairs: pairs,
        );
    expect(
      await run([
        {'text': 'a' * 32767, 'translation': 'b'},
      ]),
      snapshot,
    );
    await expectLater(
      run([
        {'text': 'a' * 32768, 'translation': 'b'},
      ]),
      throwsFormatException,
    );
    await expectLater(
      run([
        {'text': '한' * 10923, 'translation': 'b'},
      ]),
      throwsFormatException,
    );
    await expectLater(
      run([
        {'text': '\u0000' * 12000, 'translation': 'b'},
      ]),
      throwsA(isA<HttpException>()),
    );
    await expectLater(
      run([
        {'text': '', 'translation': 'b'},
      ]),
      throwsFormatException,
    );
    expect(requests, 1);
  });
  test('replays actual E4B novel and job output contracts, rejection and model change', () async {
    final fixture = jsonDecode(
      await File(
        'test/glitch/services/translate/fixtures/assistant_context_output_glitch.json',
      ).readAsString(),
    ) as Map;
    final input = fixture['request'] as Map;
    final texts = (input['texts'] as List).cast<String>();
    var mode = 'success';
    final requests = <Map>[];
    final server = await serveGlitch((request) async {
      if (request.method == 'DELETE') {
        reply(request, {});
        return;
      }
      if (request.method == 'PUT') {
        requests.add(
          jsonDecode(await utf8.decoder.bind(request).join()) as Map,
        );
        reply(request, {'state': 'complete'});
        return;
      }
      if (request.method == 'POST') {
        requests.add(
          jsonDecode(await utf8.decoder.bind(request).join()) as Map,
        );
      }
      if (mode == 'reject') {
        reply(request, fixture['rejected'], 502);
        return;
      }
      final body = Map<String, dynamic>.from(fixture['response'] as Map);
      if (mode == 'changed') body['model'] = 'other-model';
      if (mode == 'invalid-summary') {
        body['context_snapshot'] = {'past_story': 'incomplete'};
      }
      reply(request, body);
    });
    final url = 'http://127.0.0.1:${server.port}';
    for (final job in [false, true]) {
      for (mode in ['success', 'reject', 'changed', 'invalid-summary']) {
        Map<String, String>? captured;
        final call = job
            ? assistantNovelJobGlitch(
                url,
                'token',
                texts,
                source: 'ja',
                target: 'ko',
                identity: 'chapter',
                explicitContext: true,
                expectedModel: input['model'] as String,
                snapshot: Map<String, String>.from(
                  input['context_snapshot'] as Map,
                ),
                onSnapshot: (value) => captured = value,
              )
            : assistantTranslateNovelGlitch(
                url,
                'token',
                texts,
                source: 'ja',
                target: 'ko',
                explicitContext: true,
                expectedModel: input['model'] as String,
                snapshot: Map<String, String>.from(
                  input['context_snapshot'] as Map,
                ),
                onSnapshot: (value) => captured = value,
              );
        if (mode == 'reject' || mode == 'changed') {
          await expectLater(
            call,
            throwsA(
              isA<HttpException>().having(
                (e) => e.message,
                'code',
                mode == 'reject' ? 'invalid_context_output' : 'model_changed',
              ),
            ),
          );
          expect(captured, isNull);
        } else {
          expect(await call, fixture['response']['texts']);
          expect(
            captured,
            mode == 'success'
                ? fixture['response']['context_snapshot']
                : isNull,
          );
        }
        expect(requests.last['context_policy'], 'explicit_previous_v1');
        expect(requests.last['context_output'], 'snapshot_v1');
        expect(requests.last['model'], input['model']);
        expect(requests.last['context_snapshot'], input['context_snapshot']);
        expect(requests.last['texts'], texts);
      }
    }
    expect(
      assistantContextOutputFitsGlitch(List.filled(65, 'x'), null, null),
      false,
    );
    expect(assistantContextOutputFitsGlitch(['한' * 10923], null, null), false);
    expect(assistantContextOutputFitsGlitch(['x' * 32768], null, null), true);
    expect(
      assistantContextOutputFitsGlitch(['\u0000' * 12000], null, null),
      false,
    );
  });
}
