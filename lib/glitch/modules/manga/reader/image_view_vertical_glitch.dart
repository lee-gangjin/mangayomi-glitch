import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/src/min_subsampling_image_view.dart';
import 'package:mangayomi/utils/extensions/others.dart';

import 'upscale_glitch.dart';

extension ImageViewVerticalGlitch on MinSubsamplingImage {
  Widget upscaleVerticalGlitch(WidgetRef ref) => MangaUpscaleGlitch(
    data: data,
    cropBorders: cropBorders,
    image: data.getImageProvider(ref, false),
    builder: (page, scale, ready) => MinSubsamplingImage(
      data: page,
      imageIdentityGlitch: data,
      fit: fit,
      color: color,
      colorBlendMode: colorBlendMode,
      cropBorders: cropBorders && scale == 1,
      isHorizontal: isHorizontal,
      failedToLoadImage: failedToLoadImage,
      loadStateChanged: loadStateChanged,
      rotation: rotation,
      onImageLoaded: (width, height) {
        ready();
        onImageLoaded?.call(width / scale, height / scale);
      },
    ),
  );
}
