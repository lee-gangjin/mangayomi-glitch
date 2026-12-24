import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/glitch/services/translate/assistant_context_glitch.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart';
import 'package:mangayomi/glitch/services/translate/delegated_image_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';

import 'serve_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late PathProviderPlatform old;
  final cache = pageTranslationCacheGlitch;
  setUp(() async {
    HttpOverrides.global = null;
    assistantClientResetGlitch();
    old = PathProviderPlatform.instance;
    dir = await Directory.systemTemp.createTemp('image-context');
    PathProviderPlatform.instance = _Paths(dir.path);
    pageTranslationCacheGlitch = PageTranslationCacheGlitch(() async => dir);
  });
  tearDown(() async {
    assistantClientResetGlitch();
    PathProviderPlatform.instance = old;
    pageTranslationCacheGlitch = cache;
    await dir.delete(recursive: true);
  });
  test(
    'old both-on pending descriptors are neither reused nor imported',
    () async {
      const setting = PageTranslateSettingGlitch(
        compatible: true,
        consistencySummary: true,
        translator: 'assistant',
      );
      final chapter = Chapter(id: 2, mangaId: 1, name: 'one');
      final job = DelegatedImageGlitch(
        chapter,
        setting,
        'ja',
        'ko',
        'work',
        'one',
        const RemoteUpscaleConfigGlitch(),
        {},
      );
      final state = await job.prepare('same-transfer', 1, ['url']);
      final descriptor = state['descriptor'] as Map<String, dynamic>;
      final oldScope = jsonDecode(job.scope) as List;
      oldScope[5] = true;
      descriptor['scope'] = jsonEncode(oldScope);
      final post = descriptor['post'] as Map<String, dynamic>;
      post['context_output'] = 'snapshot_v1';
      dynamic canonical(dynamic value) => value is Map
          ? {
              for (final k in (value.keys.cast<String>().toList()..sort()))
                k: canonical(value[k]),
            }
          : value is List
          ? value.map(canonical).toList()
          : value;
      state['fingerprint'] = sha256
          .convert(utf8.encode(jsonEncode(canonical(descriptor))))
          .toString();
      await job.save(state, job.version);
      expect(
        await delegatedPageGlitch(
          chapter,
          setting,
          'ja',
          'ko',
          'work',
          'one',
          0,
          job.config,
          {},
          GlitchRequestCancellation(),
        ),
        isNull,
      );
      await expectLater(
        job.importPage(state, 0, GlitchRequestCancellation()),
        throwsA(isA<GlitchRequestCancelled>()),
      );
      final fresh = await job.prepare('same-transfer', 1, ['url']);
      expect(fresh['key'], isNot(state['key']));
      expect((fresh['descriptor'] as Map)['scope'], job.scope);
      final freshPost = (fresh['descriptor'] as Map)['post'] as Map;
      expect(freshPost.containsKey('context_output'), false);
      expect(freshPost.containsKey('context_snapshot'), false);
      expect(await job.context(1)?.before(0), isNull);
    },
  );
  for (final summary in [false, true]) {
    for (final compatible in [false, true]) {
      test(
        'delegated original arrays, empty page, replay and save before DELETE: summary=$summary compatible=$compatible',
        () async {
          late DelegatedImageGlitch job;
          late Map<String, dynamic> state;
          late Map<String, dynamic> health;
          final gets = <int>[];
          var deletes = 0;
          var offline = false;
          final deleted = Completer<void>();
          final snapshots = [
            for (var i = 0; i < 3; i++)
              {
                'character_profiles': 'A',
                'speech_style': 'polite',
                'past_story': 'page ${i == 1 ? 0 : i}',
              },
          ];
          final texts = [
            ['A', '  ', 'B', 'A'],
            <String>[],
            ['C'],
          ];
          final server = await serveGlitch((request) async {
            expect(request.headers.value('authorization'), 'Bearer fixture');
            if (request.uri.path == '/v1/health') {
              request.response.write(jsonEncode({'ok': !offline, ...health}));
              await request.response.close();
              return;
            }
            if (request.uri.path == '/v1/ocr/page') {
              request.response.statusCode = 503;
              request.response.write(
                jsonEncode({
                  'error': {'code': 'offline'},
                }),
              );
              await request.response.close();
              return;
            }
            if (request.method == 'DELETE') {
              expect((await job.read())!['pages'], hasLength(3));
              deletes++;
              deleted.complete();
              request.response.statusCode = 204;
            } else {
              final page = int.parse(request.uri.pathSegments.last);
              gets.add(page);
              final post = (state['descriptor'] as Map)['post'] as Map;
              final body = <String, dynamic>{
                'version': 'image_translation_v1',
                'job_key': state['key'],
                'descriptor_fingerprint': state['fingerprint'],
                'page': page,
                'total': 3,
                'prefix_end': page + 1,
                'cached': true,
                'expires_at':
                    DateTime.now().millisecondsSinceEpoch ~/ 1000 + 86400,
                'page_hash': sha256.convert([1, 2, 3]).toString(),
                for (final key in [
                  'source',
                  'target',
                  'series',
                  'chapter',
                  'model',
                  'compatibility',
                  'context_policy',
                  'context_output',
                ])
                  key: post[key],
                'previous': page == 0
                    ? null
                    : {'text': 'A', 'translation': 'translated A'},
                if (summary && !compatible)
                  'input_context_snapshot': page == 0
                      ? null
                      : snapshots[page - 1],
                if (summary && !compatible) 'context_snapshot': snapshots[page],
                'blocks': [
                  for (final text in texts[page])
                    {
                      'text': text,
                      'translation': text.trim().isEmpty
                          ? text
                          : 'translated $text',
                      'rect': [.1, .2, .2, .3],
                      'plain': true,
                    },
                ],
              };
              request.response.write(jsonEncode(body));
            }
            await request.response.close();
          });
          final chapter = Chapter(id: 2, mangaId: 1, name: 'one');
          final setting = PageTranslateSettingGlitch(
            ocr: 'assistant:nova',
            translator: 'assistant',
            consistencySummary: summary,
            compatible: compatible,
          );
          final config = RemoteUpscaleConfigGlitch(
            url: 'http://127.0.0.1:${server.port}',
            token: 'fixture',
          );
          health = <String, dynamic>{
            'translate_model': 'gemma4-e4b',
            'translate_context_policies': ['explicit_previous_v1'],
            'translate_context_summary': {
              'version': 'stateless_summary_v1',
              'available': true,
              'model': 'gemma4-e4b',
            },
            'translate_context_snapshot_versions': ['stateless_summary_v1'],
            'download_image_translation': {'wait_timeout_ms': 1000},
          };
          job = DelegatedImageGlitch(
            chapter,
            setting,
            'ja',
            'ko',
            'work',
            'one',
            config,
            health,
          );
          state = await job.prepare('transfer', 1, ['url0', 'url1', 'url2']);
          await Future.wait([
            for (var i = 0; i < 4; i++)
              job.importPage(state, 0, GlitchRequestCancellation()),
          ]);
          expect(gets, [0]);
          final first = await job.read();
          expect(first!['pages'], hasLength(1));
          final legacy = Map.of(first)..remove('count');
          await (await job.file).writeAsString(jsonEncode(legacy));
          pageTranslationCacheGlitch = PageTranslationCacheGlitch(
            () async => dir,
          );
          await delegatedPageGlitch(
            chapter,
            setting,
            'ja',
            'ko',
            'work',
            'one',
            0,
            config,
            health,
            GlitchRequestCancellation(),
          );
          await deleted.future.timeout(const Duration(seconds: 3));
          expect(gets, [0, 1, 2]);
          expect(deletes, 1);
          final saved = await job.read();
          expect(saved!['pages'], hasLength(3));
          expect(
            ((saved['pages'] as List).first['blocks'] as List).map(
              (b) => b['text'],
            ),
            texts.first,
          );
          final progress = (await job.file).parent
              .listSync()
              .whereType<File>()
              .singleWhere(
                (file) => jsonDecode(file.readAsStringSync())['count'] == 3,
              );
          await progress.writeAsString(
            jsonEncode({'fingerprint': state['fingerprint'], 'count': 2}),
          );
          await job.importPage(state, 2, GlitchRequestCancellation());
          expect((await job.read(includePages: false))!['count'], 3);
          expect(gets, [0, 1, 2]);
          final replay = await delegatedPageGlitch(
            chapter,
            setting,
            'ja',
            'ko',
            'work',
            'one',
            0,
            config,
            health,
            GlitchRequestCancellation(),
          );
          expect(replay!.map((b) => b.source), ['A', 'B', 'A']);
          final oldConfig = RemoteUpscaleConfigStoreGlitch.current;
          RemoteUpscaleConfigStoreGlitch.current = config;
          await assistantContextHealthGlitch(config.url, config.token);
          offline = true;
          resetAssistantContextHealthGlitch();
          final file = File('${dir.path}/downloaded-image')
            ..writeAsBytesSync([1, 2, 3]);
          try {
            Future<List<TranslatedBlockGlitch>> lookup({
              int count = 3,
              String ocr = 'assistant:nova',
            }) => translatePageGlitch(
              file.path,
              source: 'ja',
              target: 'ko',
              ocr: ocr,
              translator: 'assistant',
              compatible: compatible,
              consistencySummary: summary,
              contextChapter: chapter,
              pageCount: count,
              cacheOwner: '1:2',
              series: 'work',
              chapter: 'one',
              page: 0,
            );
            final actual = await lookup();
            expect(actual.map((b) => b.target), [
              'translated A',
              'translated B',
              'translated A',
            ]);
            if (!summary && !compatible) {
              await expectLater(
                lookup(count: 4),
                throwsA(isA<HttpException>()),
              );
              const channel = MethodChannel('glitch/page_translate');
              final messenger = TestDefaultBinaryMessengerBinding
                  .instance
                  .defaultBinaryMessenger;
              messenger.setMockMethodCallHandler(channel, (call) async {
                expect(call.method, 'recognize');
                return [];
              });
              addTearDown(
                () => messenger.setMockMethodCallHandler(channel, null),
              );
              expect(
                await lookup(ocr: PageTranslateSettingGlitch.ocrDevice),
                isEmpty,
              );
              await file.writeAsBytes([1, 2, 4]);
              await expectLater(lookup(), throwsA(isA<HttpException>()));
              await file.writeAsBytes([1, 2, 3]);
              expect((await lookup()).first.target, 'translated A');
            }
          } finally {
            RemoteUpscaleConfigStoreGlitch.current = oldConfig;
            resetAssistantContextHealthGlitch();
          }

          expect(gets, [0, 1, 2]);
          pageTranslationCacheGlitch = PageTranslationCacheGlitch(
            () async => dir,
          );
          final resumed = await job.prepare('transfer', 1, [
            'url0',
            'url1',
            'url2',
          ]);
          expect(resumed['key'], state['key']);
          expect(await job.context(3)?.before(0), isNull);
          expect(
            (await job.context(3)?.before(1))?['past_story'],
            summary && !compatible ? 'page 0' : null,
          );
          final invalid = Map<String, dynamic>.from(
            (saved['pages'] as List).first as Map,
          );
          invalid['descriptor_fingerprint'] = 'b' * 64;
          expect(
            () => job.validate(invalid, state, 0, []),
            throwsFormatException,
          );
          invalid['descriptor_fingerprint'] = state['fingerprint'];
          invalid['blocks'] = [
            {
              'text': 'A',
              'translation': 'T',
              'plain': true,
              'rect': [.9, .2, .2, .3],
            },
          ];
          expect(
            () => job.validate(invalid, state, 0, []),
            throwsFormatException,
          );
        },
      );
    }
  }
  test(
    '100 applied jobs retain bounded progress and restore an evicted chapter',
    () async {
      DelegatedImageGlitch job(int id, {bool summary = false}) =>
          DelegatedImageGlitch(
            Chapter(id: id, mangaId: 1, name: 'one'),
            PageTranslateSettingGlitch(
              translator: 'assistant',
              consistencySummary: summary,
            ),
            'ja',
            'ko',
            'work',
            'one',
            const RemoteUpscaleConfigGlitch(),
            {'translate_model': 'm'},
          );
      Future<Map<String, dynamic>> apply(
        DelegatedImageGlitch current,
        int generation,
        int count,
      ) async {
        final state = await current.prepare(
          'test',
          generation,
          List.generate(count, (i) => '$i'),
        );
        state['pages'] = [
          for (var i = 0; i < count; i++)
            {
              'job_key': state['key'],
              'version': 'image_translation_v1',
              'descriptor_fingerprint': state['fingerprint'],
              'page': i,
              'prefix_end': i + 1,
              'cached': true,
              'page_hash': 'a' * 64,
              'total': count,
              'blocks': [
                {'text': 'source $i', 'translation': 'target $i'},
              ],
              if (count > 1)
                'context_snapshot': {
                  'character_profiles': 'A',
                  'speech_style': 'formal',
                  'past_story': 'page $i',
                },
            },
        ];
        await current.save(state, current.version);
        await current.importPage(state, count - 1, GlitchRequestCancellation());
        return state;
      }

      final first = job(1, summary: true);
      final initial = await apply(first, 0, 3);
      final next = job(2);
      for (var i = 1; i < 100; i++) {
        await apply(next, i, 1);
      }
      expect(appliedImageJobCountGlitch, 64);
      final root = Directory('${dir.path}/glitch_translate');
      final contextFile = root.listSync().whereType<File>().singleWhere(
        (f) => jsonDecode(f.readAsStringSync())['snapshots'] != null,
      );
      await contextFile.delete();
      await first.importPage(initial, 2, GlitchRequestCancellation());
      expect((await first.context(3)!.before(1))!['past_story'], 'page 0');
      expect((await first.context(3)!.before(3))!['past_story'], 'page 2');
      expect(appliedImageJobCountGlitch, 64);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
  test(
    'registration enforces serialized UTF8 body size before saving',
    () async {
      final job = DelegatedImageGlitch(
        Chapter(id: 2, mangaId: 1, name: 'one'),
        const PageTranslateSettingGlitch(translator: 'assistant'),
        '\u0000' * 11000,
        'ko',
        'work',
        'one',
        const RemoteUpscaleConfigGlitch(),
        {'translate_model': 'gemma4-e4b'},
      );
      await expectLater(
        job.prepare('budget', 1, ['url']),
        throwsFormatException,
      );
      expect(await job.read(), isNull);
    },
  );
  test('cloud result bounds include returned previous without an initial reference', () async {
    for (final model in ['openai', 'claude', 'translategemma-4b']) {
      final post = <String, dynamic>{
        'model': model,
        'source': 'ja',
        'target': 'ko',
        'series': 'work',
        'chapter': 'one',
        'compatibility': true,
      };
      final state = <String, dynamic>{
        'key': 'a' * 40,
        'fingerprint': 'b' * 64,
        'descriptor': {
          'post': post,
          'urls': ['0', '1'],
        },
      };
      final prior = [
        {
          'blocks': [
            {'text': 'A', 'translation': 'B'},
          ],
        },
      ];
      final block = <String, dynamic>{
        'text': '가' * 10922,
        'translation': 'T',
        'rect': [0, 0, 1, 1],
        'plain': true,
      };
      final result = <String, dynamic>{
        ...post,
        'version': 'image_translation_v1',
        'job_key': state['key'],
        'descriptor_fingerprint': state['fingerprint'],
        'page': 1,
        'total': 2,
        'prefix_end': 2,
        'cached': true,
        'expires_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
        'page_hash': 'c' * 64,
        'previous': {'text': 'A', 'translation': 'B'},
        'blocks': [block],
      };
      final job = DelegatedImageGlitch(
        Chapter(id: 2, mangaId: 1, name: 'one'),
        const PageTranslateSettingGlitch(
          translator: 'assistant',
          compatible: true,
        ),
        'ja',
        'ko',
        'work',
        'one',
        const RemoteUpscaleConfigGlitch(),
        {},
      );
      job.validate(result, state, 1, prior);
      block['text'] = '${block['text']}a';
      expect(
        () => job.validate(result, state, 1, prior),
        throwsFormatException,
      );
      expect(post.containsKey('previous'), isFalse);
    }
  });
  for (final failure in [
    'not_found',
    'not_ready',
    'context_blocked',
    'invalid_summary',
  ]) {
    test('delegated $failure is not a successful page or DELETE', () async {
      var calls = 0;
      final server = await serveGlitch((request) async {
        calls++;
        expect(request.method, 'GET');
        request.response.statusCode = failure == 'not_found'
            ? 404
            : failure == 'invalid_summary'
            ? 502
            : 409;
        request.response.write(
          jsonEncode({
            'error': {'code': failure},
          }),
        );
        await request.response.close();
      });
      final chapter = Chapter(id: 2, mangaId: 1, name: 'one');
      const setting = PageTranslateSettingGlitch(
        translator: 'assistant',
        ocr: 'assistant:nova',
      );
      final config = RemoteUpscaleConfigGlitch(
        url: 'http://127.0.0.1:${server.port}',
      );
      final health = <String, dynamic>{
        'translate_model': 'gemma4-e4b',
        'translate_context_policies': ['explicit_previous_v1'],
      };
      final job = DelegatedImageGlitch(
        chapter,
        setting,
        'ja',
        'ko',
        'work',
        'one',
        config,
        health,
      );
      await job.prepare('failure-$failure', 1, ['url0']);
      Future<List<TranslatedBlockGlitch>?> run() => delegatedPageGlitch(
        chapter,
        setting,
        'ja',
        'ko',
        'work',
        'one',
        0,
        config,
        health,
        GlitchRequestCancellation(),
      );
      if (failure == 'not_found') {
        expect(await run(), isNull);
        expect(await run(), isNull);
      } else {
        await expectLater(
          run(),
          throwsA(
            isA<HttpException>().having((e) => e.message, 'code', failure),
          ),
        );
      }
      expect(calls, 1);
      expect((await job.read())!['pages'], isEmpty);
    });
  }
  for (final replace in [true, false]) {
    test(
      'cancelled waiter detaches, late success rejected after replace=$replace',
      () async {
        final entered = Completer<void>(), release = Completer<void>();
        late Map<String, dynamic> state;
        final server = await serveGlitch((request) async {
          entered.complete();
          await release.future;
          request.response.write(
            jsonEncode({
              ...((state['descriptor'] as Map)['post'] as Map),
              'version': 'image_translation_v1',
              'job_key': state['key'],
              'descriptor_fingerprint': state['fingerprint'],
              'page': 0,
              'total': 1,
              'prefix_end': 1,
              'cached': true,
              'page_hash': 'a' * 64,
              'expires_at':
                  DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
              'blocks': [],
              'previous': null,
            }),
          );
          await request.response.close();
        });
        final chapter = Chapter(id: 2, mangaId: 1, name: 'one');
        const setting = PageTranslateSettingGlitch(translator: 'assistant');
        final config = RemoteUpscaleConfigGlitch(
          url: 'http://127.0.0.1:${server.port}',
        );
        final job = DelegatedImageGlitch(
          chapter,
          setting,
          'ja',
          'ko',
          'work',
          'one',
          config,
          {'translate_model': 'gemma4-e4b'},
        );
        state = await job.prepare('cancel', 1, ['url0']);
        final cancel = GlitchRequestCancellation();
        final call = job.importPage(state, 0, cancel);
        await entered.future;
        final pending = expectLater(
          job.importPage(state, 0, GlitchRequestCancellation()),
          throwsA(isA<GlitchRequestCancelled>()),
        );
        final expectation = expectLater(
          call,
          throwsA(isA<GlitchRequestCancelled>()),
        );
        cancel.cancel();
        await expectation.timeout(const Duration(seconds: 1));
        if (replace) {
          await job.prepare('cancel', 2, ['url1']);
        } else {
          await pageTranslationCacheGlitch.delete(job.owner);
        }
        release.complete();
        await pending;
        if (replace) {
          final current = await job.read();
          expect(current!['pages'], isEmpty);
          expect(current['key'], isNot(state['key']));
        } else {
          expect(await job.read(), isNull);
          expect(await pageTranslationCacheGlitch.list(), isEmpty);
        }
      },
    );
  }
  test('replays server synthetic HTTP evidence for all four axes through result validator', () async {
    final fixture = jsonDecode(
      await File(
        'test/glitch/services/translate/fixtures/image_job_glitch.json',
      ).readAsString(),
    ) as Map;
    final rows = (fixture['responses'] as List).cast<Map>();
    expect(rows, hasLength(61));
    var validated = 0;
    for (final registration in rows.where(
      (r) => r['method'] == 'PUT' && r['status'] == 202,
    )) {
      final request = registration['request'] as Map;
      final post = request['post']['translate'] as Map;
      final path = registration['path'] as String;
      final state = <String, dynamic>{
        'key': path.split('/').last,
        'fingerprint': post['descriptor_fingerprint'],
        'descriptor': {'post': post, 'urls': request['urls']},
      };
      final setting = PageTranslateSettingGlitch(
        translator: 'assistant',
        compatible: post['compatibility'] as bool,
        consistencySummary: post['context_output'] == 'snapshot_v1',
      );
      final job = DelegatedImageGlitch(
        Chapter(id: 2, mangaId: 1, name: 'one'),
        setting,
        'ja',
        'ko',
        post['series'] as String,
        post['chapter'] as String,
        const RemoteUpscaleConfigGlitch(),
        {},
      );
      final prior = <dynamic>[];
      for (final row in rows.where(
        (r) =>
            r['status'] == 200 &&
            (r['path'] as String).startsWith('$path/translation/'),
      )) {
        final result = Map<String, dynamic>.from(row['response'] as Map);
        // Replay the committed schema independently of the fixture's original TTL date.
        result['expires_at'] =
            DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
        final page = result['page'] as int;
        if (setting.compatible && setting.consistencySummary) {
          expect(
            () => job.validate(result, state, page, prior.take(page).toList()),
            throwsFormatException,
          );
        } else {
          job.validate(result, state, page, prior.take(page).toList());
        }
        if (page == prior.length) prior.add(result);
        validated++;
      }
      expect(prior, hasLength(3));
      expect(prior[2]['previous'], {
        'text': 'A',
        'translation': prior[0]['blocks'][3]['translation'],
      });
    }
    expect(validated, 16);
  });
}
