import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/manga/reader/image_view_vertical_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/src/min_subsampling_image_view.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';

void main() {
  testWidgets('enhanced tiles retain identity and report original dimensions', (
    tester,
  ) async {
    final original = UChapDataPreload(
      null,
      null,
      null,
      true,
      null,
      0,
      null,
      0,
      localImagePath: '/original.png',
    );
    final enhanced = UChapDataPreload(
      null,
      null,
      null,
      true,
      null,
      0,
      null,
      0,
      localImagePath: '/enhanced.png',
    );
    Size? reported;
    var failed = false;
    final image = MinSubsamplingImage(
      data: original,
      fit: BoxFit.contain,
      cropBorders: true,
      isHorizontal: true,
      rotation: 90,
      failedToLoadImage: (value) => failed = value,
      onImageLoaded: (width, height) => reported = Size(width, height),
    );
    late MangaUpscaleGlitch wrapper;
    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (_, ref, _) {
            wrapper = image.upscaleVerticalGlitch(ref) as MangaUpscaleGlitch;
            return const SizedBox();
          },
        ),
      ),
    );
    var shown = 0;
    final tile =
        wrapper.builder(enhanced, 2, () => shown++) as MinSubsamplingImage;
    expect(tile.data, same(enhanced));
    expect(tile.imageIdentityGlitch, same(original));
    expect(tile.cropBorders, isFalse);
    expect(tile.isHorizontal, isTrue);
    expect(tile.rotation, 90);
    tile.onImageLoaded!(400, 800);
    expect(reported, const Size(200, 400));
    expect(shown, 1);
    tile.failedToLoadImage(true);
    expect(failed, isTrue);
    expect(
      (wrapper.builder(original, 1, () {}) as MinSubsamplingImage).cropBorders,
      isTrue,
    );
  });
}
