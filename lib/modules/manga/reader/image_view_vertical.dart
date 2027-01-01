import 'package:mangayomi/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/utils/extensions/others.dart';
import 'package:mangayomi/modules/manga/reader/reader_pages.dart'; // GLITCH
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/manga/reader/u_chap_data_preload.dart';
import 'package:mangayomi/modules/manga/reader/widgets/color_filter_widget.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/src/min_subsampling_image_view.dart';
import 'package:mangayomi/modules/manga/reader/providers/reader_controller_provider.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/subsampling_scale_image_view.dart';

class ImageViewVertical extends ConsumerWidget {
  final UChapDataPreload data;
  final Function(UChapDataPreload data) onLongPressData;
  final bool isHorizontal;
  final Function(bool) failedToLoadImage;
  final Widget? Function(SubsamplingImageState)? loadStateChanged;
  final int rotation;
  final Function(double width, double height)? onImageLoaded;

  const ImageViewVertical({
    super.key,
    required this.data,
    required this.onLongPressData,
    required this.failedToLoadImage,
    required this.isHorizontal,
    this.loadStateChanged,
    this.rotation = 0,
    this.onImageLoaded,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (colorBlendMode, color) = chapterColorFIlterValues(context, ref);
    final cropBorders = ref.watch(cropBordersStateProvider);

    final fit = getBoxFit(ref.watch(scaleTypeStateProvider));
    final imageWidget = MangaUpscaleGlitch(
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

    return applyReaderColorFilter(
      GestureDetector(
        onLongPress: () => onLongPressData.call(data),
        child: stableReaderPageSizeGlitch(page: data, horizontal: isHorizontal, rotation: rotation, cropBorders: cropBorders, child: imageWidget), // GLITCH
      ),
      ref,
    );
  }
}
