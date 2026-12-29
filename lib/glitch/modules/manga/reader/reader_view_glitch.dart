// ignore_for_file: invalid_use_of_protected_member
part of '../../../../modules/manga/reader/reader_view.dart';

extension _ReaderViewGlitch on _MangaChapterPageGalleryState {
  Future<bool> _castChapterGlitch(bool next) async {
    await _goToChapter(next);
    return ReaderChapterNavigation.isNavigatingToChapter;
  }

  void _disposeGlitch() {
    // GLITCH
    DuoReaderTurnGlitch.detach(this);
    _remoteProgressGlitch.dispose();
    _upscalePrefetchGlitch.reset();
    _translatePrefetchGlitch.reset();
    _castControllerGlitch.stopOwner(
      'manga/${identityHashCode(this)}/${chapter.id}',
    );
    WidgetsBinding.instance.removeObserver(this);
    closeSession(keepFullScreen: ReaderChapterNavigation.consume());
    _readerController.setHistoryUpdate(
      elapsedSeconds: readingStopwatch.elapsed.inSeconds,
    );

    disposePrefetchMixin();
    _failedPages.dispose();
    _hasCurrentPageImageError.dispose();
    _currentPageViewIndex.dispose();
    _showModeHint.dispose();
    _menuVisible.dispose();
    _chapterShown.dispose();
    disposeZoomControl();
    disposeAutoScroll();
    _autoScroll.removeListener(onAutoScrollChanged);
    _autoScroll.value = false;
    _autoScroll.dispose();
    _autoScrollPage.dispose();
    _currentPageDisplayIndex.dispose();
    _sliderPreviewIndex.dispose();
    _keyboardFocusNode.dispose();
    _continuousScrollController.dispose();

    _sequence.dispose();
    _extendedController.dispose();
    _saveCurrentPage(pageViewToActualIndexSync(_currentIndex ?? 0));
    _readerController.sourceReadSessionGlitch.close();
    unawaited(PendingDownloadDeletions.flush());
    preloadManager.dispose();
    _readerController.keepAliveLink?.close();
  }

