import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/eval/mihon/text_page_glitch.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const prefix = 'http://tachiyomi-lib-textinterceptor/';

  test('the reader decodes a nonblank PNG without a network request', () async {
    final url = '${prefix}Paper/Read%20this%20%2F%20%ED%95%9C%EA%B8%80';
    final provider = CustomExtendedNetworkImageProvider(url, cache: false);
    final bytes = await provider.getNetworkImageData();
    expect(bytes, isNotNull);
    final codec = await ui.instantiateImageCodec(bytes!);
    addTearDown(codec.dispose);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    addTearDown(image.dispose);
    expect(image.width, 1000);
    expect(image.height, inInclusiveRange(121, 4096));
    final pixels = (await image.toByteData())!.buffer.asUint8List();
    expect(pixels.any((v) => v < 100), isTrue);
    expect(pixels.first, 255);
  });

  test(
    'only the synthetic text origin is local and input is bounded',
    () async {
      expect(
        isMihonTextPageGlitch('http://tachiyomi-lib-textinterceptor.evil/a/b'),
        isFalse,
      );
      expect(isMihonTextPageGlitch('https://example.org/a/b'), isFalse);
      for (final bad in [
        'Title',
        'Title/',
        'Title/a/b',
        'Title/${'a' * 24577}',
        'Title/${'%0A' * 200}',
      ]) {
        await expectLater(
          mihonTextPageGlitch('$prefix$bad'),
          throwsFormatException,
        );
      }
    },
  );
}
