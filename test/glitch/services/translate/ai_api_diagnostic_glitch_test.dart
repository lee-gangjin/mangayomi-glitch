import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/translate/ai_api_diagnostic_glitch.dart';
import 'package:mangayomi/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/services/crash_report.dart';

import 'serve_glitch.dart';

void main() {
  const secret = 'PRIVATE_CANARY_token_prompt_body_url';
  const responseId = '12345678-1234-4123-8123-123456789abc';
  final logs = <String>[];
  final originalLog = aiApiLogGlitch;
  setUp(() {
    logs.clear();
    aiApiLogGlitch = logs.add;
  });
  tearDown(() => aiApiLogGlitch = originalLog);
  Map<String, dynamic> diagnostic() => jsonDecode(logs.single.substring(9));
  Future<List<String>> translate(Uri base) => aiApiTranslateGlitch(
    aiApiCompatibleGlitch,
    [secret],
    key: secret,
    model: secret,
    source: 'ja',
    target: 'ko',
    instructions: secret,
    base: base,
  );
  Object reply(Object content) => {
    'choices': [
      {
        'finish_reason': 'stop',
        'message': {'content': content},
      },
    ],
  };
  test(
    'bounded bodies do not split surrogate pairs or hide malformed UTF8',
    () {
      final value = AiApiDiagnosticGlitch(null)
        ..requestBody = '${'x' * 4095}😀'
        ..content = 'x' * 4096;
      value.responseBytes.add([0xff]);
      value.fail('decode', 'invalid_json_or_utf8');
      final data = diagnostic();
      expect((data['request_body'] as String).length, 4095);
      expect(data['request_body_chars'], 4097);
      expect(data['request_body_truncated'], true);
      expect(data['content_truncated'], false);
      expect(data['response_body_utf8_replaced'], true);
      expect(data['response_body_complete'], false);
    },
  );
  test(
    'oversized responses retain a bounded prefix and the original error',
    () async {
      final server = await serveAiApiGlitch((request) async {
        await request.drain<void>();
        request.response.write('x' * ((4 << 20) + 1));
        await request.response.close();
      });
      await expectLater(
        translate(Uri.parse('http://127.0.0.1:${server.port}/')),
        throwsA(
          isA<HttpException>().having(
            (e) => e.message,
            'error',
            'ai_api_bad_reply',
          ),
        ),
      );
      final data = diagnostic();
      expect(data['kind'], 'too_large');
      expect(data['response_body_complete'], false);
      expect(data['response_body_captured_bytes'], 4 << 20);
      expect(data['response_body_truncated'], true);
      expect(data['response_body'], 'x' * 4096);
    },
  );
  for (final content in [
    '{"segments":[{"id":0,"text":"<think>keep</think>"}]}',
    '{"segments":[{"id":0,"text":"<think>keep</think>"}],"extra":"end"}',
    '{"segments":[{"id":0,"text":"<think>"}],"</think>":0}',
  ]) {
    test('preserves think tags inside valid JSON $content', () async {
      final server = await serveAiApiGlitch((request) async {
        await request.drain<void>();
        request.response.write(jsonEncode(reply(content)));
        await request.response.close();
      });
      expect(await translate(Uri.parse('http://127.0.0.1:${server.port}/')), [
        jsonDecode(content)['segments'][0]['text'],
      ]);
      expect(logs, isEmpty);
    });
  }
  for (final (content, kind) in <(String, String?)>[
    ('```json\n{"segments":[{"id":0,"text":"$secret"}]}\n```', null),
    ('{"segments":[{"id":0,"text":"$secret",}]}', 'unexpected_character'),
    ('{"segments":[{"id":0,"text":"synthetic""}]}', 'unexpected_character'),
    (
      '```json\n{"segments":[{"id":0,"text":"$secret\nnext"}]}\n```',
      'control_character',
    ),
    (
      '{"segments":[{"id":0,"text":"$secret "quote""}]}',
      'unexpected_character',
    ),
    ('{"segments":[{"id":0,"text":"$secret\\q"}]}', 'invalid_escape'),
    ('{"segments":[{"id":0,"text":"$secret"}', 'unexpected_end'),
    ('{"segments":[{"id":1e,"text":"$secret"}]}', 'invalid_number'),
  ]) {
    test(
      'JSON structure metadata $kind is safe and does not repair text',
      () async {
        final server = await serveAiApiGlitch((request) async {
          await request.drain<void>();
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(reply(content)));
          await request.response.close();
        });
        final result = translate(Uri.parse('http://127.0.0.1:${server.port}/'));
        if (kind == null) {
          expect(await result, [secret]);
          expect(logs, isEmpty);
          return;
        }
        await expectLater(
          result,
          throwsA(
            isA<HttpException>().having(
              (e) => e.message,
              'message',
              'ai_api_bad_reply',
            ),
          ),
        );
        final data = diagnostic();
        final length = content.lastIndexOf('}') - content.indexOf('{') + 1;
        expect(data['stage'], 'segments');
        expect(data['kind'], 'invalid_json');
        expect(data['json_error'], kind);
        expect(data['json_offset'], inInclusiveRange(0, length));
        expect(data['json_chars'], length);
        expect(data['content_chars'], content.length);
        expect(data['has_code_fence'], content.startsWith('```'));
        expect(data['http_status'], 200);
        expect(data['finish_reason'], 'stop');
        expect(logs.single, isNot(contains(secret)));
      },
    );
  }
  test('unknown parser messages and invalid offsets are never logged', () {
    final value = AiApiDiagnosticGlitch(null)..jsonChars = 1;
    expect(
      () => value.invalidJson(const FormatException(secret, secret, 99)),
      throwsA(isA<HttpException>()),
    );
    expect(diagnostic()['json_error'], 'other');
    expect(diagnostic().containsKey('json_offset'), isFalse);
    expect(logs.single, isNot(contains(secret)));
  });
  test('failed wire bodies, content and offset survive disk storage', () async {
    final directory = await Directory.systemTemp.createTemp('ai-body-');
    addTearDown(() async {
      CrashReports.resetForTest();
      await directory.delete(recursive: true);
    });
    CrashReports.resetForTest();
    await CrashReports.init(directory);
    aiApiLogGlitch = originalLog;
    const content =
        '<think>reasoning</think>\n```json\n{"segments":[{"id":0,"text":"번역",}]}\n```';
    final response = jsonEncode(reply(content));
    late String sent, id;
    final server = await serveAiApiGlitch((request) async {
      sent = await utf8.decoder.bind(request).join();
      id = request.headers.value('x-request-id')!;
      expect(request.headers.value('authorization'), 'Bearer $secret');
      request.response.headers.set('x-request-id', id);
      request.response.write(response);
      await request.response.close();
    });
    await expectLater(
      aiApiTranslateGlitch(
        aiApiCompatibleGlitch,
        ['原文'],
        key: secret,
        model: 'test-model',
        source: 'ja',
        target: 'ko',
        instructions: 'Keep tone.',
        base: Uri.parse('http://127.0.0.1:${server.port}/'),
      ),
      throwsA(
        isA<HttpException>().having(
          (e) => e.message,
          'error',
          'ai_api_bad_reply',
        ),
      ),
    );
    final disk = jsonDecode(
      await File('${directory.path}/crash_reports.json').readAsString(),
    );
    final data = jsonDecode(
      (disk['reports'].last['error'] as String).substring(9),
    );
    expect(data['request_id'], id);
    expect(data['response_id'], id);
    expect(data['request_body'], sent);
    expect(data['response_body'], response);
    expect(data['response_body_complete'], true);
    expect(data['content'], content);
    expect(data['json'], '{"segments":[{"id":0,"text":"번역",}]}');
    expect((data['json'] as String)[data['json_offset'] as int], '}');
    expect(data['request_body_truncated'], false);
    expect(data['response_body_truncated'], false);
    expect(jsonEncode(data), isNot(contains(secret)));
  });
  test(
    'body limits and redaction preserve UTF16 positions and retention',
    () async {
      final directory = await Directory.systemTemp.createTemp('ai-bounds-');
      addTearDown(() async {
        CrashReports.resetForTest();
        await directory.delete(recursive: true);
      });
      CrashReports.resetForTest();
      await CrashReports.init(directory);
      aiApiLogGlitch = originalLog;
      final raw =
          'Authorization: Bearer credential-canary\n'
          '{"api_key":"key-canary","password":"password-canary with spaces"}\n'
          'https://user:pass@host/path?token=url-canary\n'
          '$secret\n${'한' * 5000}';
      for (var i = 0; i < 12; i++) {
        final value = AiApiDiagnosticGlitch(null)
          ..credential = secret
          ..requestBody = raw
          ..content = raw
          ..json = raw;
        value.responseBytes.add(utf8.encode(raw));
        value.fail('segments', 'invalid_json');
      }
      final disk = await File('${directory.path}/crash_reports.json')
          .readAsString();
      final reports = jsonDecode(disk)['reports'] as List;
      expect(reports, hasLength(10));
      for (final canary in [
        secret,
        'credential-canary',
        'key-canary',
        'password-canary',
        'url-canary',
        'user:pass',
      ]) {
        expect(disk, isNot(contains(canary)));
      }
      final data = jsonDecode((reports.last['error'] as String).substring(9));
      for (final name in ['request_body', 'response_body', 'content', 'json']) {
        expect(data['${name}_chars'], raw.length);
        expect(data['${name}_truncated'], true);
        expect(data['${name}_redacted'], true);
        expect((data[name] as String).length, 4096);
        expect((data[name] as String).indexOf('한'), raw.indexOf('한'));
      }
    },
  );
  test(
    'diagnostic write failures cannot replace the translation error',
    () async {
      aiApiLogGlitch = (_) => throw const FileSystemException('write failed');
      final server = await serveAiApiGlitch((request) async {
        await request.drain<void>();
        request.response.write(jsonEncode(reply('{broken}')));
        await request.response.close();
      });
      await expectLater(
        translate(Uri.parse('http://127.0.0.1:${server.port}/')),
        throwsA(
          isA<HttpException>().having(
            (e) => e.message,
            'original error',
            'ai_api_bad_reply',
          ),
        ),
      );
    },
  );
  test('failure metadata reaches the existing error report store', () async {
    aiApiLogGlitch = originalLog;
    final server = await serveAiApiGlitch((request) async {
      await request.drain<void>();
      request.response.headers.set('x-request-id', responseId);
      request.response.write(jsonEncode(reply('```json\n{$secret}\n```')));
      await request.response.close();
    });
    await expectLater(
      translate(Uri.parse('http://127.0.0.1:${server.port}/')),
      throwsA(isA<HttpException>()),
    );
    final report = CrashReports.reports.lastWhere((v) => v.source == 'ai_api');
    expect(report.error, contains(responseId));
    expect(report.error, contains('invalid_json'));
    expect(report.error, contains('"json_error":"unexpected_character"'));
    expect(report.error, contains('"json_offset":1'));
    expect(report.error, contains('"has_code_fence":true'));
    expect(report.error, isNot(contains(secret)));
  });
  for (final (body, kind) in <(String, String)>[
    ('', 'empty_body'),
    (secret, 'invalid_json_or_utf8'),
    ('[]', 'schema'),
    (jsonEncode(reply('')), 'empty_content'),
    (jsonEncode(reply(secret)), 'missing_json'),
    (jsonEncode(reply('{$secret}')), 'invalid_json'),
    (jsonEncode(reply('{"private":"$secret"}')), 'schema'),
    (
      jsonEncode(reply('{"segments":[{"id":9,"text":"$secret"}]}')),
      'invalid_entry',
    ),
    (jsonEncode(reply('{"segments":[]}')), 'missing_entry'),
    (
      jsonEncode(
        reply('{"segments":[{"id":0,"text":"a"},{"id":0,"text":"b"}]}'),
      ),
      'invalid_entry',
    ),
  ]) {
    test('classifies $kind without logging content', () async {
      late String requestId;
      final server = await serveAiApiGlitch((request) async {
        await request.drain<void>();
        requestId = request.headers.value('x-request-id')!;
        request.response.headers
          ..set('x-request-id', responseId)
          ..set('content-type', 'application/json; private=$secret');
        request.response.write(body);
        await request.response.close();
      });
      await expectLater(
        translate(Uri.parse('http://127.0.0.1:${server.port}/$secret/')),
        throwsA(
          isA<HttpException>().having(
            (e) => e.message,
            'message',
            'ai_api_bad_reply',
          ),
        ),
      );
      final data = diagnostic();
      expect(data['kind'], kind);
      expect(data['request_id'], requestId);
      expect(data['response_id'], responseId);
      expect(data['http_status'], 200);
      expect(data['bytes'], utf8.encode(body).length);
      expect(data['content_type'], 'application/json');
      expect(logs.single, isNot(contains(secret)));
      expect(logs.single, isNot(contains('127.0.0.1')));
    });
  }
  for (final ids in [
    <String>[],
    [secret],
    [responseId, responseId],
  ]) {
    test('ignores missing malicious or duplicate response IDs $ids', () async {
      final server = await serveAiApiGlitch((request) async {
        await request.drain<void>();
        for (final id in ids) {
          request.response.headers.add('x-request-id', id);
        }
        request.response.write('{}');
        await request.response.close();
      });
      await expectLater(
        translate(Uri.parse('http://127.0.0.1:${server.port}/')),
        throwsA(isA<HttpException>()),
      );
      expect(diagnostic().containsKey('response_id'), isFalse);
      expect(logs.single, isNot(contains(secret)));
    });
  }
  test('retry IDs are unique UUID v4 and success stays quiet', () async {
    final ids = <String>[];
    final server = await serveAiApiGlitch((request) async {
      await request.drain<void>();
      ids.add(request.headers.value('x-request-id')!);
      if (ids.length == 1) {
        request.response.statusCode = 429;
        request.response.headers.set('retry-after', '0');
        request.response.write('{}');
      } else {
        request.response.write(
          jsonEncode(reply('{"segments":[{"id":0,"text":"$secret"}]}')),
        );
      }
      await request.response.close();
    });
    final base = Uri.parse('http://127.0.0.1:${server.port}/');
    expect(await translate(base), [secret]);
    expect(ids.toSet(), hasLength(2));
    for (final id in ids) {
      expect(
        id,
        matches(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      );
    }
    expect(diagnostic()['request_id'], ids.first);
    expect(diagnostic()['http_status'], 429);
    logs.clear();
    expect(await translate(base), [secret]);
    expect(logs, isEmpty);
  });
  test('malicious retry headers never enter propagated exceptions', () async {
    final server = await serveAiApiGlitch((request) async {
      await request.drain<void>();
      request.response.statusCode = 429;
      request.response.headers.set('retry-after', secret);
      request.response.write('{}');
      await request.response.close();
    });
    await expectLater(
      translate(Uri.parse('http://127.0.0.1:${server.port}/')),
      throwsA(
        isA<HttpException>().having(
          (e) => e.toString(),
          'safe exception',
          isNot(contains(secret)),
        ),
      ),
    );
    expect(logs.single, isNot(contains(secret)));
  });
  test('unknown finish reason is not copied into the report', () async {
    final server = await serveAiApiGlitch((request) async {
      await request.drain<void>();
      request.response.write(
        jsonEncode({
          'choices': [
            {
              'finish_reason': secret,
              'message': {'content': ''},
            },
          ],
        }),
      );
      await request.response.close();
    });
    await expectLater(
      translate(Uri.parse('http://127.0.0.1:${server.port}/')),
      throwsA(isA<HttpException>()),
    );
    expect(diagnostic()['finish_reason'], 'other');
    expect(logs.single, isNot(contains(secret)));
  });
  test('interrupted response retains a safe error and failure metadata', () async {
    final server = await serveAiApiGlitch((request) async {
      await request.drain<void>();
      final socket = await request.response.detachSocket(writeHeaders: false);
      socket.write(
        'HTTP/1.1 200 OK\r\nContent-Length: 1000\r\nContent-Type: application/json\r\n\r\n$secret',
      );
      await socket.flush();
      socket.destroy();
    });
    await expectLater(
      translate(Uri.parse('http://127.0.0.1:${server.port}/$secret/')),
      throwsA(
        isA<HttpException>().having(
          (e) => e.toString(),
          'safe error',
          isNot(contains(secret)),
        ),
      ),
    );
    expect(diagnostic()['kind'], 'interrupted');
    expect(logs.single, isNot(contains(secret)));
  });
}
