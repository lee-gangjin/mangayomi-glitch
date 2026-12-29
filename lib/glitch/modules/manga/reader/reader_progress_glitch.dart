// ignore_for_file: invalid_use_of_protected_member
part of '../../../../modules/manga/reader/reader_view.dart';

extension _ReaderProgressGlitch on _MangaChapterPageGalleryState {
  void _initCurrentIndex() async {
    final readerMode = _cachedReaderMode;
    _currentPageDisplayIndex.value = _savedPageIndex;

    unawaited(prefetchPagesInOrder());

    _readerController.setHistoryUpdate();
    await Future(() {});
    if (!mounted) return;
    final fullScreenReader = ref.read(fullScreenReaderStateProvider);
    if (fullScreenReader) {
      if (isDesktop) {
        if (mayEnterFullScreenOnItsOwn) setFullScreen(value: true);
      } else {
        hideSystemBarsGlitch(SystemBarsSurfaceGlitch.manga);
      }
    }
    ref.read(_currentReaderMode.notifier).state = readerMode;
    _setReaderMode(readerMode, ref, forceIndex: _currentIndex);

    if (!readerMode.isVerticalContinuous) {
      _autoScroll.value = false;
    }
    _autoPagescroll();
    if (_readerController.getPageLength(_chapterUrlModel.pageUrls) == 1 &&
        (readerMode.isHorizontalPaged || readerMode == ReaderMode.vertical)) {
      _onPageChanged(_currentIndex!);
    }
  }

  Future<void> _onPageChangedGlitch(int index) async {
    // GLITCH
    if (_extendedController.positions.length == 1) {
      final scrolling = _extendedController.position.isScrollingNotifier;
      if (scrolling.value) {
        _pendingPageGlitch = index;
        return;
      }
    }
    _pendingPageGlitch = null;
    final int actualIndex = pageViewToActualIndex(index);

    _updateChapterIfNeeded(actualIndex);
    if (isCurrentPageZoomed) {
      currentPageController?.resetScaleAndCenter();
      if (isDoublePageActive) {
        final previousController = currentSpreadController;
        if (previousController != null) {
          previousController.scale = 1.0;
          previousController.position = Offset.zero;
        }
      }
    }

    final bool pageChanged = _currentIndex != index;
    _currentIndex = index;
    _currentPageViewIndex.value = index;

    if (pageChanged) triggerFlash();
    _updateDisplayIndex(actualIndex, true);

    // The scrolling view reports while it moves: its page work waits its turn.
    if (_cachedReaderMode.isContinuous) {
      _updateHasCurrentError();
      schedulePrefetch();
    } else {
      unawaited(prefetchPagesInOrder());
    }
  }

  void _settlePendingPageGlitch() {
    if (_pendingPageGlitch == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pending = _pendingPageGlitch;
      if (mounted && pending != null) _onPageChanged(pending);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _updateDisplayIndexGlitch(int actualIndex, bool pageView) {
    final idx = pages[actualIndex].index;
    if (idx == null) return;
    if (_currentPageDisplayIndex.value != idx) {
      _currentPageDisplayIndex.value = idx;
      _updateHasCurrentError();
      _readerController.setPageIndex(idx, false, _chapterUrlModel.pageUrls);
      final controller = _readerController;
      final urls = _chapterUrlModel.pageUrls;
      unawaited(
        controller.sourceReadSessionGlitch.shown(controller.chapter, () {
          if (mounted && identical(controller, _readerController)) {
            controller.setPageIndex(idx, true, urls);
          }
        }),
      );
      _remoteProgressGlitch.shown(idx); // GLITCH
    }
  }
}
