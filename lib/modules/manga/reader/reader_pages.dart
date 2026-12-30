import 'package:mangayomi/utils/extensions/others.dart'; // GLITCH
import 'package:mangayomi/services/http/custom_extended_image_provider.dart'; // GLITCH
import 'package:flutter/widgets.dart'; // GLITCH
import 'dart:async'; // GLITCH
import 'package:mangayomi/services/reader/decoded_image_budget.dart'; // GLITCH
import 'dart:ui' as ui; // GLITCH
import 'dart:collection';

import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/subsampling_scale_image_view.dart'
    show ffiImageDecoder;
import 'package:mangayomi/modules/manga/reader/u_chap_data_preload.dart';

/// How many readers hold a page: its bytes go when the last one lets go.
final _readers = Expando<int>();

/// The pages of the chapters a reader holds, in reading order, as one list.
class ReaderPages {
  final List<UChapDataPreload> _pages = [];
  final Set<UChapDataPreload> _owned = {};
  late final List<UChapDataPreload> pages = UnmodifiableListView(_pages);

  bool holds(int? chapter) => _pages.any((page) => page.chapter?.id == chapter);

  void _retain(Iterable<UChapDataPreload> pages) {
    for (final page in pages) {
      if (_owned.add(page)) _readers[page] = (_readers[page] ?? 0) + 1;
    }
  }

  void _release(UChapDataPreload page) {
    if (_owned.remove(page)) _readers[page] = (_readers[page] ?? 1) - 1;
    if ((_readers[page] ?? 0) > 0) return;
    _readers[page] = null;
    page.archiveImage = null;
    releaseArchiveBytesGlitch(page);
    releaseDecodedPageGlitch(page);
    page.resolvedFilePath = null;
  }

  void _number() {
    for (final (index, page) in _pages.indexed) {
      page.pageIndex = index;
    }
  }

  /// Starts over with the chapter the reader opens on.
  void initialize(List<UChapDataPreload> pages) {
    final kept = pages.toSet();
    _owned.where((page) => !kept.contains(page)).toList().forEach(_release);
    _pages
      ..clear()
      ..addAll(pages);
    _retain(pages);
  }

  /// Puts a chapter before or after the ones held.
  void join(List<UChapDataPreload> pages, {required bool before}) {
    if (pages.isEmpty || holds(pages.first.chapter?.id)) return;
    _pages.insertAll(before ? 0 : _pages.length, pages);
    _retain(pages);
    _number();
  }

  /// Lets a chapter go, with what its pages hold in memory.
  List<UChapDataPreload> remove(int? chapter) {
    final gone = [
      for (final page in _pages)
        if (page.chapter?.id == chapter) page,
    ];
    gone.forEach(_release);
    _pages.removeWhere((page) => page.chapter?.id == chapter); // GLITCH
    _number();
    return gone;
  }

  /// Puts [parts] in place of the page at [index], as when a page is split.
  void replacePage(int index, List<UChapDataPreload> parts) {
    if (index < 0 || index >= _pages.length || parts.isEmpty) return;
    _retain(parts);
    _release(_pages[index]);
    _pages.replaceRange(index, index + 1, parts);
    _number();
  }

  void dispose() {
    _owned.toList().forEach(_release);
    _pages.clear();
    ffiImageDecoder.release();
  }
}

// GLITCH
Future<void> withReaderImageGlitch(
  ui.Image image,
  Future<void> Function() use,
) async {
  try {
    await use();
  } finally {
    image.dispose();
  }
}

void releaseDecodedPageGlitch(UChapDataPreload? page) {
  if (page == null) return;
  releaseReaderImagesGlitch(page);
  page.decodedImage?.dispose();
  page.decodedImage = null;
}

void releaseArchiveBytesGlitch(UChapDataPreload page) =>
    page.chapterUrlModel?.archiveImages.clear();

// GLITCH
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
