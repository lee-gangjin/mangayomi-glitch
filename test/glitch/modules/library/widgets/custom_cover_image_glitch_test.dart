import 'dart:async';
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

  test(
    'every byte, length, manga and scale participate in the async key',
    () async {
      final base = Uint8List.fromList(bytes(1));
      Future<Object> key(Uint8List data, {int id = 7, double scale = 1}) =>
          CustomCoverMemoryImage(
            data,
            mangaId: id,
            scale: scale,
          ).obtainKey(ImageConfiguration.empty);
      final original = await key(base);
      expect(await key(Uint8List.fromList(base)), original);
      expect(await key(Uint8List.fromList(base)..[1] ^= 0xff), isNot(original));
      expect(
        await key(Uint8List.fromList(base)..[4999] ^= 0xff),
        isNot(original),
      );
      expect(await key(Uint8List.fromList(base.sublist(1))), isNot(original));
      expect(await key(base, id: 8), isNot(original));
      expect(await key(base, scale: 2), isNot(original));
      expect(await key(Uint8List(0)), await key(Uint8List(0)));
    },
  );

  test('a fresh row with the same cover reuses the provider instance', () {
    final first = glitchCustomCoverProvider(manga(bytes(5), id: 9));
    expect(
      identical(glitchCustomCoverProvider(manga(bytes(5), id: 9)), first),
      isTrue,
    );
    expect(
      identical(glitchCustomCoverProvider(manga(bytes(6), id: 9)), first),
      isFalse,
    );
    expect(
      identical(glitchCustomCoverProvider(manga(bytes(5), id: 10)), first),
      isFalse,
    );
    final a = Uint8List.fromList(bytes(5));
    expect(sameCoverSampleGlitch(a, Uint8List.fromList(bytes(5))), isTrue);
    expect(
      sameCoverSampleGlitch(a, Uint8List.fromList(bytes(5, 4999))),
      isFalse,
    );
    expect(
      sameCoverSampleGlitch(a, Uint8List.fromList(bytes(5))..[4999] ^= 1),
      isFalse,
    );
    expect(sameCoverSampleGlitch(Uint8List(0), Uint8List(0)), isTrue);
  });

  test(
    'unchanged entry reuses its provider and replacement invalidates it',
    () async {
      final entry = manga(bytes(1));
      final first = glitchCustomCoverProvider(entry);
      expect(identical(glitchCustomCoverProvider(entry), first), isTrue);
      final oldKey = await first.obtainKey(ImageConfiguration.empty);
      entry.customCoverImage = bytes(2);
      final next = glitchCustomCoverProvider(entry);
      expect(identical(next, first), isFalse);
      expect(await next.obtainKey(ImageConfiguration.empty), isNot(oldKey));
    },
  );

  test(
    'separate images with equal content share the decoded image cache',
    () async {
      final first = CustomCoverMemoryImage(
        Uint8List.fromList(bytes(1)),
        mangaId: 7,
      );
      final next = CustomCoverMemoryImage(
        Uint8List.fromList(bytes(1)),
        mangaId: 7,
      );
      final cache = ImageCache();
      final firstKey = await first.obtainKey(ImageConfiguration.empty);
      final nextKey = await next.obtainKey(ImageConfiguration.empty);
      var loads = 0;
      ImageStreamCompleter load() {
        loads++;
        return OneFrameImageStreamCompleter(Completer<ImageInfo>().future);
      }

      final pending = Completer<ImageInfo>();
      final completer = cache.putIfAbsent(firstKey, () {
        loads++;
        return OneFrameImageStreamCompleter(pending.future);
      });
      expect(identical(cache.putIfAbsent(nextKey, load), completer), isTrue);
      expect(loads, 1);
      cache.clear();
    },
  );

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
