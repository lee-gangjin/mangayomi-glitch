import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_curl_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_physics_glitch.dart';
import 'package:shiori/shiori.dart';

const _size = Size(800, 600);
final _captureDir = Platform.environment['PAGE_CURL_CAPTURE_DIR'];
final _pagesDir = Platform.environment['PAGE_CURL_PAGES_DIR'];

Widget _reader(
  PageController controller, {
  bool on = true,
  bool spread = false,
  bool reverse = false,
  List<ui.Image>? images,
  bool overlay = false,
  Color background = Colors.black,
  Color? paper,
}) {
  Widget page(int index) => paper != null
      ? const SizedBox.expand()
      : images == null
      ? ColoredBox(
          color: Colors.primaries[index % Colors.primaries.length],
          child: Center(child: Text('page $index')),
        )
      : RawImage(image: images[index % images.length], fit: BoxFit.contain);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.light(surface: background)),
    home: RepaintBoundary(
      key: const ValueKey('capture'),
      child: ColoredBox(
        color: background,
        child: PageView.builder(
          controller: controller,
          reverse: reverse,
          pageSnapping: false,
          physics: GlitchSmoothPagePhysics(curl: on),
          itemCount: 6,
          itemBuilder: (context, index) => PageCurlItemGlitch(
            controller: controller,
            index: index,
            on: on,
            spread: spread,
            paper: paper,
            child: Stack(
              fit: StackFit.expand,
              children: [
                spread
                    ? Row(
                        children: [
                          for (final i in reverse ? [1, 0] : [0, 1])
                            Expanded(child: page(index * 2 + i)),
                        ],
                      )
                    : page(index),
                if (overlay)
                  const Positioned(
                    left: 20,
                    top: 20,
                    child: PageCurlOverlayGlitch(
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: ColoredBox(color: Colors.purple),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _capture(WidgetTester tester, String name) async {
  final dir = _captureDir;
  if (dir == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('capture')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<List<ui.Image>> _marginImages({bool book = false}) async {
  final result = <ui.Image>[];
  for (var i = 0; i < 4; i++) {
    final size = book
        ? const Size(300, 560)
        : i.isEven
        ? const Size(240, 520)
        : const Size(680, 240);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawColor(Colors.primaries[i], BlendMode.src);
    canvas.drawRect(
      Rect.fromLTWH(20, 20, size.width - 40, size.height / 3),
      Paint()..color = Colors.amber,
    );
    if (book) {
      canvas.drawColor(Colors.white, BlendMode.src);
      for (var row = 0; row < 3; row++) {
        final rect = Rect.fromLTWH(10, 15 + row * 180, 280, 160);
        canvas.drawRect(rect, Paint()..color = Colors.grey.shade300);
        canvas.drawRect(
          rect,
          Paint()
            ..color = Colors.black
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
        canvas.drawCircle(
          Offset(100 + i * 20, 95 + row * 180),
          45,
          Paint()..color = Colors.grey.shade700,
        );
        for (var line = 0; line < 5; line++) {
          canvas.drawLine(
            Offset(190, 45 + row * 180 + line * 18),
            Offset(260, 45 + row * 180 + line * 18),
            Paint()
              ..color = Colors.black
              ..strokeWidth = 3,
          );
        }
      }
    }
    final picture = recorder.endRecording();
    result.add(await picture.toImage(size.width.toInt(), size.height.toInt()));
    picture.dispose();
  }
  return result;
}

void main() {
  for (final reverse in [false, true]) {
    for (final tap in [false, true]) {
      testWidgets(
        'previous single starts at the grabbed edge: rtl=$reverse tap=$tap',
        (tester) async {
          await tester.binding.setSurfaceSize(_size);
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.runAsync(PageCurlGlitch.load);
          final controller = PageController(initialPage: 2);
          final images = (await tester.runAsync(() async {
            final result = <ui.Image>[];
            for (final color in [Colors.red, Colors.blue, Colors.green]) {
              final recorder = ui.PictureRecorder();
              Canvas(recorder).drawColor(color, BlendMode.src);
              final picture = recorder.endRecording();
              result.add(await picture.toImage(800, 600));
              picture.dispose();
            }
            return result;
          }))!;
          addTearDown(() {
            for (final image in images) {
              image.dispose();
            }
          });
          await tester.pumpWidget(
            _reader(controller, reverse: reverse, images: images),
          );
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('capture')),
          );
          Future<Uint8List> pixels() async => (await tester.runAsync(() async {
            final image = await boundary.toImage();
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!.buffer.asUint8List();
            image.dispose();
            return bytes;
          }))!;
          final rest = await pixels();
          final name = 'previous_${reverse}_${tap ? 'tap' : 'drag'}';
          await _capture(tester, '${name}_rest');
          final gesture = tap
              ? null
              : await tester.startGesture(Offset(reverse ? 780 : 20, 560));
          if (tap) {
            expect(PageCurlGlitch.turn(controller, 1), true);
          } else {
            await gesture!.moveBy(Offset(reverse ? -20 : 20, 0));
          }
          await tester.pump();
          final curl = PageCurlGlitch.of(controller);
          for (final progress in [0.05, 0.15]) {
            if (tap) {
              await tester.pump(
                Duration(milliseconds: progress == 0.05 ? 80 : 60),
              );
            } else {
              final remaining = progress * 800 - (2 - controller.page!) * 800;
              await gesture!.moveBy(
                Offset(reverse ? -remaining : remaining, 0),
              );
              await tester.pump();
            }
            await tester.pump();
            await tester.pump();
            await _capture(tester, '${name}_$progress');
            final actual = await pixels();
            var changed = 0;
            for (var y = 0; y < 600; y++) {
              for (var x = 0; x < 800; x++) {
                final offset = (y * 800 + x) * 4;
                if (actual[offset] == rest[offset] &&
                    actual[offset + 1] == rest[offset + 1] &&
                    actual[offset + 2] == rest[offset + 2]) {
                  continue;
                }
                changed++;
                expect(
                  reverse ? 799 - x : x,
                  lessThan((progress + 0.2) * 800),
                  reason:
                      'changed pixel $x,$y away from grabbed edge at $progress',
                );
              }
            }
            expect(changed, greaterThan(100));
          }
          expect(curl.frame!.sheet, 2);
          expect(curl.frame!.under, 1);
          await gesture?.cancel();
          await tester.pumpAndSettle();
          expect(controller.page, tap ? 1 : 2);
          if (!tap) expect(await pixels(), rest);
          await _capture(tester, '${name}_${tap ? 'end' : 'cancel'}');
          await tester.pumpWidget(const SizedBox());
          controller.dispose();
        },
      );
    }
  }

  testWidgets('a page of text turns on the colour the reader gives it', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(_size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(PageCurlGlitch.load);
    for (final spread in [false, true]) {
      const paper = Color(0xFF292832);
      final controller = PageController();
      await tester.pumpWidget(
        _reader(controller, spread: spread, background: paper, paper: paper),
      );
      PageCurlGlitch.of(controller)
          .down(const PointerDownEvent(position: Offset(780, 300)));
      controller.jumpTo(_size.width * 0.5);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(PageCurlGlitch.of(controller).composited, 0);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('capture')),
      );
      final bytes = (await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;
      for (var y = 0; y < 600; y += 20) {
        for (var x = 0; x < 800; x += 20) {
          final at = (y * 800 + x) * 4;
          expect(
            bytes.sublist(at, at + 3).every((v) => v <= 0x40),
            isTrue,
            reason: 'spread=$spread $x,$y ${bytes.sublist(at, at + 4)}',
          );
        }
      }
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });

  testWidgets('single sheet back stays light across reader backgrounds', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(_size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(PageCurlGlitch.load);
    final images = (await tester.runAsync(_marginImages))!;
    addTearDown(() {
      for (final image in images) {
        image.dispose();
      }
    });
    List<int>? expected;
    for (final background in [
      Colors.black,
      Colors.grey,
      Colors.white,
      ShioriNeutrals.dark.ground,
      ShioriNeutrals.light.ground,
    ]) {
      final controller = PageController();
      await tester.pumpWidget(
        _reader(controller, images: images, background: background),
      );
      PageCurlGlitch.of(controller)
          .down(const PointerDownEvent(position: Offset(780, 300)));
      controller.jumpTo(_size.width * 0.7);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('capture')),
      );
      final samples = (await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        image.dispose();
        return [
          for (final x in [20, 100, 200])
            ...bytes.buffer.asUint8List((300 * 800 + x) * 4, 4),
        ];
      }))!;
      for (var i = 0; i < samples.length; i++) {
        expect(samples[i], i % 4 == 3 ? 255 : greaterThan(180));
      }
      expect(samples, expected ??= samples);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });

  for (final background in [Colors.black, Colors.white]) {
    for (final spread in [false, true]) {
      for (final reverse in [false, true]) {
        for (final book in [false, true]) {
          testWidgets(
            'margin captures: ${background.toARGB32()} $spread rtl=$reverse book=$book',
            skip: _captureDir == null,
            (tester) async {
              await tester.binding.setSurfaceSize(_size);
              addTearDown(() => tester.binding.setSurfaceSize(null));
              await tester.runAsync(PageCurlGlitch.load);
              final images = await tester.runAsync(
                () => _marginImages(book: book),
              );
              final controller = PageController(initialPage: 2);
              await tester.pumpWidget(
                _reader(
                  controller,
                  spread: spread,
                  reverse: reverse,
                  images: images,
                  background: background,
                ),
              );
              final name =
                  '${background == Colors.black ? 'black' : 'white'}_${spread ? 'spread' : 'single'}_${reverse ? 'rtl' : 'ltr'}_${book ? 'book' : 'mixed'}';
              await _capture(tester, '${name}_rest');
              for (final backward in [false, true]) {
                controller.jumpToPage(2);
                await tester.pump();
                for (final progress in [0.1, 0.4, 0.7, 0.999]) {
                  controller.jumpTo(
                    (2 + (backward ? -progress : progress)) * _size.width,
                  );
                  await tester.pump();
                  await tester.pump();
                  await tester.pump();
                  await _capture(
                    tester,
                    '${name}_${backward ? 'back' : 'next'}_$progress',
                  );
                }
                controller.jumpToPage(backward ? 1 : 3);
                await tester.pumpAndSettle();
                await _capture(
                  tester,
                  '${name}_${backward ? 'back' : 'next'}_end',
                );
              }
              await tester.pumpWidget(const SizedBox());
              controller.dispose();
              for (final image in images!) {
                image.dispose();
              }
            },
          );
        }
      }
    }
  }
  for (final different in [false, true]) {
    for (final reverse in [false, true]) {
      for (final backward in [false, true]) {
        testWidgets(
          'uncovered stationary page keeps RGBA: different=$different rtl=$reverse back=$backward',
          (tester) async {
            await tester.binding.setSurfaceSize(_size);
            addTearDown(() => tester.binding.setSurfaceSize(null));
            await tester.runAsync(PageCurlGlitch.load);
            final images = await tester.runAsync(() async {
              final result = <ui.Image>[];
              for (var i = 0; i < 4; i++) {
                final size = different && i >= 2
                    ? const Size(700, 200)
                    : const Size(400, 600);
                final recorder = ui.PictureRecorder();
                final canvas = Canvas(recorder);
                canvas.drawColor(Colors.primaries[i], BlendMode.src);
                canvas.drawRect(
                  Rect.fromLTWH(
                    0,
                    size.height / 3,
                    size.width,
                    size.height / 3,
                  ),
                  Paint()..color = Colors.teal,
                );
                final picture = recorder.endRecording();
                result.add(
                  await picture.toImage(
                    size.width.toInt(),
                    size.height.toInt(),
                  ),
                );
                picture.dispose();
              }
              return result;
            });
            final controller = PageController(initialPage: 2);
            await tester.pumpWidget(
              _reader(
                controller,
                reverse: reverse,
                spread: true,
                images: images,
              ),
            );
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('capture')),
            );
            Future<ByteData?> pixels() => tester.runAsync(() async {
              final image = await boundary.toImage();
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              );
              image.dispose();
              return bytes!;
            });
            final before = (await pixels())!;
            final mirror = reverse != backward;
            for (final progress in [0.25, 0.4]) {
              controller.jumpTo(
                (2 + (backward ? -progress : progress)) * _size.width,
              );
              await tester.pump();
              await tester.pump();
              await tester.pump();
              final during = (await pixels())!;
              for (var y = 0; y < 600; y++) {
                final start = (y * 800 + (mirror ? 400 : 0)) * 4;
                expect(
                  during.buffer.asUint8List(start, 400 * 4),
                  before.buffer.asUint8List(start, 400 * 4),
                  reason: 'stationary row $y at $progress',
                );
              }
            }
            await tester.pumpWidget(const SizedBox());
            controller.dispose();
            for (final image in images!) {
              image.dispose();
            }
          },
        );
      }
    }
  }

  for (final reverse in [false, true]) {
    for (final spread in [false, true]) {
      testWidgets(
        'opaque viewport and HUD stay separate: rtl=$reverse spread=$spread',
        (tester) async {
          await tester.binding.setSurfaceSize(_size);
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.runAsync(PageCurlGlitch.load);
          final images = await tester.runAsync(() async {
            final result = <ui.Image>[];
            for (final size in [
              const Size(180, 600),
              const Size(700, 200),
              const Size(700, 200),
              const Size(180, 600),
            ]) {
              final recorder = ui.PictureRecorder();
              Canvas(
                recorder,
              ).drawColor(Colors.orange.withValues(alpha: 0.4), BlendMode.src);
              final picture = recorder.endRecording();
              result.add(
                await picture.toImage(size.width.toInt(), size.height.toInt()),
              );
              picture.dispose();
            }
            return result;
          });
          final controller = PageController(initialPage: 2);
          await tester.pumpWidget(
            _reader(
              controller,
              reverse: reverse,
              spread: spread,
              images: images,
              overlay: true,
            ),
          );
          for (final backward in [false, true]) {
            controller.jumpToPage(2);
            await tester.pump();
            PageCurlGlitch.turn(controller, backward ? 1 : 3);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 240));
            await tester.pump();
            expect(
              PageCurlGlitch.of(controller).composited,
              backward ? 1 : 2,
              reason:
                  'page=${controller.page} frame=${PageCurlGlitch.of(controller).frame} images=${PageCurlGlitch.of(controller).images.keys}',
            );
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('capture')),
            );
            final bytes = await tester.runAsync(() async {
              final image = await boundary.toImage();
              final data = await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              );
              image.dispose();
              return data!;
            });
            final pixel = (30 * 800 + 30) * 4;
            await _capture(tester, 'hud_${reverse}_${spread}_$backward');
            expect(bytes!.getUint8(pixel), 156);
            expect(bytes.getUint8(pixel + 1), 39);
            expect(bytes.getUint8(pixel + 2), 176);
            expect(bytes.getUint8(pixel + 3), 255);
            for (var i = 3; i < bytes.lengthInBytes; i += 4) {
              expect(
                bytes.getUint8(i),
                255,
                reason: 'transparent sheet pixel ${i ~/ 4}',
              );
            }
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
          await tester.pumpWidget(const SizedBox());
          controller.dispose();
          for (final image in images!) {
            image.dispose();
          }
        },
      );
    }
  }

  test('paper geometry stays the viewport size throughout each turn', () {
    for (final spread in [false, true]) {
      for (final p in [0.0, 0.1, 0.5, 0.9, 1.0]) {
        final fold = curlFoldGlitch(_size, spread, p, 0.4, 560);
        expect(fold.sheet, spread ? 400 : 800);
        expect(fold.spine, spread ? 400 : 0);
      }
    }
  });

  test('paper excludes common margins without resizing either face', () {
    const pages = [
      Rect.fromLTRB(70, 20, 390, 580),
      Rect.fromLTRB(410, 30, 720, 570),
      Rect.fromLTRB(100, 40, 380, 560),
      Rect.fromLTRB(420, 25, 700, 575),
    ];
    for (final mirror in [false, true]) {
      final paper = curlSheetRectGlitch(_size, pages, true, mirror);
      expect(paper, const Rect.fromLTRB(400, 20, 730, 580));
      for (final p in [0.0, 0.25, 0.5, 0.75, 1.0]) {
        final fold = curlFoldGlitch(_size, true, p, 0, 300, paper: paper);
        expect(fold.sheet, 330);
        expect(fold.spine, 400);
      }
    }
    expect(curlSheetRectGlitch(_size, [], false, false), Offset.zero & _size);
    expect(
      curlSheetRectGlitch(_size, pages, false, false),
      const Rect.fromLTRB(70, 20, 720, 580),
    );
    expect(
      curlImageRectGlitch(
        const Size(300, 600),
        _size,
        BoxFit.contain,
        Alignment.center,
      ),
      const Rect.fromLTRB(250, 0, 550, 600),
    );
  });

  test('previous turns lift the current sheet from the opposite edge', () {
    for (final reverse in [false, true]) {
      for (final spread in [false, true]) {
        for (final p in [0.01, 0.25, 0.5, 0.9, 0.99]) {
          final next = curlTurnGlitch((2, p), 2, reverse);
          final previous = curlTurnGlitch((1, 1 - p), 2, reverse);
          expect(next.sheet, 2);
          expect(next.under, 3);
          expect(next.progress, p);
          expect(next.mirror, reverse);
          expect(previous.sheet, 2);
          expect(previous.under, 1);
          expect(previous.progress, closeTo(p, 1e-10));
          expect(previous.mirror, !reverse);
          final a = curlFoldGlitch(_size, spread, next.progress, 0.4, 560);
          final b = curlFoldGlitch(_size, spread, previous.progress, 0.4, 560);
          expect((a.point - b.point).distance, lessThan(1e-10));
          expect(a.radius, closeTo(b.radius, 1e-10));
          expect(a.lift, closeTo(b.lift, 1e-10));
        }
      }
    }
  });

  for (final reverse in [false, true]) {
    for (final spread in [false, true]) {
      testWidgets(
        'different sizes drag, cancel and tap both ways: rtl=$reverse spread=$spread',
        (tester) async {
          await tester.binding.setSurfaceSize(_size);
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.runAsync(PageCurlGlitch.load);
          final images = await tester.runAsync(_marginImages);
          final controller = PageController(initialPage: 2);
          await tester.pumpWidget(
            _reader(
              controller,
              reverse: reverse,
              spread: spread,
              images: images,
            ),
          );
          final curl = PageCurlGlitch.of(controller);
          final start = Offset(reverse ? 780 : 20, 560);
          final sign = reverse ? -1.0 : 1.0;
          final gesture = await tester.startGesture(start);
          await gesture.moveBy(Offset(sign * 40, 0));
          await tester.pump();
          await gesture.moveBy(Offset(sign * 200, -60));
          await tester.pump();
          await tester.pump();
          expect(curl.frame!.sheet, 2);
          expect(curl.frame!.under, 1);
          expect(curl.frame!.mirror, !reverse);
          expect(curl.frame!.progress, closeTo(0.3, 0.01));
          expect(curl.composited, 1);
          final tilt = curl.tilt(_size, spread, curl.frame!.progress).$1;
          expect(tilt, greaterThan(0));
          await gesture.up();
          expect(curl.tilt(_size, spread, curl.frame!.progress).$1, tilt);
          expect(curl.tilt(_size, spread, 0).$1, 0);
          expect(curl.tilt(_size, spread, 1).$1, 0);
          await tester.pumpAndSettle();
          expect(controller.page, 2);
          expect(curl.images, isEmpty);

          final back = await tester.startGesture(start);
          await back.moveBy(Offset(sign * 40, 0));
          await tester.pump();
          await back.moveBy(Offset(sign * 500, -60));
          await tester.pump();
          await tester.pump();
          expect(curl.frame!.sheet, 2);
          expect(curl.frame!.progress, greaterThan(0.5));
          await back.up();
          await tester.pumpAndSettle();
          expect(controller.page, 1);
          expect(curl.frame, isNull);
          expect(curl.images, isEmpty);

          expect(PageCurlGlitch.turn(controller, 0), true);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 260));
          expect(curl.frame!.sheet, 1);
          expect(curl.frame!.under, 0);
          expect(curl.frame!.mirror, !reverse);
          expect(curl.frame!.progress, closeTo(0.5, 0.05));
          await tester.pumpAndSettle();
          expect(controller.page, 0);

          PageCurlGlitch.turn(controller, 1);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 260));
          expect(curl.frame!.sheet, 0);
          expect(curl.frame!.under, 1);
          expect(curl.frame!.mirror, reverse);
          await tester.pumpAndSettle();
          expect(controller.page, 1);
          for (final distance in [200.0, 500.0]) {
            final next = await tester.startGesture(
              Offset(reverse ? 20 : 780, 560),
            );
            await next.moveBy(Offset(-sign * 40, 0));
            await tester.pump();
            await next.moveBy(Offset(-sign * distance, -60));
            await tester.pump();
            await tester.pump();
            expect(curl.frame!.sheet, 1);
            expect(curl.frame!.under, 2);
            expect(curl.composited, 1);
            await next.up();
            await tester.pumpAndSettle();
            expect(controller.page, distance < 400 ? 1 : 2);
            expect(curl.images, isEmpty);
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          controller.dispose();
          for (final image in images!) {
            image.dispose();
          }
        },
      );
    }
  }

  test('the reverse print shows only while a spread sheet lands', () {
    for (final p in [0.1, 0.5, 0.9, 1.0]) {
      expect(curlFoldGlitch(_size, false, p, 0, 300).reverse, 0);
    }
    expect(curlFoldGlitch(_size, true, 0.5, 0, 300).reverse, 0);
    expect(
      curlFoldGlitch(_size, true, 0.85, 0, 300).reverse,
      closeTo(0.5, 1e-9),
    );
    expect(curlFoldGlitch(_size, true, 1, 0, 300).reverse, 1);
  });

  test('the fold starts at the free edge and ends at the spine', () {
    final start = curlFoldGlitch(_size, true, 0, 0.4, 300);
    expect(start.point.dx, 800);
    expect(start.radius, 0);
    final end = curlFoldGlitch(_size, true, 1, 0.4, 300);
    expect(end.point.dx, 400);
    expect(end.radius, 0);
    expect(end.normal, const Offset(1, 0));
    final single = curlFoldGlitch(_size, false, 1, 0.4, 300);
    expect(single.point.dx + single.radius, lessThan(0));
    expect(single.lift, 0);
  });

  test('a tilted fold never crosses the spine', () {
    for (var p = 0.05; p < 1; p += 0.05) {
      for (final tilt in [-0.78, 0.78]) {
        final fold = curlFoldGlitch(_size, true, p, tilt, 300);
        final axis = fold.point + fold.normal * (3.14159265 * fold.radius / 2);
        final slope = fold.normal.dy / fold.normal.dx;
        for (final y in [0.0, 600.0]) {
          expect(axis.dx - (y - axis.dy) * slope, greaterThanOrEqualTo(399.99));
        }
      }
    }
  });

  testWidgets('a drag curls the page and a release finishes the turn', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(_size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(PageCurlGlitch.load);
    expect(PageCurlGlitch.program, isNotNull);
    final controller = PageController();
    await tester.pumpWidget(_reader(controller));
    final curl = PageCurlGlitch.of(controller);
    expect(curl.pair, isNull);

    final gesture = await tester.startGesture(const Offset(780, 560));
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-400, -60));
    await tester.pump();
    await tester.pump();
    expect(curl.pair!.$1, 0);
    expect(curl.composited, 0);
    expect(curl.images.keys, containsAll([0, 1]));
    expect(curl.tilt(_size, false, curl.pair!.$2).$1, greaterThan(0));
    expect(tester.takeException(), isNull);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(controller.page, 1);
    expect(curl.pair, isNull);
    expect(curl.images, isEmpty);
    expect(curl.composited, isNull);
  });

  testWidgets('a page that takes the place of another still turns', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(_size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(PageCurlGlitch.load);
    final controller = PageController();
    final curl = PageCurlGlitch.of(controller);
    var pages = ['a', 'loading', 'c', 'd'];
    Widget reader() => MaterialApp(
      home: PageView.builder(
        controller: controller,
        pageSnapping: false,
        allowImplicitScrolling: true,
        physics: const GlitchSmoothPagePhysics(curl: true),
        itemCount: pages.length,
        findChildIndexCallback: (key) {
          final index = pages.indexOf((key as ValueKey<String>).value);
          return index < 0 ? null : index;
        },
        itemBuilder: (context, index) => PageCurlItemGlitch(
          key: ValueKey(pages[index]),
          controller: controller,
          index: index,
          on: true,
          child: ColoredBox(
            color: Colors.primaries[index],
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    Future<void> turns(int to) async {
      expect(PageCurlGlitch.turn(controller, to), true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(curl.composited, to - 1);
      await tester.pumpAndSettle();
      expect(controller.page, to);
    }

    await tester.pumpWidget(reader());
    pages = ['a', 'b', 'c', 'd'];
    await tester.pumpWidget(reader());
    await turns(1);

    pages = ['before', 'a', 'b', 'c', 'd'];
    await tester.pumpWidget(reader());
    await tester.pump();
    await turns(controller.page!.round() + 1);
  });

  testWidgets('a tap turn runs for the curl duration', (tester) async {
    await tester.binding.setSurfaceSize(_size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = PageController();
    await tester.pumpWidget(_reader(controller));
    expect(PageCurlGlitch.turn(controller, 1), true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    expect(controller.page, closeTo(0.5, 0.05));
    await tester.pumpAndSettle();
    expect(controller.page, 1);
  });

  testWidgets('the settle slows down once the option has loaded', (
    tester,
  ) async {
    final controller = PageController();
    await tester.pumpWidget(_reader(controller, on: false));
    await tester.pumpWidget(_reader(controller));
    final physics =
        controller.position.physics.parent! as GlitchSmoothPagePhysics;
    expect(physics.curl, true);
  });

  testWidgets('off leaves the page view as it was', (tester) async {
    final controller = PageController();
    await tester.pumpWidget(_reader(controller, on: false));
    expect(PageCurlGlitch.turn(controller, 1), false);
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pump();
    expect(PageCurlGlitch.of(controller).pair, isNull);
    expect(PageCurlGlitch.of(controller).images, isEmpty);
    await tester.pumpAndSettle();
  });

  testWidgets('capture', skip: _captureDir == null || _pagesDir == null, (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(_size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(PageCurlGlitch.load);
    final images = await tester.runAsync(() async {
      final files = Directory(_pagesDir!).listSync().whereType<File>().toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      return [
        for (final file in files)
          (await (await ui.instantiateImageCodec(
            file.readAsBytesSync(),
          )).getNextFrame()).image,
      ];
    });
    for (final (name, spread, reverse) in [
      ('single_ltr', false, false),
      ('single_rtl', false, true),
      ('spread_ltr', true, false),
      ('spread_rtl', true, true),
    ]) {
      final controller = PageController();
      await tester.pumpWidget(
        _reader(controller, spread: spread, reverse: reverse, images: images),
      );
      final from = reverse ? const Offset(20, 560) : const Offset(780, 560);
      final gesture = await tester.startGesture(from);
      final step = Offset(reverse ? 80 : -80, -12);
      await gesture.moveBy(Offset(step.dx / 4, 0));
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(step);
        await tester.pump();
        await tester.pump();
        await _capture(tester, '${name}_drag_$i');
      }
      await gesture.up();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 60));
        await _capture(tester, '${name}_settle_$i');
      }
      await tester.pumpAndSettle();
      PageCurlGlitch.turn(controller, 2);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 80));
        await _capture(tester, '${name}_tap_$i');
      }
      await tester.pumpAndSettle();
      final back = await tester.startGesture(Offset(reverse ? 780 : 20, 560));
      await back.moveBy(Offset(-step.dx / 4, 0));
      for (var i = 0; i < 6; i++) {
        await back.moveBy(Offset(-step.dx, step.dy));
        await tester.pump();
        await tester.pump();
        await _capture(tester, '${name}_back_drag_$i');
      }
      await back.up();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 60));
        await _capture(tester, '${name}_back_settle_$i');
      }
      await tester.pumpAndSettle();
      PageCurlGlitch.turn(controller, 0);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 80));
        await _capture(tester, '${name}_back_tap_$i');
      }
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }
  });
}
