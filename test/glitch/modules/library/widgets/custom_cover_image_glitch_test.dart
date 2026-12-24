import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/glitch/modules/library/widgets/custom_cover_image_glitch.dart';
import 'package:mangayomi/glitch/utils/thumbnail_provider_glitch.dart';

import '../../../utils/thumbnail_provider_glitch_test.dart' show png, decoded;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Manga manga(List<int> cover, {int id = 7}) => Manga(
    id: id,
    source: 's',
    author: '',
    artist: '',
    genre: const [],
    imageUrl: null,
    lang: 'en',
    link: '/m',
    name: 'M',
    status: Status.ongoing,
    description: '',
    sourceId: 1,
    favorite: true,
    customCoverImage: cover,
  );

  List<int> bytes(int seed, [int length = 5000]) =>
      List<int>.generate(length, (i) => (i * 31 + seed) & 0xff);

  test('same cover content in a fresh list -> equal provider keys', () async {
    final a = glitchCustomCoverProvider(manga(bytes(1)));
    final b = glitchCustomCoverProvider(manga(List<int>.from(bytes(1))));
    expect(
      await a.obtainKey(ImageConfiguration.empty),
      equals(await b.obtainKey(ImageConfiguration.empty)),
    );
  });

  test('replaced cover of the same length -> different keys', () async {
    final a = glitchCustomCoverProvider(manga(bytes(1)));
    final b = glitchCustomCoverProvider(manga(bytes(2)));
    expect(
      await a.obtainKey(ImageConfiguration.empty),
      isNot(await b.obtainKey(ImageConfiguration.empty)),
    );
  });

  test('a single unsampled pixel invalidates a fresh row', () async {
    for (final size in [32768, 98358]) {
      final bytes = Uint8List(size);
      final first = glitchCustomCoverProvider(manga(bytes));
      final next = glitchCustomCoverProvider(
        manga(Uint8List.fromList(bytes)..[1200] = 1),
      );
      expect(
        await next.obtainKey(ImageConfiguration.empty),
        isNot(await first.obtainKey(ImageConfiguration.empty)),
      );
    }
  });

  test(
    'async keys still decode and reuse thumbnail-sized custom covers',
    () async {
      final cover = await png(1200, 1800);
      final first = await decoded(glitchCustomCoverProvider(manga(cover)));
      final second = await decoded(
        glitchCustomCoverProvider(manga(Uint8List.fromList(cover))),
      );
      expect((first.image.width, first.image.height), (400, 600));
      expect(first.image.isCloneOf(second.image), isTrue);
      first.dispose();
      second.dispose();
      PaintingBinding.instance.imageCache.clear();
    },
  );

  test('wraps the provider in a thumbnail-sized ResizeImage', () {
    final provider = glitchCustomCoverProvider(manga(bytes(1)));
    expect(provider, isA<ResizeImage>());
    final resize = provider as ResizeImage;
    expect(resize.width, thumbnailWidthGlitch);
    expect(resize.height, thumbnailHeightGlitch);
    expect(resize.policy, ResizeImagePolicy.fit);
    expect(resize.allowUpscaling, isFalse);
    expect(resize.imageProvider, isA<CustomCoverMemoryImage>());
  });
}
