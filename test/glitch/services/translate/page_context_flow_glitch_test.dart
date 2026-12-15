import 'package:mangayomi/glitch/modules/manga/reader/translate_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_status_glitch.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:isar_community/isar.dart';

import 'dart:ui';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/glitch/repositories/novel_translation_store_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/glitch/modules/reader_common/translation_summary_glitch.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/apple_intelligence_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_context_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_context_glitch.dart';
import 'package:mangayomi/glitch/services/translate/delegated_image_glitch.dart';
import 'package:mangayomi/glitch/services/translate/novel_translate_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:html/parser.dart' as parser;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'serve_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _NoNetwork extends HttpOverrides {
  var calls = 0;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    calls++;
    throw StateError('Device translation must not access HTTP');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('glitch/page_translate');
  Isar? database;
  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
  });
  late Directory dir;
  late PathProviderPlatform oldPaths;
  late HttpOverrides? oldHttp;
  late Map<String, Uri> oldEndpoints;
  late RemoteUpscaleConfigGlitch oldAssistant;
  final nativeRequests = <List<String>>[];
  late File file;
  setUp(() async {
    oldPaths = PathProviderPlatform.instance;
    oldHttp = HttpOverrides.current;
    oldEndpoints = {...aiApiEndpointsGlitch};
    oldAssistant = RemoteUpscaleConfigStoreGlitch.current;
    RemoteUpscaleConfigStoreGlitch.current = const RemoteUpscaleConfigGlitch();
    HttpOverrides.global = null;
    dir = await Directory.systemTemp.createTemp('context-flow');
    PathProviderPlatform.instance = _Paths(dir.path);
    file = File('${dir.path}/page')..writeAsBytesSync([1, 2, 3]);
    nativeRequests.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'recognize') {
            return [
              {'x': .1, 'y': .1, 'w': .1, 'h': .1, 'text': 'first'},
              {'x': .7, 'y': .7, 'w': .1, 'h': .1, 'text': 'second'},
            ];
          }
          if (call.method == 'translate') {
            final texts = (call.arguments['texts'] as List).cast<String>();
            nativeRequests.add(texts);
            return texts.map((t) => 'native-$t').toList();
          }
          throw StateError(call.method);
        });
  });
  tearDown(() async {
    await database?.close();
    database = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    HttpOverrides.global = oldHttp;
    PathProviderPlatform.instance = oldPaths;
    aiApiEndpointsGlitch = oldEndpoints;
    RemoteUpscaleConfigStoreGlitch.current = oldAssistant;
    aiApiPresetKeyGlitch(null);
    await dir.delete(recursive: true);
  });

  test(
    'health failure keeps completed pages and novels scoped to the account',
    () async {
      var model = 'm1';
      var requests = 0;
      final server = await serveGlitch((request) async {
        if (request.uri.path == '/v1/health') {
          if (model.isEmpty) {
            request.response.statusCode = 503;
          } else {
            request.response.write(
              jsonEncode({'ok': true, 'translate_model': model}),
            );
          }
        } else {
          requests++;
          request.response.write(
            jsonEncode({
              'texts': ['one', 'two'],
              'model': model,
            }),
          );
        }
        await request.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}';
      RemoteUpscaleConfigStoreGlitch.current = RemoteUpscaleConfigGlitch(
        url: url,
        token: 'fixture',
      );
      Future<String> key(String token) async => (await novelContextGlitch(
        null,
        'assistant',
        'ja',
        'ko',
        url,
        token,
        false,
      )).key;
      Future<List<TranslatedBlockGlitch>> read() => translatePageGlitch(
        file.path,
        source: 'ja',
        target: 'ko',
        translator: 'assistant',
      );
      final original = await key('fixture');
      const job = NovelTranslationJobGlitch(
        chapterId: 1,
        mangaId: 2,
        identity: 'novel',
        source: 'ja',
        target: 'ko',
      );
      await novelTranslationStoreGlitch.save(
        job,
        'original',
        'saved',
        context: original,
      );
      await read();
      model = '';
      resetAssistantContextHealthGlitch();
      await read();
      final offline = await key('fixture');
      expect(
        await novelTranslationStoreGlitch.read(
          job,
          'original',
          context: offline,
        ),
        'saved',
      );
      expect(await key('other'), isNot(original));
      model = 'm2';
      resetAssistantContextHealthGlitch();
      expect(await key('fixture'), isNot(original));
      expect([requests, offline], [1, original]);
    },
  );

  test('empty history skips chapters with no cache entries', () async {
    final manga = Manga.fromJson({
      'id': 30,
      'name': 'novel',
      'favorite': true,
      'source': 'test',
      'lang': 'ja',
      'status': 0,
      'itemType': 2,
    });
    final list = [
      for (var i = 1; i <= 20; i++)
        Chapter(id: i, mangaId: 30, name: 'Chapter $i')..manga.value = manga,
    ];
    database = await Isar.open(
      [MangaSchema, ChapterSchema],
      directory: dir.path,
      name: 'context-fixture',
    );
    await database!.writeTxn(() async {
      await database!.mangas.put(manga);
      await database!.chapters.putAll(list);
      manga.chapters.addAll(list);
      await manga.chapters.save();
    });
    await manga.chapters.load();
    final visited = <int?>[];
    final c = PageContextGlitch.forChapter(
      list.last,
      ['ja', 'ko', 'test'],
      revision: (chapter) {
        visited.add(chapter.id);
        return 0;
      },
    )!;
    expect(await c.before(0), isNull);
    expect(await c.evidenceBefore(0), isNull);
    expect(visited.length, lessThan(list.length));
    final first = PageContextGlitch.forChapter(list.first, [
      'ja',
      'ko',
      'test',
    ], revision: (_) => 0)!;
    final snapshot = {
      for (final field in pageSnapshotFieldsGlitch) field: 'saved',
    };
    await first.record(
      0,
      ['a'],
      ['b'],
      (_, _) async => snapshot,
      GlitchRequestCancellation(),
    );
    expect(await c.before(0), snapshot);
  });

  test('platform OCR follows the corrected source language', () async {
    final languages = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'recognize') {
            languages.add(call.arguments['lang'] as String);
            return [];
          }
          return [];
        });
    for (final lang in ['ja', 'ko']) {
      await translatePageGlitch(file.path, source: lang, target: 'en');
    }
    expect(languages, ['ja', 'ko']);
  });

  for (final plain in [false, true]) {
    for (final summary in [false, true]) {
      test(
        'Hidden Apple blocks generation across context and compatibility plain=$plain summary=$summary',
        () async {
          const appleChannel = MethodChannel('glitch/apple_intelligence');
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          addTearDown(
            () => messenger.setMockMethodCallHandler(appleChannel, null),
          );
          await aiApiSettingGlitch.load();
          final oldSetting = aiApiSettingGlitch.current;
          addTearDown(() => aiApiSettingGlitch.current = oldSetting);
          aiApiSettingGlitch.current = const AiApiSettingGlitch(
            mangaInstructions: 'Keep polite speech.',
          );
          final network = _NoNetwork();
          HttpOverrides.global = network;
          var requests = 0;
          messenger.setMockMethodCallHandler(appleChannel, (call) async {
            requests++;
            return '{}';
          });
          final chapter = Chapter(id: 2, mangaId: 1, name: 'one');
          Future<List<TranslatedBlockGlitch>> read(int page) =>
              translatePageGlitch(
                file.path,
                source: 'ja',
                target: 'ko',
                translator: appleIntelligenceGlitch,
                compatible: plain,
                consistencySummary: summary,
                cacheOwner: '1:2',
                contextChapter: chapter,
                chapter: assistantChapterGlitch(chapter),
                page: page,
              );
          for (final page in [0, 1, 0, 1]) {
            await expectLater(
              read(page),
              throwsA(
                isA<AppleIntelligenceErrorGlitch>().having(
                  (e) => e.code,
                  'code',
                  'unavailable',
                ),
              ),
            );
          }
          expect(requests, 0);
          expect(network.calls, 0);
        },
        skip: !Platform.isMacOS && !Platform.isIOS,
      );
    }
  }

  test('device translation is offline in both modes, with no summary and per-bubble native calls when enabled', () async {
    final network = _NoNetwork();
    HttpOverrides.global = network;
    for (final compatible in [false, true]) {
      final out = await translatePageGlitch(
        file.path,
        source: 'ja',
        target: 'ko',
        cacheOwner: '1:2',
        page: 0,
        compatible: compatible,
        consistencySummary: true,
      );
      expect(out.map((b) => b.target), ['native-first', 'native-second']);
    }
    expect(nativeRequests, [
      ['first', 'second'],
      ['first'],
      ['second'],
    ]);
    expect(network.calls, 0);
    expect(
      dir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .any((f) => f.readAsStringSync().contains('snapshots')),
      false,
    );
  });

  ({String system, String user}) messages(Map body, String provider) => (
    system: provider == 'claude'
        ? body['system'] as String
        : (body[provider == 'openai' ? 'input' : 'messages'] as List)
                  .first['content']
              as String,
    user:
        (body[provider == 'openai' ? 'input' : 'messages'] as List)
                .last['content']
            as String,
  );
  Map response(String provider, String content) => switch (provider) {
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
  };
  String endpoint(String provider) => switch (provider) {
    'openai' => '/v1/responses',
    'claude' => '/v1/messages',
    _ => '/v1/chat/completions',
  };

  test('assistant summary lookup after loss of in-memory health', () async {
    const health = {
      'ok': true,
      'translate_model': 'fixture',
      'translate_context_policies': ['explicit_previous_v1'],
      'translate_context_snapshot_versions': ['stateless_summary_v1'],
      'translate_context_summary': {
        'version': 'stateless_summary_v1',
        'model': 'fixture',
        'available': true,
      },
    };
    final server = await serveGlitch((request) async {
      request.response.write(jsonEncode(health));
      await request.response.close();
    });
    final config = RemoteUpscaleConfigGlitch(
      url: 'http://127.0.0.1:${server.port}',
      token: 'fixture',
    );
    RemoteUpscaleConfigStoreGlitch.current = config;
    await assistantContextHealthGlitch(config.url, config.token);
    final chapter = Chapter(id: 42, mangaId: 7, name: 'one')
      ..manga.value = Manga.fromJson({
        'id': 7,
        'favorite': true,
        'name': 'work',
        'source': 'test',
        'lang': 'ja',
        'status': 0,
        'itemType': 0,
      });
    const setting = PageTranslateSettingGlitch(
      translator: 'assistant',
      source: 'ja',
      target: 'ko',
      consistencySummary: true,
    );
    final context = DelegatedImageGlitch(
      chapter,
      setting,
      'ja',
      'ko',
      'test/work',
      'one',
      config,
      health,
    ).context(60)!;
    const snapshot = {
      'character_profiles': 'Mina',
      'speech_style': 'formal',
      'past_story': 'saved',
    };
    await context.record(
      23,
      ['source'],
      ['target'],
      (_, _) async => snapshot,
      GlitchRequestCancellation(),
    );
    final noNetwork = _NoNetwork();
    HttpOverrides.global = noNetwork;
    expect(await context.before(24), snapshot);
    expect(
      await storedTranslationSummaryGlitch(
        chapter,
        24,
        false,
        setting,
        const Locale('ko'),
      ),
      snapshot,
    );
    resetAssistantContextHealthGlitch();
    expect(
      await storedTranslationSummaryGlitch(
        chapter,
        24,
        false,
        setting,
        const Locale('ko'),
      ),
      snapshot,
    );
    expect(await context.before(24), snapshot);
    expect(noNetwork.calls, 0);
  });

  for (final compatible in [false, true]) {
    for (final failure in [
      'empty',
      'whitespace',
      'missing',
      'utf8',
      'length',
    ]) {
      test(
        'compatible provider preserves prior summary after $failure output, plain=$compatible',
        () async {
          var translations = 0, summaries = 0;
          var failSummary = false;
          const prior = {
            'character_profiles': 'Mina',
            'speech_style': 'formal',
            'past_story': 'arrived',
          };
          var successfulSnapshot = prior;
          final server = await serveGlitch((request) async {
            if (request.uri.path == '/v1/capabilities') {
              request.response.statusCode = 404;
              await request.response.close();
              return;
            }
            final body =
                jsonDecode(await utf8.decoder.bind(request).join()) as Map;
            final prompt = messages(body, aiApiCompatibleGlitch);
            final summaryOnly = prompt.system.startsWith(
              'Create a cumulative reference',
            );
            expect(
              body['max_tokens'],
              summaryOnly ? 2048 : aiApiDefaultOutputTokensGlitch,
            );
            final summaryOutput = summaryOnly || !compatible;
            if (summaryOnly) {
              summaries++;
            } else {
              translations++;
            }
            final candidate = !failSummary
                ? successfulSnapshot
                : switch (failure) {
                    'empty' => {for (final key in prior.keys) key: ''},
                    'whitespace' => {for (final key in prior.keys) key: ' \n'},
                    'missing' => null,
                    'utf8' => {...prior, 'past_story': '한' * 1366},
                    _ => prior,
                  };
            final payload = summaryOnly
                ? candidate
                : {
                    'segments': [
                      {'id': 0, 'text': 'one'},
                      {'id': 1, 'text': 'two'},
                    ],
                    'context_snapshot': candidate,
                  };
            final content = compatible && !summaryOnly
                ? 'translated'
                : jsonEncode(payload);
            final reply = response(aiApiCompatibleGlitch, content);
            if (failSummary && summaryOutput && failure == 'length') {
              reply['choices'][0]['finish_reason'] = 'length';
            }
            request.response.write(jsonEncode(reply));
            await request.response.close();
          });
          aiApiEndpointsGlitch[aiApiCompatibleGlitch] = Uri.parse(
            'http://127.0.0.1:${server.port}/v1/',
          );
          aiApiPresetKeyGlitch(aiApiCompatibleGlitch, 'fixture');
          await aiApiSettingGlitch.save(
            const AiApiSettingGlitch(
              models: {aiApiCompatibleGlitch: 'fixture'},
            ),
          );
          final chapter = Chapter(id: 42, mangaId: 7, name: 'one');
          final setting = PageTranslateSettingGlitch(
            translator: aiApiCompatibleGlitch,
            source: 'ja',
            target: 'ko',
            compatible: compatible,
            consistencySummary: true,
          );
          Future<List<TranslatedBlockGlitch>> read(int page) =>
              translatePageGlitch(
                file.path,
                source: 'ja',
                target: 'ko',
                translator: aiApiCompatibleGlitch,
                compatible: compatible,
                consistencySummary: true,
                contextChapter: chapter,
                cacheOwner: '7:42',
                chapter: 'one',
                page: page,
              );
          for (var page = 0; page < 23; page++) {
            await read(page);
          }
          failSummary = true;
          if (!compatible && failure == 'length') {
            await expectLater(read(23), throwsA(isA<HttpException>()));
          } else {
            expect(await read(23), hasLength(2));
            final calls = (translations, summaries);
            await read(23);
            expect((translations, summaries), calls);
          }
          if (compatible) {
            expect(summaries, 0);
            expect(translations, 48);
            expect(
              await storedTranslationSummaryGlitch(
                chapter,
                24,
                false,
                setting,
                const Locale('ko'),
              ),
              isNull,
            );
            return;
          }
          final contextFile = Directory('${dir.path}/glitch_translate')
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.json'))
              .firstWhere((f) {
                final value = jsonDecode(f.readAsStringSync());
                return value is Map && value['snapshots'] is List;
              });
          final state = jsonDecode(await contextFile.readAsString()) as Map;
          final snapshots = state['snapshots'] as List;
          expect(snapshots, hasLength(23));
          if (failure == 'empty') {
            final last = snapshots.last as Map;
            snapshots.add({
              ...last,
              'through': 23,
              'basedOn': sha256
                  .convert(utf8.encode(jsonEncode(last)))
                  .toString(),
              'snapshot': {for (final key in prior.keys) key: ' \n'},
              'evidence': List.generate(24, (index) => index),
            });
            await contextFile.writeAsString(jsonEncode(state));
            failSummary = false;
            successfulSnapshot = {...prior, 'past_story': 'future event'};
            await read(24);
          }
          final calls = (translations, summaries);
          final noNetwork = _NoNetwork();
          HttpOverrides.global = noNetwork;
          expect(
            await storedTranslationSummaryGlitch(
              chapter,
              24,
              false,
              setting,
              const Locale('ko'),
            ),
            prior,
          );
          expect(
            await storedTranslationSummaryGlitch(
              chapter,
              22,
              false,
              setting,
              const Locale('ko'),
            ),
            prior,
          );
          if (failure == 'empty') await read(24);
          expect((translations, summaries), calls);
          expect(noNetwork.calls, 0);
        },
      );
    }
  }

  for (final pageCount in [10, 60]) {
    test(
      '$pageCount page snapshots stay scoped across boundary revisits',
      () async {
        var requests = 0;
        final server = await serveGlitch((request) async {
          if (request.uri.path == '/v1/capabilities') {
            request.response.statusCode = 404;
          } else {
            final body =
                jsonDecode(await utf8.decoder.bind(request).join()) as Map;
            final prompt = messages(body, 'openai');
            if (requests == 0 || requests == pageCount) {
              expect(prompt.user, isNot(contains('event-')));
            } else {
              expect(prompt.user, contains('event-$requests'));
              expect(prompt.user, isNot(contains('event-${requests + 1}')));
            }
            requests++;
            request.response.write(
              jsonEncode(
                response(
                  'openai',
                  jsonEncode({
                    'segments': [
                      {'id': 0, 'text': 'one'},
                      {'id': 1, 'text': 'two'},
                    ],
                    'context_snapshot': {
                      'character_profiles': 'speaker-$requests',
                      'speech_style': 'formal',
                      'past_story': 'event-$requests',
                    },
                  }),
                ),
              ),
            );
          }
          await request.response.close();
        });
        aiApiEndpointsGlitch['openai'] = Uri.parse(
          'http://127.0.0.1:${server.port}/v1/',
        );
        aiApiPresetKeyGlitch('openai', 'test');
        await aiApiSettingGlitch.save(
          const AiApiSettingGlitch(mangaInstructions: 'first rule'),
        );
        final chapter = Chapter(id: 42, mangaId: 7, name: 'one');
        Future<List<TranslatedBlockGlitch>> read(int page) =>
            translatePageGlitch(
              file.path,
              source: 'ja',
              target: 'ko',
              translator: 'openai',
              consistencySummary: true,
              contextChapter: chapter,
              pageCount: pageCount,
              cacheOwner: '7:42',
              chapter: 'one',
              page: page,
            );
        for (var page = 0; page < pageCount; page++) {
          if (page == 20) {
            final queue = TranslatePrefetchGlitch();
            final ready = Completer<void>();
            void changed() {
              final stages = translateQueueStatusGlitch.value;
              if (stages.length == 10 &&
                  stages.every((s) => s == TranslateStageGlitch.ready) &&
                  !ready.isCompleted) {
                ready.complete();
              }
            }

            translateQueueStatusGlitch.addListener(changed);
            try {
              queue.configure(
                amount: 10,
                setting: const PageTranslateSettingGlitch(
                  enabled: true,
                  translator: 'openai',
                  source: 'ja',
                  target: 'ko',
                  consistencySummary: true,
                ),
                locale: const Locale('ko'),
                start: 19,
              );
              for (var index = 20; index < 30; index++) {
                queue.maybeAdd(
                  index: index,
                  startIdx: 19,
                  path: file.path,
                  page: UChapDataPreload(
                    chapter,
                    null,
                    null,
                    true,
                    null,
                    index,
                    null,
                    index,
                  ),
                );
              }
              await ready.future.timeout(const Duration(seconds: 5));
            } finally {
              translateQueueStatusGlitch.removeListener(changed);
              queue.reset();
            }
          }
          await read(page);
        }
        for (final page in [
          0,
          1,
          9,
          if (pageCount > 26) ...[21, 22, 23, 24, 25, 50],
          pageCount - 1,
          1,
          0,
        ]) {
          await read(page);
        }
        final noNetwork = _NoNetwork();
        HttpOverrides.global = noNetwork;
        for (final page in [
          0,
          1,
          9,
          if (pageCount > 26) ...[21, 22, 23, 24, 25, 50],
          pageCount - 1,
        ]) {
          final saved = await storedTranslationSummaryGlitch(
            chapter,
            page,
            false,
            const PageTranslateSettingGlitch(
              translator: "openai",
              source: "ja",
              target: "ko",
              consistencySummary: true,
            ),
            const Locale("ko"),
          );
          expect(saved?["past_story"], page == 0 ? null : "event-$page");
        }
        expect(noNetwork.calls, 0);
        HttpOverrides.global = null;
        expect(requests, pageCount);
        final states = <Map>[];
        await for (final entry in Directory(
          '${dir.path}/glitch_translate',
        ).list()) {
          if (entry is! File || !entry.path.endsWith('.json')) continue;
          final value = jsonDecode(await entry.readAsString());
          if (value is Map && value['snapshots'] is List) states.add(value);
        }
        expect(states, hasLength(1));
        final snapshots = states.single['snapshots'] as List;
        expect(snapshots, hasLength(pageCount));
        for (var page = 0; page < pageCount; page++) {
          expect(snapshots[page]['through'], page);
          expect(
            snapshots[page]['snapshot']['past_story'],
            'event-${page + 1}',
          );
          expect(snapshots[page]['evidence'], [
            [0, page],
          ]);
        }
        await aiApiSettingGlitch.save(
          const AiApiSettingGlitch(mangaInstructions: 'changed rule'),
        );
        await read(0);
        expect(requests, pageCount + 1);
      },
    );
  }

  test('compatibility ignores old both-on cache and summaries, then restores summary mode', () async {
    final prompts = <({String system, String user})>[];
    final server = await serveGlitch((request) async {
      if (request.method == 'GET') {
        request.response.statusCode = 404;
      } else {
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        final prompt = messages(body, aiApiCompatibleGlitch);
        prompts.add(prompt);
        final plain = prompt.system.contains('plain text');
        final content = plain
            ? 'plain-result'
            : jsonEncode({
                'segments': [
                  {'id': 0, 'text': 'one'},
                  {'id': 1, 'text': 'two'},
                ],
                'context_snapshot': {
                  'character_profiles': 'saved-profile',
                  'speech_style': '',
                  'past_story': 'saved-story',
                },
              });
        request.response.write(
          jsonEncode(response(aiApiCompatibleGlitch, content)),
        );
      }
      await request.response.close();
    });
    aiApiEndpointsGlitch[aiApiCompatibleGlitch] = Uri.parse(
      'http://127.0.0.1:${server.port}/v1/',
    );
    aiApiPresetKeyGlitch(aiApiCompatibleGlitch, 'fixture');
    const ai = AiApiSettingGlitch(models: {aiApiCompatibleGlitch: 'fixture'});
    await aiApiSettingGlitch.save(ai);
    final chapter = Chapter(id: 2, mangaId: 1, name: 'one');
    const setting = PageTranslateSettingGlitch(
      source: 'ja',
      target: 'ko',
      translator: aiApiCompatibleGlitch,
      consistencySummary: true,
    );
    Future<List<TranslatedBlockGlitch>> read(int page, bool compatible) =>
        translatePageGlitch(
          file.path,
          source: 'ja',
          target: 'ko',
          translator: aiApiCompatibleGlitch,
          compatible: compatible,
          consistencySummary: true,
          contextChapter: chapter,
          cacheOwner: '1:2',
          chapter: 'one',
          page: page,
        );
    await read(0, false);
    final saved = await storedTranslationSummaryGlitch(
      chapter,
      1,
      false,
      setting,
      const Locale('ko'),
    );
    expect(saved?['past_story'], 'saved-story');
    final providerContext = jsonEncode([
      aiApiTranslateContextGlitch(
        ai,
        aiApiCompatibleGlitch,
        ai.mangaInstructions,
      ),
      sha256.convert(utf8.encode('fixture')).toString(),
    ]);
    final oldContext = PageContextGlitch.forChapter(chapter, [
      'ja',
      'ko',
      providerContext,
      true,
    ])!;
    await oldContext.record(
      0,
      ['old-source'],
      ['old-target'],
      (_, _) async => saved!,
      GlitchRequestCancellation(),
    );
    final snapshot = await oldContext.before(1);
    final previous = await oldContext.previous(1);
    final oldKey = jsonEncode([
      'context-v2',
      true,
      providerContext,
      '1:2',
      'one',
      1,
      true,
      snapshot,
      await oldContext.evidenceBefore(1),
      previous?.source,
      previous?.target,
    ]);
    final digest = sha256.convert(file.readAsBytesSync()).toString();
    final cacheHash = sha256.convert(
      utf8.encode(
        jsonEncode(['page-v2', digest, 'ja', 'ko', 'platform', oldKey]),
      ),
    );
    final oldCache = File('${dir.path}/glitch_translate/$cacheHash.json');
    oldCache.writeAsStringSync(
      jsonEncode([
        TranslatedBlockGlitch(
          const Rect.fromLTWH(.1, .1, .1, .1),
          'old-source',
          'old-summary-result',
        ).toJson(),
      ]),
    );
    final oldBytes = oldCache.readAsBytesSync();
    expect((await read(1, true)).map((b) => b.target), [
      'plain-result',
      'plain-result',
    ]);
    expect(prompts, hasLength(3));
    for (final prompt in prompts.skip(1)) {
      expect(prompt.user, isNot(contains('saved-profile')));
      expect(prompt.user, isNot(contains('old-source')));
      expect(
        prompt.system,
        isNot(contains('Also return a "context_snapshot"')),
      );
    }
    expect(
      await storedTranslationSummaryGlitch(
        chapter,
        1,
        false,
        setting.copyWith(compatible: true),
        const Locale('ko'),
      ),
      isNull,
    );
    await read(1, true);
    expect(prompts, hasLength(3));
    expect(oldCache.readAsBytesSync(), oldBytes);
    expect(await oldContext.before(1), snapshot);
    expect(
      await storedTranslationSummaryGlitch(
        chapter,
        1,
        false,
        setting,
        const Locale('ko'),
      ),
      saved,
    );
    await read(1, false);
    expect(prompts.last.user, contains('saved-profile'));
  });

  for (final provider in aiApiProvidersGlitch) {
    for (final compatible in [false, true]) {
      for (final summaryEnabled in [false, true]) {
        test(
          'Assistant-free manga $provider compatible=$compatible summary=$summaryEnabled: instructions, cumulative context, sharing, cache and summary failure',
          () async {
            var summaries = 0;
            var translations = 0;
            final entered = Completer<void>(), release = Completer<void>();
            var hold = false;
            final prompts = <String>[];
            final server = await serveGlitch((request) async {
              if (request.uri.path == '/v1/capabilities') {
                expect(compatible, false);
                request.response.write(
                  '{"local_api":{"response_formats":["json_object"]}}',
                );
                await request.response.close();
                return;
              }
              expect(request.uri.path, endpoint(provider));
              final body =
                  jsonDecode(await utf8.decoder.bind(request).join()) as Map;
              final prompt = messages(body, provider);
              final summary =
                  prompt.system.contains('Create a cumulative reference') &&
                  !prompt.system.contains('professional');
              String content;
              if (summary) {
                expect(body.containsKey('response_format'), false);
                summaries++;
                if (summaries == 2) {
                  request.response
                    ..statusCode = 502
                    ..write('{}');
                  await request.response.close();
                  return;
                }
                content = jsonEncode({
                  'character_profiles': 'past-profile',
                  'speech_style': 'past-style',
                  'past_story': 'past-events',
                });
              } else {
                expect(prompt.system, contains('custom manga rule'));
                expect(prompt.system, contains('never use future events'));
                expect(prompt.system, isNot(contains('past-profile')));
                if (compatible) {
                  expect(body.containsKey('response_format'), false);
                }
                translations++;
                if (hold) {
                  if (!entered.isCompleted) entered.complete();
                  await release.future;
                }
                prompts.add(prompt.user);
                content = compatible
                    ? 'one'
                    : jsonEncode({
                        'segments': [
                          {'id': 0, 'text': 'one'},
                          {'id': 1, 'text': 'two'},
                        ],
                        'context_snapshot': {
                          'character_profiles': 'past-profile',
                          'speech_style': 'past-style',
                          'past_story': 'past-events',
                        },
                      });
              }
              request.response.write(jsonEncode(response(provider, content)));
              await request.response.close();
            });
            aiApiEndpointsGlitch[provider] = Uri.parse(
              'http://127.0.0.1:${server.port}/v1/',
            );
            aiApiPresetKeyGlitch(provider, 'test');
            await aiApiSettingGlitch.save(
              AiApiSettingGlitch(
                models: {provider: 'model'},
                mangaInstructions: 'custom manga rule',
              ),
            );
            Chapter contextChapter(String owner) => Chapter(
              id: int.parse(owner.split(':').last),
              mangaId: int.parse(owner.split(':').first),
              name: 'one',
            );
            Future<List<TranslatedBlockGlitch>> read(
              int page, {
              String owner = '1:2',
            }) => translatePageGlitch(
              file.path,
              source: 'ja',
              target: 'ko',
              translator: provider,
              compatible: compatible,
              consistencySummary: summaryEnabled,
              cacheOwner: owner,
              contextChapter: contextChapter(owner),
              chapter: assistantChapterGlitch(contextChapter(owner)),
              page: page,
            );
            await read(0);
            final queue = TranslatePrefetchGlitch();
            final ready = Completer<void>();
            void changed() {
              if (translateQueueStatusGlitch.value.contains(
                    TranslateStageGlitch.ready,
                  ) &&
                  !ready.isCompleted) {
                ready.complete();
              }
            }

            translateQueueStatusGlitch.addListener(changed);
            try {
              queue.configure(
                amount: 1,
                setting: PageTranslateSettingGlitch(
                  enabled: true,
                  source: 'ja',
                  target: 'ko',
                  translator: provider,
                  compatible: compatible,
                  consistencySummary: summaryEnabled,
                ),
                locale: const Locale('ko'),
                start: 0,
              );
              queue.maybeAdd(
                index: 1,
                startIdx: 0,
                path: file.path,
                page: UChapDataPreload(
                  contextChapter('1:2'),
                  null,
                  null,
                  true,
                  null,
                  1,
                  null,
                  1,
                ),
              );
              await ready.future.timeout(const Duration(seconds: 3));
            } finally {
              translateQueueStatusGlitch.removeListener(changed);
              queue.reset();
            }
            for (var page = 1; page < 4; page++) {
              await read(page);
            }
            expect(summaries, 0);
            expect(prompts.first, isNot(contains('past-profile')));
            expect(
              prompts.last.contains('past-profile'),
              summaryEnabled && !compatible,
            );
            await read(0);
            expect(translations, compatible ? 8 : 4);
            await Future.wait([read(4), read(4)]);
            expect(translations, compatible ? 10 : 5);
            expect(
              prompts.last.contains('past-profile'),
              summaryEnabled && !compatible,
            );
            for (var page = 5; page < 8; page++) {
              expect(await read(page), hasLength(2));
            }
            expect(summaries, 0);
            expect(await read(8), hasLength(2));
            expect(
              prompts.last.contains('past-profile'),
              summaryEnabled && !compatible,
            );
            await read(9, owner: '2:2');
            expect(prompts.last, isNot(contains('past-profile')));
            expect(summaries, 0);
            final beforeRevisit = translations;
            for (final page in [1, 3, 2, 0, 1]) {
              await read(page);
            }
            expect(translations, beforeRevisit);
            hold = true;
            final futurePage = read(10);
            await entered.future;
            final requestsAtHit = translations;
            final cachedPage = read(1);
            Future<List<TranslatedBlockGlitch>>? laterPage;
            try {
              await cachedPage.timeout(const Duration(seconds: 2));
              expect(translations, requestsAtHit);
              if (summaryEnabled && !compatible) {
                laterPage = read(11);
                await Future<void>.delayed(const Duration(milliseconds: 50));
                expect(translations, requestsAtHit);
              }
            } finally {
              release.complete();
              await Future.wait([futurePage, cachedPage, ?laterPage]);
            }
          },
        );
      }
    }
    for (final summaryEnabled in [false, true]) {
      test(
        'Assistant-free novel $provider summary=$summaryEnabled: full HTML path, custom and common rules, previous batch and fresh chapter isolation',
        () async {
          final users = <String>[];
          final server = await serveGlitch((request) async {
            if (request.uri.path == '/v1/capabilities') {
              request.response.statusCode = 404;
              await request.response.close();
              return;
            }
            expect(request.uri.path, endpoint(provider));
            final body =
                jsonDecode(await utf8.decoder.bind(request).join()) as Map;
            final prompt = messages(body, provider);
            expect(prompt.system, contains('custom novel rule'));
            expect(prompt.system, contains('narrative viewpoint'));
            expect(prompt.system, contains('blank lines'));
            expect(prompt.system, contains('never use future events'));
            users.add(prompt.user);
            final text = prompt.user.substring(
              prompt.user.lastIndexOf('{"segments"'),
            );
            final payload = jsonDecode(text) as Map<String, dynamic>;
            if (summaryEnabled) {
              payload['context_snapshot'] = {
                'character_profiles': 'known-profile',
                'speech_style': 'known-style',
                'past_story': 'known-story',
              };
            }
            expect(
              prompt.system.contains('Also return a "context_snapshot"'),
              summaryEnabled,
            );
            request.response.write(
              jsonEncode(response(provider, jsonEncode(payload))),
            );
            await request.response.close();
          });
          aiApiEndpointsGlitch[provider] = Uri.parse(
            'http://127.0.0.1:${server.port}/v1/',
          );
          aiApiPresetKeyGlitch(provider, 'test');
          await aiApiSettingGlitch.save(
            AiApiSettingGlitch(
              models: {provider: 'model'},
              novelInstructions: 'custom novel rule',
            ),
          );
          final manga = Manga.fromJson({
            'id': 30,
            'favorite': true,
            'name': 'novel',
            'source': 'test',
            'lang': 'ja',
            'status': 0,
            'itemType': 2,
          });
          final first = Chapter(id: 31, mangaId: 30, name: 'Chapter 1')
            ..manga.value = manga;
          final second = Chapter(id: 32, mangaId: 30, name: 'Chapter 2')
            ..manga.value = manga;
          database = await Isar.open(
            [MangaSchema, ChapterSchema],
            directory: dir.path,
            name: 'context-fixture',
          );
          await database!.writeTxn(() async {
            await database!.mangas.put(manga);
            await database!.chapters.putAll([first, second]);
            await first.manga.save();
            await second.manga.save();
          });
          await manga.chapters.load();
          final contextKeys = <String>[];
          Future<String> translate(String html, {Chapter? chapter}) =>
              translateNovelHtmlGlitch(
                html,
                url: '',
                token: '',
                translator: provider,
                consistencySummary: summaryEnabled,
                contextChapter: chapter ?? first,
                onContext: contextKeys.add,
                source: 'ja',
                target: 'ko',
                cancellation: GlitchRequestCancellation(),
              );
          final html = List.generate(
            34,
            (i) => '<p>「paragraph $i」\n\nvoice</p>',
          ).join();
          final translated = await translate(html);
          expect(
            parser.parse(translated).querySelectorAll('p').map((p) => p.text),
            parser.parse(html).querySelectorAll('p').map((p) => p.text),
          );
          expect(users, hasLength(2));
          expect(users.first, isNot(contains('Previous passage')));
          expect(users.last, contains('paragraph 31'));
          expect(users.last, contains('Previous passage'));
          final setting = PageTranslateSettingGlitch(
            translator: provider,
            consistencySummary: summaryEnabled,
            source: 'ja',
            target: 'ko',
          );
          final noLookupNetwork = _NoNetwork();
          HttpOverrides.global = noLookupNetwork;
          expect(
            await storedTranslationSummaryGlitch(
              first,
              0,
              true,
              setting,
              const Locale('ko'),
            ),
            isNull,
          );
          final reference = await storedTranslationSummaryGlitch(
            second,
            0,
            true,
            setting,
            const Locale('ko'),
          );
          expect(reference != null, summaryEnabled);
          expect(noLookupNetwork.calls, 0);
          HttpOverrides.global = null;
          await translate('<p>earlier chapter</p>', chapter: second);
          expect(users.last, isNot(contains('Previous passage')));
          expect(users.last.contains('known-profile'), summaryEnabled);
          final pendingFirst = translate('<p>changed first chapter</p>');
          final beforeWaiting = (await novelContextGlitch(
            second,
            provider,
            'ja',
            'ko',
            '',
            '',
            summaryEnabled,
          )).key;
          final pendingSecond = translate(
            '<p>following chapter</p>',
            chapter: second,
          );
          await Future.wait([pendingFirst, pendingSecond]);
          final actualContext = (await novelContextGlitch(
            second,
            provider,
            'ja',
            'ko',
            '',
            '',
            summaryEnabled,
          )).key;
          expect(contextKeys.last, actualContext);
          if (summaryEnabled) expect(contextKeys.last, isNot(beforeWaiting));
          final long = '${'あ' * 1199}\n\n${'い' * 1201}';
          expect(
            parser
                .parse(await translate('<p>$long</p>'))
                .querySelector('p')!
                .text,
            long,
          );
        },
      );
    }
  }
  for (final (supported, enabled, combined, compatible) in [
    (false, false, false, true),
    (true, false, false, true),
    (true, true, false, true),
    (true, true, false, false),
    (true, true, true, false),
  ]) {
    test(
      'managed page path capability=$supported summary=$enabled combined=$combined compatible=$compatible: first page, separate snapshot, and old-server isolation',
      () async {
        var summaries = 0;
        var hold = false;
        final entered = Completer<void>(), release = Completer<void>();
        final requests = <Map>[];
        final server = await serveGlitch((request) async {
          expect(request.headers.value('authorization'), 'Bearer token');
          Object reply;
          if (request.uri.path == '/v1/health') {
            reply = {
              'ok': true,
              'translate_model': 'gemma4-e4b',
              if (supported) ...{
                'translate_context_policies': ['explicit_previous_v1'],
                if (combined) 'translate_context_outputs': ['snapshot_v1'],
                'translate_context_snapshot_versions': ['stateless_summary_v1'],
                'translate_context_summary': {
                  'version': 'stateless_summary_v1',
                  'model': 'gemma4-e4b',
                  'available': true,
                },
              },
            };
          } else {
            final body =
                jsonDecode(await utf8.decoder.bind(request).join()) as Map;
            if (request.uri.path == '/v1/translate/context-summary') {
              summaries++;
              expect(body['pairs'], [
                {'text': 'first', 'translation': 'translated'},
                {'text': 'second', 'translation': 'translated'},
              ]);
              reply = {
                'model': 'gemma4-e4b',
                'snapshot': {
                  'character_profiles': 'Mina',
                  'speech_style': 'formal',
                  'past_story': 'past',
                },
              };
            } else {
              expect(request.uri.path, '/v1/translate/manga');
              requests.add(body);
              if (hold) {
                if (!entered.isCompleted) entered.complete();
                await release.future;
              }
              expect(body['texts'], hasLength(compatible ? 1 : 2));
              expect(body['context_output'], combined ? 'snapshot_v1' : null);
              if (combined) expect(body['model'], 'gemma4-e4b');
              if (!enabled || compatible) {
                expect(body.containsKey('previous'), false);
                expect(body.containsKey('context_snapshot'), false);
              }
              if (supported) {
                expect(body['context_policy'], 'explicit_previous_v1');
              } else {
                expect(body.containsKey('context_policy'), false);
                expect(body.containsKey('context_snapshot'), false);
                expect(body.containsKey('series'), false);
              }
              reply = {
                'texts': [for (final _ in body['texts']) 'translated'],
                if (combined)
                  'context_snapshot': {
                    'character_profiles': 'Mina',
                    'speech_style': 'formal',
                    'past_story': 'past',
                  },
                'model': 'gemma4-e4b',
              };
            }
          }
          request.response.write(jsonEncode(reply));
          await request.response.close();
        });
        RemoteUpscaleConfigStoreGlitch.current = RemoteUpscaleConfigGlitch(
          url: 'http://127.0.0.1:${server.port}',
          token: 'token',
        );
        Future<List<TranslatedBlockGlitch>> read(int page) =>
            translatePageGlitch(
              file.path,
              source: 'ja',
              target: 'ko',
              translator: 'assistant',
              compatible: compatible,
              consistencySummary: enabled,
              cacheOwner: '1:2',
              series: 'work',
              chapter: 'one',
              page: page,
            );
        for (var page = 0; page < 5; page++) {
          await read(page);
        }
        expect(requests, hasLength(compatible ? 10 : 5));
        expect(requests.first.containsKey('previous'), false);
        expect(summaries, enabled && !compatible && !combined ? 5 : 0);
        expect(
          requests.last.containsKey('context_snapshot'),
          enabled && !compatible,
        );
        if (enabled && !compatible) {
          expect(requests[compatible ? 2 : 1]['previous'], {
            'text': 'second',
            'translation': 'translated',
          });
        }
        hold = true;
        final futurePage = read(5);
        await entered.future;
        final count = requests.length, summaryCount = summaries;
        final cached = read(1);
        try {
          await cached.timeout(const Duration(seconds: 2));
          expect(requests.length, count);
          expect(summaries, summaryCount);
        } finally {
          release.complete();
          await Future.wait([futurePage, cached]);
        }
      },
    );
  }
}
