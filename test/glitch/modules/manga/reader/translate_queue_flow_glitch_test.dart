import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart';
import 'package:path_provider/path_provider.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/manga/reader/page_translate_overlay_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_status_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_context_glitch.dart';
import 'package:mangayomi/glitch/providers/ocr_compute_units_glitch.dart';
import 'package:mangayomi/glitch/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/subsampling_scale_image_view.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/shiori.dart';

import '../../../services/translate/device_ocr_fake_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
  @override
  Future<String?> getApplicationDocumentsPath() async => '$path/docs';
  @override
  Future<String?> getApplicationCachePath() async => '$path/cache';
  @override
  Future<String?> getTemporaryPath() async => '$path/tmp';
}

class _Setting extends PageTranslateNotifierGlitch {
  _Setting(this.value);
  final PageTranslateSettingGlitch value;
  @override
  Future<PageTranslateSettingGlitch> build() async => value;
}

class _Crop extends CropBordersState {
  @override
  bool build() => false;
}

class _Controller extends SubsamplingScaleImageViewController {
  @override
  bool get isReady => true;
  @override
  Size get imageSize => const Size(400, 600);
  @override
  double get scale => 1;
  @override
  Offset get translation => Offset.zero;
}

class _Server {
  _Server(this.ocrGates);
  final Map<int, Completer<void>> ocrGates;
  final ocrOrder = <String>[];
  final translated = <String>[];
  final summaries = <String>[];
  final translationGates = <String, Completer<void>>{};
  final prompts = <String>[];
  final failures = <String, int>{};
  var ocrInFlight = 0, ocrMaxInFlight = 0;

  Future<void> handle(HttpRequest request) async {
    if (request.uri.path == '/v1/health') {
      request.response.write(jsonEncode({'ok': true}));
      await request.response.close();
      return;
    }
    if (request.uri.path == '/v1/capabilities') {
      request.response.statusCode = 404;
      await request.response.close();
      return;
    }
    final body = jsonDecode(await utf8.decoder.bind(request).join());
    final response = request.response..headers.contentType = ContentType.json;
    String segments(List<String> texts) => jsonEncode({
      'segments': [
        for (var i = 0; i < texts.length; i++)
          {'id': i, 'text': 't-${texts[i]}'},
      ],
    });
    List<String> prompted(String user) => [
      for (final m in RegExp(r'"text":"(p\d+)"').allMatches(user)) m.group(1)!,
    ];
    Future<void> translate(
      List<String> texts,
      Object Function(List<String>) reply,
    ) async {
      translated.add(texts.join(','));
      await translationGates[texts.join(',')]?.future;
      if (texts.any((text) {
        final remaining = failures[text] ?? 0;
        if (remaining == 0) return false;
        failures[text] = remaining - 1;
        return true;
      })) {
        response.statusCode = HttpStatus.internalServerError;
      } else {
        response.write(jsonEncode(reply(texts)));
      }
    }

    switch (request.uri.path) {
      case '/v1/ocr/page':
        final page = body['page'] as int;
        ocrOrder.add('p$page');
        ocrInFlight++;
        ocrMaxInFlight = max(ocrMaxInFlight, ocrInFlight);
        await ocrGates[page]?.future;
        ocrInFlight--;
        response.write(
          jsonEncode({
            'blocks': [
              {
                'rect': [.1, .1, .2, .3],
                'text': 'p$page',
              },
            ],
          }),
        );
      case '/v1/translate/manga':
        await translate(
          (body['texts'] as List).cast<String>(),
          (texts) => {
            'texts': [for (final t in texts) 't-$t'],
          },
        );
      case '/v1/responses':
        await translate(
          prompted(body['input'][1]['content'] as String),
          (texts) => {
            'status': 'completed',
            'output': [
              {
                'type': 'message',
                'content': [
                  {'type': 'output_text', 'text': segments(texts)},
                ],
              },
            ],
          },
        );
      case '/v1/messages':
        await translate(
          prompted(body['messages'][0]['content'] as String),
          (texts) => {
            'stop_reason': 'end_turn',
            'content': [
              {'type': 'text', 'text': segments(texts)},
            ],
          },
        );
      case '/v1/chat/completions':
        final system = body['messages'][0]['content'] as String;
        final user = body['messages'][1]['content'] as String;
        final snapshot = {
          'character_profiles': 'Mina',
          'speech_style': 'formal',
          'past_story': 'past-${translated.length}',
        };
        if (system.startsWith('Create a cumulative reference')) {
          summaries.add(user);
          response.write(
            jsonEncode({
              'choices': [
                {
                  'finish_reason': 'stop',
                  'message': {'content': jsonEncode(snapshot)},
                },
              ],
            }),
          );
          break;
        }
        final plain = system.contains('as plain text');
        prompts.add(user);
        await translate(
          plain ? [user.split('\n').last] : prompted(user),
          (texts) => {
            'choices': [
              {
                'finish_reason': 'stop',
                'message': {
                  'content': plain
                      ? 't-${texts.single}'
                      : jsonEncode({
                          ...jsonDecode(segments(texts)) as Map,
                          if (system.contains(
                            'Also return a "context_snapshot"',
                          ))
                            'context_snapshot': snapshot,
                        }),
                },
              },
            ],
          },
        );
      default:
        response.statusCode = HttpStatus.notFound;
    }
    try {
      await response.close();
    } catch (_) {}
  }
}

