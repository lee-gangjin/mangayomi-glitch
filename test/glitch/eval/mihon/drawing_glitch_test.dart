import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/eval/mihon/drawing_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/text_page_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final original = Uri.parse('https://example.org/image#text');
  const row = {
    'text': '한글 A',
    'width': 180,
    'height': 1.2,
    'size': 24,
    'style': 1,
    'color': 0xffffffff,
    'align': 'ALIGN_CENTER',
    'pad': true,
  };
  test(
    'APK layout uses measured heights and encodes a background with text',
    () async {
      final source = await mihonTextPageGlitch(
        'http://tachiyomi-lib-textinterceptor/Demo/Background',
      );
      var passes = 0;
      final url = await resolveDrawingGlitch(original, (
        heights,
        dimensions,
        headers,
      ) async {
        passes++;
        if (dimensions == null) return {'background': base64Encode(source)};
        final [width, height] = dimensions;
        if (heights.isEmpty) {
          return {
            'layouts': [row],
          };
        }
        return {
          'layouts': [row],
          'canvas': {
            'width': width,
            'height': height + heights.single,
            'color': 0xff151515,
            'commands': [
              [null, 0, 0],
              [0, 0, height],
            ],
          },
        };
      });
      expect(passes, 3);
      expect(isMihonTextPageGlitch(url.toString()), isTrue);
      final png = await mihonTextPageGlitch(url.toString());
      final codec = await ui.instantiateImageCodec(png);
      addTearDown(codec.dispose);
      final image = (await codec.getNextFrame()).image;
      addTearDown(image.dispose);
      expect(image.width, 1000);
      final pixels = (await image.toByteData())!;
      expect(pixels.getUint8(0), 255);
      expect(pixels.getUint8(pixels.lengthInBytes - 4), 0x15);
    },
  );
  test(
    'no interceptor keeps address, malformed or oversized drawing fails closed',
    () async {
      expect(
        await resolveDrawingGlitch(original, (_, _, _) async => null),
        original,
      );
      await expectLater(
        resolveDrawingGlitch(
          original,
          (_, _, _) async => {
            'layouts': [
              {...row, 'width': 99999},
            ],
          },
        ),
        throwsFormatException,
      );
      await expectLater(
        resolveDrawingGlitch(
          original,
          (h, _, _) async => {
            'layouts': [
              {...row, 'text': h.isEmpty ? 'a' : 'b'},
            ],
            'canvas': {},
          },
        ),
        throwsFormatException,
      );
    },
  );
}
