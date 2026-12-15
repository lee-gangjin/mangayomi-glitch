import 'package:mangayomi/glitch/services/translate/assistant_context_glitch.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_novel_job_glitch.dart';
import 'package:mangayomi/glitch/services/translate/novel_translate_glitch.dart';

void main() {
  late HttpServer server;
  late List<String> kinds;
  late List<({String method, String path, Map<String, dynamic>? body})> log;
  late Map<String, Map<String, Object?>> jobs;
  late List<Map<String, Object?>> states;
  late bool loseOnce;
  const texts = ['一', '二'];
  const interval = Duration(milliseconds: 20);

  String url() => 'http://127.0.0.1:${server.port}';
  Iterable<String> calls(String method) =>
      log.where((e) => e.method == method).map((e) => e.path);

  setUp(() async {
    kinds = ['video', 'hls', 'images', 'novel'];
    log = [];
    jobs = {};
    loseOnce = false;
    states = [
      {'state': 'queued', 'done': 0, 'total': 0, 'phase': 'translating'},
      {'state': 'downloading', 'done': 0, 'total': 0, 'phase': 'translating'},
      {'state': 'complete', 'done': 0, 'total': 0, 'bytes': 40, 'size': 40},
    ];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final raw = await utf8.decoder.bind(request).join();
      final body = raw.isEmpty ? null : jsonDecode(raw) as Map<String, dynamic>;
      log.add((method: request.method, path: request.uri.path, body: body));
      final response = request.response;
      Future<void> json(int code, Object? value) async {
        response.statusCode = code;
        response.headers.contentType = ContentType.json;
        response.write(jsonEncode(value));
        await response.close();
      }

      expect(request.headers.value('authorization'), 'Bearer tok');
      final segments = request.uri.pathSegments;
      if (request.uri.path == '/v1/health') {
        return json(200, {
          'ok': true,
          'download_jobs': {'capacity': 2, 'kinds': kinds},
        });
      }
      if (request.uri.path == '/v1/translate/novel/chapter') {
        return json(200, {
          'texts': [for (final t in body!['texts'] as List) 'post:$t'],
        });
      }
      final key = segments[3];
      if (segments.length == 5) {
        if (jobs[key]?['state'] != 'complete') return json(409, {});
        return json(200, {
          'texts': [for (final t in texts) 'job:$t'],
          'model': 'gemma4-e4b',
          'cached': false,
        });
      }
      switch (request.method) {
        case 'PUT':
          final existing = jobs[key];
          if (existing != null) return json(200, existing);
          return json(202, jobs[key] = Map.of(states.first));
        case 'GET':
          if (loseOnce) {
            loseOnce = false;
            jobs.remove(key);
          }
          final job = jobs[key];
          if (job == null) return json(404, {});
          final index = states.indexWhere((s) => s['state'] == job['state']);
          if (index >= 0 && index + 1 < states.length) {
            jobs[key] = Map.of(states[index + 1]);
          }
          return json(200, job);
        case 'DELETE':
          jobs.remove(key);
          response.statusCode = 204;
          return response.close();
      }
      return json(405, {});
    });
  });

  tearDown(() => server.close(force: true));

  test('a novel chapter is registered as a job, polled to completion and '
      'read back from the result, then deleted', () async {
    final out = await assistantNovelJobGlitch(
      url(),
      'tok',
      texts,
      source: 'ja',
      target: 'ko',
      identity: 'id',
      series: 'src/name',
      chapter: 'Ch 1',
      interval: interval,
    );
    expect(out, ['job:一', 'job:二']);
    final key = assistantNovelJobKeyGlitch('id', 'ja', 'ko', texts);
    final put = log.firstWhere((e) => e.method == 'PUT');
    expect(put.path, '/v1/download/job/$key');
    expect(put.body, {
      'kind': 'novel',
      'texts': texts,
      'source': 'ja',
      'target': 'ko',
      'series': 'src/name',
      'chapter': 'Ch 1',
      'title': 'Ch 1',
    });
    expect(calls('GET').toList(), [
      '/v1/download/job/$key',
      '/v1/download/job/$key',
      '/v1/download/job/$key',
      '/v1/download/job/$key/result',
    ]);
    await Future<void>.delayed(interval);
    expect(calls('DELETE'), ['/v1/download/job/$key']);
    expect(jobs, isEmpty);
  });

  test('a job already finished on the assistant returns at once and a job '
      'lost by a restart is registered again', () async {
    final key = assistantNovelJobKeyGlitch('id', 'ja', 'ko', texts);
    jobs[key] = Map.of(states.last);
    await assistantNovelJobGlitch(
      url(),
      'tok',
      texts,
      source: 'ja',
      target: 'ko',
      identity: 'id',
      interval: interval,
    );
    expect(calls('GET').toList(), ['/v1/download/job/$key/result']);

    log.clear();
    states = [
      {'state': 'queued'},
      {'state': 'complete'},
    ];
    loseOnce = true;
    expect(
      await assistantNovelJobGlitch(
        url(),
        'tok',
        texts,
        source: 'ja',
        target: 'ko',
        identity: 'id',
        interval: interval,
      ),
      ['job:一', 'job:二'],
    );
    expect(calls('PUT').length, 2);
  });

  test('a failed job raises its error code and cancellation stops '
      'polling', () async {
    states = [
      {'state': 'queued'},
      {'state': 'failed', 'error': 'translate_unavailable'},
    ];
    await expectLater(
      assistantNovelJobGlitch(
        url(),
        'tok',
        texts,
        source: 'ja',
        target: 'ko',
        identity: 'id',
        interval: interval,
      ),
      throwsA(
        isA<HttpException>().having(
          (e) => e.message,
          'message',
          'translate_unavailable',
        ),
      ),
    );
    await Future<void>.delayed(interval);
    expect(jobs, isEmpty);

    states = [
      {'state': 'queued'},
      {'state': 'downloading'},
    ];
    final cancellation = GlitchRequestCancellation();
    final pending = assistantNovelJobGlitch(
      url(),
      'tok',
      texts,
      source: 'ja',
      target: 'ko',
      identity: 'other',
      interval: const Duration(seconds: 30),
      cancellation: cancellation,
    );
    final check = expectLater(pending, throwsA(isA<GlitchRequestCancelled>()));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    cancellation.cancel();
    await check;
    expect(jobs.length, 1);
  });

  test('the novel HTML path uses a job only with an identity and a '
      'capable assistant', () async {
    const html = '<p>一</p><p>二</p>';
    expect(
      await translateNovelHtmlGlitch(
        html,
        url: url(),
        token: 'tok',
        source: 'ja',
        target: 'ko',
        jobIdentity: 'id',
        cancellation: GlitchRequestCancellation(),
      ),
      contains('job:一'),
    );
    expect(calls('POST'), isEmpty);

    log.clear();
    kinds = ['video', 'hls', 'images'];
    resetAssistantContextHealthGlitch();
    expect(
      await translateNovelHtmlGlitch(
        html,
        url: url(),
        token: 'tok',
        source: 'ja',
        target: 'ko',
        jobIdentity: 'id',
        cancellation: GlitchRequestCancellation(),
      ),
      contains('post:一'),
    );
    expect(calls('PUT'), isEmpty);

    log.clear();
    kinds = ['video', 'hls', 'images', 'novel'];
    expect(
      await translateNovelHtmlGlitch(
        html,
        url: url(),
        token: 'tok',
        source: 'ja',
        target: 'ko',
        cancellation: GlitchRequestCancellation(),
      ),
      contains('post:一'),
    );
    expect(calls('GET'), isEmpty);
  });
}
