import 'dart:io';
import 'dart:ui' as ui;

import 'package:bot_toast/bot_toast.dart';
import 'package:photo_view/photo_view.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/glitch/utils/widget_wrap_glitch.dart';
import 'package:mangayomi/modules/manga/reader/widgets/double_page_view.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/spread_status_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_status_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _Translate extends PageTranslateNotifierGlitch {
  static bool enabled = false;
  @override
  Future<PageTranslateSettingGlitch> build() async =>
      PageTranslateSettingGlitch(enabled: enabled, source: 'ja', target: 'ko');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => Isar.initializeIsarCore(download: true));
  for (final enabled in [false, true]) {
    testWidgets(
      'actual spread image alignment and translation bounds, enabled=$enabled',
      (tester) async {
        final directory = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('spread207'),
        ))!;
        final oldPaths = PathProviderPlatform.instance;
        PathProviderPlatform.instance = _Paths(directory.path);
        final database = (await tester.runAsync(
          () => Isar.open(
            [SettingsSchema, SourceSchema],
            directory: directory.path,
            name: 'spread207',
          ),
        ))!;
        app.isar = database;
        await tester.runAsync(
          () => database.writeTxn(
            () async => database.settings.put(Settings()..id = 227),
          ),
        );
        await tester.runAsync(() => pageTranslationCacheGlitch.list());
        _Translate.enabled = enabled;
        final pages = <UChapDataPreload>[];
        for (final width in [400, 300]) {
          final image = (await tester.runAsync(() async {
            final recorder = ui.PictureRecorder();
            Canvas(recorder).drawColor(Colors.white, BlendMode.src);
            final picture = recorder.endRecording();
            final image = await picture.toImage(width, 600);
            picture.dispose();
            return image;
          }))!;
          final file = File('${directory.path}/$width.png');
          await tester.runAsync(() async {
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            await file.writeAsBytes(png!.buffer.asUint8List());
          });
          pages.add(
            UChapDataPreload(
              null,
              null,
              null,
              true,
              null,
              pages.length,
              null,
              pages.length,
              localImagePath: file.path,
            )..decodedImage = image,
          );
        }
        final calls = <String>[];
        const channel = MethodChannel('glitch/page_translate');
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async {
            calls.add('${call.method}: ${call.arguments}');
            if (call.method == 'supported') return true;
            if (call.method == 'recognize') {
              return [
                {
                  'x': .2,
                  'y': .3,
                  'w': .2,
                  'h': .2,
                  'text': (call.arguments['source'] as String).contains('400')
                      ? 'left'
                      : 'right',
                },
              ];
            }
            if (call.method == 'translate') {
              return [
                for (final text in call.arguments['texts']) 'overlay-$text',
              ];
            }
            return null;
          },
        );
        addTearDown(() async {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            channel,
            null,
          );
          PathProviderPlatform.instance = oldPaths;
          await database.close();
          await directory.delete(recursive: true);
          await tester.binding.setSurfaceSize(null);
        });
        await tester.binding.setSurfaceSize(const Size(1200, 600));
        PhotoViewController? zoom;
        Widget view(List<UChapDataPreload> ordered, {bool spread = false}) =>
            ProviderScope(
              overrides: [
                pageTranslateProviderGlitch.overrideWith(_Translate.new),
                pageTranslateSupportedProviderGlitch.overrideWith(
                  (ref) async => true,
                ),
              ],
              child: MaterialApp(
                builder: BotToastInit(),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: appLocalizationsDelegates,
                home: Stack(
                  children: [
                    DoublePageView.paged(
                      onControllerChanged: (controller, attached) {
                        if (attached) zoom = controller;
                      },
                      pages: ordered,
                      backgroundColor: BackgroundColor.black,
                      scrollDirection: Axis.horizontal,
                    ).wrapGlitch(
                      (child) => spread
                          ? SpreadStatusScopeGlitch(child: child)
                          : child,
                    ),
                    if (spread)
                      Positioned.fill(
                        child: SpreadStatusGlitch(
                          pages: ordered,
                          number: '1-2 / 2',
                        ),
                      ),
                  ],
                ),
              ),
            );
        await tester.pumpWidget(view(pages));
        for (var i = 0; i < 1000; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 20));
          if (!enabled ||
              find.text('overlay-left').evaluate().isNotEmpty &&
                  find.text('overlay-right').evaluate().isNotEmpty) {
            break;
          }
        }
        if (enabled) {
          expect(
            find.text('overlay-left'),
            findsOneWidget,
            reason:
                calls.join('\n') +
                tester
                    .widgetList<Text>(find.byType(Text))
                    .map((w) => w.data)
                    .join(','),
          );
        }
        void check(
          List<UChapDataPreload> ordered,
          double width,
          double height, {
          double scale = 1,
        }) {
          final images = find.descendant(
            of: find.byType(DoublePageView),
            matching: find.byType(RawImage),
          );
          expect(images, findsNWidgets(2));
          final rects = [
            for (var i = 0; i < 2; i++) tester.getRect(images.at(i)),
          ];
          expect(rects.first.left, closeTo(width - rects.last.right, .01));
          expect(rects.first.right, closeTo(rects.last.left, .01));
          expect(rects.first.center.dy, closeTo(height / 2, .01));
          if (enabled) {
            for (var i = 0; i < 2; i++) {
              final text = ordered[i].decodedImage!.width == 400
                  ? 'overlay-left'
                  : 'overlay-right';
              final box = tester.getRect(
                find
                    .ancestor(
                      of: find.text(text),
                      matching: find.byType(DecoratedBox),
                    )
                    .first,
              );
              expect(
                box.left,
                closeTo(rects[i].left + rects[i].width * .2 - 2 * scale, .1),
              );
              expect(
                box.top,
                closeTo(rects[i].top + rects[i].height * .3 - 2 * scale, .1),
              );
            }
          }
        }

        check(pages, 1200, 600);
        await tester.binding.setSurfaceSize(const Size(1000, 450));
        await tester.pumpAndSettle();
        check(pages, 1000, 450);
        await tester.pumpWidget(view(pages.reversed.toList()));
        await tester.pumpAndSettle();
        check(pages.reversed.toList(), 1000, 450);
        zoom!.scale = 1.5;
        await tester.pumpAndSettle();
        check(pages.reversed.toList(), 1000, 450, scale: 1.5);
        zoom!.scale = 1;
        await tester.pumpWidget(view([pages.first]));
        await tester.pumpAndSettle();
        final single = find.descendant(
          of: find.byType(DoublePageView),
          matching: find.byType(RawImage),
        );
        expect(single, findsOneWidget);
        final singleRect = tester.getRect(single);
        expect(singleRect.center, const Offset(500, 225));
        if (enabled) {
          final box = tester.getRect(
            find
                .ancestor(
                  of: find.text('overlay-left'),
                  matching: find.byType(DecoratedBox),
                )
                .first,
          );
          expect(
            box.left,
            closeTo(singleRect.left + singleRect.width * .2 - 2, .1),
          );
          expect(
            box.top,
            closeTo(singleRect.top + singleRect.height * .3 - 2, .1),
          );
        }
        if (enabled) {
          await tester.pumpWidget(view(pages));
          await tester.pumpAndSettle();
          expect(find.byType(TranslateStatusGlitch), findsNWidgets(2));
          const dots = ValueKey('translate-current-stages');
          final done = translateStageColorGlitch(TranslateStageGlitch.ready);
          await tester.pumpWidget(view(pages, spread: true));
          for (var i = 0; i < 1000; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump(const Duration(milliseconds: 20));
            final line = find.byKey(dots).evaluate();
            if (line.isNotEmpty &&
                (line.single.widget as ShioriStatusDots).colors.every(
                  (color) => color == done,
                )) {
              break;
            }
          }
          await tester.pumpAndSettle();
          final pill = find.byType(ShioriStatusPill);
          expect(find.byType(TranslateStatusGlitch), findsOneWidget);
          expect(tester.widget<ShioriStatusDots>(find.byKey(dots)).colors, [
            done,
            done,
          ]);
          final place = tester.getRect(pill);
          expect(place.left, ShioriSpace.s12);
          final requests = calls.length;
          await tester.pumpWidget(view(pages.reversed.toList(), spread: true));
          await tester.pumpAndSettle();
          expect(calls, hasLength(requests));
          expect(tester.widget<ShioriStatusDots>(find.byKey(dots)).colors, [
            done,
            done,
          ]);
          expect(tester.getRect(pill), place);
          await tester.pumpWidget(view([pages.first], spread: true));
          await tester.pumpAndSettle();
          expect(find.byKey(dots), findsNothing);
          expect(
            find.byKey(const ValueKey('translate-current-stage')),
            findsOneWidget,
          );
          expect(calls, hasLength(requests));
          expect(tester.getRect(pill).left, place.left);
          expect(tester.getRect(pill).center.dy, place.center.dy);
        }
        BotToast.cleanAll();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        for (final page in pages) {
          page.decodedImage = null;
        }
      },
    );
  }
}