  void _didChangeAppLifecycleStateGlitch(AppLifecycleState state) {
    // GLITCH
    if (state == AppLifecycleState.resumed) {
      unawaited(prefetchPagesInOrder());
    } else if (state != AppLifecycleState.inactive) {
      _upscalePrefetchGlitch.reset();
      _translatePrefetchGlitch.reset();
      ++_prefetchSessionIdGlitch;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      suspendSession();
      _saveCurrentPage(pageViewToActualIndex(_currentIndex ?? 0));
      _readerController.setHistoryUpdate();
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_remoteProgressGlitch.resumed());
      resumeSession();
    }
  }

  void _initStateGlitch() {
    // GLITCH
    DuoReaderTurnGlitch.attach(
      this,
      (forward) => turnPage(forward: forward),
      _isViewFunction,
    );
    _upscalePrefetchGlitch.listenSettings(
      ref,
      chapter.mangaId,
      prefetchPagesInOrder,
    );
    _translatePrefetchGlitch.listenSettings(
      ref,
      chapter.mangaId,
      prefetchPagesInOrder,
    );
    _castControllerGlitch = ref.read(castControllerProviderGlitch);
    openSession();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Future.delayed(const Duration(milliseconds: 1800), () {
        if (mounted) _showModeHint.value = false;
      });
      downloadAheadGlitch(context, chapter.id);
    });

    preloadManager.initialize(_chapterUrlModel.uChapDataPreload);
    initPageNavigation(showPage: _sequence.show, turnPage: _sequence.turn);
    _initCurrentIndex();
    WidgetsBinding.instance.addObserver(this);
    _autoScroll.addListener(onAutoScrollChanged);
    if (_autoScroll.value && isContinuousMode()) {
      startAutoScroll();
    }
  }

  Widget _buildGlitch(BuildContext context) {
    final backgroundColor = ref.watch(backgroundColorStateProvider);
    final fullScreenReader = ref.watch(fullScreenReaderStateProvider);
    final readerMode = ref.watch(_currentReaderMode);
    if (readerMode == null) return const SizedBox.shrink();
    _sequence.marginGlitch = unfoldedMarginGlitch(context, ref, readerMode);
    listenSession();

    final thresholdIdx = ref.watch(readerHideThresholdStateProvider);
    final double scrollHideThreshold = switch (thresholdIdx) {
      0 => 5.0,
      1 => 13.0,
      2 => 31.0,
      _ => 47.0,
    };

    final doublePageAuto = ref.watch(doublePageAutoStateProvider);
    final orientation = MediaQuery.orientationOf(context);
    final currentEffectivePageMode = doublePageAuto
        ? (orientation == Orientation.landscape
              ? PageMode.doublePage
              : PageMode.onePage)
        : _pageMode;

    final prevEffectiveMode = _lastEffectivePageMode ?? _pageMode;
    if (prevEffectiveMode != currentEffectivePageMode) {
      final currentActual = getCurrentPagesActualIndex(prevEffectiveMode);
      final targetIndex = currentEffectivePageMode == PageMode.doublePage
          ? ReaderPageIndexMath(
              isDoublePageActive: true,
              singleFirst: ref.read(doublePageSingleFirstPageStateProvider),
              pageCount: pages.length,
              pages: pages,
            ).actualToPageViewIndex(currentActual)
          : currentActual;
      _currentIndex = targetIndex;
      _currentPageViewIndex.value = targetIndex;
    }
    _lastOrientation = orientation;
    _lastEffectivePageMode = currentEffectivePageMode;

    ref.listen<bool>(doublePageSingleFirstPageStateProvider, (previous, next) {
      if (previous != null &&
          previous != next &&
          isDoublePageActive &&
          mounted) {
        final currentActual = getCurrentPagesActualIndex();
        final newPvIndex = ReaderPageIndexMath(
          isDoublePageActive: true,
          singleFirst: next,
          pageCount: pages.length,
          pages: pages,
        ).actualToPageViewIndex(currentActual);
        _currentIndex = newPvIndex;
        setState(() {});
      }
    });

    final reader =
        ReaderKeyboardHandler(
          onPreviousPage: () {
            if (isCurrentPageZoomed && currentSpreadController != null) {
              handlePreviousPageZoomed();
            } else {
              handlePageNavigation(forward: false);
            }
          },
          onNextPage: () {
            if (isCurrentPageZoomed && currentSpreadController != null) {
              handleNextPageZoomed();
            } else {
              handlePageNavigation(forward: true);
            }
          },
          onEscape: () => _goBack(context),
          onFullScreen: () => _setFullScreen(),
          onNextChapter: () => _goToChapter(true),
          onPreviousChapter: () => _goToChapter(false),
          onToggleUI: _isViewFunction,
          onZoomIn: () => zoomBy(1.5),
          onZoomOut: () => zoomBy(1 / 1.5),
          onZoomReset: zoomReset,
          onShowShortcuts: () => showReaderShortcuts(
            context,
            isReverseHorizontal: isReverseHorizontal,
            bindings: ref.read(keyBindingsStateProvider),
          ),
          bindings: ref.watch(keyBindingsStateProvider),
        ).wrapWithKeyboardListener(
          isReverseHorizontal: isReverseHorizontal,
          focusNode: _keyboardFocusNode,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              _onScrollGlitch(notification);
              if (notification is ScrollStartNotification) {
                if (notification.dragDetails != null) {
                  isUserDragging = true;
                }
              } else if (notification is ScrollEndNotification) {
                isUserDragging = false;
                if (notification.depth == 0) {
                  _settlePendingPageGlitch();
                  _sequence.settled();
                }
              }
              if (notification is ScrollUpdateNotification) {
                final delta = notification.scrollDelta ?? 0.0;
                if (delta.abs() > scrollHideThreshold && _isView) {
                  _isViewFunction();
                }
              }
              return true;
            },
            child: ReaderVolumeKeysGlitch(
              // GLITCH
              scroll: readerMode.isContinuous
                  ? _continuousScrollController
                  : null,
              onPage: (forward) => handlePageNavigation(forward: forward),
              child: UpscaleReaderSurfaceGlitch(
                backgroundColor: readerBackgroundColorGlitch(
                  context,
                  backgroundColor,
                ),
                child: SafeArea(
                  top: readerPageTopSafeGlitch(
                    context,
                    fullScreenReader,
                  ), // GLITCH
                  right: readerPageRightSafeGlitch(context), // GLITCH
                  bottom: AlwaysShowBarsGlitch.alwaysShow(
                    SystemBarsSurfaceGlitch.manga,
                  ), // GLITCH
                  child: Stack(
                    children: [
                      Listener(
                        onPointerSignal: isDesktop && !readerMode.isContinuous
                            ? onPointerSignal
                            : null,
                        child:
                            ReaderPageContent(
                              pages: pages,
                              chapter: widget.chapter,
                              readerMode: readerMode,
                              pageMode: currentEffectivePageMode,
                              backgroundColor: backgroundColor,
                              isCurrentPageZoomed: isCurrentPageZoomed,
                              continuousScrollController:
                                  _continuousScrollController,
                              scrollDirection: _scrollDirection,
                              sequence: (curl) => _sequence.build(
                                layoutRevision: (
                                  readerMode,
                                  _sequence.marginGlitch,
                                ),
                                paged: !readerMode.isContinuous,
                                spread: isDoublePageActive,
                                curl: curl,
                              ),
                              onFailedToLoadImage: _onFailedToLoadImage,
                            ).wrapGlitch(
                              (child) => ReaderBackgroundGlitch(
                                child: SizedBox.expand(child: child),
                              ),
                            ),
                      ),
                      Positioned.fill(
                        child: ListenableBuilder(
                          listenable: Listenable.merge([
                            _sequence,
                            _currentPageViewIndex,
                            _currentPageDisplayIndex,
                            _chapterShown,
                          ]),
                          builder: (context, _) {
                            final unit = _spreadGlitch(
                              pages.elementAtOrNull(
                                pageViewToActualIndex(_currentIndex ?? 0),
                              ),
                            );
                            return SpreadStatusGlitch(
                              number:
                                  '${currentIndexLabel(_currentPageDisplayIndex.value)} / ${_readerController.getCachedPageLength(_chapterUrlModel.pageUrls)}',
                              pages: _sequence.reverse
                                  ? unit.reversed.toList()
                                  : unit,
                            );
                          },
                        ),
                      ),
                      ValueListenableBuilder<bool>(
                        valueListenable: _hasCurrentPageImageError,
                        builder: (context, hasCurrentError, child) {
                          return ReaderOverlays(
                            scrollControllerGlitch: readerMode.isContinuous
                                ? _continuousScrollController
                                : null, // GLITCH
                            isReverseHorizontal: isReverseHorizontal,
                            hasCurrentPageImageError: hasCurrentError,
                            isContinuousMode: readerMode.isContinuous,
                            onToggleUI: _isViewFunction,
                            onPreviousPage: () {
                              if (isCurrentPageZoomed &&
                                  currentSpreadController != null) {
                                handlePreviousPageZoomed();
                              } else {
                                handlePageNavigation(forward: false);
                              }
                            },
                            onNextPage: () {
                              if (isCurrentPageZoomed &&
                                  currentSpreadController != null) {
                                handleNextPageZoomed();
                              } else {
                                handlePageNavigation(forward: true);
                              }
                            },
                            isFlashing: isFlashing,
                            flashOverlayColor: flashOverlayColor,
                            showNavigationOverlay: showNavigationOverlay,
                            onCloseNavigationOverlay: () {
                              setState(() {
                                showNavigationOverlay = false;
                              });
                            },
                          );
                        },
                      ),
                      if (isDesktop)
                        for (final top in [true, false])
                          Positioned(
                            left: 0,
                            right: 0,
                            top: top ? 0 : null,
                            bottom: top ? null : 0,
                            height: 40,
                            child: _menuGlitch(
                              (menu) => menu
                                  ? const SizedBox.shrink()
                                  : MouseRegion(
                                      hitTestBehavior:
                                          HitTestBehavior.translucent,
                                      onEnter: (_) {
                                        if (!_isView) _isViewFunction();
                                      },
                                    ),
                            ),
                          ),
                      _menuGlitch(
                        (menu) => ReaderAppBar(
                          // GLITCH
                          castAction: CastMangaButtonGlitch(
                            owner:
                                'manga/${identityHashCode(this)}/${chapter.id}',
                            chapter: chapter,
                            previousChapter:
                                _readerController.hasPreviousChapter
                                ? () => _castChapterGlitch(false)
                                : null,
                            nextChapter: _readerController.hasNextChapter
                                ? () => _castChapterGlitch(true)
                                : null,
                            pages: () => pages,
                            currentPage: () => pages.isEmpty
                                ? 0
                                : pages[pageViewToActualIndex(
                                            _currentIndex ?? 0,
                                          ).clamp(0, pages.length - 1)]
                                          .index ??
                                      0,
                            rightToLeft:
                                ref.read(_currentReaderMode)?.isRTL ?? false,
                            webtoon:
                                ref
                                    .read(_currentReaderMode)
                                    ?.isVerticalContinuous ??
                                false,
                            onPage: (index) {
                              if (!mounted) return;
                              _autoScroll.value = false;
                              _autoScrollPage.value = false;
                              final actual = actualIndexOfChapterPage(index);
                              if (actual < 0) return;
                              _saveCurrentPage(actual);
                              navigationService.jumpToPage(
                                index: actualToPageViewIndex(actual),
                                readerMode: ref.read(_currentReaderMode)!,
                              );
                            },
                          ),
                          chapter: chapter,
                          mangaName: _readerController.getMangaName(),
                          chapterTitle: chapterDisplayName(
                            chapter,
                            _readerController.getManga(),
                            context.l10n,
                            byNumber: ref.watch(
                              chapterNumberDisplayProvider.select(
                                (ids) => ids.contains(
                                  _readerController.getManga().id,
                                ),
                              ),
                            ),
                          ),
                          isVisible: menu,
                          isBookmarked: _isBookmarked,
                          backgroundColor: _backgroundColor,
                          showChapterList: false,
                          onBackPressed: () => Navigator.pop(context),
                          onBookmarkPressed: () {
                            _readerController.setChapterBookmarked();
                            setState(() {
                              _isBookmarked = !_isBookmarked;
                            });
                          },
                          onWebViewPressed:
                              (chapter.manga.value!.isLocalArchive ?? false) ==
                                  false
                              ? () {
                                  final data = buildWebViewData(chapter);
                                  if (data != null) {
                                    context.push("/mangawebview", extra: data);
                                  }
                                }
                              : null,
                          onRefreshPressed:
                              (chapter.manga.value!.isLocalArchive ?? false) ==
                                  false
                              ? () async {
                                  await ChapterCache().remove(chapter);
                                  ref.invalidate(
                                    getChapterPagesProvider(chapter: chapter),
                                  );
                                  if (chapter.id != null) {
                                    ref.invalidate(
                                      mangaReaderProvider(chapter.id!),
                                    );
                                  }
                                  if (context.mounted) {
                                    pushReplacementMangaReaderView(
                                      chapter: chapter,
                                      context: context,
                                    );
                                  }
                                }
                              : null,
                        ),
                      ),
                      _menuGlitch(
                        (menu) => ReaderBottomBar(
                          chapter: chapter,
                          isVisible: menu,
                          hasPreviousChapter:
                              _readerController.hasPreviousChapter,
                          hasNextChapter: _readerController.hasNextChapter,
                          onPreviousChapter: () => _goToChapter(false),
                          onNextChapter: () => _goToChapter(true),
                          onSliderChanged: (value, ref) {
                            _sliderPreviewIndex.value = value;
                            _currentPageDisplayIndex.value = value;
                          },
                          onSliderChangeEnd: (value) {
                            _sliderPreviewIndex.value = null;
                            int jumpIndex = actualIndexOfChapterPage(value);
                            if (jumpIndex == -1) return;
                            if (isDoublePageActive) {
                              jumpIndex = actualToPageViewIndex(jumpIndex);
                            }
                            _currentIndex = jumpIndex;
                            _currentPageViewIndex.value = jumpIndex;
                            navigationService.jumpToPage(
                              index: jumpIndex,
                              readerMode: ref.read(_currentReaderMode)!,
                            );
                          },
                          onReaderModeChanged: (mode, ref) {
                            ref.read(_currentReaderMode.notifier).state = mode;
                            _setReaderMode(mode, ref, fromUser: true);
                          },
                          onPageModeToggle: () async {
                            final readerMode = ref.read(_currentReaderMode);
                            if (!(readerMode?.isHorizontalContinuous ??
                                false)) {
                              final currentEffective = effectivePageMode;
                              final currentActual = getCurrentPagesActualIndex(
                                currentEffective,
                              );
                              final PageMode newPageMode =
                                  currentEffective == PageMode.onePage
                                  ? PageMode.doublePage
                                  : PageMode.onePage;
                              ref
                                  .read(doublePageAutoStateProvider.notifier)
                                  .set(false);
                              _readerController.setPageMode(newPageMode);

                              final singleFirst = ref.read(
                                doublePageSingleFirstPageStateProvider,
                              );
                              final int targetIndex =
                                  newPageMode == PageMode.doublePage
                                  ? ReaderPageIndexMath(
                                      isDoublePageActive: true,
                                      singleFirst: singleFirst,
                                      pageCount: pages.length,
                                      pages: pages,
                                    ).actualToPageViewIndex(currentActual)
                                  : currentActual;

                              _currentIndex = targetIndex;
                              _currentPageViewIndex.value = targetIndex;
                              if (mounted) {
                                setState(() {
                                  _pageMode = newPageMode;
                                  _lastEffectivePageMode = newPageMode;
                                });
                              }
                            }
                          },
                          onSettingsPressed: () => ReaderSettingsModal.show(
                            mangaIdGlitch: chapter.mangaId, // GLITCH
                            summaryChapterGlitch: pages.isEmpty
                                ? chapter
                                : pages[pageViewToActualIndex(
                                        _currentIndex ?? 0,
                                      ).clamp(0, pages.length - 1)]
                                      .chapter,
                            summaryPageGlitch: pages.isEmpty
                                ? 0
                                : pages[pageViewToActualIndex(
                                            _currentIndex ?? 0,
                                          ).clamp(0, pages.length - 1)]
                                          .index ??
                                      0,
                            context: context,
                            vsync: this,
                            currentReaderModeProvider: _currentReaderMode,
                            autoScroll: _autoScroll,
                            autoScrollPage: _autoScrollPage,
                            pageOffset: _pageOffset,
                            onAutoPageScroll: _autoPagescroll,
                            seriesName: _readerController.getManga().name ?? '',
                            onReaderModeChanged: (mode, widgetRef) {
                              widgetRef
                                      .read(_currentReaderMode.notifier)
                                      .state =
                                  mode;
                              _setReaderMode(mode, widgetRef, fromUser: true);
                            },
                            onAutoScrollSave: (enabled, offset) {
                              _readerController.setAutoScroll(enabled, offset);
                            },
                            onFullScreenToggle: () {
                              final fullScreen = ref.read(
                                fullScreenReaderStateProvider,
                              );
                              _setFullScreen(value: !fullScreen);
                            },
                          ),
                          currentReaderModeProvider: _currentReaderMode,
                          currentPageListenable: _currentPageDisplayIndex,
                          currentPageMode: currentEffectivePageMode,
                          isReverseHorizontal: isReverseHorizontal,
                          totalPages: _readerController.getCachedPageLength(
                            _chapterUrlModel.pageUrls,
                          ),
                          currentIndexLabel: currentIndexLabel,
                          backgroundColor: _backgroundColor,
                          autoScrollEnabled: _autoScrollPage,
                          onAutoScrollPressed: _showAutoScrollSheet,
                        ),
                      ),
                      _menuGlitch(
                        (menu) => ReaderSliderPreviewOverlay(
                          sliderPreviewIndex: _sliderPreviewIndex,
                          isUiVisible: menu,
                          pages: pages,
                          totalPages: _readerController.getCachedPageLength(
                            _chapterUrlModel.pageUrls,
                          ),
                          isReverseHorizontal: isReverseHorizontal,
                          actualIndexOfChapterPage: actualIndexOfChapterPage,
                          currentIndexLabel: currentIndexLabel,
                        ),
                      ),
                      RepaintBoundary(
                        child: _menuGlitch(
                          (menu) => PageIndicator(
                            isUiVisible: menu,
                            currentPageListenable: _currentPageDisplayIndex,
                            totalPages: _readerController.getCachedPageLength(
                              _chapterUrlModel.pageUrls,
                            ),
                            formatCurrentIndex: currentIndexLabel,
                          ),
                        ),
                      ),
                      Builder(
                        builder: (context) => Positioned(
                          top:
                              MediaQuery.paddingOf(context).top +
                              ShioriSpace.s16,
                          left: 0,
                          right: 0,
                          child: IgnorePointer(
                            child: Center(
                              child: ListenableBuilder(
                                listenable: Listenable.merge([
                                  _showModeHint,
                                  _menuVisible,
                                ]),
                                builder: (context, child) => AnimatedOpacity(
                                  opacity: _showModeHint.value && !_isView
                                      ? 1
                                      : 0,
                                  duration: ShioriMotion.of(
                                    context,
                                    ShioriMotion.standard,
                                  ),
                                  child: child,
                                ),
                                child: ShioriOverlayLabel(
                                  getReaderModeName(readerMode, context),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      _menuGlitch(
                        (menu) => ReaderAutoScrollButton(
                          isContinuousMode: readerMode.isContinuous,
                          isUiVisible: menu,
                          autoScrollPage: _autoScrollPage,
                          autoScroll: _autoScroll,
                          onToggle: () {
                            _autoScroll.value = !_autoScroll.value;
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ), // GLITCH
          ),
        );
    return ListenableBuilder(
      listenable: _chapterShown,
      child: reader,
      builder: (context, child) => child!.castSurfaceGlitch(
        'manga/${identityHashCode(this)}/${chapter.id}',
      ),
    );
  }

  Widget _menuGlitch(Widget Function(bool menu) build) => ListenableBuilder(
    listenable: Listenable.merge([_menuVisible, _chapterShown]),
    builder: (context, _) => build(_isView),
  );

  ReaderRemoteProgress _remoteProgressGlitchOf() => ReaderRemoteProgress(
    ref: ref,
    isMounted: () => mounted,
    chapter: () => _readerController.chapter,
    current: () => _currentPageDisplayIndex.value,
    jump: (page) {
      var index = actualIndexOfChapterPage(page.toInt());
      if (index == -1 || !mounted) return;
      if (isDoublePageActive) index = actualToPageViewIndex(index);
      _readerController.sourceReadSessionGlitch.received(
        page: page.toInt() + 1,
        displayedPage:
            (pages[pageViewToActualIndexSync(index)].index ?? page.toInt()) + 1,
      );
      _currentIndex = index;
      _currentPageViewIndex.value = index;
      navigationService.jumpToPage(
        index: index,
        readerMode: ref.read(_currentReaderMode)!,
      );
    },
    save: (page) => _readerController.setPageIndex(
      page.toInt(),
      true,
      _chapterUrlModel.pageUrls,
    ),
    finish: () {
      _readerController.sourceReadSessionGlitch.received(complete: true);
      _goBack(context);
    },
  );
}
