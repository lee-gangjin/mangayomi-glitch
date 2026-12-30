import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_diagnostic_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/subtitle_diagnostic_glitch.dart';
import 'package:mangayomi/services/crash_report.dart';

import 'serve_glitch.dart';

void main() {
  setUp(CrashReports.resetForTest);
  tearDown(CrashReports.resetForTest);
  test('subtitle reports only allowlisted stages, codes and HTTP status', () {
    const private =
        'PRIVATE title subtitle key https://private.invalid/?token=private';
    for (final (stage, error, expected)
        in <(String, Object, Map<String, Object>)>[
          (
            'parse',
            const FormatException('subtitle_time', private),
            {'stage': 'parse', 'code': 'subtitle_time'},
          ),
          (
            'read',
            const FormatException('subtitle_load', 403),
            {'stage': 'read', 'code': 'subtitle_load', 'http_status': 403},
          ),
          (
            'read',
            const FormatException('Subtitle request failed: HTTP 404'),
            {'stage': 'read', 'code': 'http', 'http_status': 404},
          ),
          (
            'translate',
            const HttpException('ai_api_http_401', uri: null),
            {'stage': 'translate', 'code': 'http', 'http_status': 401},
          ),
          (
            'read',
            const FormatException('Subtitle request failed: not UTF-8'),
            {'stage': 'read', 'code': 'subtitle_encoding'},
          ),
          (
            'read',
            const FormatException('Subtitle request failed: too large'),
            {'stage': 'read', 'code': 'subtitle_too_large'},
          ),
          (
            'read',
            const FormatException('Subtitle request failed: connection'),
            {'stage': 'read', 'code': 'connection'},
          ),
          (
            'read',
            const FormatException('Subtitle request failed: HTTP 404 PRIVATE'),
            {'stage': 'read', 'code': 'format'},
          ),
          (
            'credentials',
            PlatformException(
              code: private,
              message: private,
              details: private,
            ),
            {'stage': 'credentials', 'code': 'platform'},
          ),
          (
            'display',
            StateError(private),
            {'stage': 'display', 'code': 'unknown'},
          ),
          (
            private,
            const FormatException(private, private),
            {'stage': 'unknown', 'code': 'format'},
          ),
        ]) {
      recordSubtitleFailureGlitch(stage, error);
      final report = CrashReports.latest!;
      expect(report.source, 'subtitle_translation');
      expect(jsonDecode(report.error), expected);
      expect(report.stack, isNull);
      expect(report.error, isNot(contains('PRIVATE')));
    }
  });

  test(
    'subtitle API failures omit key, model, source and request/response bodies',
    () async {
      HttpOverrides.global = null;
      final logs = <String>[];
      final original = aiApiLogGlitch;
      aiApiLogGlitch = logs.add;
      addTearDown(() => aiApiLogGlitch = original);
      final server = await serveGlitch((request) async {
        await request.drain<void>();
        request.response.statusCode = 400;
        request.response.write('{"error":"PRIVATE response"}');
        await request.response.close();
      });
      await expectLater(
        aiApiTranslateGlitch(
          'openai',
          ['PRIVATE subtitle'],
          key: 'PRIVATE key',
          model: 'PRIVATE model',
          base: Uri.parse('http://127.0.0.1:${server.port}/v1/'),
          source: 'auto',
          target: 'ko',
          instructions: 'PRIVATE instructions',
          subtitle: true,
        ),
        throwsA(isA<HttpException>()),
      );
      expect(logs, hasLength(1));
      expect(jsonDecode(logs.single.substring(9)), {
        'stage': 'http',
        'kind': 'status',
        'http_status': 400,
      });
      expect(logs.single, isNot(contains('PRIVATE')));
    },
  );
}
