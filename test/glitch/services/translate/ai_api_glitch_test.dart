import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_diagnostic_glitch.dart';

import 'serve_glitch.dart';

void main() {
  test('Retry-After parses dates and keeps malformed header errors', () async {
    String? header;
    final server = await serveAiApiGlitch((request) async {
      await request.drain<void>();
      request.response.statusCode = 429;
      if (header != null) request.response.headers.set('retry-after', header);
      request.response.write('{}');
      await request.response.close();
    });
    for (final value in <String?>[
      ' 7 ',
      HttpDate.format(DateTime.now().add(const Duration(seconds: 60))),
      HttpDate.format(DateTime(2000)),
      null,
      'invalid',
    ]) {
      header = value;
      await expectLater(
        aiApiTranslateGlitch(
          aiApiCompatibleGlitch,
          ['x'],
          key: '',
          model: 'local',
          base: Uri.parse('http://127.0.0.1:${server.port}/v1/'),
          source: 'ja',
          target: 'ko',
          instructions: '',
          retryRateLimit: false,
        ),
        value == 'invalid'
            ? throwsA(
                isA<HttpException>().having(
                  (e) => e.message,
                  'code',
                  'ai_api_retry_after',
                ),
              )
            : throwsA(isA<AiApiRateLimitedGlitch>()),
      );
    }
  });

  late Map<String, Uri> previous;
  setUp(() => previous = {...aiApiEndpointsGlitch});
  tearDown(() => aiApiEndpointsGlitch = previous);

  Future<void> serve(
    String provider,
    Future<void> Function(HttpRequest request) handler,
  ) async {
    final server = await serveAiApiGlitch(handler);
    aiApiEndpointsGlitch[provider] = Uri.parse(
      'http://${server.address.host}:${server.port}/v1/',
    );
  }

  void reply(HttpRequest request, Object body, {int status = 200}) {
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body))
      ..close();
  }

  test(
    'anime settings preserve legacy fallback and explicit empty instructions',
    () {
      final legacy = AiApiSettingGlitch.fromJson({
        'manga_instructions': 'legacy',
      });
      expect(legacy.animeInstructions, isNull);
      expect(legacy.subtitleInstructions, 'legacy');
      expect(legacy.toJson(), isNot(contains('anime_instructions')));
      for (final text in ['', 'anime', 'a' * 16384]) {
        final stored = legacy.copyWith(animeInstructions: text).toJson();
        expect(validAiApiSettingGlitch(stored), isTrue);
        final read = AiApiSettingGlitch.fromJson(stored);
        expect(read.subtitleInstructions, text);
        expect(read.mangaInstructions, 'legacy');
        expect(
          read.copyWith(mangaInstructions: 'changed').subtitleInstructions,
          text,
        );
      }
      for (final value in [null, 42, 'a' * 16385]) {
        expect(
          validAiApiSettingGlitch({
            ...legacy.toJson(),
            'anime_instructions': value,
          }),
          isFalse,
        );
      }
    },
  );

  for (final provider in aiApiProvidersGlitch) {
    test(
      '$provider sends separate media instructions and validates subtitle IDs',
      () async {
        var instruction = '', kind = '', duplicate = false, calls = 0;
        await serve(provider, (request) async {
          if (request.method == 'GET') {
            reply(request, {}, status: 404);
            return;
          }
          calls++;
          final body =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          final messages =
              (body[provider == 'openai' ? 'input' : 'messages'] as List);
          final system =
              (provider == 'claude'
                      ? body['system']
                      : messages.first['content'])
                  as String;
          expect(system, contains('Translation instructions:\n$instruction'));
          expect(system, contains(kind));
          expect(system, contains('Return each input id exactly once'));
          for (final other in [
            'anime rule',
            'manga rule',
            'novel rule',
          ].where((s) => s != instruction)) {
            expect(system, isNot(contains(other)));
          }
          final content = jsonEncode({
            'segments': [
              {'id': 1, 'text': 'second'},
              {'id': duplicate ? 1 : 0, 'text': 'first'},
            ],
          });
          reply(request, switch (provider) {
            'openai' => {
              'status': 'completed',
              'output': [
                {
                  'type': 'message',
                  'content': [
                    {'type': 'output_text', 'text': content},
                  ],
                },
              ],
            },
            'claude' => {
              'stop_reason': 'end_turn',
              'content': [
                {'type': 'text', 'text': content},
              ],
            },
            _ => {
              'choices': [
                {
                  'finish_reason': 'stop',
                  'message': {'content': content},
                },
              ],
            },
          });
        });
        const setting = AiApiSettingGlitch(
          mangaInstructions: 'manga rule',
          novelInstructions: 'novel rule',
          animeInstructions: 'anime rule',
        );
        for (final (novel, subtitle, rule, subject) in [
          (false, true, setting.subtitleInstructions, 'video subtitles'),
          (false, false, setting.mangaInstructions, 'manga speech bubbles'),
          (true, false, setting.novelInstructions, 'a novel'),
        ]) {
          instruction = rule;
          kind = subject;
          Future<List<String>> translate() => aiApiTranslateGlitch(
            provider,
            ['one', 'two'],
            key: 'fixture',
            model: 'fixture',
            source: 'en',
            target: 'ko',
            instructions: rule,
            base: aiApiEndpointsGlitch[provider],
            novel: novel,
            subtitle: subtitle,
            retryRateLimit: false,
          );
          expect(await translate(), ['first', 'second']);
          if (subtitle) {
            duplicate = true;
            await expectLater(translate(), throwsA(isA<HttpException>()));
            duplicate = false;
          }
        }
        expect(calls, 4);
      },
    );
  }

  test('Gemini uses its own endpoint, schema, and redacted errors', () async {
    const setting = AiApiSettingGlitch(
      compatibleUrl: 'https://untrusted.invalid/',
    );
    expect(
      setting.endpoint('gemini').toString(),
      'https://generativelanguage.googleapis.com/v1beta/openai/',
    );
    final logs = <String>[];
    final log = aiApiLogGlitch;
    aiApiLogGlitch = logs.add;
    addTearDown(() => aiApiLogGlitch = log);
    var response = 'stop';
    final bodies = <dynamic>[];
    const key = 'fixture-gemini-secret';
    await serve('gemini', (request) async {
      expect(request.headers.value('authorization'), 'Bearer $key');
      if (request.method == 'GET') {
        expect(request.uri.path, '/v1/models');
        reply(request, {
          'data': [
            {'id': 'models/gemini-test'},
            {'id': 'gemini-test'},
            {'id': 'gemini-embedding-001'},
          ],
        });
        return;
      }
      expect(request.uri.path, '/v1/chat/completions');
      bodies.add(jsonDecode(await utf8.decoder.bind(request).join()));
      if (response == '429') {
        request.response.headers.set('retry-after', '7');
        return reply(request, {'error': key}, status: 429);
      }
      reply(request, {
        'choices': [
          {
            'finish_reason': response == 'duplicate' ? 'stop' : response,
            'message': {
              'content': jsonEncode({
                'segments': [
                  {'id': 1, 'text': 'two'},
                  {'id': response == 'duplicate' ? 1 : 0, 'text': 'one'},
                ],
              }),
            },
          },
        ],
      });
    });
    final other = setting.endpoint(aiApiCompatibleGlitch);
    expect(
      (await aiApiModelsGlitch('gemini', key, base: other)).single.id,
      'gemini-test',
    );
    Future<List<String>> translate() => aiApiTranslateGlitch(
      'gemini',
      ['first', 'second'],
      key: key,
      base: other,
      model: 'gemini-test',
      source: 'ja',
      target: 'en',
      instructions: 'private-instructions',
      subtitle: true,
      retryRateLimit: false,
    );
    expect(await translate(), ['one', 'two']);
    final format = bodies.single['response_format'];
    expect(format['type'], 'json_schema');
    final schema = format['json_schema']['schema'];
    expect(schema['required'], ['segments']);
    expect(schema['properties']['segments']['items']['required'], [
      'id',
      'text',
    ]);
    for (final (reason, message) in [
      ('duplicate', 'ai_api_bad_reply'),
      ('content_filter', 'ai_api_declined'),
      ('other', 'ai_api_incomplete'),
      ('429', 'ai_api_rate_limited'),
    ]) {
      response = reason;
      await expectLater(
        translate(),
        throwsA(
          isA<HttpException>().having((e) => e.message, 'error', message),
        ),
      );
    }
    expect(bodies, hasLength(5));
    expect(logs, hasLength(4));
    expect(logs.join(), isNot(contains(key)));
    expect(logs.join(), isNot(contains('private-instructions')));
  });

  for (final novel in [false, true]) {
    test(
      'JSON output contract preserves custom instructions and input (novel=$novel)',
      () {
        const instructions = 'Keep 「dialogue」 and names.\nUse a formal tone.';
        const source = 'A "quote", a \\ path\nand another line';
        final messages = aiApiMessagesGlitch(
          source: 'ja',
          target: 'ko',
          novel: novel,
          instructions: instructions,
          segments: [(id: 3, text: source)],
          previous: novel
              ? (source: 'earlier', target: 'translated earlier')
              : null,
        );
        expect(
          messages.system,
          contains('Translation instructions:\n$instructions'),
        );
        expect(messages.system, contains(novel ? 'one chapter' : 'one page'));
        expect(messages.system, contains('exactly one valid JSON object'));
        expect(
          messages.system,
          contains(
            r'escape double quotes as \", backslashes as \\, and line breaks as \n',
          ),
        );
        expect(messages.system, contains('Return each input id exactly once'));
        expect(messages.system, isNot(contains('Output only the translation')));
        final passage = messages.user.substring(messages.user.indexOf('{'));
        expect(jsonDecode(passage), {
          'segments': [
            {'id': 3, 'text': source},
          ],
        });
        if (novel) {
          expect(
            messages.user,
            startsWith(
              'Previous passage (already translated, for context only):\nearlier\n\nIts translation:\ntranslated earlier',
            ),
          );
        }
      },
    );
  }

  test('claude: one request per page, segments restored by id', () async {
    final bodies = <Map<String, dynamic>>[];
    final headers = <String, String?>{};
    await serve('claude', (request) async {
      headers['key'] = request.headers.value('x-api-key');
      headers['version'] = request.headers.value('anthropic-version');
      final body = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
      bodies.add(body);
      reply(request, {
        'stop_reason': 'end_turn',
        'content': [
          {
            'type': 'text',
            'text': '```json\n{"segments":[{"id":2,"text":"둘"},{"id":0,"text":"하나"}]}\n```',
          },
        ],
      });
    });
    final out = await aiApiTranslateGlitch(
      'claude',
      ['一', '', '二'],
      key: 'sk-test',
      model: 'claude-opus-5-5',
      source: 'ja',
      target: 'ko',
      instructions: 'Keep tone.',
    );
    expect(out, ['하나', '', '둘']);
    expect(bodies, hasLength(1));
    expect(headers['key'], 'sk-test');
    expect(headers['version'], '2026-10-21');
    expect(bodies.single['model'], 'claude-opus-5-5');
    expect(bodies.single['max_tokens'], aiApiDefaultOutputTokensGlitch);
    expect(bodies.single['system'], contains('manga speech bubbles'));
    expect(bodies.single['system'], contains('Keep tone.'));
    final user = (bodies.single['messages'] as List).single['content'];
    expect(jsonDecode(user as String)['segments'], [
      {'id': 0, 'text': '一'},
      {'id': 2, 'text': '二'},
    ]);
  });

  test('openai: responses API, retry once on 429 with Retry-After', () async {
    var calls = 0;
    final limits = <Object?>[];
    await serve('openai', (request) async {
      calls++;
      limits.add(
        jsonDecode(
          await utf8.decoder.bind(request).join(),
        )['max_output_tokens'],
      );
      if (calls == 1) {
        request.response.headers.set('retry-after', '1');
        reply(request, {'error': 'rate'}, status: 429);
        return;
      }
      reply(request, {
        'status': 'completed',
        'output': [
          {
            'type': 'message',
            'content': [
              {
                'type': 'output_text',
                'text': '{"segments":[{"id":0,"text":"hello"}]}',
              },
            ],
          },
        ],
      });
    });
    final out = await aiApiTranslateGlitch(
      'openai',
      ['こんにちは'],
      key: 'k',
      model: 'gpt-6.2-astra',
      source: 'ja',
      target: 'en',
      instructions: '',
      outputTokens: 4096,
    );
    expect(out, ['hello']);
    expect(calls, 2);
    expect(limits, [4096, 4096]);
  });

  test('truncated and rejected replies have settings-pointing messages', () {
    for (final ko in [false, true]) {
      final message = aiApiErrorTextGlitch(
        const AiApiOutputLimitGlitch(4096, summary: true),
        ko: ko,
      )!;
      expect(message, contains('4096'));
      expect(message, contains(ko ? '높이거나' : 'Raise'));
    }
    expect(
      aiApiErrorTextGlitch(
        const AiApiOutputLimitGlitch(4096, summary: true),
        ko: true,
      ),
      contains('출력 한도'),
    );
    expect(
      aiApiErrorTextGlitch(const HttpException('ai_api_http_400'), ko: false),
      contains('output limit'),
    );
    expect(
      aiApiErrorTextGlitch(const HttpException('ai_api_http_401'), ko: true),
      isNull,
    );
    expect(aiApiErrorTextGlitch(StateError('x'), ko: true), isNull);
  });

  test('refusals, missing segments and missing keys are errors', () async {
    await serve('claude', (request) async {
      await utf8.decoder.bind(request).join();
      reply(request, {
        'stop_reason': 'refusal',
        'content': [
          {'type': 'text', 'text': '{"segments":[]}'},
        ],
      });
    });
    await expectLater(
      aiApiTranslateGlitch(
        'claude',
        ['x'],
        key: 'k',
        model: 'm',
        source: 'ja',
        target: 'ko',
        instructions: '',
      ),
      throwsA(
        isA<HttpException>().having((e) => e.message, 'm', 'ai_api_declined'),
      ),
    );
    await serve('claude', (request) async {
      await utf8.decoder.bind(request).join();
      reply(request, {
        'stop_reason': 'end_turn',
        'content': [
          {'type': 'text', 'text': '{"segments":[{"id":0,"text":"a"}]}'},
        ],
      });
    });
    await expectLater(
      aiApiTranslateGlitch(
        'claude',
        ['x', 'y'],
        key: 'k',
        model: 'm',
        source: 'ja',
        target: 'ko',
        instructions: '',
      ),
      throwsA(
        isA<HttpException>().having((e) => e.message, 'm', 'ai_api_bad_reply'),
      ),
    );
    await expectLater(
      aiApiTranslateGlitch(
        'openai',
        ['x'],
        key: ' ',
        model: 'm',
        source: 'ja',
        target: 'ko',
        instructions: '',
      ),
      throwsA(
        isA<HttpException>().having(
          (e) => e.message,
          'm',
          'ai_api_key_missing',
        ),
      ),
    );
  });

  for (final oversized in [false, true]) {
    test(
      'novel previous context stays within UTF8 budget: oversized=$oversized',
      () async {
        final users = <String>[];
        await serve('openai', (request) async {
          final body = jsonDecode(
            await utf8.decoder.bind(request).join(),
          ) as Map<String, dynamic>;
          final user = (body['input'] as List).last['content'] as String;
          users.add(user);
          final text = user.substring(user.indexOf('{'));
          final ids = [
            for (final s in jsonDecode(text)['segments'] as List)
              s['id'] as int,
          ];
          reply(request, {
            'status': 'completed',
            'output': [
              {
                'type': 'message',
                'content': [
                  {
                    'type': 'output_text',
                    'text': jsonEncode({
                      'segments': [
                        for (final id in ids)
                          {
                            'id': id,
                            'text': oversized && id == 31
                                ? '한' * 11000
                                : 't$id',
                          },
                      ],
                    }),
                  },
                ],
              },
            ],
          });
        });
        final texts = List.generate(40, (i) => 'p$i');
        final out = await aiApiTranslateGlitch(
          'openai',
          texts,
          key: 'k',
          model: 'm',
          source: 'ja',
          target: 'ko',
          instructions: '',
          novel: true,
        );
        expect(out.length, 40);
        expect(out[0], 't0');
        expect(out[35], 't3');
        expect(users, hasLength(2));
        expect(users[1].contains('Previous passage'), !oversized);
        expect(users[1].contains('p31'), !oversized);
      },
    );
  }

  test('model lists follow pagination and filter retired models', () async {
    var page = 0;
    await serve('claude', (request) async {
      page++;
      expect(request.uri.queryParameters['limit'], '100');
      if (page == 1) {
        reply(request, {
          'data': [
            {'id': 'claude-opus-5-5', 'display_name': 'Opus 5.5'},
            {'id': 'old', 'lifecycle': 'retired'},
          ],
          'has_more': true,
          'last_id': 'old',
        });
      } else {
        expect(request.uri.queryParameters['after_id'], 'old');
        reply(request, {
          'data': [
            {'id': 'claude-sonnet-5-5'},
          ],
          'has_more': false,
        });
      }
    });
    final models = await aiApiModelsGlitch('claude', 'k');
    expect(models.map((m) => m.id), ['claude-opus-5-5', 'claude-sonnet-5-5']);
    expect(models.first.title, 'Opus 5.5');
  });

  test('settings never carry API keys and reject unknown providers', () {
    const setting = AiApiSettingGlitch(models: {'openai': 'gpt-6.2-sol'});
    expect(setting.toJson().keys, [
      'models',
      'manga_instructions',
      'novel_instructions',
    ]);
    expect(jsonEncode(setting.toJson()), isNot(contains('key')));
    expect(validAiApiSettingGlitch(setting.toJson()), isTrue);
    expect(
      validAiApiSettingGlitch({
        ...setting.toJson(),
        'models': {'openai': 'x', 'keys': 'y'},
      }),
      isFalse,
    );
    expect(validAiApiSettingGlitch({...setting.toJson(), 'key': 'z'}), isFalse);
    final parsed = AiApiSettingGlitch.fromJson({
      'models': {'claude': ' claude-haiku-5-5 ', 'other': 'x'},
    });
    expect(parsed.model('claude'), 'claude-haiku-5-5');
    expect(parsed.model('openai'), aiApiDefaultModelsGlitch['openai']!.first);
    expect(parsed.mangaInstructions, aiApiDefaultMangaInstructionsGlitch);
    expect(parsed.model(aiApiCompatibleGlitch), '');
    expect(parsed.compatibleUrl, '');
    expect(parsed.endpoint(aiApiCompatibleGlitch), isNull);
    expect(
      validAiApiSettingGlitch({...setting.toJson(), 'compatible_url': 7}),
      isFalse,
    );
    const compatible = AiApiSettingGlitch(
      models: {aiApiCompatibleGlitch: 'local'},
      compatibleUrl: 'http://host:1234/v1/',
    );
    expect(validAiApiSettingGlitch(compatible.toJson()), isTrue);
    expect(compatible.toJson().keys, contains('compatible_url'));
    expect(
      AiApiSettingGlitch.fromJson({'compatible_url': 'http://user:pw@host/v1'})
          .compatibleUrl,
      '',
    );
    expect(
      aiApiTranslateContextGlitch(compatible, aiApiCompatibleGlitch, 'i'),
      contains('http://host:1234/v1/'),
    );
    expect(
      aiApiTranslateContextGlitch(compatible, 'openai', 'i'),
      isNot(contains('host:1234')),
    );
    expect(setting.outputTokens, aiApiDefaultOutputTokensGlitch);
    final limited = setting.copyWith(outputTokens: 30000);
    expect(limited.toJson()['output_tokens'], 30000);
    expect(validAiApiSettingGlitch(limited.toJson()), isTrue);
    expect(AiApiSettingGlitch.fromJson(limited.toJson()).outputTokens, 30000);
    for (final bad in ['30000', 30000.0, 500, 1 << 20, null]) {
      expect(
        validAiApiSettingGlitch({...setting.toJson(), 'output_tokens': bad}),
        isFalse,
        reason: '$bad',
      );
      expect(
        AiApiSettingGlitch.fromJson({'output_tokens': bad}).outputTokens,
        aiApiDefaultOutputTokensGlitch,
      );
    }
    expect(
      aiApiTranslateContextGlitch(limited, 'openai', 'i'),
      aiApiTranslateContextGlitch(setting, 'openai', 'i'),
    );
  });

  test('compatible server addresses are normalized', () {
    for (final (input, expected) in [
      ('https://host', 'https://host/v1/'),
      ('https://host/', 'https://host/v1/'),
      ('host', 'https://host/v1/'),
      ('http://10.0.0.2:11434/v1', 'http://10.0.0.2:11434/v1/'),
      ('http://host:8080/v1/', 'http://host:8080/v1/'),
      ('https://host/v1/chat/completions', 'https://host/v1/'),
      ('https://host/api/v1/chat/completions/', 'https://host/api/v1/'),
      ('https://host/v1beta/openai/models', 'https://host/v1beta/openai/'),
      ('https://host/v1?x=1#f', 'https://host/v1/'),
    ]) {
      expect(aiApiCompatibleUrlGlitch(input)?.toString(), expected);
    }
    for (final input in ['', '  ', 'ftp://host/v1', 'https://u:p@host/v1']) {
      expect(aiApiCompatibleUrlGlitch(input), isNull);
    }
  });

  test('compatible: chat completions with minimal parameters, optional key, '
      'noisy replies', () async {
    final requests = <(String, String?, Map<String, dynamic>)>[];
    var reply = '';
    final server = await serveAiApiGlitch((request) async {
      requests.add((
        request.uri.path,
        request.headers.value(HttpHeaders.authorizationHeader),
        jsonDecode(await utf8.decoder.bind(request).join()),
      ));
      request.response
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'choices': [
              {
                'finish_reason': 'stop',
                'message': {
                  'role': 'assistant',
                  'reasoning_content': '{"segments":[]} wrong',
                  'content': reply,
                },
              },
            ],
          }),
        )
        ..close();
    });
    final base = aiApiCompatibleUrlGlitch(
      'http://${server.address.host}:${server.port}/chat/completions',
    );
    reply =
        '<think>Maybe {"segments":[{"id":0,"text":"x"}]}?</think>\n'
        '```json\n{"segments":[{"id":1,"text":"둘"},{"id":0,"text":"하나"}]}\n```';
    final out = await aiApiTranslateGlitch(
      aiApiCompatibleGlitch,
      ['一', '二'],
      key: '',
      model: 'local',
      base: base,
      source: 'ja',
      target: 'ko',
      instructions: '',
      outputTokens: 3000,
    );
    expect(out, ['하나', '둘']);
    final (path, auth, body) = requests.single;
    expect(path, '/v1/chat/completions');
    expect(auth, isNull);
    expect(body.keys.toSet(), {'model', 'messages', 'max_tokens'});
    expect(body['max_tokens'], 3000);
    expect(body['model'], 'local');
    expect((body['messages'] as List).map((m) => m['role']), [
      'system',
      'user',
    ]);
    reply = '{"segments":[{"id":0,"text":"a"}]}';
    await aiApiTranslateGlitch(
      aiApiCompatibleGlitch,
      ['x'],
      key: 'k',
      model: 'local',
      base: base,
      source: 'ja',
      target: 'ko',
      instructions: '',
    );
    expect(requests.last.$2, 'Bearer k');
    Matcher fails(String message) =>
        throwsA(isA<HttpException>().having((e) => e.message, 'm', message));
    await expectLater(
      aiApiTranslateGlitch(
        aiApiCompatibleGlitch,
        ['x'],
        key: '',
        model: 'local',
        source: 'ja',
        target: 'ko',
        instructions: '',
      ),
      fails('ai_api_url_missing'),
    );
    await expectLater(
      aiApiTranslateGlitch(
        aiApiCompatibleGlitch,
        ['x'],
        key: '',
        model: ' ',
        base: base,
        source: 'ja',
        target: 'ko',
        instructions: '',
      ),
      fails('ai_api_model_missing'),
    );
  });

  test('compatible: error statuses, finish reasons and timeouts', () async {
    var status = 200;
    var finish = 'stop';
    var hang = false;
    final server = await serveAiApiGlitch((request) async {
      await utf8.decoder.bind(request).join();
      if (hang) return;
      if (status == 429) request.response.headers.set('retry-after', '1');
      request.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'choices': [
              {
                'finish_reason': finish,
                'message': {'content': '{"segments":[{"id":0,"text":"a"}]}'},
              },
            ],
          }),
        )
        ..close();
    });
    final base = Uri.parse('http://${server.address.host}:${server.port}/v1/');
    Future<List<String>> run({Duration? timeout}) => aiApiTranslateGlitch(
      aiApiCompatibleGlitch,
      ['x'],
      key: '',
      model: 'local',
      base: base,
      source: 'ja',
      target: 'ko',
      instructions: '',
      timeout: timeout ?? const Duration(seconds: 30),
    );
    Matcher fails(String message) =>
        throwsA(isA<HttpException>().having((e) => e.message, 'm', message));
    for (final code in [401, 404, 500]) {
      status = code;
      await expectLater(run(), fails('ai_api_http_$code'));
    }
    status = 429;
    await expectLater(
      run(),
      throwsA(
        isA<AiApiRateLimitedGlitch>().having(
          (e) => e.retryAfter,
          'after',
          const Duration(seconds: 1),
        ),
      ),
    );
    status = 200;
    finish = 'length';
    await expectLater(run(), fails('ai_api_incomplete'));
    finish = 'content_filter';
    await expectLater(run(), fails('ai_api_declined'));
    hang = true;
    await expectLater(
      run(timeout: const Duration(milliseconds: 300)),
      fails('timeout'),
    );
  });

  test(
    'compatible: model list works without a key and reports failures',
    () async {
      var status = 200;
      String? auth;
      final server = await serveAiApiGlitch((request) async {
        auth = request.headers.value(HttpHeaders.authorizationHeader);
        expect(request.uri.path, '/v1/models');
        expect(request.uri.query, isEmpty);
        request.response
          ..statusCode = status
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'object': 'list',
              'data': [
                {'id': 'qwen3:8b', 'object': 'model', 'owned_by': 'library'},
                {'id': 'gemma3:4b', 'object': 'model'},
              ],
            }),
          )
          ..close();
      });
      final base = Uri.parse(
        'http://${server.address.host}:${server.port}/v1/',
      );
      final models = await aiApiModelsGlitch(
        aiApiCompatibleGlitch,
        '',
        base: base,
      );
      expect(models.map((m) => m.id), ['qwen3:8b', 'gemma3:4b']);
      expect(auth, isNull);
      status = 404;
      await expectLater(
        aiApiModelsGlitch(aiApiCompatibleGlitch, '', base: base),
        throwsA(
          isA<HttpException>().having((e) => e.message, 'm', 'ai_api_http_404'),
        ),
      );
      await expectLater(
        aiApiModelsGlitch(aiApiCompatibleGlitch, ''),
        throwsA(
          isA<HttpException>().having(
            (e) => e.message,
            'm',
            'ai_api_url_missing',
          ),
        ),
      );
    },
  );
}
