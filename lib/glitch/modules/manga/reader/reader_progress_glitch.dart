// ignore_for_file: invalid_use_of_protected_member
part of '../../../../modules/manga/reader/reader_view.dart';

extension _ReaderProgressGlitch on _MangaChapterPageGalleryState {
  void _readProgressListener() async {
    if (_previousChapterGlitch.adjusting) return; // GLITCH
    if (!mounted || !_listController.isAttached) return;
    final range = _listController.visibleRange;
    if (range == null) return;
    final (first, last) = range;
    if (_initialContinuousJumpPending &&
        _previousChapterGlitch.hasInitialBoundary &&
        first == _initialContinuousTargetIndex) {
      setState(() {
        _initialContinuousJumpPending = false;
        _initialContinuousTargetIndex = null;
      });
    }
    if (_initialContinuousJumpPending) {
      if (!isUserDragging) {
        final targetIndex = _initialContinuousTargetIndex;
        if (targetIndex != null && _currentIndex != targetIndex) {
          _currentIndex = targetIndex;
          _currentPageViewIndex.value = targetIndex;
        }
        return;
      }
      _initialContinuousJumpPending = false;
      _initialContinuousTargetIndex = null;
    }
    final newIndex = first;
    final bool pageChanged = _currentIndex != newIndex;
    _currentIndex = newIndex;
    _currentPageViewIndex.value = newIndex;
    _previousChapterGlitch.enterBoundary(newIndex);
    if (pageChanged) triggerFlash();
    final currentReaderMode = ref.read(_currentReaderMode);
    int pagesLength =
        (effectivePageMode == PageMode.doublePage &&
            !(currentReaderMode?.isHorizontalContinuous ?? false))
        ? pageViewPageCount
        : pages.length;
    if (_currentIndex! >= 0 && _currentIndex! < pagesLength) {
      final actualIndex = pageViewToActualIndex(_currentIndex!);
      _updateChapterIfNeeded(actualIndex);

      final distToEnd = pagesLength - 1 - last;
      if (pageChanged &&
          distToEnd <= pagePreloadAmount &&
          !isLastPageTransition) {
        triggerNextChapterPreload();
      }

      _updateDisplayIndex(actualIndex, false);
      if (pageChanged) {
        _updateHasCurrentError();
        scheduleEvictionsAndPrefetch();
      }
    }
  }

  void _onContinuousPageImageLoadedGlitch(int index) {
    if (!_initialContinuousJumpPending ||
        !_cachedReaderMode.isContinuous ||
        _initialContinuousTargetIndex == null) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_initialContinuousJumpPending) return;
      final targetIndex = _initialContinuousTargetIndex;
      if (targetIndex == null ||
          !_listController.isAttached ||
          !_continuousScrollController.hasClients) {
        return;
      }
      _listController.jumpToItem(
        index: targetIndex,
        scrollController: _continuousScrollController,
        alignment: 0.0,
      );
    });
  }

  void _initCurrentIndex() async {
    final readerMode = _cachedReaderMode;
    _currentPageDisplayIndex.value = _savedPageIndex;

    unawaited(prefetchPagesInOrder());

    proactivePreload();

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
    if (_previousChapterGlitch.adjusting) return; // GLITCH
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
    final int prevActualIndex = pageViewToActualIndex(_currentIndex!);

    _updateChapterIfNeeded(actualIndex);
    if (isCurrentPageZoomed) {
      pageControllers[prevActualIndex]?.resetScaleAndCenter();
      if (isDoublePageActive) {
        final previousController = doublePageControllers[_currentIndex!];
        if (previousController != null) {
          previousController.scale = 1.0;
          previousController.position = Offset.zero;
        }
      }
    }

    final bool pageChanged = _currentIndex != index;
    _currentIndex = index;
    _currentPageViewIndex.value = index;
    _previousChapterGlitch.enterBoundary(index);

    if (pageChanged) triggerFlash();
    _updateDisplayIndex(actualIndex, true);

    final distToEnd = pages.length - 1 - actualIndex;
    if (distToEnd <= pagePreloadAmount && !isLastPageTransition) {
      triggerNextChapterPreload();
    }

    await handleEvictionsAndPrefetch();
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
      _remoteProgressGlitch.pageShown(idx); // GLITCH
    }
  }
}
