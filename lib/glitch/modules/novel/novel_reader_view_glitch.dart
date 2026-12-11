// ignore_for_file: invalid_use_of_protected_member
part of '../../../modules/novel/novel_reader_view.dart';

extension _NovelReaderViewGlitch on _NovelWebViewState {
  void _disposeGlitch() {
    _saveNovelProgressGlitch();
    _sequenceGlitch.dispose();
    _sequenceSubscriptionGlitch?.close();
    DuoReaderTurnGlitch.detach(this);
    _readingStopwatch.stop();
    WidgetsBinding.instance.removeObserver(this);
    final lastReaderGlitch =
        --_NovelWebViewState._mountedReadersGlitch == 0; // GLITCH
    if (lastReaderGlitch) {
      // GLITCH
      VolumeKeys.disable();
      releaseReaderOrientation();
      applyReaderScreenBrightness(-1);
    }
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
    if (lastReaderGlitch) {
      // GLITCH
      if (isDesktop) {
        setFullScreen(value: false);
      } else {
        restoreSystemUI();
      }
      WakelockPlus.disable();
    }
    final discordReaderSession = _discordReaderSession;
    if (discordReaderSession != null) {
      unawaited(discordRpc?.endReaderSession(discordReaderSession));
    }
  }

  void _didChangeAppLifecycleStateGlitch(AppLifecycleState state) {
    final keepOn = ref.read(keepScreenOnReaderStateProvider);
    if (state == AppLifecycleState.inactive || // GLITCH
        state == AppLifecycleState.hidden || // GLITCH
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _readingStopwatch.stop();
      if (!_novelSuspendedGlitch) _saveNovelProgressGlitch(); // GLITCH
      _novelSuspendedGlitch = true; // GLITCH
      if (keepOn) {
        WakelockPlus.disable();
      }
      VolumeKeys.disable();
      applyReaderScreenBrightness(-1);
    } else if (state == AppLifecycleState.resumed) {
      _novelSuspendedGlitch = false; // GLITCH
      _readingStopwatch.start();
      if (keepOn) {
        WakelockPlus.enable();
      }
      _setVolumeKeys(ref.read(volumeKeysPagingStateProvider));
      applyReaderScreenBrightness(
        ref.read(readerScreenBrightnessStateProvider),
      );
    }
  }

  void _initStateGlitch() {
    DuoReaderTurnGlitch.attach(
      this,
      (forward) => _onBtnTapped(forward ? 100 : -100),
      _isViewFunction,
    );
    _NovelWebViewState._mountedReadersGlitch++; // GLITCH
    _sequenceSubscriptionGlitch = ref.listenManual(
      novelReaderControllerProvider(chapter: chapter),
      (_, _) {},
    ); // GLITCH
    readerController = ref.read(
      novelReaderControllerProvider(chapter: chapter).notifier,
    );
    chapter = readerController.chapter; // GLITCH
    _novelInitialProgressGlitch = NovelChapterBoundaryGlitch.initialProgress(
      chapter,
    ); // GLITCH
    readerController.setHistoryUpdate(); // GLITCH
    WidgetsBinding.instance.addObserver(this);
    _readingStopwatch.start();
    _autoScroll.addListener(onAutoScrollChanged);
    _initWakelock();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _setVolumeKeys(ref.read(volumeKeysPagingStateProvider));
        applyReaderOrientation(ref.read(readerOrientationStateProvider));
        applyReaderScreenBrightness(
          ref.read(readerScreenBrightnessStateProvider),
        );
      }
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
    _discordReaderSession = discordRpc?.beginReaderSession();
    discordRpc?.showChapterDetails(ref, chapter);

