part of '../../../../modules/manga/reader/reader_view.dart';

class _PreviousChapterGlitch {
  _PreviousChapterGlitch(this.reader, this._setState);

  final _MangaChapterPageGalleryState reader;
  final StateSetter _setState;
  final _gesture = PreviousChapterGestureGlitch();
  bool _loading = false;
  bool adjusting = false;
  bool readingBackward = false;

  Object? _preparedKey;
  GetChapterPagesModel? _prepared;
  Future<GetChapterPagesModel?>? _preparing;
  Object? _error;
  VoidCallback? _retry;
  int _preparationGeneration = 0;
  int _moveGeneration = 0;

  void _releasePrepared() {
    for (final page in _prepared?.uChapDataPreload ?? <UChapDataPreload>[]) {
      if (!reader.pages.contains(page)) {
        reader.preloadManager.releasePageGlitch(page);
      }
    }
    _prepared = null;
  }

  void dispose() {
    _preparationGeneration++;
    _releasePrepared();
  }

  void releaseOutside(Set<int?> retained) {
    final id = _prepared?.uChapDataPreload.firstOrNull?.chapter?.id;
    if (id != null && !retained.contains(id)) {
      _releasePrepared();
      _preparedKey = null;
      _preparationGeneration++;
    }
  }

  Future<GetChapterPagesModel?> prepare() {
    if (!reader.mounted || !reader._readerController.hasPreviousChapter) {
      return Future.value();
    }
    final previous = reader._readerController.getPrevChapter();
    if (reader.isChapterLoaded(previous)) return Future.value();
    final key = (
      previous.id,
      reader.chapter.id,
      reader._cachedReaderMode,
      reader.ref.read(cropBordersStateProvider),
      MediaQuery.sizeOf(reader.context),
      reader.ref.read(dualPageRotateToFitStateProvider),
      reader.ref.read(webtoonSidePaddingStateProvider),
    );
    if (_preparedKey == key) return _preparing ?? Future.value(_prepared);
    _preparedKey = key;
    _releasePrepared();
    final generation = ++_preparationGeneration;
    final current = reader.chapter.id;
    final mode = reader._cachedReaderMode;
    bool valid() =>
        reader.mounted &&
        generation == _preparationGeneration &&
        reader.chapter.id == current &&
        reader._cachedReaderMode == mode;
    return _preparing = Future(() async {
      try {
        final data = await reader.ref.read(
          getChapterPagesProvider(chapter: previous).future,
        );
        if (!valid()) {
          return null;
        }
        reader.preloadManager.retainPagesGlitch(data.uChapDataPreload);
        var prepared = false;
        try {
          await _preparePrevious(data, valid: valid);
          prepared = true;
        } finally {
          if (!valid() || !prepared) {
            for (final page in data.uChapDataPreload) {
              reader.preloadManager.releasePageGlitch(page);
            }
          }
        }
        if (!valid()) {
          return null;
        }
        if (data.uChapDataPreload.isEmpty) {
          throw StateError("No pages in previous chapter");
        }
        _prepared = data;
        return data;
      } catch (error) {
        if (generation == _preparationGeneration) _error = error;
        return null;
      } finally {
        if (generation == _preparationGeneration) _preparing = null;
      }
    });
  }

