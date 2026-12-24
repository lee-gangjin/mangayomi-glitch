import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/manga/reader/adaptive_ground_glitch.dart';

const _white = Color.fromARGB(255, 255, 255, 255);
const _black = Color.fromARGB(255, 0, 0, 0);
const _grey = Color.fromARGB(255, 128, 128, 128);

const _red = Color.fromARGB(255, 194, 24, 35);

Color? _ground(List<(Color, int)> shares) {
  final edge = [
    for (final (color, count) in shares)
      for (var i = 0; i < count; i++) color,
  ];
  final rgba = Uint8List(32 * 32 * 4);
  var next = 0;
  for (var y = 0; y < 32; y++) {
    for (var x = 0; x < 32; x++) {
      if (x > 0 && x < 31 && y > 0 && y < 31) continue;
      final color = edge[next++];
      rgba.setAll((y * 32 + x) * 4, [
        (color.r * 255).round(),
        (color.g * 255).round(),
        (color.b * 255).round(),
        255,
      ]);
    }
  }
  return edgeColorGlitch(rgba);
}

Future<ui.Image> _sheet(
  Color paper, [
  Rect? art,
  Size size = const Size(400, 600),
]) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(paper, BlendMode.src);
  if (art != null) canvas.drawRect(art, Paint()..color = _grey);
  return recorder.endRecording().toImage(
    size.width.toInt(),
    size.height.toInt(),
  );
}

Future<Color?> _edge(ui.Image image) => sampleEdgeColorGlitch([
  (image, Offset.zero & Size(image.width + 0.0, image.height + 0.0)),
], Size(image.width + 0.0, image.height + 0.0));

void main() {
  test('a page with a plain edge gives its edge colour', () async {
    const inner = Rect.fromLTWH(40, 40, 320, 520);
    expect(await _edge(await _sheet(_white, inner)), _white);
    expect(await _edge(await _sheet(_black, inner)), _black);
  });

  test('a page with no paper at its edge gives none', () async {
    expect(
      _ground([(_grey, 30), (_black, 30), (_white, 30), (_red, 34)]),
      isNull,
    );
    expect(await _edge(await _sheet(const Color.fromARGB(0, 0, 0, 0))), isNull);
  });

  test('panels that reach the page end leave the paper colour', () async {
    expect(
      await _edge(await _sheet(_white, const Rect.fromLTWH(0, 0, 400, 250))),
      _white,
    );
    expect(
      await _edge(await _sheet(_black, const Rect.fromLTWH(0, 0, 400, 250))),
      _black,
    );
  });

  test('edge shares measured on scanned pages', () {
    const paper = Color.fromARGB(255, 231, 231, 231);
    expect(
      _ground([(_white, 60), (paper, 17), (_grey, 20), (_black, 27)]),
      _white,
    );
    expect(_ground([(_black, 66), (_white, 30), (_grey, 28)]), _black);
    expect(
      _ground([(_white, 58), (_red, 22), (_grey, 22), (_black, 22)]),
      _white,
    );
    expect(
      _ground([(_white, 46), (_red, 26), (_grey, 26), (_black, 26)]),
      isNull,
    );
    expect(_ground([(_red, 64), (_white, 30), (_black, 30)]), _red);
  });

  test('tiles and a shown part are read as one page', () async {
    final top = await _sheet(_white, null, const Size(200, 150));
    final bottom = await _sheet(_black, null, const Size(200, 150));
    const size = Size(400, 600);
    expect(
      await sampleEdgeColorGlitch([
        (top, const Rect.fromLTWH(0, 0, 400, 200)),
        (bottom, const Rect.fromLTWH(0, 200, 400, 400)),
      ], size),
      _black,
    );
    expect(
      await sampleEdgeColorGlitch([
        (top, const Rect.fromLTWH(0, 0, 400, 300)),
        (top, const Rect.fromLTWH(0, 300, 400, 300)),
      ], size),
      _white,
    );
    final wide = await _sheet(_white, const Rect.fromLTWH(200, 0, 200, 600));
    expect(
      await sampleEdgeColorGlitch([
        (wide, const Rect.fromLTWH(0, 0, 400, 600)),
      ], const Size(200, 600)),
      _white,
    );
    expect(
      await sampleEdgeColorGlitch([
        (wide, const Rect.fromLTWH(-200, 0, 400, 600)),
      ], const Size(200, 600)),
      _grey,
    );
  });

  test('a page is read once and a spread needs both pages to agree', () async {
    final white = Object(), black = Object(), art = Object(), late = Object();
    final sheets = {
      white: await _sheet(_white),
      black: await _sheet(_black),
      art: await _sheet(const Color.fromARGB(0, 0, 0, 0)),
    };
    var changes = 0;
    void changed() => changes++;
    readerEdgesGlitch.addListener(changed);
    addTearDown(() => readerEdgesGlitch.removeListener(changed));
    for (final MapEntry(key: page, value: image) in sheets.entries) {
      final rect = Offset.zero & Size(image.width + 0.0, image.height + 0.0);
      sampleReaderEdgeGlitch(page, [(image, rect)], rect.size);
      sampleReaderEdgeGlitch(page, [(sheets[black]!, rect)], rect.size);
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(changes, 2);
    expect(adaptiveGroundGlitch([white]), _white);
    expect(adaptiveGroundGlitch([black]), _black);
    expect(adaptiveGroundGlitch([white, white]), _white);
    expect(adaptiveGroundGlitch([white, black]), isNull);
    expect(adaptiveGroundGlitch([white, art]), isNull);
    expect(adaptiveGroundGlitch([white, late]), isNull);
    expect(adaptiveGroundGlitch([]), isNull);
  });
}
