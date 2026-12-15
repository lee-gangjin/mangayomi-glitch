import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_curl_glitch.dart';
import 'package:shiori/shiori.dart';

const _size = Size(80, 60);

Future<ui.Image> _page(bool wide, bool spread, Color color) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  for (var side = 0; side < (spread ? 2 : 1); side++) {
    final width = spread ? 40.0 : 80.0;
    final rect = wide
        ? Rect.fromLTWH(side * width + 2, 22, width - 4, 16)
        : Rect.fromLTWH(side * width + width / 3, 2, width / 3, 56);
    canvas.drawRect(rect, Paint()..color = color);
    canvas.drawRect(
      Rect.fromLTWH(rect.left, rect.top, rect.width / 2, rect.height / 2),
      Paint()..color = Colors.amber.withValues(alpha: 0.4),
    );
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(80, 60);
  picture.dispose();
  return image;
}

Future<Uint8List> _pixels(void Function(Canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = await picture.toImage(80, 60);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  picture.dispose();
  return bytes!.buffer.asUint8List();
}

void main() {
  testWidgets('spread margins, gutter and landing preserve the reader ground', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await PageCurlGlitch.load();
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTRB(6, 6, 74, 54),
        Paint()..color = Colors.white,
      );
      final picture = recorder.endRecording();
      final page = await picture.toImage(80, 60);
      picture.dispose();
      final shader = PageCurlGlitch.program!.fragmentShader();
      final paper = ShioriNeutrals.light.ground;
      try {
        for (final background in [
          Colors.black,
          Colors.grey,
          Colors.white,
          ShioriNeutrals.dark.ground,
          ShioriNeutrals.light.ground,
        ]) {
          for (final mirror in [false, true]) {
            for (final p in [0.0, 0.01, 0.25, 0.4, 0.7, 0.9, 0.99, 1.0]) {
              const bounds = Rect.fromLTRB(40, 6, 74, 54);
              final fold = curlFoldGlitch(_size, true, p, 0, 30, paper: bounds);
              final values = [
                80.0,
                60.0,
                fold.point.dx,
                fold.point.dy,
                fold.normal.dx,
                fold.normal.dy,
                fold.radius,
                fold.spine,
                fold.sheet,
                mirror ? 1.0 : 0.0,
                1.0,
                fold.lift,
                background.r,
                background.g,
                background.b,
                paper.r,
                paper.g,
                paper.b,
                bounds.left,
                bounds.top,
                bounds.right,
                bounds.bottom,
                fold.reverse,
              ];
              for (var i = 0; i < values.length; i++) {
                shader.setFloat(i, values[i]);
              }
              shader
                ..setImageSampler(0, page)
                ..setImageSampler(1, page);
              final pixels = await _pixels(
                (canvas) => canvas.drawRect(
                  Offset.zero & _size,
                  Paint()..shader = shader,
                ),
              );
              List<int> at(int x, int y) => pixels.sublist(
                (y * 80 + (mirror ? 79 - x : x)) * 4,
                (y * 80 + (mirror ? 79 - x : x) + 1) * 4,
              );
              final ground = [
                (background.r * 255).round(),
                (background.g * 255).round(),
                (background.b * 255).round(),
                255,
              ];
              for (final (x, y) in [(1, 30), (78, 30), (40, 2), (40, 58)]) {
                expect(
                  at(x, y),
                  ground,
                  reason: 'margin $x,$y p=$p mirror=$mirror',
                );
              }
              if (p == 0.25 || p == 0.4) {
                expect(at(40, 30)[0], inInclusiveRange(225, 250));
                expect(at(44, 30)[0], greaterThan(at(40, 30)[0]));
                expect(at(38, 30), [255, 255, 255, 255]);
              }
              if (p == 0.7) {
                expect(at(25, 30)[0], inInclusiveRange(170, 254));
              }
              if (p == 0 || p == 1) {
                final rest = await _pixels((canvas) {
                  canvas.drawColor(background, BlendMode.src);
                  canvas.drawImage(page, Offset.zero, Paint());
                });
                expect(pixels, rest);
              }
            }
          }
        }
      } finally {
        shader.dispose();
        page.dispose();
      }
    });
  });

  testWidgets(
    'white print and unprinted single back have the same paper color',
    (tester) async {
      await tester.runAsync(() async {
        await PageCurlGlitch.load();
        final page = await _page(false, false, Colors.white);
        final shader = PageCurlGlitch.program!.fragmentShader();
        final paper = ShioriNeutrals.light.ground;
        try {
          final values = [
            80.0,
            60.0,
            32.0,
            30.0,
            1.0,
            0.0,
            0.0,
            0.0,
            80.0,
            0.0,
            0.0,
            0.0,
            0.0,
            0.0,
            0.0,
            paper.r,
            paper.g,
            paper.b,
            0.0,
            0.0,
            80.0,
            60.0,
          ];
          for (var i = 0; i < values.length; i++) {
            shader.setFloat(i, values[i]);
          }
          shader
            ..setImageSampler(0, page)
            ..setImageSampler(1, page);
          final pixels = await _pixels(
            (canvas) =>
                canvas.drawRect(Offset.zero & _size, Paint()..shader = shader),
          );
          List<int> at(int x) =>
              pixels.sublist((45 * 80 + x) * 4, (45 * 80 + x + 1) * 4);
          for (var i = 0; i < 4; i++) {
            expect(at(20)[i], closeTo(at(2)[i], 1));
          }
          expect(at(2), [246, 246, 249, 255]);
        } finally {
          shader.dispose();
          page.dispose();
        }
      });
    },
  );

  testWidgets('single back has mirrored ink on background-independent paper', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await PageCurlGlitch.load();
      final a = await _page(false, false, Colors.red);
      final b = await _page(true, false, Colors.blue);
      final shader = PageCurlGlitch.program!.fragmentShader();
      final paper = ShioriNeutrals.light.ground;
      try {
        List<int>? expected;
        for (final background in [
          Colors.black,
          Colors.grey,
          Colors.white,
          ShioriNeutrals.dark.ground,
          ShioriNeutrals.light.ground,
        ]) {
          final values = [
            80.0,
            60.0,
            32.0,
            30.0,
            1.0,
            0.0,
            0.0,
            0.0,
            80.0,
            0.0,
            0.0,
            1.0,
            background.r,
            background.g,
            background.b,
            paper.r,
            paper.g,
            paper.b,
            0.0,
            0.0,
            80.0,
            60.0,
          ];
          for (var i = 0; i < values.length; i++) {
            shader.setFloat(i, values[i]);
          }
          shader
            ..setImageSampler(0, a)
            ..setImageSampler(1, b);
          final pixels = await _pixels(
            (canvas) =>
                canvas.drawRect(Offset.zero & _size, Paint()..shader = shader),
          );
          final back = [
            for (var y = 0; y < 60; y++)
              ...pixels.sublist(y * 80 * 4, (y * 80 + 32) * 4),
          ];
          for (var i = 0; i < back.length; i++) {
            expect(back[i], i % 4 == 3 ? 255 : greaterThan(210));
          }
          expect(back, expected ??= back);
          List<int> at(int x, int y) =>
              pixels.sublist((y * 80 + x) * 4, (y * 80 + x + 1) * 4);
          expect(at(2, 10), [246, 246, 249, 255]);
          expect(at(12, 10)[1], lessThan(at(28, 10)[1]));
          expect(at(12, 10)[1], lessThan(at(2, 10)[1]));
        }
      } finally {
        shader.dispose();
        a.dispose();
        b.dispose();
      }
    });
  });

  testWidgets('one back rule: blank paper in the air, visible on black', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await PageCurlGlitch.load();
      final a = await _page(false, true, Colors.red);
      final b = await _page(true, true, Colors.blue);
      final shader = PageCurlGlitch.program!.fragmentShader();
      try {
        Future<List<int>> back(
          bool spread,
          Color paper,
          double reverse, [
          ui.Image? front,
        ]) async {
          final values = [
            80.0,
            60.0,
            60.0,
            30.0,
            1.0,
            0.0,
            4.0,
            spread ? 40.0 : 0.0,
            spread ? 40.0 : 80.0,
            0.0,
            spread ? 1.0 : 0.0,
            1.0,
            paper.r,
            paper.g,
            paper.b,
            paper.r,
            paper.g,
            paper.b,
            spread ? 40.0 : 0.0,
            0.0,
            80.0,
            60.0,
            reverse,
          ];
          for (var i = 0; i < values.length; i++) {
            shader.setFloat(i, values[i]);
          }
          shader
            ..setImageSampler(0, front ?? a)
            ..setImageSampler(1, b);
          final pixels = await _pixels(
            (canvas) =>
                canvas.drawRect(Offset.zero & _size, Paint()..shader = shader),
          );
          return pixels.sublist((30 * 80 + 58) * 4, (30 * 80 + 58) * 4 + 3);
        }

        final light = ShioriNeutrals.light.ground;
        expect(await back(true, light, 0), await back(false, light, 0));
        expect(await back(true, light, 1), isNot(await back(true, light, 0)));
        expect(
          (await back(false, Colors.black, 0)).every((v) => v > 8),
          isTrue,
        );
        const dark = Color(0xFF292832);
        final filled = await _page(true, true, dark);
        final onFilled = await back(false, dark, 0, filled);
        filled.dispose();
        expect(onFilled, await back(false, dark, 0));
        final values = [
          80.0, 60.0, 66.0, 30.0, 1.0, 0.0, 4.0, 10.0, 60.0, 0.0, 0.0, 1.0, //
          0.5, 0.5, 0.5, light.r, light.g, light.b, 10.0, 10.0, 70.0, 50.0, 0.0,
        ];
        for (var i = 0; i < values.length; i++) {
          shader.setFloat(i, values[i]);
        }
        shader.setImageSampler(1, a);
        final pixels = await _pixels(
          (canvas) =>
              canvas.drawRect(Offset.zero & _size, Paint()..shader = shader),
        );
        expect(pixels.sublist((30 * 80 + 72) * 4, (30 * 80 + 72) * 4 + 3), [
          128,
          128,
          128,
        ]);
      } finally {
        shader.dispose();
        a.dispose();
        b.dispose();
      }
    });
  });

  testWidgets(
    'one sheet: even light across the fold line, shaded roll and fold ends',
    (tester) async {
      await tester.runAsync(() async {
        await PageCurlGlitch.load();
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawPaint(Paint()..color = Colors.white);
        final picture = recorder.endRecording();
        final page = await picture.toImage(80, 60);
        picture.dispose();
        final shader = PageCurlGlitch.program!.fragmentShader();
        final paper = ShioriNeutrals.light.ground;
        try {
          final values = [
            80.0,
            60.0,
            40.0,
            30.0,
            0.753,
            -0.658,
            8.0,
            0.0,
            80.0,
            0.0,
            0.0,
            1.0,
            0.0, 0.0, 0.0, paper.r, paper.g, paper.b, 0.0, 0.0, 80.0, 60.0, //
          ];
          for (var i = 0; i < values.length; i++) {
            shader.setFloat(i, values[i]);
          }
          shader
            ..setImageSampler(0, page)
            ..setImageSampler(1, page);
          final pixels = await _pixels(
            (canvas) =>
                canvas.drawRect(Offset.zero & _size, Paint()..shader = shader),
          );
          List<int> at(int x, int y) =>
              pixels.sublist((y * 80 + x) * 4, (y * 80 + x + 1) * 4);
          // The back is one sheet: no step in brightness where it leaves the flat for the roll,
          // then it darkens as it turns away.
          expect(at(41, 29)[1], closeTo(at(39, 31)[1], 4));
          expect(at(45, 26)[1], lessThan(at(41, 29)[1] - 20));
          // Rising front just under the curled-over paper edge, then far from it.
          expect(at(27, 8)[1], lessThan(at(19, 2)[1] - 20));
          // The flat page keeps its look.
          expect(at(10, 30), [255, 255, 255, 255]);
        } finally {
          shader.dispose();
          page.dispose();
        }
      });
    },
  );

  testWidgets('the flap shadow fades round its corner instead of to a point', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await PageCurlGlitch.load();
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawPaint(Paint()..color = Colors.white);
      final picture = recorder.endRecording();
      final page = await picture.toImage(80, 60);
      picture.dispose();
      final shader = PageCurlGlitch.program!.fragmentShader();
      final paper = ShioriNeutrals.light.ground;
      try {
        // A flat fold at x=50 lays the flap over x 20..50, y 10..50: its corner is at (20, 10).
        final values = [
          80.0, 60.0, 50.0, 30.0, 1.0, 0.0, 0.0, 0.0, 80.0, 0.0, 0.0, 1.0,
          0.0, 0.0, 0.0, paper.r, paper.g, paper.b, 0.0, 10.0, 80.0, 50.0, //
        ];
        for (var i = 0; i < values.length; i++) {
          shader.setFloat(i, values[i]);
        }
        shader
          ..setImageSampler(0, page)
          ..setImageSampler(1, page);
        final pixels = await _pixels(
          (canvas) =>
              canvas.drawRect(Offset.zero & _size, Paint()..shader = shader),
        );
        int at(int x, int y) => pixels[(y * 80 + x) * 4];
        // Beside the edge and diagonally off the corner, the same step out on each axis.
        expect(at(18, 20), lessThan(235));
        expect(at(18, 8), greaterThan(at(18, 20) + 15));
      } finally {
        shader.dispose();
        page.dispose();
      }
    });
  });

  testWidgets(
    'the under page is shaded where the lifting sheet edge leaves it',
    (tester) async {
      await tester.runAsync(() async {
        await PageCurlGlitch.load();
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawPaint(Paint()..color = Colors.white);
        final picture = recorder.endRecording();
        final page = await picture.toImage(80, 60);
        picture.dispose();
        final shader = PageCurlGlitch.program!.fragmentShader();
        final paper = ShioriNeutrals.light.ground;
        try {
          for (final mirror in [false, true]) {
            for (final down in [1.0, -1.0]) {
              final values = [
                80.0, 60.0, 80 - 0.735 * 8, 30 - down * (5 + 0.678 * 8), 0.735,
                down * 0.678, 8.0, 0.0, 80.0, mirror ? 1.0 : 0.0, 0.0, 1.0, 0.0,
                0.0, 0.0, paper.r, paper.g, paper.b, 0.0, 0.0, 80.0, 60.0, //
              ];
              for (var i = 0; i < values.length; i++) {
                shader.setFloat(i, values[i]);
              }
              shader
                ..setImageSampler(0, page)
                ..setImageSampler(1, page);
              final pixels = await _pixels(
                (canvas) => canvas.drawRect(
                  Offset.zero & _size,
                  Paint()..shader = shader,
                ),
              );
              int at(int x, int y) =>
                  pixels[((down > 0 ? y : 59 - y) * 80 +
                          (mirror ? 79 - x : x)) *
                      4];
              expect(at(79, 24), inInclusiveRange(180, 225));
              expect(at(79, 26), lessThan(at(79, 24)));
              expect(at(79, 10), 255);
            }
          }
        } finally {
          shader.dispose();
          page.dispose();
        }
      });
    },
  );

  for (final background in [Colors.black, Colors.white]) {
    for (final spread in [false, true]) {
      for (final mirror in [false, true]) {
        for (final wide in [false, true]) {
          testWidgets(
            'opaque full sheet and exact endpoints: background=$background spread=$spread mirror=$mirror wide=$wide',
            (tester) async {
              await tester.runAsync(() async {
                await PageCurlGlitch.load();
                final a = await _page(wide, spread, Colors.red);
                final b = await _page(!wide, spread, Colors.blue);
                final shader = PageCurlGlitch.program!.fragmentShader();
                try {
                  Future<Uint8List> rest(ui.Image image) => _pixels((canvas) {
                    canvas.drawColor(background, BlendMode.src);
                    canvas.drawImage(image, Offset.zero, Paint());
                  });

                  final start = await rest(a);
                  final end = await rest(b);
                  for (final p in [0.0, 0.01, 0.25, 0.4, 0.7, 0.99, 1.0]) {
                    final fold = curlFoldGlitch(_size, spread, p, 0.4, 60);
                    final values = [
                      _size.width,
                      _size.height,
                      fold.point.dx,
                      fold.point.dy,
                      fold.normal.dx,
                      fold.normal.dy,
                      fold.radius,
                      fold.spine,
                      fold.sheet,
                      mirror ? 1.0 : 0.0,
                      spread ? 1.0 : 0.0,
                      fold.lift,
                      background.r,
                      background.g,
                      background.b,
                      ShioriNeutrals.light.ground.r,
                      ShioriNeutrals.light.ground.g,
                      ShioriNeutrals.light.ground.b,
                      spread ? 40.0 : 0.0,
                      0.0,
                      80.0,
                      60.0,
                      fold.reverse,
                    ];
                    for (var i = 0; i < values.length; i++) {
                      shader.setFloat(i, values[i]);
                    }
                    shader
                      ..setImageSampler(0, a)
                      ..setImageSampler(1, b);
                    final pixels = await _pixels(
                      (canvas) => canvas.drawRect(
                        Offset.zero & _size,
                        Paint()..shader = shader,
                      ),
                    );
                    for (var i = 3; i < pixels.length; i += 4) {
                      expect(
                        pixels[i],
                        255,
                        reason: 'alpha at p=$p pixel=${i ~/ 4}',
                      );
                    }
                    if (p == 0 || p == 1) {
                      expect(
                        pixels,
                        p == 0 ? start : end,
                        reason: 'endpoint p=$p',
                      );
                    }
                    if (spread && (p == 0.25 || p == 0.4)) {
                      for (var y = 0; y < 60; y++) {
                        final offset = (y * 80 + (mirror ? 40 : 0)) * 4;
                        expect(
                          pixels.sublist(offset, offset + 160),
                          start.sublist(offset, offset + 160),
                        );
                      }
                    }
                    if (p == 0.01) {
                      final offset = (30 * 80 + (mirror ? 79 : 0)) * 4;
                      expect(
                        pixels.sublist(offset, offset + 4),
                        start.sublist(offset, offset + 4),
                        reason: 'under page must not leak through the unturned margin',
                      );
                    }
                  }
                } finally {
                  shader.dispose();
                  a.dispose();
                  b.dispose();
                }
              });
            },
          );
        }
      }
    }
  }
}
