import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart';
import 'package:path_provider/path_provider.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/page_translate_overlay_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/subsampling_scale_image_view.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/shiori.dart';

import '../../../utils/close_toasts_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _Setting extends PageTranslateNotifierGlitch {
  @override
  Future<PageTranslateSettingGlitch> build() async =>
      const PageTranslateSettingGlitch(
        enabled: true,
        source: 'ja',
        target: 'en',
      );
}

class _RetrySetting extends _Setting {
  static String target = 'ko';
  @override
  Future<PageTranslateSettingGlitch> build() async =>
      (await super.build()).copyWith(target: target);
}

class _NovaSetting extends PageTranslateNotifierGlitch {
  @override
  Future<PageTranslateSettingGlitch> build() async =>
      const PageTranslateSettingGlitch(
        enabled: true,
        source: 'ja',
        target: 'en',
        ocr: 'assistant:nova',
      );
  @override
  Future<void> set(PageTranslateSettingGlitch value) async {
    state = AsyncData(value);
  }
}

class _Crop extends CropBordersState {
  @override
  bool build() => false;
}

class _Controller extends SubsamplingScaleImageViewController {
  double factor = 1;
  @override
  bool get isReady => true;
  @override
  Size get imageSize => Size(400 * factor, 600 * factor);
  @override
  double get scale => 1 / factor;
  @override
  Offset get translation => Offset.zero;
  void swap(double value) {
    factor = value;
    notifyListeners();
  }
}

