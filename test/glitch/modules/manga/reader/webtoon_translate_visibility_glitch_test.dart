import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/modules/manga/reader/page_translate_overlay_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_status_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/unfolded_margin_glitch.dart';
import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/reader/image_view_webtoon.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../../../utils/close_toasts_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String> getApplicationSupportPath() async => path;
  @override
  Future<String> getTemporaryPath() async => path;
}

class _Setting extends PageTranslateNotifierGlitch {
  _Setting(this.target);
  final String target;
  @override
  Future<PageTranslateSettingGlitch> build() async =>
      PageTranslateSettingGlitch(enabled: true, source: 'ja', target: target);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late PathProviderPlatform oldPaths;
  setUp(() async {
    await Isar.initializeIsarCore(download: false);
    directory = Directory.systemTemp.createTempSync('webtoon-translate');
    oldPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    pageTranslationCacheGlitch = PageTranslationCacheGlitch(
      () async => directory,
    );
    isar = await StorageProvider().initDB(directory.path);
    isar.writeTxnSync(() => isar.settings.putSync(Settings()));
  });
  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    PathProviderPlatform.instance = oldPaths;
    directory.deleteSync(recursive: true);
  });

  for (final mode in [ReaderMode.verticalContinuous, ReaderMode.webtoon]) {
    testWidgets(
      '$mode translates visible pages without cache items taking the queue',
      (tester) async {
        final margin = mode == ReaderMode.verticalContinuous ? 50 : 0;
        tester.view.physicalSize = Size(margin == 0 ? 400 : 800, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final pages = <UChapDataPreload>[];
        for (var i = 0; i < 3; i++) {
          final image = (await tester.runAsync(() async {
            final recorder = ui.PictureRecorder();
            Canvas(recorder).drawColor(
              [Colors.red, Colors.green, Colors.blue][i],
              BlendMode.src,
            );
            final picture = recorder.endRecording();
            final image = await picture.toImage(400, 900);
            picture.dispose();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            File('${directory.path}/$i.png')
                .writeAsBytesSync(bytes!.buffer.asUint8List());
            return image;
          }))!;
          pages.add(
            UChapDataPreload(
                null,
                null,
                null,
                true,
                null,
                i,
                null,
                i,
                localImagePath: '${directory.path}/$i.png',
              )
              ..decodedImage = image
              ..loadedWidth = 400
              ..loadedHeight = 900,
          );
        }
        final recognized = <int>[];
        final translated = <String>[];
        final held = Completer<void>();
        const channel = MethodChannel('glitch/page_translate');
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async {
            switch (call.method) {
              case 'recognize':
                final path = call.arguments['source'] as String;
                final index = int.parse(path.split('/').last.split('.').first);
                recognized.add(index);
                if (index == 1) await held.future;
                return [
                  {'x': .1, 'y': .1, 'w': .5, 'h': .1, 'text': 'page $index'},
                ];
              case 'translate':
                final texts = (call.arguments['texts'] as List).cast<String>();
                translated.addAll(texts);
                return [for (final text in texts) 'translated $text'];
              default:
                return null;
            }
          },
        );
        addTearDown(() {
          if (!held.isCompleted) held.complete();
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            channel,
            null,
          );
        });
        final scroll = ScrollController();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              pageTranslateProviderGlitch.overrideWith(
                () => _Setting(mode == ReaderMode.webtoon ? 'ko' : 'en'),
              ),
              pageTranslateSupportedProviderGlitch.overrideWith(
                (ref) async => true,
              ),
            ],
            child: MaterialApp(
              builder: BotToastInit(),
              home: Scaffold(
                body: ImageViewWebtoon(
                  scrollController: scroll,
                  scrollDirection: Axis.vertical,
                  child: ListView(
                    controller: scroll,
                    scrollCacheExtent: const ScrollCacheExtent.pixels(1200),
                    physics: const ClampingScrollPhysics(),
                    children: [
                      for (final (i, page) in pages.indexed)
                        unfoldedPageGlitch(
                          margin,
                          WebtoonItem(
                            unit: [page],
                            index: i,
                            spread: false,
                            horizontal: false,
                            gap: false,
                            backgroundColor: BackgroundColor.black,
                            onLongPressData: (_) {},
                            onFailedToLoadImage: (_, _) {},
                            onImageLoaded: (_, _, _) {},
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        Future<void> settle([bool Function()? ready]) async {
          for (var i = 0; i < 200; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump(const Duration(milliseconds: 20));
            if (ready?.call() ?? (i >= 30)) break;
          }
          expect(tester.takeException(), isNull);
        }

        await settle(
          () => translated.isNotEmpty && translateForegroundGlitch.value == 0,
        );
        expect(
          find.byType(PageTranslateOverlayGlitch, skipOffstage: false),
          findsAtLeast(2),
        );
        expect(recognized, [0]);
        expect(translated, ['page 0']);
        expect(translateForegroundGlitch.value, 0);
        scroll.jumpTo(700);
        await settle();
        expect(recognized, [0, 1]);
        expect(translateForegroundGlitch.value, 1);
        scroll.jumpTo(1800);
        await settle(
          () =>
              translated.contains('page 2') &&
              translateForegroundGlitch.value == 0,
        );
        expect(recognized, [0, 1, 2]);
        expect(translated, ['page 0', 'page 2']);
        expect(translateForegroundGlitch.value, 0);
        held.complete();
        await settle();
        expect(translated, ['page 0', 'page 2']);
        scroll.jumpTo(900);
        await settle(() => translated.length > 2);
        expect(recognized, [0, 1, 2, 1]);
        expect(translated, ['page 0', 'page 2', 'page 1']);
        scroll.jumpTo(0);
        await settle();
        expect(recognized, [0, 1, 2, 1]);
        expect(find.text('translated page 0'), findsOneWidget);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ImageViewWebtoon)),
        );
        final setting = container
            .read(pageTranslateProviderGlitch)
            .requireValue;
        Future<void> turn(bool enabled) => tester.runAsync(
          () => container
              .read(pageTranslateProviderGlitch.notifier)
              .set(setting.copyWith(enabled: enabled)),
        );
        for (final enabled in [false, true]) {
          await turn(enabled);
          await settle(() => !enabled || translateForegroundGlitch.value == 0);
          expect(
            find.text('translated page 0'),
            enabled ? findsOneWidget : findsNothing,
          );
          expect(recognized, [0, 1, 2, 1]);
        }
        await turn(false);
        await settle();
        scroll.jumpTo(1800);
        await settle();
        expect(find.text('translated page 2'), findsNothing);
        await turn(true);
        await settle(
          () => find.text('translated page 2').evaluate().isNotEmpty,
        );
        expect(find.text('translated page 2'), findsOneWidget);
        expect(recognized, [0, 1, 2, 1]);
        scroll.jumpTo(0);
        await settle();
        if (margin > 0) {
          final overlay = find.byType(PageTranslateOverlayGlitch).first;
          final image = find.byType(RawImage).first;
          expect(
            tester.getRect(overlay),
            const Rect.fromLTWH(200, 0, 400, 900),
          );
          expect(tester.getRect(image), tester.getRect(overlay));
          const center = Offset(400, 300);
          await tester.tapAt(center);
          await tester.pump(const Duration(milliseconds: 80));
          await tester.tapAt(center);
          await settle();
          expect(tester.getRect(overlay).width, greaterThan(400));
          expect(tester.getRect(image), tester.getRect(overlay));
        }
        await closeToastsGlitch(tester);
        await tester.pumpWidget(const SizedBox());
        await settle();
        scroll.dispose();
        for (final page in pages) {
          page.decodedImage?.dispose();
        }
      },
    );
  }
}
