import 'dart:convert';
import 'dart:async';

import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'serve_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late File image;
  late PathProviderPlatform previous;
  late Map<String, Uri> endpoints;
  var recognized = 0;
  var translated = 0;
  var failures = 0;
  var status = 200;
  Completer<void>? responseGate;
  final requestIds = <String>[];
  HttpOverrides? previousHttp;
  const channel = MethodChannel('glitch/page_translate');

  setUp(() async {
    previousHttp = HttpOverrides.current;
    HttpOverrides.global = null;
    directory = Directory.systemTemp.createTempSync('page-cache');
    previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    endpoints = {...aiApiEndpointsGlitch};
    image = File('${directory.path}/page.png')
      ..writeAsBytesSync(img.encodePng(img.Image(width: 100, height: 200)));
    recognized = 0;
    translated = 0;
    failures = 0;
    status = 200;
    responseGate = null;
    requestIds.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'recognize') {
            recognized++;
            return [
              {'x': 0.1, 'y': 0.1, 'w': 0.05, 'h': 0.3, 'text': '一'},
            ];
          }
          throw StateError(call.method);
        });
    final server = await serveGlitch((request) async {
      translated++;
      requestIds.add(request.headers.value('x-request-id')!);
      if (responseGate != null) await responseGate!.future;
      final body = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
      final system = body['system'] as String;
      if (translated <= failures) {
        request.response
          ..statusCode = status
          ..headers.set('retry-after', '1')
          ..write(
            jsonEncode({
              'stop_reason': 'end_turn',
              'content': [
                {
                  'type': 'text',
                  'text': '{"segments":[{"id":0,"text":"synthetic""}]}',
                },
              ],
            }),
          )
          ..close();
        return;
      }
      request.response
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'stop_reason': 'end_turn',
            'content': [
              {
                'type': 'text',
                'text': jsonEncode({
                  'segments': [
                    {
                      'id': 0,
                      'text':
                          system.contains('instructions:\nUse polite speech.')
                          ? 'polite'
                          : 'plain',
                    },
                  ],
                }),
              },
            ],
          }),
        )
        ..close();
    });
    aiApiEndpointsGlitch['claude'] = Uri.parse(
      'http://${server.address.host}:${server.port}/v1/',
    );
    aiApiPresetKeyGlitch('claude', 'sk-test');
    await aiApiSettingGlitch.save(const AiApiSettingGlitch());
  });
  tearDown(() {
    HttpOverrides.global = previousHttp;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    aiApiEndpointsGlitch = endpoints;
    aiApiPresetKeyGlitch(null);
    PathProviderPlatform.instance = previous;
    directory.deleteSync(recursive: true);
  });

  Future<List<TranslatedBlockGlitch>> run(String target) => translatePageGlitch(
    image.path,
    source: 'ja',
    target: target,
    translator: 'claude',
  );
  for (final code in [
    'unsupported',
    'unsupported_language',
    'guardrail',
    'refusal',
    'busy',
    'timeout',
    'translate',
  ]) {
    test('native $code retries OCR only for transient errors', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'recognize') {
              recognized++;
              return [
                {'x': .1, 'y': .1, 'w': .2, 'h': .1, 'text': '一'},
              ];
            }
            if (++translated == 1) throw PlatformException(code: code);
            return ['one'];
          });
      final result = translatePageGlitch(
        image.path,
        source: 'ja',
        target: 'en',
      );
      if (['translate', 'busy', 'timeout'].contains(code)) {
        expect(await result, hasLength(1));
        expect(translated, 2);
      } else {
        await expectLater(result, throwsA(isA<PlatformException>()));
        expect(translated, 1);
        expect(recognized, 1);
      }
    });
  }

  test('download marker shares effective summary-off policy without accepting old both-on marker', () {
    String marker(bool summary) => downloadTranslationMarkerNameGlitch(
      1,
      source: 'ja',
      target: 'ko',
      ocr: 'platform',
      assistant: 'fixture',
      compatible: true,
      consistencySummary: summary,
    );
    expect(marker(true), marker(false));
    final legacy = md5
        .convert(utf8.encode('1|ja|ko|platform|fixture|plain-v1|summary-v2'))
        .toString();
    expect(marker(true), isNot(legacy));
  });

  test('assistant OCR markers distinguish translator, model, prompt and credential without exposing them', () async {
    addTearDown(RemoteUpscaleConfigStoreGlitch.reset);
    await RemoteUpscaleConfigStoreGlitch.write(
      const RemoteUpscaleConfigGlitch(url: 'http://127.0.0.1'),
    );
    aiApiPresetKeyGlitch('openai', 'fixture');
    Future<String> context(String translator) =>
        downloadTranslationContextGlitch(
          PageTranslateSettingGlitch(
            ocr: 'assistant:nova',
            translator: translator,
          ),
        );
    final original = await context('claude');
    expect(original, matches(RegExp(r'^[a-f0-9]{64}$')));
    expect(await context('openai'), isNot(original));
    await aiApiSettingGlitch.save(
      const AiApiSettingGlitch(models: {'claude': 'other'}),
    );
    final changed = await context('claude');
    expect(changed, isNot(original));
    await aiApiSettingGlitch.save(
      const AiApiSettingGlitch(
        models: {'claude': 'other'},
        mangaInstructions: 'different',
      ),
    );
    final prompted = await context('claude');
    expect(prompted, isNot(changed));
    aiApiPresetKeyGlitch('claude', 'new-fixture');
    expect(await context('claude'), isNot(prompted));
  });

  for (final provider in aiApiProvidersGlitch) {
    for (final summary in [provider == aiApiProvidersGlitch.first]) {
      test(
        'explicit output limit stops without retry: $provider summary=$summary',
        () async {
          var calls = 0;
          final server = await serveGlitch((request) async {
            if (request.method == 'GET') {
              request.response.statusCode = 404;
            } else {
              calls++;
              final body =
                  jsonDecode(await utf8.decoder.bind(request).join()) as Map;
              expect(
                body[provider == 'openai' ? 'max_output_tokens' : 'max_tokens'],
                50000,
              );
              request.response.write(
                jsonEncode(switch (provider) {
                  'openai' => {
                    'status': 'incomplete',
                    'incomplete_details': {'reason': 'max_output_tokens'},
                  },
                  'claude' => {'stop_reason': 'max_tokens'},
                  _ => {
                    'choices': [
                      {
                        'finish_reason': 'length',
                        'message': {'content': ''},
                      },
                    ],
                  },
                }),
              );
            }
            await request.response.close();
          });
          aiApiEndpointsGlitch[provider] = Uri.parse(
            'http://127.0.0.1:${server.port}/v1/',
          );
          aiApiPresetKeyGlitch(provider, 'fixture');
          await aiApiSettingGlitch.save(
            AiApiSettingGlitch(
              models: {provider: 'fixture'},
              outputTokens: 50000,
            ),
          );
          await expectLater(
            translatePageGlitch(
              image.path,
              source: 'ja',
              target: 'ko',
              translator: provider,
              consistencySummary: summary,
              cacheOwner: '1:2',
              page: 0,
            ),
            throwsA(
              isA<AiApiOutputLimitGlitch>().having(
                (e) => e.limit,
                'limit',
                50000,
              ),
            ),
          );
          expect(calls, 1);
        },
      );
    }
  }

  for (final failureStatus in [200, 429]) {
    for (final recover in [true, false]) {
      test(
        'automatic retry shares work and stops at two ($failureStatus/$recover)',
        () async {
          await run('en');
          final before = translated;
          failures = before + (recover ? 1 : 2);
          status = failureStatus;
          final requests = [run('ko'), run('ko')];
          if (recover) {
            expect(
              (await Future.wait(requests))
                  .every((r) => r.single.target == 'plain'),
              true,
            );
          } else {
            await Future.wait([
              for (final request in requests)
                expectLater(request, throwsA(isA<Exception>())),
            ]);
          }
          expect(translated, before + 2);
          expect(requestIds.toSet(), hasLength(translated));
          expect(recognized, 1);
          expect(image.existsSync(), true);
          await run('en');
          expect(
            translated,
            before + 2,
            reason: 'other translation is preserved',
          );
          if (recover) {
            await run('ko');
            expect(translated, before + 2);
          }
        },
      );
    }
  }

  test('cancelled failed response never launches an automatic retry', () async {
    failures = 2;
    responseGate = Completer<void>();
    final cancellation = GlitchRequestCancellation();
    final request = translatePageGlitch(
      image.path,
      source: 'ja',
      target: 'ko',
      translator: 'claude',
      cancellation: cancellation,
    );
    final stopped = expectLater(
      request,
      throwsA(isA<GlitchRequestCancelled>()),
    );
    while (translated == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    cancellation.cancel();
    responseGate!.complete();
    await stopped;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(translated, 1);
  });

  test('assistant translation retries once while keeping local OCR', () async {
    final previous = RemoteUpscaleConfigStoreGlitch.current;
    addTearDown(() {
      RemoteUpscaleConfigStoreGlitch.current = previous;
      assistantClientResetGlitch();
    });
    var requests = 0;
    final server = await serveGlitch((request) async {
      if (request.uri.path == '/v1/health') {
        request.response.write(jsonEncode({'ok': true}));
        await request.response.close();
        return;
      }
      expect(request.uri.path, '/v1/translate/manga');
      await request.drain<void>();
      requests++;
      request.response.write(
        jsonEncode({
          'texts': requests == 1 ? [] : ['fresh'],
        }),
      );
      await request.response.close();
    });
    RemoteUpscaleConfigStoreGlitch.current = RemoteUpscaleConfigGlitch(
      url: 'http://127.0.0.1:${server.port}',
    );
    final result = await translatePageGlitch(
      image.path,
      source: 'ja',
      target: 'ko',
      translator: 'assistant',
    );
    expect(result.single.target, 'fresh');
    expect(requests, 2);
    expect(recognized, 1);
    expect(image.existsSync(), true);
  });

  test('OCR is cached separately from translations', () async {
    final first = await run('ko');
    expect(first.single.source, '一');
    expect(first.single.target, 'plain');
    expect(recognized, 1);
    expect(translated, 1);

    final again = await run('ko');
    expect(again.single.target, 'plain');
    expect(recognized, 1);
    expect(translated, 1);

    final english = await run('en');
    expect(english.single.target, 'plain');
    expect(recognized, 1);
    expect(translated, 2);

    await aiApiSettingGlitch.save(
      const AiApiSettingGlitch(mangaInstructions: 'Use polite speech.'),
    );
    final polite = await run('ko');
    expect(polite.single.target, 'polite');
    expect(recognized, 1);
    expect(translated, 3);

    await aiApiSettingGlitch.save(
      const AiApiSettingGlitch(models: {'claude': 'claude-haiku-5-5'}),
    );
    await run('ko');
    expect(recognized, 1);
    expect(translated, 4);
    expect(
      Directory('${directory.path}/glitch_translate/ocr-v1').listSync(),
      hasLength(1),
    );
  });

  test('clearing the cache recognizes and translates again', () async {
    await run('ko');
    await run('ko');
    expect(recognized, 1);
    expect(translated, 1);
    final markers = Directory('${directory.path}/glitch_translate/chapters-v2')
      ..createSync(recursive: true);
    final baseline = File(
      '${directory.path}/glitch_translate/downloads_baseline.json',
    )..writeAsStringSync('[3]');
    await clearPageTranslateCacheGlitch();
    expect(markers.existsSync(), isFalse);
    expect(baseline.readAsStringSync(), '[3]');
    baseline.deleteSync();
    await clearDownloadTranslationsGlitch();
    expect(baseline.existsSync(), isFalse, reason: 'no baseline is invented');
    await run('ko');
    expect(recognized, 2);
    expect(translated, 2);
  });

  test('settings keep old assistant flags and new fields apart', () {
    final old = PageTranslateSettingGlitch.fromJson({
      'enabled': true,
      'assistant': true,
      'source': 'ja',
      'target': 'ko',
    });
    expect(old.ocr, 'assistant:nova');
    expect(old.translator, 'assistant');
    expect(old.useAssistant, isTrue);
    expect(old.toJson().keys, ['enabled', 'assistant', 'source', 'target']);

    final file = PageTranslateSettingGlitch.fromJson({
      'enabled': true,
      'assistant': false,
      'source': null,
      'target': null,
      'ocr': 'device:nova',
      'translator': 'openai',
    });
    expect(file.ocr, 'device:nova');
    expect(file.translator, 'openai');
    expect(file.useAssistant, isFalse);
    expect(file.cloudTranslator, isTrue);
    expect(file.toJson()['assistant'], isFalse);

    final merged = PageTranslateSettingGlitch.fromJson({
      'enabled': true,
      'assistant': false,
      'source': 'ja',
      'target': 'en',
    }).mergeLocalGlitch(file);
    expect(merged.ocr, 'device:nova');
    expect(merged.translator, 'openai');
    expect(merged.target, 'en');

    final toAssistant = PageTranslateSettingGlitch.fromJson({
      'enabled': true,
      'assistant': true,
      'source': null,
      'target': null,
    }).mergeLocalGlitch(file);
    expect(toAssistant.translator, 'assistant');
    expect(toAssistant.ocr, 'device:nova');
  });
}
