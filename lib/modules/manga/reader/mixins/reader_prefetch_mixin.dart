import 'dart:async';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/manga/reader/mixins/reader_memory_management.dart';
import 'package:mangayomi/modules/manga/reader/u_chap_data_preload.dart';
import 'package:mangayomi/services/reader/tall_image_slices.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';

/// Handles background chapter preloading, evicted archive page reloading,
/// ordered image prefetching, and wide-page splitting for the manga reader.
mixin ReaderPrefetchMixin<T extends ConsumerStatefulWidget>
    on ConsumerState<T>, ReaderMemoryManagement {
  Timer? evictionAndPrefetchDebounce;

  int? get currentPrefetchPageViewIndex;
  bool get isReverseHorizontal;
  bool get isDoublePageActive;

  /// Called once [count] pages were put before the one being read, so it
  /// can be kept in view.
  void onPagesInsertedBeforeCurrent(int count);

  void disposePrefetchMixin() {
    evictionAndPrefetchDebounce?.cancel();
  }

  /// Brings the next pages' files to the disk cache, in reading order, and
  /// notes each page's file path.
  Future<void> prefetchPagesInOrder();

  void schedulePrefetch() {
    evictionAndPrefetchDebounce?.cancel();
    evictionAndPrefetchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) prefetchPagesInOrder();
    });
  }

  void splitWidePage(int index, double width, double height) {
    if (index < 0 || index >= pages.length) return;
    final page = pages[index];
    if (page.srcRect != null) return;
    if (isDoublePageActive) return;

    final isRTL = isReverseHorizontal;
    final dualPageInvert = ref.read(dualPageInvertStateProvider);
    final shouldInvert = isRTL ^ dualPageInvert;
    final halfWidth = width / 2;

    final Rect firstRect;
    final Rect secondRect;

    if (shouldInvert) {
      firstRect = Rect.fromLTWH(halfWidth, 0, halfWidth, height);
      secondRect = Rect.fromLTWH(0, 0, halfWidth, height);
    } else {
      firstRect = Rect.fromLTWH(0, 0, halfWidth, height);
      secondRect = Rect.fromLTWH(halfWidth, 0, halfWidth, height);
    }

    // The page before the one read is built, and so split, ahead of time:
    // the one read is then one further on.
    final current = currentPrefetchPageViewIndex;
    setState(() {
      preloadManager.replacePage(index, [
        _part(page, firstRect),
        _part(page, secondRect),
      ]);
    });
    if (current != null && index < current) onPagesInsertedBeforeCurrent(1);
  }

  /// Replaces a very tall page, read top to bottom, with slices of it: see
  /// [tallImageSlices].
  void splitTallPage(int index, double width, double height) {
    if (index < 0 || index >= pages.length) return;
    final page = pages[index];
    if (page.srcRect != null) return;
    final slices = tallImageSlices(width, height);
    if (slices.isEmpty) return;
    final parts = [
      for (final slice in slices)
        _part(page, slice)..resolvedFilePath = page.resolvedFilePath,
    ];
    setState(() => preloadManager.replacePage(index, parts));
  }

  UChapDataPreload _part(UChapDataPreload page, Rect rect) =>
      UChapDataPreload(
          page.chapter,
          page.directory,
          page.pageUrl,
          page.isLocale,
          page.archiveImage,
          page.index,
          page.chapterUrlModel,
          page.pageIndex,
          srcRect: rect,
          localImagePath: page.localImagePath,
        )
        ..loadedWidth = rect.width
        ..loadedHeight = rect.height;
}
