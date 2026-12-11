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
    _previousChapterGlitch.dispose();
    _remoteProgressGlitch.dispose();
    _upscalePrefetchGlitch.reset();
    _translatePrefetchGlitch.reset();
    _castControllerGlitch.stopOwner(
      'manga/${identityHashCode(this)}/${chapter.id}',
    );
    WidgetsBinding.instance.removeObserver(this);
    VolumeKeys.disable();
    releaseReaderOrientation();
    applyReaderScreenBrightness(-1);
    _readingStopwatch.stop();
    _readerController.setHistoryUpdate(
      elapsedSeconds: _readingStopwatch.elapsed.inSeconds,
    );

    disposePrefetchMixin();
    _failedPageIndexes.dispose();
    _hasCurrentPageImageError.dispose();
    _currentPageViewIndex.dispose();
    disposeZoomControl();
    disposeAutoScroll();
    _autoScroll.removeListener(onAutoScrollChanged);
    _autoScroll.value = false;
    _autoScroll.dispose();
    _autoScrollPage.dispose();
    _currentPageDisplayIndex.dispose();
    _sliderPreviewIndex.dispose();
    _keyboardFocusNode.dispose();
    _continuousScrollController.removeListener(_scheduleReadProgressListener);
    _listController.removeListener(_scheduleReadProgressListener);
    _continuousScrollController.dispose();
    _listController.dispose();

    _extendedController.dispose();
    if (ReaderChapterNavigation.consume()) {
    } else if (isDesktop) {
      setFullScreen(value: false);
    } else {
      restoreSystemUI();
    }
    final discordReaderSession = _discordReaderSession;
    if (discordReaderSession != null) {
      unawaited(discordRpc?.endReaderSession(discordReaderSession));
    }
    _saveCurrentPage(pageViewToActualIndexSync(_currentIndex ?? 0));
    unawaited(PendingDownloadDeletions.flush());
    disposePreloadManager();
    _readerController.keepAliveLink?.close();
    WakelockPlus.disable();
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
    final keepOn = ref.read(keepScreenOnReaderStateProvider);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _readingStopwatch.stop();
      if (keepOn) {
        WakelockPlus.disable();
      }
      _saveCurrentPage(pageViewToActualIndex(_currentIndex ?? 0));
      VolumeKeys.disable();
      applyReaderScreenBrightness(-1);
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_remoteProgressGlitch.resumed()); // GLITCH
      _readingStopwatch.start();
      if (keepOn) {
        WakelockPlus.enable();
      }
      setVolumeKeys(ref.read(volumeKeysPagingStateProvider));
      applyReaderScreenBrightness(
        ref.read(readerScreenBrightnessStateProvider),
      );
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
    _readingStopwatch.start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Future.delayed(const Duration(milliseconds: 1800), () {
        if (mounted) setState(() => _showModeHint = false);
      });
      setVolumeKeys(ref.read(volumeKeysPagingStateProvider));
      applyReaderOrientation(ref.read(readerOrientationStateProvider));
      applyReaderScreenBrightness(
        ref.read(readerScreenBrightnessStateProvider),
      );
      downloadAhead(ref, chapter);
    });

    initializePreloadManager(_chapterUrlModel, onPagesUpdated: () {});
    _previousChapterGlitch.stageInitial();
    if (_currentIndex! > 0 && _cachedReaderMode.isContinuous) {
      _initialContinuousJumpPending = true;
      _initialContinuousTargetIndex = _currentIndex;
    }

    _continuousScrollController.addListener(_scheduleReadProgressListener);
    _listController.addListener(_scheduleReadProgressListener);
    initPageNavigation(
      listController: _listController,
      continuousScrollController: _continuousScrollController,
      extendedController: _extendedController,
    );
    _initCurrentIndex();
    _discordReaderSession = discordRpc?.beginReaderSession();
    discordRpc?.showChapterDetails(ref, chapter);
    WidgetsBinding.instance.addObserver(this);
    _autoScroll.addListener(onAutoScrollChanged);
    if (_autoScroll.value && isContinuousMode()) {
      startAutoScroll();
    }
    _initWakelock();
  }

  Widget _buildGlitch(BuildContext context) {
    final backgroundColor = ref.watch(backgroundColorStateProvider);
    final fullScreenReader = ref.watch(fullScreenReaderStateProvider);
    final readerMode = ref.watch(_currentReaderMode);
    if (readerMode == null) return const SizedBox.shrink();
    ref.listen<bool>(volumeKeysPagingStateProvider, (_, on) {
      setVolumeKeys(on);
    });
    ref.listen<int>(readerOrientationStateProvider, (_, value) {
      applyReaderOrientation(value);
    });
    ref.listen<int>(readerScreenBrightnessStateProvider, (_, value) {
      applyReaderScreenBrightness(value);
    });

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
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final mode = ref.read(_currentReaderMode);
        if (mode != null) {
          navigationService.jumpToPage(index: targetIndex, readerMode: mode);
        }
      });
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
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          navigationService.jumpToPage(
            index: newPvIndex,
            readerMode: ref.read(_currentReaderMode)!,
          );
        });
      }
    });

    return ReaderKeyboardHandler(
          onPreviousPage: () {
            if (isCurrentPageZoomed &&
                doublePageControllers[_currentIndex] != null) {
              handlePreviousPageZoomed();
            } else {
              handlePageNavigation(forward: false);
            }
          },
          onNextPage: () {
            if (isCurrentPageZoomed &&
                doublePageControllers[_currentIndex] != null) {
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
            isReverseHorizontal: _isReverseHorizontal,
            bindings: ref.read(keyBindingsStateProvider),
          ),
          bindings: ref.watch(keyBindingsStateProvider),
        )
        .wrapWithKeyboardListener(
          isReverseHorizontal: _isReverseHorizontal,
          focusNode: _keyboardFocusNode,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              _previousChapterGlitch.onScroll(notification); // GLITCH
              if (notification is ScrollStartNotification) {
                if (notification.dragDetails != null) {
                  isUserDragging = true;
                }
              } else if (notification is ScrollEndNotification) {
                isUserDragging = false;
                if (notification.depth == 0) _settlePendingPageGlitch();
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
                backgroundColor: readerBackgroundColorGlitch(context, backgroundColor),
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
                        child: ReaderPageContent(
                          pages: pages,
                          chapter: widget.chapter,
                          readerMode: readerMode,
                          pageMode: currentEffectivePageMode,
                          backgroundColor: backgroundColor,
                          pagePreloadAmount: pagePreloadAmount,
                          initialScrollIndex: _currentIndex!,
                          currentPageViewIndex: _currentPageViewIndex, // GLITCH
                          pageViewPageCount: pageViewPageCount,
                          isReverseHorizontal: _isReverseHorizontal,
                          isCurrentPageZoomed: isCurrentPageZoomed,
                          listController: _listController,
                          continuousScrollController:
                              _continuousScrollController,
                          extendedController: _extendedController,
                          scrollDirection: _scrollDirection,
                          pageControllerFor: (index) =>
                              pageControllers.putIfAbsent(
                                index,
                                () => ssiv.SubsamplingScaleImageViewController()
                                  ..addListener(
                                    () => updateZoomStateForIndex(index),
                                  ),
                              ),
                          onFailedToLoadImage: _onFailedToLoadImage,
                          onWidePage: splitWidePage,
                          onTallPage: splitTallPage,
                          onPageImageLoaded: _onContinuousPageImageLoaded,
                          onWideSinglePageLoaded: (index) {
                            Future.delayed(
                              const Duration(milliseconds: 300),
                              () {
                                if (!mounted) return;
                                final currentActual =
                                    getCurrentPagesActualIndex();
                                final targetIndex = isDoublePageActive
                                    ? actualToPageViewIndex(currentActual)
                                    : currentActual;

                                setState(() {
                                  if (_currentIndex != targetIndex) {
                                    _currentIndex = targetIndex;
                                    _currentPageViewIndex.value = targetIndex;
                                    if (_extendedController.hasClients) {
                                      _extendedController.jumpToPage(
                                        targetIndex,
                                      );
                                    }
                                  }
                                });
                              },
                            );
                          },
                          onDoublePageZoomChanged: (index, zoomed) {
                            if (index == _currentIndex) {
                              if (mounted && isCurrentPageZoomed != zoomed) {
                                setState(() {
                                  isCurrentPageZoomed = zoomed;
                                });
                              }
                            }
                          },
                          onDoublePageControllerChanged:
                              (index, controller, attached) {
                                if (attached) {
                                  doublePageControllers[index] = controller;
                                } else if (identical(
                                  doublePageControllers[index],
                                  controller,
                                )) {
                                  doublePageControllers.remove(index);
                                }
                              },
                          onPageChanged: _onPageChanged,
                        ).wrapGlitch(
                          (child) => ReaderBackgroundGlitch(
                            child: SizedBox.expand(
                              child: Offstage(
                                // Lay out the restored strip before showing it.
                                offstage: readerMode.isContinuous &&
                                    _initialContinuousJumpPending &&
                                    _previousChapterGlitch.hasInitialBoundary,
                                child: child,
                              ),
                            ),
                          ),
                        ),
                      ),
                      ValueListenableBuilder<bool>(
                        valueListenable: _hasCurrentPageImageError,
                        builder: (context, hasCurrentError, child) {
                          return ReaderOverlays(
                            scrollControllerGlitch: readerMode.isContinuous
                                ? _continuousScrollController
                                : null, // GLITCH
                            isReverseHorizontal: _isReverseHorizontal,
                            hasCurrentPageImageError: hasCurrentError,
                            isContinuousMode: readerMode.isContinuous,
                            onToggleUI: _isViewFunction,
                            onPreviousPage: () {
                              if (isCurrentPageZoomed &&
                                  doublePageControllers[_currentIndex] !=
                                      null) {
                                handlePreviousPageZoomed();
                              } else {
                                handlePageNavigation(forward: false);
                              }
                            },
                            onNextPage: () {
                              if (isCurrentPageZoomed &&
                                  doublePageControllers[_currentIndex] !=
                                      null) {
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
                      if (isDesktop && !_isView) ...[
                        for (final top in [true, false])
                          Positioned(
                            left: 0,
                            right: 0,
                            top: top ? 0 : null,
                            bottom: top ? null : 0,
                            height: 40,
                            child: MouseRegion(
                              hitTestBehavior: HitTestBehavior.translucent,
                              onEnter: (_) {
                                if (!_isView) _isViewFunction();
                              },
                            ),
                          ),
                      ],
                      ReaderAppBar(
                        // GLITCH
                        castAction: CastMangaButtonGlitch(
                          owner:
                              'manga/${identityHashCode(this)}/${chapter.id}',
                          chapter: chapter,
                          previousChapter: _readerController.hasPreviousChapter
                              ? () => _castChapterGlitch(false)
                              : null,
                          nextChapter: _readerController.hasNextChapter
                              ? () => _castChapterGlitch(true)
                              : null,
                          pages: () => pages,
                          currentPage: () => pages.isEmpty
                              ? 0
                              : pages[pageViewToActualIndex(_currentIndex ?? 0)
                                            .clamp(0, pages.length - 1)]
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
                              (ids) =>
                                  ids.contains(_readerController.getManga().id),
                            ),
                          ),
                        ),
                        isVisible: _isView,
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
                      ReaderBottomBar(
                        chapter: chapter,
                        isVisible: _isView,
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
                          if (!(readerMode?.isHorizontalContinuous ?? false)) {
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

                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (!mounted) return;
                              navigationService.jumpToPage(
                                index: targetIndex,
                                readerMode: ref.read(_currentReaderMode)!,
                              );
                            });
                          }
                        },
                        onSettingsPressed: () => ReaderSettingsModal.show(
                          mangaIdGlitch: chapter.mangaId, // GLITCH
                          summaryChapterGlitch: pages.isEmpty
                              ? chapter
                              : pages[pageViewToActualIndex(_currentIndex ?? 0)
                                        .clamp(0, pages.length - 1)]
                                    .chapter,
                          summaryPageGlitch: pages.isEmpty
                              ? 0
                              : pages[pageViewToActualIndex(_currentIndex ?? 0)
                                            .clamp(0, pages.length - 1)]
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
                            widgetRef.read(_currentReaderMode.notifier).state =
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
                        isReverseHorizontal: _isReverseHorizontal,
                        totalPages: _readerController.getCachedPageLength(
                          _chapterUrlModel.pageUrls,
                        ),
                        currentIndexLabel: currentIndexLabel,
                        backgroundColor: _backgroundColor,
                        autoScrollEnabled: _autoScrollPage,
                        onAutoScrollPressed: _showAutoScrollSheet,
                      ),
                      ReaderSliderPreviewOverlay(
                        sliderPreviewIndex: _sliderPreviewIndex,
                        isUiVisible: _isView,
                        pages: pages,
                        totalPages: _readerController.getCachedPageLength(
                          _chapterUrlModel.pageUrls,
                        ),
                        isReverseHorizontal: _isReverseHorizontal,
                        actualIndexOfChapterPage: actualIndexOfChapterPage,
                        currentIndexLabel: currentIndexLabel,
                      ),
                      RepaintBoundary(
                        child: PageIndicator(
                          isUiVisible: _isView,
                          currentPageListenable: _currentPageDisplayIndex,
                          totalPages: _readerController.getCachedPageLength(
                            _chapterUrlModel.pageUrls,
                          ),
                          formatCurrentIndex: currentIndexLabel,
                        ),
                      ),
                      Positioned(
                        top:
                            MediaQuery.paddingOf(context).top + ShioriSpace.s16,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: Center(
                            child: AnimatedOpacity(
                              opacity: _showModeHint && !_isView ? 1 : 0,
                              duration: ShioriMotion.of(
                                context,
                                ShioriMotion.standard,
                              ),
                              child: ShioriOverlayLabel(
                                getReaderModeName(readerMode, context),
                              ),
                            ),
                          ),
                        ),
                      ),
                      ReaderAutoScrollButton(
                        isContinuousMode: readerMode.isContinuous,
                        isUiVisible: _isView,
                        autoScrollPage: _autoScrollPage,
                        autoScroll: _autoScroll,
                        onToggle: () {
                          _autoScroll.value = !_autoScroll.value;
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ), // GLITCH
          ),
        )
        .castSurfaceGlitch(
          'manga/${identityHashCode(this)}/${chapter.id}',
        ); // GLITCH
  }

  ReaderRemoteProgressGlitch _remoteProgressGlitchOf() =>
      ReaderRemoteProgressGlitch(
        ref: ref,
        chapter: () => _readerController.chapter,
        currentPage: () => _currentPageDisplayIndex.value,
        jumpToPage: (page) {
          var index = actualIndexOfChapterPage(page);
          if (index == -1 || !mounted) return;
          if (isDoublePageActive) index = actualToPageViewIndex(index);
          _currentIndex = index;
          _currentPageViewIndex.value = index;
          navigationService.jumpToPage(
            index: index,
            readerMode: ref.read(_currentReaderMode)!,
          );
        },
        save: (page) => _readerController.setPageIndex(
          page,
          true,
          _chapterUrlModel.pageUrls,
        ),
        finish: () => _goBack(context),
      );
}
