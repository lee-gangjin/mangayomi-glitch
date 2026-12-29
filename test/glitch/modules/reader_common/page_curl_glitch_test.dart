import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_curl_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_physics_glitch.dart';
import 'package:mangayomi/glitch/services/app_exit_glitch.dart';
import 'package:shiori/shiori.dart';

const _size = Size(800, 600);

Widget _reader(
  PageController controller, {
  bool on = true,
  bool spread = false,
  bool reverse = false,
  List<ui.Image?>? images,
  bool overlay = false,
  Color background = Colors.black,
  Color? paper,
  bool Function(bool left)? printed,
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
            printed: printed,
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
    for (final tap in [reverse]) {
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

  testWidgets('the turn is the page cell whatever the size of its image', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(_size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(PageCurlGlitch.load);
    Future<ui.Image> clear(int width, int height) async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder);
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, height);
      picture.dispose();
      return image;
    }

    final narrow = (await tester.runAsync(() => clear(120, 480)))!;
    final wide = (await tester.runAsync(() => clear(480, 120)))!;
    addTearDown(narrow.dispose);
    addTearDown(wide.dispose);
    for (final spread in [false, true]) {
      for (final progress in [1.1, 1.4, 1.7, 0.9, 0.6, 0.3]) {
        final frames = <Uint8List>[];
        for (final images in [
          [narrow, narrow],
          [wide, wide],
          [narrow, narrow, wide, wide],
        ]) {
          final controller = PageController(initialPage: 1);
          await tester.pumpWidget(
            _reader(
              controller,
              spread: spread,
              images: images,
              background: Colors.white,
            ),
          );
          controller.jumpTo(progress * _size.width);
          await tester.pump();
          await tester.pump();
          await tester.pump();
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('capture')),
          );
          frames.add(
            (await tester.runAsync(() async {
              final frame = await boundary.toImage();
              final data = await frame.toByteData();
              frame.dispose();
              return data!.buffer.asUint8List();
            }))!,
          );
          await tester.pumpWidget(const SizedBox());
          controller.dispose();
        }
        final reason = 'spread=$spread progress=$progress';
        expect(frames[0].any((value) => value != 255), isTrue, reason: reason);
        expect(frames[1], frames[0], reason: reason);
        expect(frames[2], frames[0], reason: reason);
      }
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

  for (final different in [false, true]) {
    for (final reverse in [false, true]) {
      for (final backward in [different != reverse]) {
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
    for (final spread in [reverse]) {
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
        expect(
          curlSheetRectGlitch(_size, spread),
          Rect.fromLTRB(fold.spine, 0, 800, 600),
        );
      }
    }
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
    for (final spread in [!reverse]) {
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

  test('a spread sheet with no page behind it prints only as it lands', () {
    for (final p in [0.1, 0.5, 0.9, 1.0]) {
      expect(curlFoldGlitch(_size, false, p, 0, 300).reverse, 0);
      expect(curlFoldGlitch(_size, false, p, 0, 300, true).reverse, 0);
      expect(curlFoldGlitch(_size, true, p, 0, 300, true).reverse, 1);
    }
    expect(curlFoldGlitch(_size, true, 0.5, 0, 300).reverse, 0);
    expect(
      curlFoldGlitch(_size, true, 0.85, 0, 300).reverse,
      closeTo(0.5, 1e-9),
    );
    expect(curlFoldGlitch(_size, true, 1, 0, 300).reverse, 1);
  });

  for (final reverse in [false, true]) {
    for (final backward in [reverse]) {
      testWidgets(
        'the back of a spread sheet is the page it lands as: rtl=$reverse back=$backward',
        (tester) async {
          await tester.binding.setSurfaceSize(_size);
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.runAsync(PageCurlGlitch.load);
          final mirror = reverse != backward;
          final asked = <bool>[];
          var faced = true;
          final controller = PageController(initialPage: 2);
          await tester.pumpWidget(
            _reader(
              controller,
              reverse: reverse,
              spread: true,
              printed: (left) {
                asked.add(left);
                return faced;
              },
            ),
          );
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('capture')),
          );
          Future<int> row(Color colour, double within) async {
            final bytes = (await tester.runAsync(() async {
              final image = await boundary.toImage();
              final data = await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              );
              image.dispose();
              return data!;
            }))!;
            var found = 0;
            for (var x = 0; x < 800; x++) {
              final at = (300 * 800 + x) * 4;
              final off =
                  (bytes.getUint8(at) / 255 - colour.r).abs() +
                  (bytes.getUint8(at + 1) / 255 - colour.g).abs() +
                  (bytes.getUint8(at + 2) / 255 - colour.b).abs();
              if (off < within) found++;
            }
            return found;
          }

          Future<void> turn() async {
            controller.jumpTo(2 * _size.width);
            await tester.pump();
            controller.jumpTo((2 + (backward ? -0.4 : 0.4)) * _size.width);
            await tester.pump();
            await tester.pump();
            await tester.pump();
          }

          final landing =
              Colors.primaries[(backward ? 1 : 3) * 2 + (backward ? 1 : 0)];
          final paper = ShioriNeutrals.light.ground;
          await turn();
          expect(asked.toSet(), {!mirror});
          expect(await row(landing, 0.15), greaterThan(10));
          expect(await row(paper, 0.3), 0);
          faced = false;
          await turn();
          expect(await row(landing, 0.15), 0);
          expect(await row(paper, 0.3), greaterThan(10));
          await tester.pumpWidget(const SizedBox());
          controller.dispose();
        },
      );
    }
  }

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
    expect(curl.shader, isNull);
  });

  testWidgets('a turn stopped under the finger lets go of its page images', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(_size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(PageCurlGlitch.load);
    final controller = PageController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_reader(controller));
    final curl = PageCurlGlitch.of(controller);
    final gesture = await tester.startGesture(const Offset(780, 560));
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-500, -60));
    await tester.pump();
    await tester.pump();
    expect(curl.shader, isNotNull);

    AppExitGlitch.clearing.value = true;
    addTearDown(() => AppExitGlitch.clearing.value = false);
    await tester.pumpWidget(_reader(controller));
    expect(curl.shader, isNull);
    await gesture.moveBy(const Offset(-50, 0));
    await tester.pump();
    expect(curl.shader, isNull);
    expect(curl.images, isEmpty);

    AppExitGlitch.clearing.value = false;
    await gesture.moveBy(const Offset(-50, 0));
    await tester.pump();
    await tester.pump();
    expect(curl.shader, isNotNull);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(controller.page, 1);
  });

  testWidgets('a reader closed during a turn lets go of its page images', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(_size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(PageCurlGlitch.load);
    final controller = PageController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_reader(controller));
    final curl = PageCurlGlitch.of(controller);
    PageCurlGlitch.turn(controller, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    final shader = curl.shader!;
    expect(shader.debugDisposed, false);

    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
    expect(curl.shader, isNull);
    expect(shader.debugDisposed, true);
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
}
