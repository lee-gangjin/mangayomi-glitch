import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/utils/extensions/others.dart';

import '../../../../modules/manga/reader/subsampling_scale_image_view/subsampling_scale_image_view.dart';
import '../../../../modules/manga/reader/u_chap_data_preload.dart';

final _fallbackAspects = Expando<({double? ratio})>();

double? readerPageAspectGlitch(List<List<UChapDataPreload>> units, int part) {
  double? aspect(UChapDataPreload? page) {
    final width = page?.loadedWidth;
    final height = page?.loadedHeight;
    return width != null && width > 0 && height != null ? height / width : null;
  }

  final measured = aspect(units.elementAtOrNull(part)?.first);
  if (measured != null) return measured;
  final cached = _fallbackAspects[units];
  if (cached != null) return cached.ratio;
  final ratio = units.map((unit) => aspect(unit.first)).nonNulls.firstOrNull;
  _fallbackAspects[units] = (ratio: ratio);
  scheduleMicrotask(() => _fallbackAspects[units] = null);
  return ratio;
}

final _preparedSizes = Expando<({Size size, bool cropBorders})>();

Future<Size?> prepareReaderPageSizeGlitch(
  UChapDataPreload page,
  ImageProvider provider, {
  required bool cropBorders,
}) async {
  final prepared = _preparedSizes[page];
  if (prepared?.cropBorders == cropBorders) return prepared!.size;
  final path =
      page.resolvedFilePath ??
      await page.getLocalFilePath ??
      (await loadImageFileGlitch(provider))?.path;
  if (path == null) return null;
  page.resolvedFilePath = path;
  final Size size;
  if (cropBorders) {
    final dimensions = await ffiImageDecoder.getImageDimensionsAsync(
      path,
      cropBorders: true,
    );
    if (dimensions == null || dimensions.length < 2) return null;
    size = Size(dimensions[0].toDouble(), dimensions[1].toDouble());
  } else {
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        size = Size(descriptor.width.toDouble(), descriptor.height.toDouble());
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }
  final shown = page.srcRect?.size ?? size;
  if (shown.width <= 0 || shown.height <= 0) return null;
  _preparedSizes[page] = (size: shown, cropBorders: cropBorders);
  page.loadedWidth = shown.width;
  page.loadedHeight = shown.height;
  return shown;
}

Widget stableReaderPageSizeGlitch({
  required UChapDataPreload page,
  required bool horizontal,
  required int rotation,
  required bool cropBorders,
  required Widget child,
}) {
  return LayoutBuilder(
    builder: (context, constraints) {
      final prepared = _preparedSizes[page];
      if (prepared == null ||
          prepared.cropBorders != cropBorders ||
          !(horizontal
              ? constraints.hasBoundedHeight
              : constraints.hasBoundedWidth)) {
        return SizedBox(child: child);
      }
      final size = prepared.size;
      final rotated = rotation == 90 || rotation == 270;
      final aspect = rotated
          ? size.height / size.width
          : size.width / size.height;
      if (horizontal) {
        return SizedBox(
          width: constraints.maxHeight * aspect,
          height: constraints.maxHeight,
          child: child,
        );
      }
      return SizedBox(
        width: constraints.maxWidth,
        height: constraints.maxWidth / aspect,
        child: child,
      );
    },
  );
}