    initTtsSubscriptions();
    novelTtsStartGlitch = _sequenceGlitch.ttsStart;
    novelTtsCompletedGlitch = _sequenceGlitch.ttsCompleted;
    novelTtsCancelGlitch = _sequenceGlitch.cancelTts;
  }

  Widget _buildGlitch(BuildContext context) {
    ref.listen<bool>(volumeKeysPagingStateProvider, (_, on) {
      _setVolumeKeys(on);
    });
    ref.listen<int>(readerOrientationStateProvider, (_, value) {
      applyReaderOrientation(value);
    });
    ref.listen<int>(readerScreenBrightnessStateProvider, (_, value) {
      applyReaderScreenBrightness(value);
    });
    ref.listen(keepScreenOnReaderStateProvider, (_, next) {
      if (next) {
        WakelockPlus.enable();
      } else {
        WakelockPlus.disable();
      }
    });
    final backgroundColor = ref.watch(backgroundColorStateProvider);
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
    lastEffectivePageMode = effectivePageMode;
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
                                    NovelReaderBodyGlitch(
                                      // GLITCH
                                      isUiVisible: _isView,
                                      progress:
                                          ref.watch(
                                            novelShowScrollPercentageStateProvider,
                                          )
                                          ? _novelProgressBannerGlitch(
                                              effectivePageMode,
                                            )
                                          : null,
                                      child: Builder(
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
                                              .watch(
                                                novelDefaultsGlitchProvider,
                                              )
                                              .paragraphSpacing;
                                          final customBackgroundColor = ref
                                              .watch(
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
                                              return ValueListenableBuilder<
                                                ({
                                                  int paragraph,
                                                  int wordStart,
                                                  int wordEnd,
                                                })
                                              >(
                                                valueListenable: ttsProgress,
                                                builder: (context, tts, _) {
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
                                                      getNovelTextAlign(
                                                        textAlign,
                                                      );

                                                  return _sequenceGlitch.build(
                                                    layoutRevision: (
                                                      fontSize,
                                                      lineHeight,
                                                      padding,
                                                      fontFamily,
                                                      removeExtraSpacing,
                                                      paragraphSpacing,
                                                      textAlignEnum,
                                                      parsedTextColor,
                                                      parsedBackgroundColor,
                                                    ),
                                                    paged: !_readerMode
                                                        .isContinuous,
                                                    spread:
                                                        effectivePageMode ==
                                                        PageMode.doublePage,
                                                    builder:
                                                        (
                                                          sourceChapter,
                                                          book,
                                                          html,
                                                          measure,
                                                        ) => _buildNovelHtmlWidget(
                                                          context: context,
                                                          htmlData: html,
                                                          fontFamily:
                                                              fontFamily,
                                                          fontSize: fontSize,
                                                          lineHeight:
                                                              lineHeight,
                                                          padding: padding,
                                                          textAlign:
                                                              textAlignEnum,
                                                          removeExtraSpacing:
                                                              removeExtraSpacing,
                                                          textColor:
                                                              parsedTextColor,
                                                          backgroundColor:
                                                              parsedBackgroundColor,
                                                          showTts:
                                                              sourceChapter
                                                                      .id ==
                                                                  chapter.id &&
                                                              showTts,
                                                          tts: tts,
                                                          measureOnlyGlitch:
                                                              measure,
                                                          measureBookGlitch:
                                                              book,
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
                                          );
                                        },
                                      ),
                                    ),
                                    IgnorePointer(
                                      ignoring: _sequenceGlitch.boundaryVisible,
                                      child: NovelTapZonesGlitch(
                                        // GLITCH
                                        isRTL: _readerMode.isRTL, // GLITCH
                                        usePageTapZones: ref.watch(
                                          novelTapToScrollStateProvider,
                                        ),
                                        isContinuousMode:
                                            _readerMode.isContinuous,
                                        onPageStep: _novelReaderTapGlitch,
                                        onToggleUi: () =>
                                            _novelReaderTapGlitch(),
                                      ),
                                    ),

                                    _appBar(),
                                    _bottomBar(
                                      backgroundColor,
                                      effectivePageMode,
                                    ),
                                    ReaderAutoScrollButton(
                                      isContinuousMode:
                                          _readerMode.isContinuous,
                                      isUiVisible: _isView,
                                      autoScrollPage: _autoScrollPage,
                                      autoScroll: _autoScroll,
                                      onToggle: () {
                                        _autoScroll.value = !_autoScroll.value;
                                      },
                                    ),
                                    if (ttsSupported &&
                                        showTts &&
                                        currentHtmlContent != null)
                                      Positioned(
                                        bottom: _isView
                                            ? novelBottomBarHeightAbove(context)
                                            : 0,
                                        left: 0,
                                        right: 0,
                                        child: TtsPlayerBar(
                                          htmlContent: currentHtmlContent!,
                                          onClose: () {
                                            if (mounted) {
                                              setState(() => showTts = false);
                                            }
                                          },
                                        ),
                                      ),
                                  ],
                                );
                              },
                              loading: () =>
                                  scaffoldWith(context, const ShioriLoading()),
                              error: (err, stack) {
                                if (widget.result.isRefreshing ||
                                    widget.result.isReloading) {
                                  return scaffoldWith(
                                    context,
                                    const ShioriLoading(),
                                  );
                                }
                                novelChapterReadyGlitch(
                                  context,
                                  chapter.id!,
                                ); // GLITCH
                                return scaffoldWith(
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
      if (spreadController.hasClients) {
        turnNovelPageGlitch(
          // GLITCH
          spreadController,
          forward: value > 0,
          mode: _readerMode,
          duration: ShioriMotion.standard,
          curve: Curves.easeOut,
        );
      }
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
    if (mounted) {
      setState(() {
        _isView = !_isView;
      });
    }
    // GLITCH
    updateNovelMenuSystemUiGlitch(
      fullScreenReader: fullScreenReader,
      menuVisible: _isView,
    );
  }
}
