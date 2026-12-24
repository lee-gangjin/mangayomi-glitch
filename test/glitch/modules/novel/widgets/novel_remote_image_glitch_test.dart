import 'dart:convert';

import '../../../utils/thumbnail_provider_glitch_test.dart' show png, decoded;

import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as parser;
import 'package:mangayomi/glitch/modules/novel/widgets/novel_remote_image_glitch.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final remote = parser
      .parse(
        '<p><img src="https://komga.test/api/v1/books/1/resource/a.jpg"></p>',
      )
      .querySelector('img')!;
  final local = parser.parse('<img src="images/a.jpg">').querySelector('img')!;

  testWidgets(
    'TTS rebuilds, resizing and release share one inline byte array per chapter',
    (tester) async {
      final owner = NovelIllustrationsGlitch();
      ResizeImage image(String data, int width) {
        final element = parser
            .parse('<img src="data:image/png;base64,$data">')
            .querySelector('img')!;
        final widget = novelRemoteImageGlitch(
          element,
          headers: const {},
          owner: owner,
          decodeWidth: width,
        ) as Padding;
        return (widget.child as Image).image as ResizeImage;
      }

      final data = base64Encode((await tester.runAsync(() => png(780, 1200)))!);
      final first = image(data, 390);
      final keys = <Object>{};
      for (var i = 0; i < 120; i++) {
        final current = image(data, 390);
        expect(current, same(first));
        keys.add(await current.obtainKey(ImageConfiguration.empty));
      }
      expect(keys, hasLength(1));
      final firstInfo = (await tester.runAsync(() => decoded(first)))!;
      final secondInfo = (await tester.runAsync(
        () => decoded(image(data, 390)),
      ))!;
      expect((firstInfo.image.width, firstInfo.image.height), (390, 600));
      expect(firstInfo.image.isCloneOf(secondInfo.image), isTrue);
      firstInfo.dispose();
      secondInfo.dispose();
      final wide = image(data, 780);
      expect(wide.width, 780);
      expect(wide.imageProvider, same(first.imageProvider));
      expect(
        image('Ag==', 390).imageProvider,
        isNot(same(first.imageProvider)),
      );
      final cache = PaintingBinding.instance.imageCache;
      expect(cache.containsKey(keys.single), isTrue);
      owner.dispose();
      expect(cache.containsKey(keys.single), isFalse);
      final next = NovelIllustrationsGlitch();
      expect(
        (next.provider(
          'data:image/png;base64,$data',
          {},
          390,
        ) as ResizeImage).imageProvider,
        isNot(same(first.imageProvider)),
      );
      next.dispose();
    },
  );

  test('only absolute http(s) and base64 data sources are drawn', () {
    expect(novelRemoteImageSrcGlitch(local), isNull);
    final data = parser
        .parse('<img src="data:image/png;base64,iVBORw0KGgo=">')
        .querySelector('img')!;
    expect(novelRemoteImageSrcGlitch(data), startsWith('data:image/png'));
    final inline =
        (novelRemoteImageGlitch(data, headers: const {}) as Padding).child
            as Image;
    expect((inline.image as MemoryImage).bytes.length, 8);
    final broken = parser
        .parse('<img src="data:image/png;base64,***">')
        .querySelector('img')!;
    expect(novelRemoteImageGlitch(broken, headers: const {}), isNull);
    expect(
      novelRemoteImageSrcGlitch(remote),
      'https://komga.test/api/v1/books/1/resource/a.jpg',
    );
    expect(novelRemoteImageGlitch(local, headers: const {}), isNull);
  });

  test(
    'inline measurement agrees with decoding for padding and invalid bytes',
    () {
      const valid = ['AQ==', 'AQ%3d=', 'AQI=', '-_8=', 'AAAB'];
      for (final payload in [
        ...valid,
        '***',
        'AB==',
        'AAB=',
        'A=',
        'AA',
        'AAA=A',
      ]) {
        final data = parser
            .parse('<img src="DATA:image/png;BASE64,$payload">')
            .querySelector('img')!;
        final measured = novelRemoteImageGlitch(
          data,
          headers: const {},
          pageHeight: 500,
          measureOnly: true,
        ) as SizedBox?;
        final shown = novelRemoteImageGlitch(
          data,
          headers: const {},
          pageHeight: 500,
        ) as SizedBox?;
        expect(
          shown?.height,
          valid.contains(payload) ? 500 : null,
          reason: payload,
        );
        expect(measured?.height, shown?.height, reason: payload);
        expect(measured?.child, isNull);
        if (shown != null) {
          expect((shown.child as Image).image, isA<MemoryImage>());
        }
      }
    },
  );

  test('a paged illustration fills its page and measures without loading', () {
    final measured = novelRemoteImageGlitch(
      remote,
      headers: const {},
      pageHeight: 500,
      measureOnly: true,
    ) as SizedBox;
    expect(measured.height, 500);
    expect(measured.child, isNull);
    final shown = novelRemoteImageGlitch(
      remote,
      headers: const {'X-API-Key': 'k'},
      pageHeight: 500,
    ) as SizedBox;
    final image = shown.child as Image;
    expect(image.fit, BoxFit.contain);
    expect((image.image as CustomExtendedNetworkImageProvider).headers, {
      'X-API-Key': 'k',
    });
    final flowing =
        (novelRemoteImageGlitch(remote, headers: const {}) as Padding).child
            as Image;
    expect(flowing.fit, BoxFit.fitWidth);
  });
}
