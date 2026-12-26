// ignore_for_file: invalid_use_of_protected_member
part of '../../../modules/novel/novel_reader_view.dart';

extension _NovelReaderViewGlitch on _NovelWebViewState {
  void _disposeGlitch() {
    _saveNovelProgressGlitch(disposing: true);
    _menuVisible.dispose();
    _sequenceGlitch.dispose();
    _remoteProgress.dispose();
    _sequenceSubscriptionGlitch?.close();
    DuoReaderTurnGlitch.detach(this);
    WidgetsBinding.instance.removeObserver(this);
    closeSession();
    scrollController.removeListener(onScroll);
    scrollController.dispose();
    rebuildDetail.close();
    disposeAutoScroll();
    _autoScroll.removeListener(onAutoScrollChanged);
    _autoScroll.value = false;
    _autoScroll.dispose();
    _autoScrollPage.dispose();
    _keyboardFocusNode.dispose();
    disposePaginationAndTts();
    if (novelTtsStartGlitch == _sequenceGlitch.ttsStart) {
      novelTtsStartGlitch = null;
    }
  }

  void _didChangeAppLifecycleStateGlitch(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      resumeSession();
      _sequenceGlitch.ttsForeground();
      // Reading aloud keeps its own place.
      if (NovelTtsService.instance.state == TtsState.stopped) {
        unawaited(_remoteProgress.resumed());
      }
      return;
    }
    if (!sessionSuspended) _saveNovelProgressGlitch();
    suspendSession();
    if (state == AppLifecycleState.inactive &&
        ref.read(volumeKeysPagingStateProvider)) {
      NovelTtsService.instance.keepBackgroundSessionGlitch();
    }
  }

  void _initStateGlitch() {
    DuoReaderTurnGlitch.attach(
      this,
      (forward) => turnPage(forward: forward),
      _isViewFunction,
    );
    _sequenceSubscriptionGlitch = ref.listenManual(
      novelReaderControllerProvider(chapter: chapter),
      (_, _) {},
    ); // GLITCH
    readerController = ref.read(
      novelReaderControllerProvider(chapter: chapter).notifier,
    );
    chapter = readerController.chapter; // GLITCH
    _novelInitialProgressGlitch = chapter.lastPageRead;
    readerController.setHistoryUpdate(); // GLITCH
    WidgetsBinding.instance.addObserver(this);
    openSession();
    _autoScroll.addListener(onAutoScrollChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      scrollController.addListener(onScroll);
      final initFontSize = ref.read(novelFontSizeStateProvider);
      setState(() {
        fontSize = initFontSize;
      });
      if (_autoScroll.value && _isContinuousMode()) {
        startAutoScroll();
      }
    });
    if (!isDesktop && ref.read(fullScreenReaderStateProvider)) {
      hideSystemBarsGlitch(SystemBarsSurfaceGlitch.novel); // GLITCH
    }
    initTtsSubscriptions();
    novelTtsStartGlitch = _sequenceGlitch.ttsStart;
    novelTtsCompletedGlitch = _sequenceGlitch.ttsCompleted;
    novelTtsCancelGlitch = _sequenceGlitch.cancelTts;
  }

  Widget _novelScaffoldGlitch(BuildContext context, Widget body) =>
      NovelReaderInsetGlitch(child: scaffoldWith(context, body));

  Widget _buildGlitch(BuildContext context) {
    listenSession();
    final backgroundColor = ref.watch(backgroundColorStateProvider);
    final showProgress = ref.watch(novelShowScrollPercentageStateProvider);
    final doublePageAuto = ref.watch(doublePageAutoStateProvider);
    final orientation = MediaQuery.orientationOf(context);
    final effectivePageMode = doublePageAuto
        ? (orientation == Orientation.landscape
              ? PageMode.doublePage
              : PageMode.onePage)
        : _pageMode;

    if (lastReaderMode != _readerMode && !_readerMode.isContinuous) {
      _autoScroll.value = false;
      stopAutoScroll();
    }
    lastReaderMode = _readerMode;

    return ReaderChapterTurnGlitch(
      turn: _goToChapter,
      select: (target) => _sequenceGlitch.go(
        target,
        progress: target.id == chapter.id
            ? offset
            : double.tryParse(
                    chapterRepository.getById(target.id!).lastPageRead ?? '',
                  ) ??
                  0,
      ),
      child: _withNovelProgressGlitch(
        ReaderKeyboardHandler(
          // GLITCH
          onEscape: () => _goBack(context),
          onFullScreen: () => _setFullScreen(),
          onNextChapter: () => _goToChapter(true),
          onPreviousChapter: () => _goToChapter(false),
          onNextPage: () => _onBtnTapped(100),
          onPreviousPage: () => _onBtnTapped(-100),
          onToggleUI: _isViewFunction,
          onShowShortcuts: () => showReaderShortcuts(
            context,
            zoom: false,
            bindings: ref.read(keyBindingsStateProvider),
          ),
          bindings: ref.watch(keyBindingsStateProvider),
        ).wrapWithKeyboardListener(
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is ScrollStartNotification) {
                if (notification.dragDetails != null) {
                  isUserDragging = true;
                  _sequenceGlitch.cancelNavigation();
                }
              } else if (notification is ScrollEndNotification) {
                isUserDragging = false;
                _sequenceGlitch.settled();
              }
              if (notification is UserScrollNotification) {
                if (notification.direction == ScrollDirection.idle) {
                  if (_isView) {
                    _isViewFunction();
                  }
                }
              }
              return true;
            },
            child: ReaderVolumeKeysGlitch(
              // GLITCH
              scroll: _readerMode.isContinuous ? scrollController : null,
              onPage: (forward) => _onBtnTapped(forward ? 100 : -100),
              child: _novelScrollTapGlitch.wrap(
                // GLITCH
                continuous: _readerMode.isContinuous,
                controller: scrollController,
                child: NovelReaderSurfaceGlitch(
                  // GLITCH
                  child: NovelReaderSafeAreaGlitch(
                    // GLITCH
                    top: !DuoGlitch.current, // GLITCH
                    bottom: !duoFoldedGlitch(
                      MediaQuery.sizeOf(context),
                    ), // GLITCH
                    right: readerPageRightSafeGlitch(context), // GLITCH
                    child:
                        (_sequenceGlitch.ready
                                ? AsyncData(
                                    _sequenceGlitch
                                        .entries[chapter.id]!
                                        .content!,
                                  )
                                : widget.result)
                            .when(
                              data: (initialData) {
                                final data =
                                    _sequenceGlitch
                                        .entries[chapter.id]
                                        ?.content ??
                                    initialData;
                                return Stack(
                                  children: [
                                    Builder(
                                      builder: (context) {
                                        epubBook = data.$2;
                                        currentHtmlContent = data.$1;
                                        chapterMinutes ??= readingMinutes(
                                          data.$1,
                                        ); // GLITCH

                                        final padding = ref.watch(
                                          novelReaderPaddingStateProvider,
                                        );
                                        final lineHeight = ref.watch(
                                          novelReaderLineHeightStateProvider,
                                        );
                                        final textAlign = ref.watch(
                                          novelTextAlignStateProvider,
                                        );
                                        final removeExtraSpacing = ref.watch(
                                          novelRemoveExtraParagraphSpacingStateProvider,
                                        );
                                        final paragraphSpacing = ref
                                            .watch(novelDefaultsGlitchProvider)
                                            .paragraphSpacing;
                                        final customBackgroundColor = ref.watch(
                                          novelReaderThemeStateProvider,
                                        );
                                        final customTextColor = ref.watch(
                                          novelReaderTextColorStateProvider,
                                        );
                                        final fontFamily =
                                            resolveNovelFontFamily(
                                              ref.watch(
                                                novelFontFamilyStateProvider,
                                              ),
                                            ) ??
                                            CustomFontsGlitch.familyFor(
                                              ref.watch(
                                                novelFontFamilyStateProvider,
                                              ),
                                            ) ??
                                            ref.watch(
                                              appFontFamilyProvider.select(
                                                (t) => t.$2,
                                              ),
                                            );

                                        return Consumer(
                                          builder: (context, ref, _) {
                                            final fontSize = ref.watch(
                                              novelFontSizeStateProvider,
                                            );
                                            final parsedTextColor =
                                                parseNovelColor(
                                                  customTextColor,
                                                  fallback: Colors.white,
                                                );
                                            final parsedBackgroundColor =
                                                parseNovelColor(
                                                  customBackgroundColor,
                                                  // shiori: the book's own styles, set against whatever page colour the reader chose
                                                  fallback: const Color(
                                                    0xFF292832,
                                                  ),
                                                );
                                            final textAlignEnum =
                                                getNovelTextAlign(textAlign);

                                            return _sequenceGlitch.view(
                                              layoutRevision: (
                                                fontSize,
                                                lineHeight,
                                                padding,
                                                fontFamily,
                                                removeExtraSpacing,
                                                paragraphSpacing,
                                                textAlignEnum,
                                              ),
                                              paged: !_readerMode.isContinuous,
                                              spread:
                                                  effectivePageMode ==
                                                  PageMode.doublePage,
                                              sheet: (item, child) =>
                                                  NovelReaderInsetGlitch(
                                                    child: _menuGlitch(
                                                      (
                                                        menu,
                                                      ) => NovelReaderBodyGlitch(
                                                        isUiVisible: menu,
                                                        progress: showProgress
                                                            ? _novelProgressBannerGlitch(
                                                                effectivePageMode,
                                                                item,
                                                              )
                                                            : null,
                                                        child: child,
                                                      ),
                                                    ),
                                                  ),
                                              curl: pageCurlOnGlitch(
                                                context,
                                                ref,
                                                _readerMode.isVertical
                                                    ? Axis.vertical
                                                    : Axis.horizontal,
                                                false,
                                              ),
                                              builder:
                                                  (
                                                    sourceChapter,
                                                    book,
                                                    html,
                                                    measure,
                                                  ) => _buildNovelHtmlWidget(
                                                    context: context,
                                                    htmlData: html,
                                                    fontFamily: fontFamily,
                                                    fontSize: fontSize,
                                                    lineHeight: lineHeight,
                                                    padding: padding,
                                                    textAlign: textAlignEnum,
                                                    removeExtraSpacing:
                                                        removeExtraSpacing,
                                                    textColor: parsedTextColor,
                                                    backgroundColor:
                                                        parsedBackgroundColor,
                                                    showTts:
                                                        sourceChapter.id ==
                                                            chapter.id &&
                                                        showTts,
                                                    measureOnlyGlitch: measure,
                                                    measureBookGlitch: book,
                                                    sequenceChapterGlitch:
                                                        sourceChapter,
                                                    scrollFragmentGlitch:
                                                        _readerMode
                                                            .isContinuous,
                                                  ),
                                            );
                                          },
                                        );
                                      },
                                    ),
                                    Positioned.fill(
                                      child: NovelReaderInsetGlitch(
                                        child: Stack(
                                          children: [
                                            ReaderInteractiveHitTestBlocker(
                                              child: NovelTapZonesGlitch(
                                                // GLITCH
                                                isRTL:
                                                    _readerMode.isRTL, // GLITCH
                                                usePageTapZones: ref.watch(
                                                  novelTapToScrollStateProvider,
                                                ),
                                                isContinuousMode:
                                                    _readerMode.isContinuous,
                                                onPageStep:
                                                    _novelReaderTapGlitch,
                                                onToggleUi: () =>
                                                    _novelReaderTapGlitch(),
                                              ),
                                            ),

                                            _menuGlitch((_) => _appBar()),
                                            _menuGlitch(
                                              (_) => _bottomBar(
                                                backgroundColor,
                                                effectivePageMode,
                                              ),
                                            ),
                                            _menuGlitch(
                                              (menu) => ReaderAutoScrollButton(
                                                isContinuousMode:
                                                    _readerMode.isContinuous,
                                                isUiVisible: menu,
                                                autoScrollPage: _autoScrollPage,
                                                autoScroll: _autoScroll,
                                                onToggle: () {
                                                  _autoScroll.value =
                                                      !_autoScroll.value;
                                                },
                                              ),
                                            ),
                                            if (ttsSupported &&
                                                showTts &&
                                                currentHtmlContent != null)
                                              _menuGlitch(
                                                (menu) => Positioned(
                                                  bottom: menu
                                                      ? ReaderBottomPanel.heightAbove(
                                                          context,
                                                        )
                                                      : 0,
                                                  left: 0,
                                                  right: 0,
                                                  child: TtsPlayerBar(
                                                    htmlContent:
                                                        currentHtmlContent!,
                                                    onClose: () {
                                                      if (mounted) {
                                                        setState(
                                                          () => showTts = false,
                                                        );
                                                      }
                                                    },
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                              loading: () => _novelScaffoldGlitch(
                                context,
                                const ShioriLoading(),
                              ),
                              error: (err, stack) {
                                if (widget.result.isRefreshing ||
                                    widget.result.isReloading) {
                                  return _novelScaffoldGlitch(
                                    context,
                                    const ShioriLoading(),
                                  );
                                }
                                return _novelScaffoldGlitch(
                                  context,
                                  ErrorState(
                                    detail: err.toString(),
                                    onRetry: () => ref.invalidate(
                                      novelChapterContentProviderGlitch(
                                        widget.chapter.id!,
                                      ), // GLITCH
                                    ),
                                  ),
                                );
                              },
                            ),
                  ),
                ),
              ), // GLITCH
            ), // GLITCH
          ),
          focusNode: _keyboardFocusNode,
        ),
      ),
    ); // GLITCH
  }

  void _onBtnTappedGlitch(double value) {
    if (!_readerMode.isContinuous) {
      _sequenceGlitch.turn(value > 0);
      return;
    }
    if (scrollController.hasClients) {
      final currentOffset = scrollController.offset;
      final maxScroll = scrollController.position.maxScrollExtent;

      final newOffset = currentOffset + value;
      scrollController.animateTo(
        min(newOffset, maxScroll),
        duration: ShioriMotion.of(context, ShioriMotion.fast),
        curve: Curves.linear,
      );
    }
  }

  Widget _menuGlitch(Widget Function(bool menu) build) =>
      ValueListenableBuilder(
        valueListenable: _menuVisible,
        builder: (context, menu, _) => build(menu),
      );

  void _isViewFunctionGlitch() {
    final fullScreenReader = ref.read(fullScreenReaderStateProvider);
    if (mounted) _menuVisible.value = !_isView;
    // GLITCH
    updateNovelMenuSystemUiGlitch(
      fullScreenReader: fullScreenReader,
      menuVisible: _isView,
    );
  }
}
