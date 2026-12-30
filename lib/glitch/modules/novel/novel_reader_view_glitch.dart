// ignore_for_file: invalid_use_of_protected_member
part of '../../../modules/novel/novel_reader_view.dart';

extension _NovelReaderViewGlitch on _NovelWebViewState {
  Widget _novelScaffoldGlitch(BuildContext context, Widget body) =>
      NovelReaderInsetGlitch(child: scaffoldWith(context, body));

  Widget _readerSurfaceGlitch(
    BuildContext context,
    PageMode effectivePageMode,
    BackgroundColor backgroundColor,
    bool showProgress,
  ) {
    return ReaderChapterTurnGlitch(
      turn: _goToChapter,
      select: (target) => _sequence.go(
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
                  _sequence.cancelNavigation();
                }
              } else if (notification is ScrollEndNotification) {
                isUserDragging = false;
                _sequence.settled();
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
                        (_sequence.ready
                                ? AsyncData(
                                    _sequence.entries[chapter.id]!.content!,
                                  )
                                : widget.result)
                            .when(
                              data: (initialData) {
                                final data =
                                    _sequence.entries[chapter.id]?.content ??
                                    initialData;
                                return Stack(
                                  children: [
                                    Consumer(
                                      builder: (context, ref, _) {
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
                                        final (paragraphSpacing, _) = ref.watch(
                                          novelDefaultsGlitchProvider.select(
                                            (settings) => (
                                              settings.paragraphSpacing,
                                              settings.skipChapterPage,
                                            ),
                                          ),
                                        );
                                        final customBackgroundColor = ref.watch(
                                          novelReaderThemeStateProvider,
                                        );
                                        final customTextColor = ref.watch(
                                          novelReaderTextColorStateProvider,
                                        );
                                        final fontKey = ref.watch(
                                          novelFontFamilyStateProvider,
                                        );
                                        final fontFamily =
                                            resolveNovelFontFamily(fontKey) ??
                                            CustomFontsGlitch.familyFor(
                                              fontKey,
                                            ) ??
                                            ref.watch(
                                              appFontFamilyProvider.select(
                                                (t) => t.$2,
                                              ),
                                            );
                                        final fontSize = ref.watch(
                                          novelFontSizeStateProvider,
                                        );
                                        final parsedTextColor = parseNovelColor(
                                          customTextColor,
                                          fallback: Colors.white,
                                        );
                                        final parsedBackgroundColor =
                                            parseNovelColor(
                                              customBackgroundColor,
                                              // shiori: the book's own styles, set against whatever page colour the reader chose
                                              fallback: const Color(0xFF292832),
                                            );
                                        final textAlignEnum = getNovelTextAlign(
                                          textAlign,
                                        );

                                        return _sequence.view(
                                          layoutRevision: (
                                            fontSize,
                                            lineHeight,
                                            padding,
                                            fontFamily,
                                            paragraphSpacing,
                                            textAlignEnum,
                                          ),
                                          paged: !_readerMode.isContinuous,
                                          spread:
                                              effectivePageMode ==
                                              PageMode.doublePage,
                                          sheet: (item, child) =>
                                              NovelReaderInsetGlitch(
                                                child: _menu(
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
                                            _readerMode,
                                            novel: true,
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
                                                paragraphSpacing:
                                                    paragraphSpacing,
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
                                                    _readerMode.isContinuous,
                                              ),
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

                                            _menu((_) => _appBar()),
                                            _menu(
                                              (_) => _bottomBar(
                                                backgroundColor,
                                                effectivePageMode,
                                              ),
                                            ),
                                            _menu(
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
                                              _menu(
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
      _sequence.turn(value > 0);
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
