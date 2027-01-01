import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/manga/reader/image_view_vertical.dart';
import 'package:mangayomi/modules/manga/reader/providers/color_filter_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/reader/upscale_glitch.dart';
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
    final image = ImageViewVertical(
      data: original,
      onLongPressData: (_) {},
      isHorizontal: true,
      rotation: 90,
      failedToLoadImage: (value) => failed = value,
      onImageLoaded: (width, height) => reported = Size(width, height),
    );
    late MangaUpscaleGlitch wrapper;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          customColorFilterStateProvider.overrideWithBuild((_, _) => null),
          colorFilterBlendModeStateProvider.overrideWithBuild((_, _) => ColorFilterBlendMode.values.first),
          cropBordersStateProvider.overrideWithBuild((_, _) => true),
          scaleTypeStateProvider.overrideWithBuild((_, _) => ScaleType.values.first),
          invertColorsStateProvider.overrideWithBuild((_, _) => false),
          grayscaleStateProvider.overrideWithBuild((_, _) => false),
          readerBrightnessStateProvider.overrideWithBuild((_, _) => 0),
          readerContrastStateProvider.overrideWithBuild((_, _) => 1),
          readerSaturationStateProvider.overrideWithBuild((_, _) => 1),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            final gesture = image.build(context, ref) as GestureDetector;
            final layout = gesture.child! as LayoutBuilder;
            final size = layout.builder(context, const BoxConstraints()) as SizedBox;
            wrapper = size.child! as MangaUpscaleGlitch;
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
