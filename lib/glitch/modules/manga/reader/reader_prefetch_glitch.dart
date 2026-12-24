part of '../../../../modules/manga/reader/reader_view.dart';

extension _ReaderPrefetchGlitch on _MangaChapterPageGalleryState {
  /// The pages changed under a prefetch on its way: it starts over from where the reader is.
  void _prefetchChangedGlitch() {
    ++_prefetchSessionIdGlitch;
    _upscalePrefetchGlitch.reset();
    _translatePrefetchGlitch.reset();
    schedulePrefetch();
  }

  void _onScrollGlitch(ScrollNotification notification) {
    if (notification.depth == 0 &&
        notification is ScrollUpdateNotification &&
        notification.dragDetails != null &&
        notification.scrollDelta != 0) {
      _readingBackwardGlitch = (notification.scrollDelta ?? 0) < 0;
    }
  }

  List<UChapDataPreload> _unitGlitch(UChapDataPreload? page) =>
      _sequence
          .units(page?.chapter?.id)
          .where((unit) => unit.contains(page))
          .firstOrNull ??
      const [];

  List<UChapDataPreload> _spreadGlitch(UChapDataPreload? page) =>
      _sequence.continuous ? const [] : _unitGlitch(page);

  List<UChapDataPreload> _shownUnitGlitch() => _unitGlitch(
    pages.elementAtOrNull(pageViewToActualIndex(_currentIndex ?? 0)),
  );

  Future<void> _prefetchPagesInOrderGlitch() async {
    // GLITCH
    final upscaleMode = _upscalePrefetchGlitch.beginSession(
      ref,
      chapter.mangaId,
    );
    final sessionId = ++_prefetchSessionIdGlitch;
    if (pages.isEmpty) return;
    final actualIdx = pageViewToActualIndexSync(_currentIndex ?? 0);
    final startIdx = actualIdx.clamp(0, pages.length - 1);
    final shown = max(1, _spreadGlitch(pages[startIdx]).length);
    _upscalePrefetchGlitch.prepareQueue(
      pages,
      startIdx,
      upscaleMode,
      shown: shown,
    ); // GLITCH
    _translatePrefetchGlitch.beginSession(
      ref,
      startIdx,
      chapter.mangaId,
      shown: shown,
    );

    final preloadAmount = ref.read(pagePreloadAmountStateProvider);
    // GLITCH
    final ahead = _translatePrefetchGlitch.aheadFor(
      _upscalePrefetchGlitch.aheadFor(preloadAmount, upscaleMode),
    );
    final forwardLimit = (startIdx + ahead).clamp(0, pages.length - 1);
    final backwardLimit = (startIdx - max<int>(2, preloadAmount)).clamp(
      0,
      pages.length - 1,
    ); // GLITCH

    final forward = [for (var i = startIdx + 1; i <= forwardLimit; i++) i];
    final backward = [for (var i = startIdx - 1; i >= backwardLimit; i--) i];
    final indices = [
      startIdx,
      if (_readingBackwardGlitch) ...backward,
      ...forward,
      if (!_readingBackwardGlitch) ...backward,
    ];

    final queue = indices.iterator;

    Future<void> worker() async {
      while (queue.moveNext()) {
        if (sessionId != _prefetchSessionIdGlitch || !mounted) return;
        final i = queue.current;
        if (i >= pages.length) continue;
        final page = pages[i];
        try {
          if (page.resolvedFilePath == null) {
            final path = await page.getLocalFilePath;
            if (!mounted || sessionId != _prefetchSessionIdGlitch) return;
            if (path != null) {
              page.resolvedFilePath = path;
            }
          }

          final provider = page.getImageProvider(ref, true);
          if (provider is CustomExtendedNetworkImageProvider) {
            // GLITCH
            final file = await loadImageFileGlitch(provider);
            if (mounted &&
                sessionId == _prefetchSessionIdGlitch &&
                file != null) {
              page.resolvedFilePath = file.path;
            }
          }
          if (mounted && sessionId == _prefetchSessionIdGlitch) {
            if (_cachedReaderMode.isContinuous) {
              await prepareReaderPageSizeGlitch(
                page,
                provider,
                cropBorders: ref.read(cropBordersStateProvider),
              );
            }
            if (!mounted || sessionId != _prefetchSessionIdGlitch) return;
            if (i >= pages.length || !identical(pages[i], page)) continue;
            _upscalePrefetchGlitch.maybeAdd(
              index: i,
              pageKey: page.widgetKey(i), // GLITCH
              startIdx: startIdx,
              path: page.resolvedFilePath,
              mode: upscaleMode,
            );
            _translatePrefetchGlitch.maybeAdd(
              index: i,
              startIdx: startIdx,
              path: page.resolvedFilePath,
              page: page,
            );
          }
        } catch (_) {
          if (mounted && sessionId == _prefetchSessionIdGlitch) {
            _upscalePrefetchGlitch.failed(
              i,
              pageKey: page.widgetKey(i),
            ); // GLITCH
            _translatePrefetchGlitch.skip(i, startIdx: startIdx);
          }
        }
      }
    }

    await Future.wait([worker(), worker(), worker()]);
  }
}