  bool _prefetchScheduled = false;
  void prefetchNearStart(int index) {
    if (reader.pagePreloadAmount <= 0 ||
        index > reader.pagePreloadAmount ||
        _loading ||
        _prefetchScheduled) {
      return;
    }
    _prefetchScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _prefetchScheduled = false;
      if (reader.mounted && !_loading) unawaited(prepare());
    });
  }

  int? _previousTarget, _nextTarget;
  bool _previousRequested = false;
  bool get hasInitialBoundary => _previousTarget != null && !_previousRequested;
  Object? _nextError;
  Future<void>? _nextPreparing;

  void stageInitial() {
    if (reader._savedPageIndex != 0 ||
        !reader._readerController.hasPreviousChapter) {
      return;
    }
    final previous = reader._readerController.getPrevChapter();
    _previousTarget = previous.id;
    final count = reader.preloadManager.stageChapterGlitch(
      previous,
      reader.chapter,
      leading: true,
    );
    reader._currentIndex = reader.actualToPageViewIndexSync(count);
  }

  void enterBoundary(int index) {
    if (index == 0 && _previousTarget != null && !_loading && !adjusting) {
      unawaited(_open());
    }
  }

  Widget? boundary(Chapter current, Chapter? next) {
    if (next == null) return null;
    final previous = current.id == _previousTarget;
    if (!previous && (next.id != _nextTarget || reader.isChapterLoaded(next))) {
      return null;
    }
    final error = previous ? _error : _nextError;
    return SizedBox(
      // A short strip still needs room to align its first content page.
      width: reader._cachedReaderMode.isHorizontalContinuous
          ? MediaQuery.sizeOf(reader.context).width
          : null,
      child: ShioriReaderBoundary(
        label:
            (previous ? current.name : next.name) ??
            reader.context.l10n.chapter,
        loading: error == null,
        error: error?.toString(),
        retryLabel: reader.context.l10n.retry,
        onRetry: () {
          if (previous) {
            _preparedKey = null;
            _error = null;
            reader.ref.invalidate(getChapterPagesProvider(chapter: current));
            _retry?.call();
          } else {
            _nextError = null;
            reader.ref.invalidate(getChapterPagesProvider(chapter: next));
            unawaited(prefetchNext());
          }
        },
      ),
    );
  }

  Future<void> prefetchNext() {
    if (!reader.mounted) return Future.value();
    final controller = reader._readerController;
    final current = reader.chapter;
    if (!controller.hasNextChapter) {
      return Future(() {
        if (!reader.mounted) return;
        reader.addLastPageTransition(current);
      });
    }
    final target = controller.getNextChapter();
    if (_nextTarget == target.id && _nextPreparing != null) {
      return _nextPreparing!;
    }
    if (reader.isChapterLoaded(target) ||
        (_nextTarget == target.id && _nextError != null)) {
      return Future.value();
    }
    _nextTarget = target.id;
    _nextError = null;
    late Future<void> pending;
    pending =
        Future<void>(() async {
          if (!reader.mounted) return;
          try {
            final provider = getChapterPagesProvider(chapter: target);
            if (!reader.ref.read(provider).hasValue) {
              reader.preloadManager.stageChapterGlitch(current, target);
            }
            final data = await reader.ref.read(provider.future);
            if (!reader.mounted ||
                !reader._residentChapterIdsGlitch.contains(target.id)) {
              return;
            }
            if (data.uChapDataPreload.isEmpty) {
              throw StateError('No pages in chapter');
            }
            await reader.preloadNextChapter(data, current);
            if (reader.mounted) _setState(() {});
          } catch (error) {
            if (!reader.mounted ||
                _nextTarget != target.id ||
                !reader._residentChapterIdsGlitch.contains(target.id)) {
              return;
            }
            _nextError = error;
            if (reader.mounted) _setState(() {});
          }
        }).whenComplete(() {
          if (identical(_nextPreparing, pending)) _nextPreparing = null;
        });
    return _nextPreparing = pending;
  }

  List<int> prefetchIndices(int start, int end, int beginning) {
    final forward = [for (var i = start + 1; i <= end; i++) i];
    final backward = [for (var i = start - 1; i >= beginning; i--) i];
    return [
      start,
      if (readingBackward) ...backward,
      ...forward,
      if (!readingBackward) ...backward,
    ];
  }

  Future<Size?> preparePage(
    UChapDataPreload page,
    ImageProvider provider,
  ) async {
    if (!reader.mounted || !reader._cachedReaderMode.isContinuous) return null;
    return prepareReaderPageSizeGlitch(
      page,
      provider,
      cropBorders: reader.ref.read(cropBordersStateProvider),
    );
  }

  Future<void> _preparePrevious(
    GetChapterPagesModel data, {
    required bool Function() valid,
  }) async {
    if (!reader._cachedReaderMode.isContinuous) return;
    final viewport = MediaQuery.sizeOf(reader.context);
    final horizontal = reader._cachedReaderMode.isHorizontalContinuous;
    final sidePadding = reader.ref.read(webtoonSidePaddingStateProvider) / 100;
    final width = viewport.width * (1 - sidePadding * 2);
    final target =
        (horizontal ? viewport.width : viewport.height) *
        (1 + reader.pagePreloadAmount.clamp(1, 3) * 1.5);
    var prepared = 0.0;
    for (final page in data.uChapDataPreload.reversed) {
      if (!valid()) return;
      try {
        final size = await preparePage(
          page,
          page.getImageProvider(reader.ref, true),
        );
        if (size == null || !reader.mounted) break;
        final rotate =
            reader.ref.read(dualPageRotateToFitStateProvider) &&
            size.width > size.height;
        final aspect = rotate
            ? size.height / size.width
            : size.width / size.height;
        prepared += horizontal ? viewport.height * aspect : width / aspect;
      } catch (_) {
        break;
      }
      if (prepared >= target) break;
    }
  }

  bool get _atStart {
    if (!reader.mounted || reader.isCurrentPageZoomed) return false;
    if (reader._cachedReaderMode.isContinuous) {
      final controller = reader._continuousScrollController;
      return controller.hasClients &&
          controller.position.pixels <= controller.position.minScrollExtent;
    }
    final controller = reader._extendedController;
    return reader._currentIndex == 0 &&
        controller.hasClients &&
        controller.position.pixels <= controller.position.minScrollExtent;
  }

  void onScroll(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _moveGeneration++;
    }
    if (notification.depth == 0 &&
        notification is ScrollUpdateNotification &&
        notification.dragDetails != null &&
        notification.scrollDelta != 0) {
      readingBackward = (notification.scrollDelta ?? 0) < 0;
    }
    if (notification is ScrollEndNotification &&
        _previousTarget != null &&
        _previousRequested &&
        _prepared != null &&
        !_loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (reader.mounted) unawaited(_open(explicit: true));
      });
    }
    if (_gesture.handle(notification) && _atStart) unawaited(_open());
  }

  bool navigate(bool forward) {
    if (adjusting) return true;
    readingBackward = !forward;
    if (forward || !_atStart || !reader._readerController.hasPreviousChapter) {
      return false;
    }
    unawaited(_open());
    return true;
  }

  Future<void> turn(bool next) async {
    if (_loading || adjusting || !reader.mounted) return;
    final generation = ++_moveGeneration;
    final origin = reader.chapter.id;
    final controller = reader._readerController;
    if (next ? !controller.hasNextChapter : !controller.hasPreviousChapter) {
      return;
    }
    final target = next
        ? controller.getNextChapter()
        : controller.getPrevChapter();
    if (next &&
        !await confirmSkippingMissingChapters(
          reader.context,
          controller,
          target,
        )) {
      return;
    }
    if (!reader.mounted) return;
    var index = next
        ? reader.pages.indexWhere(
            (page) => !page.isTransitionPage && page.chapter?.id == target.id,
          )
        : reader.pages.lastIndexWhere(
            (page) => !page.isTransitionPage && page.chapter?.id == target.id,
          );
    if (index < 0 && !next) {
      await _open(explicit: true);
      return;
    }
    if (index < 0) {
      await prefetchNext();
      if (!reader.mounted ||
          generation != _moveGeneration ||
          reader.chapter.id != origin) {
        return;
      }
      index = reader.pages.indexWhere(
        (page) => !page.isTransitionPage && page.chapter?.id == target.id,
      );
      if (index < 0) {
        index = reader.pages.indexWhere(
          (page) => page.isTransitionPage && page.nextChapter?.id == target.id,
        );
      }
      _setState(() {});
      await WidgetsBinding.instance.endOfFrame;
    }
    if (index < 0 || !reader.mounted) return;
    reader._initialContinuousJumpPending = false;
    reader._initialContinuousTargetIndex = null;
    reveal(index);
  }

  void reveal(int actual) {
    final index = reader.actualToPageViewIndex(actual);
    if (ShioriMotion.reducedOf(reader.context)) {
      reader.navigationService.jumpToPage(
        index: index,
        readerMode: reader._cachedReaderMode,
      );
    } else if (reader._cachedReaderMode.isContinuous) {
      if (reader._listController.isAttached &&
          reader._continuousScrollController.hasClients) {
        reader._listController.animateToItem(
          index: index,
          scrollController: reader._continuousScrollController,
          alignment: 0,
          duration: (_) => ShioriMotion.readerTurn,
          curve: (_) => ShioriMotion.readerCurve,
        );
      }
    } else if (reader._extendedController.hasClients) {
      reader._extendedController.animateToPage(
        index,
        duration: ShioriMotion.readerTurn,
        curve: ShioriMotion.readerCurve,
      );
    }
  }

  void select(Chapter target) {
    _moveGeneration++;
    if (target.id == reader.chapter.id) return;
    final saved = reader.ref
        .read(readerControllerProvider(chapter: target).notifier)
        .getPageIndex();
    final index = reader.pages.indexWhere(
      (page) =>
          !page.isTransitionPage &&
          page.chapter?.id == target.id &&
          page.index == saved,
    );
    if (index >= 0) {
      reveal(index);
    } else {
      ReaderChapterNavigation.markNavigatingToChapter();
      pushReplacementMangaReaderView(context: reader.context, chapter: target);
    }
  }

  double pixelAt(int actual) {
    if (!reader._cachedReaderMode.isContinuous ||
        !reader._listController.isAttached ||
        !reader._continuousScrollController.hasClients) {
      return 0;
    }
    final view = reader.actualToPageViewIndex(actual);
    var before = 0.0;
    for (var i = 0; i < view; i++) {
      before += reader._listController.extentForIndex(i).$1;
    }
    return reader._continuousScrollController.offset - before;
  }

  void _updateVisiblePage() {
    if (!reader.mounted) return;
    if (reader._cachedReaderMode.isContinuous) {
      reader._readProgressListener();
    } else if (reader._extendedController.hasClients) {
      final page = reader._extendedController.page;
      if (page != null) unawaited(reader._onPageChanged(page.round()));
    }
  }

  Future<void> _open({bool explicit = false}) async {
    if (_loading || adjusting || !reader._readerController.hasPreviousChapter) {
      return;
    }
    final generation = ++_moveGeneration;
    _retry = () => unawaited(_open(explicit: explicit));
    _loading = true;
    _error = null;

    readingBackward = true;
    final current = reader.chapter;
    final mode = reader._cachedReaderMode;
    var staged = _previousTarget != null;
    final revealInitial = explicit && staged && !_previousRequested;
    _previousRequested = true;
    try {
      final preparation = prepare();
      if ((_prepared == null && !staged) || revealInitial) {
        final previous = reader._readerController.getPrevChapter();
        _previousTarget = previous.id;
        adjusting = true;
        final actual = reader.getCurrentPagesActualIndex();
        final pixel = pixelAt(actual);
        final count = reader.preloadManager.stageChapterGlitch(
          previous,
          current,
          leading: true,
        );
        staged = count > 0 || reader.pages.first.isTransitionPage;
        final start = reader.actualToPageViewIndex(actual + count);
        reader._currentIndex = start;
        reader._currentPageViewIndex.value = start;
        _setState(() {});
        await WidgetsBinding.instance.endOfFrame;
        if (!reader.mounted) return;
        await revealPreviousBoundaryGlitch(
          controller: mode.isContinuous
              ? reader._continuousScrollController
              : reader._extendedController,
          list: mode.isContinuous ? reader._listController : null,
          current: start,
          currentPixel: pixel,
          boundary: 0,
          reduceMotion: ShioriMotion.reducedOf(reader.context),
        );
        adjusting = false;
        if (!reader.mounted || reader._cachedReaderMode != mode) return;
        reader._initialContinuousJumpPending = false;
        reader._initialContinuousTargetIndex = null;
        _updateVisiblePage();
      }
      final data = await preparation;
      if (!reader.mounted) return;
      if (data == null) throw _error ?? StateError('Could not prepare chapter');
      if ((generation != _moveGeneration && !staged) ||
          (!explicit && !staged && !_atStart) ||
          reader.chapter != current ||
          reader._cachedReaderMode != mode) {
        return;
      }
      if (data.uChapDataPreload.isEmpty) {
        throw StateError('No pages in previous chapter');
      }
      if (reader.isUserDragging) return;

      adjusting = true;
      final currentActual = reader.getCurrentPagesActualIndex();
      final keepCurrent = staged && currentActual > 0;
      final currentPixel = pixelAt(currentActual);
      reader._saveCurrentPage(currentActual);
      final count = await reader.preloadPreviousChapter(data, current);
      if (!reader.mounted ||
          !reader.isChapterLoaded(data.uChapDataPreload.first.chapter)) {
        return;
      }
      _prepared = null;
      _preparedKey = null;

      ++reader._prefetchSessionIdGlitch;
      reader._upscalePrefetchGlitch.reset();
      reader._translatePrefetchGlitch.reset();
      reader.evictionAndPrefetchDebounce?.cancel();
      final oldControllers = reader.pageControllers.values.toList();
      reader.pageControllers.clear();
      reader.cropBorderCheckList.clear();
      reader._failedPageIndexes.value = {};
      final last = reader.pages.lastIndexWhere(
        (p) =>
            !p.isTransitionPage &&
            p.chapter?.id == data.uChapDataPreload.first.chapter?.id,
      );
      final after =
          last + 1 < reader.pages.length &&
              reader.pages[last + 1].isTransitionPage
          ? last + 1
          : last;
      final targetActual = keepCurrent
          ? count + currentActual
          : staged
          ? last
          : after;
      final target = reader.actualToPageViewIndex(targetActual);
      _previousTarget = null;
      final start = reader.actualToPageViewIndex(count + currentActual);
      reader._currentIndex = start;
      reader._currentPageViewIndex.value = start;
      reader._initialContinuousJumpPending = false;
      reader._initialContinuousTargetIndex = null;
      _setState(() {});
      await WidgetsBinding.instance.endOfFrame;
      for (final controller in oldControllers) {
        controller.dispose();
      }
      if (!reader.mounted) return;

      final arrived = await revealPreviousBoundaryGlitch(
        controller: mode.isContinuous
            ? reader._continuousScrollController
            : reader._extendedController,
        list: mode.isContinuous ? reader._listController : null,
        current: keepCurrent ? target : start,
        currentPixel: staged ? 0 : currentPixel,
        boundaryPixel: keepCurrent ? currentPixel : 0,
        boundary: target,
        reduceMotion:
            (staged && keepCurrent) || ShioriMotion.reducedOf(reader.context),
      );
      await WidgetsBinding.instance.endOfFrame;
      if (!reader.mounted || reader._cachedReaderMode != mode) return;
      if (arrived) {
        if (!keepCurrent && !reader.pages[targetActual].isTransitionPage) {
          reader._updateChapterIfNeeded(targetActual);
          reader._updateDisplayIndex(targetActual, !mode.isContinuous);
        }
        reader._currentIndex = target;
        reader._currentPageViewIndex.value = target;
        reader._initialContinuousJumpPending = mode.isContinuous;
        reader._initialContinuousTargetIndex = mode.isContinuous
            ? target
            : null;
      }
      reader._updateHasCurrentError();
      reader.scheduleEvictionsAndPrefetch();
    } catch (error, stack) {
      debugPrint('Previous chapter: $error\n$stack');
      if (reader.mounted) {
        _setState(() {
          _error = error;
        });
      }
    } finally {
      adjusting = false;
      _updateVisiblePage();
      _loading = false;
      if (reader.mounted) _setState(() {});
    }
  }
}
