import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mangayomi/glitch/modules/manga/reader/unfolded_margin_glitch.dart';
import 'package:mangayomi/glitch/utils/reader_image_residency_glitch.dart';

import 'package:mangayomi/glitch/modules/manga/reader/fit_resize_glitch.dart';

import 'subsampling_sample_size_glitch.dart';

ImageProvider capWebtoonProviderGlitch(
  BuildContext context,
  ImageProvider provider, {
  bool fitHeight = false,
  Rect? sourceRect,
}) {
  if (sourceRect != null) return provider;
  final view = View.of(context);
  final width = UnfoldedPageGlitch.widthOf(context);
  if (FitResizeGlitch.current) {
    final dpr = view.devicePixelRatio > 0 ? view.devicePixelRatio : 1;
    return ResizeImage(
      provider,
      width: fitHeight ? null : math.max(1, (width * dpr).round()),
      height: fitHeight
          ? math.max(1, (MediaQuery.sizeOf(context).height * dpr).round())
          : null,
      policy: ResizeImagePolicy.fit,
      allowUpscaling: false,
    ).inheritReaderImageGlitch(provider);
  }
  final cap = webtoonDecodeWidthCapGlitch(
    viewportLogicalWidth: width,
    devicePixelRatio: view.devicePixelRatio,
  );
  return ResizeImage(
    provider,
    width: cap,
    policy: ResizeImagePolicy.fit,
    allowUpscaling: false,
  ).inheritReaderImageGlitch(provider);
}

int webtoonSampleSizeGlitch(
  BuildContext context,
  int croppedWidth,
  int croppedHeight,
) {
  final cap = webtoonDecodeWidthCapGlitch(
    viewportLogicalWidth: UnfoldedPageGlitch.widthOf(context),
    devicePixelRatio: View.of(context).devicePixelRatio,
  );
  final sample = sampleSizeForWidthGlitch(
    effWidth: croppedWidth,
    drawnLogicalWidth: cap.toDouble(),
    devicePixelRatio: 1,
  );
  return boundedPageSampleGlitch(croppedWidth, croppedHeight, sample);
}