void main() {
  setUp(() {
    pageTranslationCacheGlitch = PageTranslationCacheGlitch(
      getApplicationSupportDirectory,
    );
  });
  late Directory directory;
  late PathProviderPlatform previousPaths;
  late RemoteUpscaleConfigGlitch previousConfig;
  late HttpOverrides? previousHttp;
  late Map<String, Uri> endpoints;
  late HttpServer server;
  late _Server fake;
  late DeviceOcrFakeGlitch device;
  late WidgetTester tester;
  const channel = MethodChannel('glitch/page_translate');
  late Map<int, Completer<void>> platformGates;
  late List<String> platformOrder, platformTranslated;
  final platformTexts = <int, String>{};

  UChapDataPreload page(int i) => UChapDataPreload(
    null,
    null,
    null,
    true,
    null,
    i,
    null,
    i,
    localImagePath: '${directory.path}/p$i.png',
  );

  Future<void> tick() async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1)),
    );
    await tester.pump();
  }

  Future<void> until(bool Function() done, {int limit = 10000}) async {
    for (var i = 0; i < limit && !done(); i++) {
      await tick();
    }
    expect(done(), isTrue);
  }

  Color currentDot() => tester
      .widget<ShioriStatusDot>(
        find.byKey(const ValueKey('translate-current-stage')),
      )
      .color;

  Future<void> pumpOverlay(
    PageTranslateSettingGlitch setting,
    Widget overlay,
  ) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        pageTranslateProviderGlitch.overrideWith(() => _Setting(setting)),
        cropBordersStateProvider.overrideWith(_Crop.new),
      ],
      child: MaterialApp(builder: BotToastInit(), home: overlay),
    ),
  );

  Future<void> pumpPages(
    PageTranslateSettingGlitch setting,
    ValueNotifier<UChapDataPreload> current,
  ) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        effectivePageTranslateProviderGlitch(7)
            .overrideWithValue(AsyncData(setting)),
        cropBordersStateProvider.overrideWith(_Crop.new),
      ],
      child: MaterialApp(
        builder: BotToastInit(),
        home: ValueListenableBuilder(
          valueListenable: current,
          builder: (_, data, _) => PageTranslateOverlayGlitch(
            data: data,
            image: FileImage(
              File(data.resolvedFilePath ?? data.localImagePath!),
            ),
            controller: _Controller(),
          ),
        ),
      ),
    ),
  );

  Future<void> cleanup() async {
    for (final gate in fake.translationGates.values) {
      if (!gate.isCompleted) gate.complete();
    }
    for (final gate in [...fake.ocrGates.values, ...device.gates.values]) {
      if (!gate.isCompleted) gate.complete();
    }
    for (final gate in platformGates.values) {
      if (!gate.isCompleted) gate.complete();
    }
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      null,
    );
    pageTranslatePlatformGlitch =
        Platform.isIOS || Platform.isMacOS || Platform.isAndroid;
    await server.close(force: true);
    await device.uninstall();
    assistantClientResetGlitch();
    aiApiEndpointsGlitch = endpoints;
    aiApiPresetKeyGlitch(null);
    PathProviderPlatform.instance = previousPaths;
    RemoteUpscaleConfigStoreGlitch.current = previousConfig;
    HttpOverrides.global = previousHttp;
    translateForegroundGlitch.value = 0;
    translateQueueStatusGlitch.value = const [];
    directory.deleteSync(recursive: true);
  }

  Future<void> prepare() async {
    directory = Directory.systemTemp.createTempSync('translate-queue');
    for (var i = 0; i < 4; i++) {
      File('${directory.path}/p$i.png').writeAsBytesSync([i + 1]);
    }
    previousPaths = PathProviderPlatform.instance;
    previousConfig = RemoteUpscaleConfigStoreGlitch.current;
    previousHttp = HttpOverrides.current;
    endpoints = {...aiApiEndpointsGlitch};
    HttpOverrides.global = null;
    PathProviderPlatform.instance = _Paths(directory.path);
    fake = _Server({});
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) => unawaited(fake.handle(request)));
    final base = 'http://127.0.0.1:${server.port}';
    RemoteUpscaleConfigStoreGlitch.current = RemoteUpscaleConfigGlitch(
      url: base,
    );
    for (final provider in ['openai', 'claude']) {
      aiApiEndpointsGlitch[provider] = Uri.parse('$base/v1/');
      aiApiPresetKeyGlitch(provider, 'sk-test');
    }
    aiApiPresetKeyGlitch(aiApiCompatibleGlitch, '');
    await tester.runAsync(() async {
      device = await DeviceOcrFakeGlitch.install();
      await Zone.root.run(aiApiSettingGlitch.load);
      await Zone.root.run(
        () => aiApiSettingGlitch.save(
          AiApiSettingGlitch(
            models: {aiApiCompatibleGlitch: 'local'},
            compatibleUrl: '$base/v1/',
          ),
        ),
      );
    });
    pageTranslatePlatformGlitch = true;
    platformGates = {};
    platformOrder = [];
    platformTranslated = [];
    platformTexts.clear();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      switch (call.method) {
        case 'supported':
          return true;
        case 'recognize':
          final page = RegExp(r'p(\d+)\.png$')
              .firstMatch(call.arguments['source'] as String)!
              .group(1)!;
          platformOrder.add('p$page');
          await platformGates[int.parse(page)]?.future;
          return [
            {
              'x': .1,
              'y': .1,
              'w': .2,
              'h': .1,
              'text': platformTexts[int.parse(page)] ?? 'p$page',
            },
          ];
        case 'translate':
          final texts = (call.arguments['texts'] as List).cast<String>();
          platformTranslated.add(texts.join(','));
          return [for (final t in texts) 't-$t'];
        default:
          return null;
      }
    });
    translateForegroundGlitch.value = 0;
    addTearDown(cleanup);
  }

  void gate(String ocr, int i) => switch (ocr) {
    PageTranslateSettingGlitch.ocrDevice =>
      device.gates['p$i.png'] = Completer<void>(),
    PageTranslateSettingGlitch.ocrPlatform =>
      platformGates[i] = Completer<void>(),
    _ => fake.ocrGates[i] = Completer<void>(),
  };
  void release(String ocr, int i) => switch (ocr) {
    PageTranslateSettingGlitch.ocrDevice => device.gates['p$i.png']!.complete(),
    PageTranslateSettingGlitch.ocrPlatform => platformGates[i]!.complete(),
    _ => fake.ocrGates[i]!.complete(),
  };
  List<String> ocrOrder(String ocr) => switch (ocr) {
    PageTranslateSettingGlitch.ocrDevice => [
      for (final name in device.detected) name.split('.').first,
    ],
    PageTranslateSettingGlitch.ocrPlatform => platformOrder,
    _ => fake.ocrOrder,
  };
  const ocrs = [
    PageTranslateSettingGlitch.ocrPlatform,
    'assistant:nova',
    PageTranslateSettingGlitch.ocrDevice,
  ];

  testWidgets(
    'OCR loops are shortened before translation, including cached OCR',
    (t) async {
      tester = t;
      await prepare();
      final sound = 'K${'I' * 252}!';
      final normal = '${'HA' * 31} ${'A' * 63}';
      platformTexts[1] = '$sound $normal ${'ドン' * 32}';
      final expected = 'KIIIIII! $normal ${'ドン' * 6}';
      for (final target in ['ko', 'fr']) {
        final blocks = await t.runAsync(
          () => translatePageGlitch(
            '${directory.path}/p1.png',
            source: 'en',
            target: target,
          ),
        );
        expect(blocks!.single.source, expected);
      }
      expect(platformOrder, ['p1']);
      expect(platformTranslated, List.filled(2, expected));
    },
  );

  testWidgets(
    'a silent translation expires for both readers and lets the next page run',
    (t) async {
      tester = t;
      await prepare();
      fake.translationGates['p1'] = Completer<void>();
      const setting = PageTranslateSettingGlitch(
        enabled: true,
        source: 'en',
        target: 'ko',
        translator: aiApiCompatibleGlitch,
      );
      final queue = TranslatePrefetchGlitch()
        ..configure(
          amount: 2,
          setting: setting,
          locale: const Locale('ko'),
          start: 0,
        );
      addTearDown(queue.reset);
      for (final i in [1, 2]) {
        queue.maybeAdd(
          index: i,
          startIdx: 0,
          path: '${directory.path}/p$i.png',
          page: page(i),
        );
      }
      await until(() => fake.translated.isNotEmpty);
      final joined = expectLater(
        translatePageGlitch(
          '${directory.path}/p1.png',
          source: 'en',
          target: 'ko',
          translator: aiApiCompatibleGlitch,
          page: 1,
        ),
        throwsA(
          isA<HttpException>().having((e) => e.message, 'message', 'timeout'),
        ),
      );
      await t.pump(pageTranslationTimeoutGlitch);
      await until(
        () =>
            translateQueueStatusGlitch.value.last == TranslateStageGlitch.ready,
      );
      await joined;
      expect(
        translateQueueStatusGlitch.value.first,
        TranslateStageGlitch.failed,
      );
      expect(fake.translated, ['p1', 'p2']);
    },
  );

  for (final compatible in [false, true]) {
    for (final summary in [false, if (!compatible) true]) {
      for (final (destination, changed) in [
        (1, false),
        (6, false),
        (6, true),
      ]) {
        testWidgets(
          'cached overlay $destination precedes held middle prefetch plain=$compatible summary=$summary changed=$changed',
          (t) async {
            tester = t;
            await prepare();
            final chapter = Chapter(id: 42, mangaId: 7, name: 'one');
            final pages = [
              for (var i = 0; i < 11; i++) page(i)..chapter = chapter,
            ];
            final setting = PageTranslateSettingGlitch(
              enabled: true,
              source: 'ja',
              target: 'ko',
              translator: aiApiCompatibleGlitch,
              compatible: compatible,
              consistencySummary: summary,
            );
            for (var i = 0; i < pages.length; i++) {
              File('${directory.path}/p$i.png').writeAsBytesSync([i + 1]);
              var done = false;
              final work = translatePageGlitch(
                '${directory.path}/p$i.png',
                source: 'ja',
                target: 'ko',
                translator: aiApiCompatibleGlitch,
                compatible: compatible,
                consistencySummary: summary,
                contextChapter: chapter,
                chapter: 'one',
                cacheOwner: '7:42',
                page: i,
              ).whenComplete(() => done = true);
              await until(() => done);
              await work;
            }
            final files = Directory('${directory.path}/glitch_translate')
                .listSync()
                .whereType<File>();
            final missing = files.singleWhere((file) {
              final value = jsonDecode(file.readAsStringSync());
              return value is List && value.toString().contains('t-p5');
            });
            missing.deleteSync();
            if (changed) {
              File(pages[5].localImagePath!).writeAsBytesSync([99]);
              platformTexts[5] = 'p55';
            }
            final release = fake.translationGates[changed ? 'p55' : 'p5'] =
                Completer<void>();
            final current = ValueNotifier(pages.first);
            addTearDown(current.dispose);
            final queue = TranslatePrefetchGlitch();
            addTearDown(queue.reset);
            await pumpPages(setting, current);
            await until(() => currentDot() == Colors.greenAccent);
            queue.configure(
              amount: 10,
              setting: setting,
              locale: const Locale('ko'),
              start: 0,
            );
            for (var i = 1; i < 11; i++) {
              queue.maybeAdd(
                index: i,
                startIdx: 0,
                path: pages[i].localImagePath,
                page: pages[i],
              );
            }
            await until(() => fake.translated.length == 12);
            expect(translateQueueStatusGlitch.value.take(5), [
              ...List.filled(4, TranslateStageGlitch.ready),
              TranslateStageGlitch.translating,
            ]);
            final summaries = fake.summaries.length;
            try {
              current.value = pages[destination];
              await tester.pump();
              final stages = <TranslateStageGlitch>{};
              for (var i = 0; i < 200; i++) {
                stages.add(
                  tester
                      .widget<TranslateStatusGlitch>(
                        find.byType(TranslateStatusGlitch),
                      )
                      .current,
                );
                if (currentDot() == Colors.greenAccent) break;
                await tick();
              }
              expect(fake.translated, hasLength(12));
              expect(fake.summaries, hasLength(summaries));
              expect(release.isCompleted, false);
              expect(currentDot(), Colors.greenAccent);
              expect(find.text('t-p$destination'), findsOneWidget);
              expect(stages, {
                TranslateStageGlitch.preparing,
                TranslateStageGlitch.ready,
              });
              current.value = pages[5];
              await tick();
              await until(() => currentDot() == Colors.purpleAccent);
              expect(fake.translated, hasLength(12));
              expect(release.isCompleted, false);
              current.value = pages[destination];
              await tick();
              await until(() => currentDot() == Colors.greenAccent);
              expect(fake.translated, hasLength(12));
              expect(fake.summaries, hasLength(summaries));
            } finally {
              if (!release.isCompleted) release.complete();
              await until(
                () => translateQueueStatusGlitch.value.every(
                  (s) => s == TranslateStageGlitch.ready,
                ),
              );
              await tester.pumpWidget(const SizedBox());
              await tick();
            }
          },
        );
      }
      testWidgets(
        'completed compatible prefetch is reused by the visible overlay plain=$compatible summary=$summary',
        (t) async {
          tester = t;
          await prepare();
          final chapter = Chapter(id: 42, mangaId: 7, name: 'one');
          final pages = [
            for (var i = 0; i < 4; i++)
              page(i)
                ..chapter = chapter
                ..pageUrl = PageUrl('https://fixture.invalid/p$i.png')
                ..resolvedFilePath = '${directory.path}/p$i.png',
          ];
          final setting = PageTranslateSettingGlitch(
            enabled: true,
            source: 'ja',
            target: 'ko',
            translator: aiApiCompatibleGlitch,
            compatible: compatible,
            consistencySummary: summary,
          );
          final current = ValueNotifier(pages.first);
          addTearDown(current.dispose);
          final queue = TranslatePrefetchGlitch();
          addTearDown(queue.reset);
          await pumpPages(setting, current);
          await until(() => currentDot() == Colors.greenAccent);
          queue.configure(
            amount: 2,
            setting: setting,
            locale: const Locale('ko'),
            start: 0,
          );
          for (final i in [1, 2]) {
            queue.maybeAdd(
              index: i,
              startIdx: 0,
              path: pages[i].resolvedFilePath,
              page: pages[i],
            );
          }
          await until(
            () => listEquals(translateQueueStatusGlitch.value, [
              TranslateStageGlitch.ready,
              TranslateStageGlitch.ready,
            ]),
          );
          expect(fake.translated, ['p0', 'p1', 'p2']);
          expect(fake.summaries, hasLength(0));
          final saved = Directory('${directory.path}/glitch_translate')
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.json'))
              .toList();
          expect(
            saved.where((f) => jsonDecode(f.readAsStringSync()) is List),
            hasLength(3),
          );
          final before = {
            for (final file in saved) file.path: file.readAsStringSync(),
          };
          for (final i in [1, 2, 0, 1]) {
            current.value = pages[i];
            await tester.pump();
            expect(currentDot(), Colors.amberAccent);
            await tick();
            await until(() => currentDot() == Colors.greenAccent);
            expect(find.text('t-p$i'), findsOneWidget);
            expect(fake.translated, ['p0', 'p1', 'p2']);
            expect(fake.summaries, hasLength(0));
          }
          expect(platformOrder, ['p0', 'p1', 'p2']);
          expect({
            for (final file in saved) file.path: file.readAsStringSync(),
          }, before);
          final copied = Directory('${directory.path}/copy')..createSync();
          final copiedPath = '${copied.path}/p1.png';
          File(pages[1].resolvedFilePath!).copySync(copiedPath);
          current.value = page(1)
            ..chapter = chapter
            ..pageIndex = 101
            ..pageUrl = PageUrl('https://fixture.invalid/changed-url')
            ..resolvedFilePath = copiedPath;
          await tick();
          await until(() => currentDot() == Colors.greenAccent);
          expect(fake.translated, ['p0', 'p1', 'p2']);
          expect(fake.summaries, hasLength(0));
          File(copiedPath).writeAsBytesSync([99]);
          current.value = page(1)
            ..chapter = chapter
            ..resolvedFilePath = copiedPath;
          await tick();
          await until(() => currentDot() == Colors.greenAccent);
          expect(fake.translated, ['p0', 'p1', 'p2', 'p1']);
          expect(platformOrder, ['p0', 'p1', 'p2', 'p1']);
          await tester.pumpWidget(const SizedBox());
          await tick();
        },
      );
    }
  }

  for (final ocr in ocrs) {
    for (final translator in [
      'assistant',
      'openai',
      'claude',
      aiApiCompatibleGlitch,
    ]) {
      final onDevice = ocr == PageTranslateSettingGlitch.ocrDevice;
      final onPhone = ocr != 'assistant:nova';
      testWidgets(
        'the queue waits for the visible page, runs one page at a time, '
        'moves past a failure, serves the cache and cancels ($ocr, $translator)',
        (t) async {
          tester = t;
          await prepare();
          final setting = PageTranslateSettingGlitch(
            enabled: true,
            source: 'ja',
            target: 'ko',
            ocr: ocr,
            translator: translator,
          );
          fake.failures['p1'] = 2;
          final queue = TranslatePrefetchGlitch();
          addTearDown(queue.reset);
          final stages = translateQueueStatusGlitch;

          gate(ocr, 0);
          await pumpOverlay(
            setting,
            PageTranslateOverlayGlitch(
              data: page(0),
              image: FileImage(File('${directory.path}/p0.png')),
              controller: _Controller(),
            ),
          );
          await until(() => ocrOrder(ocr).isNotEmpty);
          expect(ocrOrder(ocr), ['p0']);
          expect(translateForegroundGlitch.value, 1);
          expect(currentDot(), Colors.lightBlueAccent);

          queue.configure(
            amount: 2,
            setting: setting,
            locale: const Locale('ko'),
            start: 0,
          );
          if (onDevice) await until(() => device.calls.contains('load'));
          for (final i in [1, 2]) {
            queue.maybeAdd(
              index: i,
              startIdx: 0,
              path: '${directory.path}/p$i.png',
              page: page(i),
            );
          }
          for (var i = 0; i < 5; i++) {
            await tick();
          }
          expect(ocrOrder(ocr), ['p0'], reason: 'the visible page goes first');
          expect(stages.value, [
            TranslateStageGlitch.waiting,
            TranslateStageGlitch.waiting,
          ]);

          gate(ocr, 1);
          release(ocr, 0);
          await until(() => currentDot() == Colors.greenAccent);
          expect(translateForegroundGlitch.value, 0);
          await until(() => ocrOrder(ocr).length == 2);
          expect(ocrOrder(ocr), ['p0', 'p1']);
          await until(
            () => stages.value.first == TranslateStageGlitch.recognizing,
          );
          release(ocr, 1);
          await until(
            () => listEquals(stages.value, [
              TranslateStageGlitch.failed,
              TranslateStageGlitch.ready,
            ]),
          );
          expect(
            ocrOrder(ocr),
            onPhone ? ['p0', 'p1', 'p2'] : ['p0', 'p1', 'p1', 'p2'],
          );
          expect(fake.translated, ['p0', 'p1', 'p1', 'p2']);
          expect(device.interleaved, 0);
          expect(fake.ocrMaxInFlight, lessThanOrEqualTo(1));
          if (!onDevice) expect(device.calls, isEmpty);

          queue.configure(
            amount: 2,
            setting: setting,
            locale: const Locale('ko'),
            start: 0,
          );
          for (final i in [1, 2]) {
            queue.maybeAdd(
              index: i,
              startIdx: 0,
              path: '${directory.path}/p$i.png',
              page: page(i),
            );
          }
          await tick();
          expect(stages.value, [
            TranslateStageGlitch.failed,
            TranslateStageGlitch.ready,
          ]);
          expect(fake.translated, ['p0', 'p1', 'p1', 'p2']);
          for (final start in [1, 0]) {
            queue.configure(
              amount: 2,
              setting: setting,
              locale: const Locale('ko'),
              start: start,
            );
          }
          queue.maybeAdd(
            index: 1,
            startIdx: 0,
            path: '${directory.path}/p1.png',
            page: page(1),
          );
          await until(
            () => listEquals(stages.value, [
              TranslateStageGlitch.ready,
              TranslateStageGlitch.ready,
            ]),
          );
          expect(fake.translated, ['p0', 'p1', 'p1', 'p2', 'p1']);
          expect(
            ocrOrder(ocr),
            onPhone ? ['p0', 'p1', 'p2'] : ['p0', 'p1', 'p1', 'p2', 'p1'],
            reason:
                'device OCR is cached on the phone, assistant OCR on the host',
          );
          expect(platformTranslated, isEmpty);

          gate(ocr, 3);
          final seen = <List<TranslateStageGlitch>>[];
          void record() => seen.add(stages.value);
          stages.addListener(record);
          addTearDown(() => stages.removeListener(record));
          queue.configure(
            amount: 2,
            setting: setting,
            locale: const Locale('ko'),
            start: 1,
          );
          for (final i in [2, 3]) {
            queue.maybeAdd(
              index: i,
              startIdx: 1,
              path: '${directory.path}/p$i.png',
              page: page(i),
            );
          }
          await until(
            () => listEquals(stages.value, [
              TranslateStageGlitch.ready,
              TranslateStageGlitch.recognizing,
            ]),
          );
          expect(
            seen.where((s) => s.isNotEmpty).map((s) => s.first),
            everyElement(TranslateStageGlitch.ready),
            reason: 'turning the page keeps page 2 done',
          );
          queue.reset();
          await tick();
          expect(stages.value, isEmpty);
          release(ocr, 3);
          for (var i = 0; i < 10; i++) {
            await tick();
          }
          expect(fake.translated, ['p0', 'p1', 'p1', 'p2', 'p1']);
          await tester.pumpWidget(const SizedBox());
          await tick();
        },
      );
    }
  }

  testWidgets('pages translated ahead are read, reopened and restarted without '
      'another request or model load', (t) async {
    const ocr = PageTranslateSettingGlitch.ocrDevice;
    tester = t;
    await prepare();
    final chapter = Chapter(id: 42, mangaId: 7, name: 'one');
    final setting = PageTranslateSettingGlitch(
      enabled: true,
      source: 'ja',
      target: 'fr',
      ocr: ocr,
      translator: aiApiCompatibleGlitch,
    );
    List<String> translated() => [...fake.translated, ...platformTranslated];
    int loads() => device.calls.where((c) => c == 'load').length;
    const all = ['p0', 'p1', 'p2', 'p3'];

    Future<void> read(
      PageTranslateSettingGlitch setting, {
      bool turnOntoHeld = false,
    }) async {
      final pages = [for (var i = 0; i < 4; i++) page(i)..chapter = chapter];
      final current = ValueNotifier(pages.first);
      addTearDown(current.dispose);
      final queue = TranslatePrefetchGlitch();
      addTearDown(queue.reset);
      void turn(int start) {
        current.value = pages[start];
        queue.configure(
          amount: 3,
          setting: setting,
          locale: const Locale('ko'),
          start: start,
        );
        for (var i = start + 1; i < 4; i++) {
          queue.maybeAdd(
            index: i,
            startIdx: start,
            path: pages[i].localImagePath,
            page: pages[i],
          );
        }
      }

      await pumpPages(setting, current);
      await until(() => currentDot() == Colors.greenAccent);
      if (turnOntoHeld) gate(ocr, 1);
      turn(0);
      if (turnOntoHeld) {
        await until(() => ocrOrder(ocr).contains('p1'));
        turn(1);
        for (var i = 0; i < 5; i++) {
          await tick();
        }
        release(ocr, 1);
      }
      await until(
        () =>
            currentDot() == Colors.greenAccent &&
            translateQueueStatusGlitch.value.every(
              (s) => s == TranslateStageGlitch.ready,
            ),
      );
      for (final i in [1, 2, 3, 0, 2]) {
        turn(i);
        await tick();
        await until(() => currentDot() == Colors.greenAccent);
        expect(find.text('t-p$i'), findsOneWidget);
      }
      queue.reset();
      await tester.pumpWidget(const SizedBox());
      await tick();
    }

    await read(setting, turnOntoHeld: true);
    expect(ocrOrder(ocr), all);
    expect(translated(), all);
    final loaded = loads();

    await read(setting);
    expect(ocrOrder(ocr), all, reason: 'reopened');
    expect(translated(), all, reason: 'reopened');

    pageTranslationCacheGlitch = PageTranslationCacheGlitch(
      getApplicationSupportDirectory,
    );
    resetAssistantContextHealthGlitch();
    await read(setting);
    expect(ocrOrder(ocr), all, reason: 'restarted');
    expect(translated(), all, reason: 'restarted');
    expect(loads(), loaded, reason: 'a cached chapter loads no model');

    await read(setting.copyWith(target: 'pt'));
    expect(
      ocrOrder(ocr),
      all,
      reason: 'another language reuses what the phone recognized',
    );
    expect(translated(), [...all, ...all]);
    expect(loads(), loaded);
  });

  testWidgets('a page translated ahead stays translated when an earlier page '
      'is translated after it', (t) async {
    tester = t;
    await prepare();
    final chapter = Chapter(id: 42, mangaId: 7, name: 'one');
    final setting = PageTranslateSettingGlitch(
      enabled: true,
      source: 'ja',
      target: 'fr',
      ocr: PageTranslateSettingGlitch.ocrDevice,
      translator: aiApiCompatibleGlitch,
      consistencySummary: true,
    );
    final pages = [for (var i = 0; i < 4; i++) page(i)..chapter = chapter];
    final current = ValueNotifier(pages[1]);
    addTearDown(current.dispose);
    final queue = TranslatePrefetchGlitch();
    addTearDown(queue.reset);
    Future<void> turn(int start) async {
      current.value = pages[start];
      queue.configure(
        amount: 3,
        setting: setting,
        locale: const Locale('ko'),
        start: start,
      );
      for (var i = start + 1; i < 4; i++) {
        queue.maybeAdd(
          index: i,
          startIdx: start,
          path: pages[i].localImagePath,
          page: pages[i],
        );
      }
      await tick();
      await until(
        () =>
            currentDot() == Colors.greenAccent &&
            translateQueueStatusGlitch.value.every(
              (s) => s == TranslateStageGlitch.ready,
            ),
      );
      expect(find.text('t-p$start'), findsOneWidget);
    }

    await pumpPages(setting, current);
    for (final i in [1, 0, 1, 2, 3]) {
      await turn(i);
    }
    expect(fake.translated, ['p1', 'p2', 'p3', 'p0']);
    queue.reset();
    await tester.pumpWidget(const SizedBox());
    await tick();
  });

  for (final ocr in ocrs) {
    testWidgets(
      'the Default translator translates the visible page on the device '
      'channel before translating ahead on the same channel ($ocr)',
      (t) async {
        tester = t;
        await prepare();
        final setting = PageTranslateSettingGlitch(
          enabled: true,
          source: 'ja',
          target: const ['ko', 'en', 'es'][ocrs.indexOf(ocr)],
          ocr: ocr,
          translator: PageTranslateSettingGlitch.translatorPlatform,
        );
        final queue = TranslatePrefetchGlitch();
        addTearDown(queue.reset);
        gate(ocr, 0);
        await pumpOverlay(
          setting,
          PageTranslateOverlayGlitch(
            data: page(0),
            image: FileImage(File('${directory.path}/p0.png')),
            controller: _Controller(),
          ),
        );
        await until(() => ocrOrder(ocr).isNotEmpty);
        expect(currentDot(), Colors.lightBlueAccent);
        queue.configure(
          amount: 2,
          setting: setting,
          locale: const Locale('ko'),
          start: 0,
        );
        expect(queue.active, isTrue);
        for (final i in [1, 2, 3]) {
          queue.maybeAdd(
            index: i,
            startIdx: 0,
            path: '${directory.path}/p$i.png',
            page: page(i),
          );
        }
        await tick();
        expect(ocrOrder(ocr), ['p0']);
        expect(translateQueueStatusGlitch.value, [
          TranslateStageGlitch.waiting,
          TranslateStageGlitch.waiting,
        ]);
        expect(
          tester.widget<ShioriStatusDots>(find.byType(ShioriStatusDots)).colors,
          [Colors.amber, Colors.amber],
        );
        release(ocr, 0);
        await until(() => currentDot() == Colors.greenAccent);
        await until(() => platformTranslated.length == 3);
        await until(
          () => translateQueueStatusGlitch.value.every(
            (stage) => stage == TranslateStageGlitch.ready,
          ),
        );
        expect(translateQueueStatusGlitch.value, hasLength(2));
        expect(ocrOrder(ocr), ['p0', 'p1', 'p2']);
        expect(platformTranslated, ['p0', 'p1', 'p2']);
        expect(fake.translated, isEmpty);
        expect(
          tester.widget<ShioriStatusDots>(find.byType(ShioriStatusDots)).colors,
          [Colors.greenAccent, Colors.greenAccent],
        );
        queue.reset();
        await tick();
        expect(find.byType(ShioriStatusDots), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await tick();
      },
    );
  }

  testWidgets('leaving a page before its request is sent releases the queue', (
    t,
  ) async {
    tester = t;
    await prepare();
    const setting = PageTranslateSettingGlitch(
      enabled: true,
      source: 'ja',
      target: 'ko',
      translator: 'openai',
    );
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pageTranslateProviderGlitch.overrideWith(() => _Setting(setting)),
          cropBordersStateProvider.overrideWith(_Crop.new),
          pageTranslateSupportedProviderGlitch.overrideWith(
            (ref) => Completer<bool>().future,
          ),
        ],
        child: MaterialApp(
          builder: BotToastInit(),
          home: ValueListenableBuilder(
            valueListenable: visible,
            builder: (context, value, child) => PageTranslateOverlayGlitch(
              data: page(0),
              image: FileImage(File('${directory.path}/p0.png')),
              visible: value,
              controller: _Controller(),
            ),
          ),
        ),
      ),
    );
    await tick();
    expect(translateForegroundGlitch.value, 1);
    visible.value = false;
    await tick();
    expect(translateForegroundGlitch.value, 0);
    await tester.pumpWidget(const SizedBox());
    await tick();
  });

  testWidgets('a transient load failure retries with the original units', (
    t,
  ) async {
    tester = t;
    await prepare();
    device.loadError = 'temporary';
    final warmUp = deviceOcrWarmUpGlitch();
    await until(() => device.loads.isNotEmpty);
    device.loadError = null;
    addTearDown(() => OcrComputeUnitsGlitch.store.current = 'auto');
    OcrComputeUnitsGlitch.store.current = 'cpu';
    await t.pump(const Duration(seconds: 5));
    await warmUp;
    expect(device.units, ['auto', 'auto']);
    final next = deviceOcrWarmUpGlitch();
    await until(() => device.loads.length == 3);
    await next;
    expect(device.units, ['auto', 'auto', 'cpu']);
  });

  testWidgets('a device model that fails to load shows a short toast', (
    t,
  ) async {
    tester = t;
    await prepare();
    device.loadError = 'first load failed';
    await pumpOverlay(
      const PageTranslateSettingGlitch(
        enabled: true,
        source: 'ja',
        target: 'ko',
        ocr: PageTranslateSettingGlitch.ocrDevice,
        translator: 'openai',
      ),
      PageTranslateOverlayGlitch(
        data: page(0),
        image: FileImage(File('${directory.path}/p0.png')),
        visible: true,
        controller: _Controller(),
      ),
    );
    await until(() => device.loads.isNotEmpty);
    await t.pump(const Duration(milliseconds: 4999));
    device.loadError = 'Failed to build the model execution plan';
    expect(device.loads, hasLength(1));
    await t.pump(const Duration(milliseconds: 1));
    expect(device.loads, hasLength(2));
    await until(
      () => find
          .textContaining('text recognition model could not be loaded')
          .evaluate()
          .isNotEmpty,
    );
    expect(find.textContaining('execution plan'), findsNothing);
    await t.pump(const Duration(minutes: 1));
    device.loadError = null;
    final retained = expectLater(
      deviceRecognizePageGlitch('${directory.path}/p1.png'),
      throwsA(
        isA<PlatformException>().having(
          (e) => e.message,
          'diagnosis',
          'Failed to build the model execution plan',
        ),
      ),
    );
    await tick();
    await retained;
    expect(device.loads, hasLength(2));
    await tester.pumpWidget(const SizedBox());
    await tick();
  });
}
