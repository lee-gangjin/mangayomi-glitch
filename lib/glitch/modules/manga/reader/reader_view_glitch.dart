// ignore_for_file: invalid_use_of_protected_member
part of '../../../../modules/manga/reader/reader_view.dart';

extension _ReaderViewGlitch on _MangaChapterPageGalleryState {
  Future<bool> _castChapterGlitch(bool next) async {
    await _goToChapter(next);
    return ReaderChapterNavigation.isNavigatingToChapter;
  }

  Widget _readerSurfaceGlitch(
    BuildContext context,
    ReaderMode readerMode,
    PageMode currentEffectivePageMode,
    BackgroundColor backgroundColor,
    bool fullScreenReader,
    double scrollHideThreshold,
  ) {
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
                            ReaderBackgroundGlitch(
                                child: SizedBox.expand(child: ReaderPageContent(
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
                            )),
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
                            child: _menu(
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
                      _menu(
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
                      _menu(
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
                      _menu(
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
                        child: _menu(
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
                      _menu(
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

  ReaderRemoteProgress _remoteProgressGlitchOf() => ReaderRemoteProgress(
    ref: ref,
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