void main() {
  setUp(() {
    pageTranslationCacheGlitch = PageTranslationCacheGlitch(
      getApplicationSupportDirectory,
    );
  });
  for (final recover in [true, false]) {
    testWidgets('page retries once without a button; recovery=$recover', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      _RetrySetting.target = recover ? 'ko' : 'fr';
      final directory = Directory.systemTemp.createTempSync('translate-retry');
      final previousPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(directory.path);
      final image = File('${directory.path}/page.png')..writeAsBytesSync([1]);
      final other = File('${directory.path}/other.png')..writeAsBytesSync([2]);
      UChapDataPreload page(File file) => UChapDataPreload(
        null,
        null,
        null,
        true,
        null,
        0,
        null,
        0,
        localImagePath: file.path,
      );
      final current = ValueNotifier(page(image));
      final controller = _Controller();
      final release = Completer<void>();
      var recognized = 0, translated = 0;
      const channel = MethodChannel('glitch/page_translate');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        switch (call.method) {
          case 'recognize':
            recognized++;
            return [
              {'x': .1, 'y': .1, 'w': .2, 'h': .2, 'text': 'source'},
            ];
          case 'translate':
            translated++;
            if (translated == 1 || (!recover && translated == 2)) {
              throw PlatformException(code: 'synthetic');
            }
            if (translated == 2) await release.future;
            return [translated == 2 ? 'fresh translation' : 'other page'];
          default:
            return null;
        }
      });
      addTearDown(() {
        if (!release.isCompleted) release.complete();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        );
        controller.dispose();
        current.dispose();
        PathProviderPlatform.instance = previousPaths;
        directory.deleteSync(recursive: true);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pageTranslateProviderGlitch.overrideWith(_RetrySetting.new),
            pageTranslateSupportedProviderGlitch.overrideWith(
              (ref) async => true,
            ),
            cropBordersStateProvider.overrideWith(_Crop.new),
          ],
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: BotToastInit()(context, child),
            ),
            home: ValueListenableBuilder(
              valueListenable: current,
              builder: (context, data, _) => PageTranslateOverlayGlitch(
                data: data,
                image: FileImage(image),
                controller: controller,
              ),
            ),
          ),
        ),
      );
      Future<void> until(bool Function() ready) async {
        final deadline = DateTime.now().add(const Duration(seconds: 20));
        while (!ready() && DateTime.now().isBefore(deadline)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(ready(), true);
      }

      await until(() => translated == 2);
      expect(find.byType(ShioriButton), findsNothing);
      expect(find.text('Clear cache and retry'), findsNothing);
      expect(find.text('캐시 삭제 후 재시도'), findsNothing);
      expect(recognized, 1);
      release.complete();
      if (recover) {
        await until(() => find.text('fresh translation').evaluate().isNotEmpty);
      } else {
        await until(
          () => find
              .textContaining('Overlay translation failed:')
              .evaluate()
              .isNotEmpty,
        );
      }
      for (var i = 0; i < 4; i++) {
        current.notifyListeners();
        await tester.pump();
      }
      expect(translated, 2);
      current.value = page(other);
      await tester.pump();
      await until(() => find.text('other page').evaluate().isNotEmpty);
      expect(translated, 3);
      expect(recognized, 2);
      current.value = page(image);
      await tester.pump();
      await until(
        () => find
            .text(recover ? 'fresh translation' : 'other page')
            .evaluate()
            .isNotEmpty,
      );
      expect(translated, recover ? 3 : 4);
      expect(recognized, 2);
      await closeToastsGlitch(tester);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('changing source and target languages preserves Nova selection', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        pageTranslateSupportedProviderGlitch.overrideWith((_) async => true),
        pageTranslateProviderGlitch.overrideWith(_NovaSetting.new),
      ],
    );
    addTearDown(container.dispose);
    await container.read(pageTranslateProviderGlitch.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: PageTranslateTilesGlitch()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Text recognition'),
      deviceOcrPlatformGlitch ? findsOneWidget : findsNothing,
    );
    expect(find.text('Translator'), findsOneWidget);
    expect(find.text('Glitch Assistant'), findsNWidgets(2));
    expect(find.text('Overlay translation'), findsNothing);
    await tester.tap(find.text('Source language'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').hitTestable());
    await tester.pumpAndSettle();
    expect(
      container.read(pageTranslateProviderGlitch).requireValue.source,
      'en',
    );
    expect(
      container.read(pageTranslateProviderGlitch).requireValue.ocr,
      'assistant:nova',
    );
    await tester.tap(find.text('Translation language'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Korean').hitTestable());
    await tester.pumpAndSettle();
    expect(
      container.read(pageTranslateProviderGlitch).requireValue.target,
      'ko',
    );
    expect(
      container.read(pageTranslateProviderGlitch).requireValue.ocr,
      'assistant:nova',
    );
    await tester.tap(find.text('Translator'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Default').hitTestable());
    await tester.pumpAndSettle();
    expect(
      container.read(pageTranslateProviderGlitch).requireValue.useAssistant,
      isFalse,
    );
    expect(
      container.read(pageTranslateProviderGlitch).requireValue.ocr,
      'assistant:nova',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'leaving a page cancels OCR without a failure toast and allows retry',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync('translate-cancel');
      final previousPaths = PathProviderPlatform.instance;
      final previousConfig = RemoteUpscaleConfigStoreGlitch.current;
      final previousHttp = HttpOverrides.current;
      HttpOverrides.global = null;
      PathProviderPlatform.instance = _Paths(directory.path);
      final file = File('${directory.path}/page.png')..writeAsBytesSync([1]);
      final visible = ValueNotifier(true);
      final controller = _Controller();
      var requests = 0;
      var translations = 0;
      late Completer<void> release;
      final server = await tester.runAsync(() async {
        release = Completer<void>();
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          if (request.uri.path == '/v1/health') {
            request.response.statusCode = 404;
            await request.response.close();
            return;
          }
          await request.drain<void>();
          if (request.uri.path == '/v1/ocr/page') {
            requests++;
            if (requests == 1) await release.future;
            request.response.write(
              jsonEncode({
                'blocks': [
                  {
                    'rect': [.1, .1, .2, .5],
                    'text': 'source',
                  },
                ],
              }),
            );
          } else {
            translations++;
            request.response.write(
              jsonEncode({
                'texts': ['translated'],
              }),
            );
          }
          try {
            await request.response.close();
          } catch (_) {}
        });
        return server;
      });
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        await server!.close(force: true);
        assistantClientResetGlitch();
        visible.dispose();
        controller.dispose();
        PathProviderPlatform.instance = previousPaths;
        RemoteUpscaleConfigStoreGlitch.current = previousConfig;
        HttpOverrides.global = previousHttp;
        directory.deleteSync(recursive: true);
      });
      RemoteUpscaleConfigStoreGlitch.current = RemoteUpscaleConfigGlitch(
        url: 'http://127.0.0.1:${server!.port}',
      );
      final page = UChapDataPreload(
        null,
        null,
        null,
        true,
        null,
        0,
        null,
        0,
        localImagePath: file.path,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pageTranslateProviderGlitch.overrideWith(_NovaSetting.new),
            cropBordersStateProvider.overrideWith(_Crop.new),
          ],
          child: MaterialApp(
            builder: BotToastInit(),
            home: ValueListenableBuilder(
              valueListenable: visible,
              builder: (context, value, child) => PageTranslateOverlayGlitch(
                data: page,
                image: FileImage(file),
                visible: value,
                controller: controller,
              ),
            ),
          ),
        ),
      );
      Future<void> tick() async {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }

      for (var i = 0; i < 1000 && requests == 0; i++) {
        await tick();
      }
      expect(requests, 1);
      visible.value = false;
      await tester.pump();
      release.complete();
      for (var i = 0; i < 5; i++) {
        await tick();
      }
      expect(translations, 0);
      expect(find.textContaining('Overlay translation failed'), findsNothing);
      visible.value = true;
      await tester.pump();
      for (
        var i = 0;
        i < 1000 && find.text('translated').evaluate().isEmpty;
        i++
      ) {
        await tick();
      }
      expect(requests, 2);
      expect(translations, 1);
      expect(find.text('translated'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tick();
    },
  );

  testWidgets('translation keeps its screen position across 1x 2x 1x images', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('translate-geometry');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    final file = File('${directory.path}/page.png')..writeAsBytesSync([1]);
    final key = sha256.convert(
      utf8.encode(
        jsonEncode([
          'page-v2',
          '${sha256.convert([1])}',
          'ja',
          'en',
          PageTranslateSettingGlitch.ocrPlatform,
          '',
        ]),
      ),
    );
    final cache = File('${directory.path}/glitch_translate/$key.json');
    cache.parent.createSync();
    cache.writeAsStringSync(
      jsonEncode([
        const TranslatedBlockGlitch(
          Rect.fromLTWH(.25, .25, .25, .1),
          'source',
          'translated',
        ).toJson(),
        const TranslatedBlockGlitch(
          Rect.fromLTWH(.5, .4, .4, .3),
          'sound',
          'effect',
          plain: false,
        ).toJson(),
        const TranslatedBlockGlitch(
          Rect.fromLTWH(.1, .4, .04, .3),
          'vertical',
          'short',
        ).toJson(),
      ]),
    );
    const channel = MethodChannel('glitch/page_translate');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => null,
    );
    final controller = _Controller();
    addTearDown(() {
      controller.dispose();
      PathProviderPlatform.instance = previous;
      directory.deleteSync(recursive: true);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
    });
    final page = UChapDataPreload(
      null,
      null,
      null,
      true,
      null,
      0,
      null,
      0,
      localImagePath: file.path,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pageTranslateProviderGlitch.overrideWith(_Setting.new),
          pageTranslateSupportedProviderGlitch.overrideWith(
            (ref) async => true,
          ),
          cropBordersStateProvider.overrideWith(_Crop.new),
        ],
        child: MaterialApp(
          builder: BotToastInit(),
          home: SizedBox(
            width: 400,
            height: 600,
            child: PageTranslateOverlayGlitch(
              data: page,
              image: FileImage(file),
              controller: controller,
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20 && find.text('translated').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('translated'), findsOneWidget);
    final box = find
        .ancestor(
          of: find.text('translated'),
          matching: find.byType(GestureDetector),
        )
        .first;
    final effectText = find.text('effect');
    final caption = find
        .ancestor(of: effectText, matching: find.byType(DecoratedBox))
        .first;
    expect(tester.getSize(caption).width, lessThan(100));
    expect(tester.getSize(caption).height, lessThan(30));
    final verticalBox = find
        .ancestor(
          of: find.text('short'),
          matching: find.byType(GestureDetector),
        )
        .first;
    expect(tester.getSize(verticalBox).width, closeTo(20, .01));
    double effectHeight() =>
        (tester.getBottomRight(effectText) - tester.getTopLeft(effectText)).dy;
    final originalHeight = effectHeight();
    expect(originalHeight, lessThanOrEqualTo(12));
    final original = tester.getCenter(box);
    for (final factor in [2.0, 1.0, 2.0]) {
      controller.swap(factor);
      await tester.pump();
      expect(tester.getCenter(box).dx, closeTo(original.dx, .01));
      expect(tester.getCenter(box).dy, closeTo(original.dy, .01));
      expect(effectHeight(), closeTo(originalHeight, 1));
    }
    await tester.pumpWidget(const SizedBox());
  });
}
