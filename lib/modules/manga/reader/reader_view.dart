import 'package:mangayomi/glitch/providers/page_curl_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/manga/reader/spread_status_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/manga/reader/unfolded_margin_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/manga/reader/reader_background_glitch.dart'; // GLITCH
import 'package:mangayomi/utils/extensions/manga_extensions.dart'; // GLITCH
import "package:mangayomi/glitch/modules/reader_common/reader_chapter_turn_glitch.dart"; // GLITCH
import 'package:mangayomi/glitch/providers/always_show_bars_glitch.dart'; // GLITCH
import 'package:mangayomi/utils/extensions/others.dart'; // GLITCH
import 'package:mangayomi/modules/widgets/custom_extended_image_provider.dart'; // GLITCH
import 'package:mangayomi/glitch/utils/duo_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/reader_common/widgets/reader_app_bar_glitch.dart'; // GLITCH
import 'package:mangayomi/modules/reader_common/engine/reader_remote_progress.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_interaction_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/reader_keys_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/widgets/cast_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/cast/controller_glitch.dart'; // GLITCH
import 'package:mangayomi/modules/manga/reader/u_chap_data_preload.dart'; // GLITCH
import 'package:mangayomi/modules/manga/reader/image_view_webtoon.dart';
import 'package:mangayomi/modules/manga/reader/utils/webtoon_scroll_physics.dart';
import 'package:mangayomi/modules/manga/reader/reader_pages.dart'; // GLITCH
import 'dart:async';
import 'package:mangayomi/glitch/providers/skip_chapter_page_glitch.dart';
import 'package:mangayomi/modules/manga/reader/widgets/chapter_transition_page.dart';
import 'package:mangayomi/modules/manga/reader/widgets/double_page_view.dart';
import 'package:mangayomi/modules/manga/reader/widgets/image_actions_dialog.dart';
import 'package:mangayomi/modules/reader_common/engine/reader_page_controller.dart';
import 'package:mangayomi/modules/reader_common/engine/reader_sequence.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_interactive_region.dart';
import 'dart:math';

import 'package:mangayomi/modules/reader_common/missing_chapters_warning.dart';
import 'package:mangayomi/modules/reader_common/key_bindings.dart';
import 'package:mangayomi/services/download_manager/delete_after_reading.dart';
import 'package:mangayomi/glitch/modules/more/download_queue/download_ahead_glitch.dart'; // GLITCH
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/subsampling_scale_image_view.dart'
    as ssiv;
import 'package:mangayomi/modules/more/settings/reader/reader_screen.dart'
    show getReaderModeName;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/reader/mixins/reader_double_page_mixin.dart';
import 'package:mangayomi/modules/reader_common/mixins/reader_gestures.dart';
import 'package:mangayomi/modules/manga/reader/mixins/reader_input_and_mode_mixin.dart';
import 'package:mangayomi/modules/manga/reader/services/page_navigation_service.dart';
import 'package:mangayomi/modules/manga/reader/mixins/reader_memory_management.dart';
import 'package:mangayomi/modules/manga/reader/mixins/reader_prefetch_mixin.dart';
import 'package:mangayomi/modules/manga/reader/mixins/reader_zoom_control.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_app_bar.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_auto_scroll_sheet.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_bottom_bar.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_overlays.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_page_content.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_settings_modal.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_slider_preview_overlay.dart';
import 'package:mangayomi/modules/reader_common/widgets/auto_scroll_button.dart';
import 'package:mangayomi/modules/manga/reader/widgets/page_indicator.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/riverpod.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/modules/reader_common/widgets/chapter_bar_title.dart';
import 'package:mangayomi/modules/manga/reader/utils/reader_page_index_math.dart';
import 'package:mangayomi/modules/manga/reader/providers/reader_controller_provider.dart';
import 'package:mangayomi/modules/manga/reader/providers/manga_reader_provider.dart';
import 'package:mangayomi/modules/widgets/progress_center.dart';
import 'package:mangayomi/services/reader/decoded_image_budget.dart';
import 'package:mangayomi/utils/system_ui.dart';
import 'package:window_manager/window_manager.dart';
import 'package:mangayomi/modules/reader_common/mixins/reader_auto_scroll.dart';
import 'package:mangayomi/modules/reader_common/mixins/reader_session.dart';
part '../../../glitch/modules/manga/reader/reader_view_glitch.dart'; // GLITCH
part 'manga_sequence.dart';

class MangaReaderView extends ConsumerWidget {
  final int chapterId;
  const MangaReaderView({super.key, required this.chapterId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = l10nLocalizations(context)!;
    final chapterData = ref.watch(mangaReaderProvider(chapterId));
    // The chapter as stored, for the bar and the way to the web while its
    // pages are not there yet.
    final stored = chapterRepository.findByIdSync(chapterId);
    Future<void> retry() async {
      final chapter = await chapterRepository.findById(chapterId);
      if (chapter != null) {
        await ChapterCache().remove(chapter);
        ref.invalidate(getChapterPagesProvider(chapter: chapter));
      }
      ref.invalidate(mangaReaderProvider(chapterId));
    }

    // The source's own page for the chapter, where a reader can see why it
    // gives nothing; local archives have none.
    final webView =
        stored == null || (stored.manga.value?.isLocalArchive ?? true)
        ? null
        : buildWebViewData(stored);
    void openWebView() => context.push("/mangawebview", extra: webView);

    if (chapterData.isRefreshing || chapterData.isReloading) {
      return scaffoldWith(context, ref, stored, const ProgressCenter());
    }
    return chapterData.when(
      loading: () => scaffoldWith(context, ref, stored, const ProgressCenter()),
      error: (error, _) {
        if (chapterData.isRefreshing || chapterData.isReloading) {
          return scaffoldWith(context, ref, stored, const ProgressCenter());
        }
        return scaffoldWith(
          context,
          ref,
          stored,
          ErrorState(
            detail: error.toString(),
            onRetry: retry,
            secondaryLabel: webView == null ? null : l10n.webview,
            secondaryIcon: Symbols.public_rounded,
            onSecondary: webView == null ? null : openWebView,
          ),
        );
      },
      data: (data) {
        final chapter = data.chapter;
        final model = data.pages;

        if (model.pageUrls.isEmpty &&
            !(chapter.manga.value?.isLocalArchive ?? false)) {
          // No pages is a failure like another: say so, and offer to try
          // again or to look at the source's page.
          return scaffoldWith(
            context,
            ref,
            chapter,
            ErrorState(
              message: l10n.error_no_pages_available,
              onRetry: retry,
              secondaryLabel: webView == null ? null : l10n.webview,
              secondaryIcon: Symbols.public_rounded,
              onSecondary: webView == null ? null : openWebView,
            ),
            restoreUi: true,
          );
        }

        return MangaChapterPageGallery(
          chapter: chapter,
          chapterUrlModel: model,
        );
      },
    );
  }

  /// The loading, failure and no-page states, under a bar that says which
  /// chapter is being opened, as the reader's own top bar does.
  Widget scaffoldWith(
    BuildContext context,
    WidgetRef ref,
    Chapter? chapter,
    Widget body, {
    bool restoreUi = false,
  }) {
    return Scaffold(
      backgroundColor: readerBackgroundColorGlitch(context, ref.watch(backgroundColorStateProvider)), // GLITCH
      appBar: AppBar(
        titleSpacing: 0,
        centerTitle: false,
        title: ChapterBarTitle(chapter: chapter),
        // scaffoldWith is only the loading / error / no-pages states, whose
        // bodies have nothing focusable. Without this the d-pad has no starting
        // point on TV and cannot even reach the back button. IconButton, not
        // BackButton, because only IconButton takes autofocus.
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          autofocus: isTv,
          icon: const BackButtonIcon(),
          onPressed: () {
            if (restoreUi) {
              restoreSystemUI();
            }
            Navigator.of(context).pop();
          },
        ),
      ),
      body: ReaderBackgroundGlitch(child: body), // GLITCH
    );
  }
}

class MangaChapterPageGallery extends ConsumerStatefulWidget {
  const MangaChapterPageGallery({
    super.key,
    required this.chapter,
    required this.chapterUrlModel,
  });
  final GetChapterPagesModel chapterUrlModel;

  final Chapter chapter;

  @override
  ConsumerState createState() {
    return _MangaChapterPageGalleryState();
  }
}

class _MangaChapterPageGalleryState
    extends ConsumerState<MangaChapterPageGallery>
    with
        TickerProviderStateMixin,
        WidgetsBindingObserver,
        ReaderMemoryManagement,
        ReaderDoublePageMixin,
        ReaderPrefetchMixin,
        ReaderZoomControl,
        PageNavigationMixin,
        ReaderInputAndModeMixin,
        ReaderAutoScroll,
        ReaderSession {
  @override
  ValueNotifier<bool> get autoScrollEnabled => _autoScroll;
  @override
  ValueNotifier<double> get autoScrollSpeed => _pageOffset;
  @override
  ScrollController get autoScrollController => _continuousScrollController;
  @override
  bool get canAutoScroll => isContinuousMode();

  @override
  Chapter get activeChapterForDoublePage => chapter;
  @override
  ReaderController get activeReaderControllerForDoublePage => _readerController;
  @override
  GetChapterPagesModel get activeChapterUrlModelForDoublePage =>
      _chapterUrlModel;
  @override
  ReaderMode get cachedReaderMode => _cachedReaderMode;
  @override
  ReaderMode? get activeReaderMode => ref.read(_currentReaderMode);
  @override
  PageMode get configuredPageMode => _pageMode;
  @override
  Orientation? get lastKnownOrientation => _lastOrientation;
  @override
  int? get currentDoublePageViewIndex => _currentIndex;
  @override
  int get currentDoublePageDisplayIndex => _currentPageDisplayIndex.value;

  @override
  ScrollController get inputContinuousScrollController =>
      _continuousScrollController;
  @override
  int? get currentPrefetchPageViewIndex => _currentIndex;

  @override
  void onPagesInsertedBeforeCurrent(int count) => _sequence.relist();

  @override
  UChapDataPreload? get currentZoomPage =>
      pages.elementAtOrNull(pageViewToActualIndex(_currentIndex ?? 0));
  @override
  void handlePageNavigationFromZoom({required bool forward}) =>
      handlePageNavigation(forward: forward);

  late ReaderController _readerController = ref.read(
    readerControllerProvider(chapter: chapter).notifier,
  );
  late final CastControllerGlitch _castControllerGlitch; // GLITCH

  // Fullscreen is kept when navigating between chapters via pushReplacement:
  // the old widget's dispose runs after the new widget is created, which
  // would clobber the new reader's fullscreen state. See
  // [ReaderChapterNavigation].

  @override
  void dispose() {
    // GLITCH
    DuoReaderTurnGlitch.detach(this);
    _remoteProgressGlitch.dispose();
    ++_prefetchSessionIdGlitch;
    _upscalePrefetchGlitch.dispose();
    _translatePrefetchGlitch.dispose();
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
    _hintTimer?.cancel();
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
    _rebuildDetail.close();
    super.dispose();
  }

  @override
  void didHaveMemoryPressure() {
    DecodedImageBudget.instance.clear();
    ssiv.ffiImageDecoder.release();
    super.didHaveMemoryPressure();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) { // GLITCH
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

  /// Persists the page at [actualIndex] as this chapter's reading position.
  /// Bounds-checked: it runs from dispose, where a throw would skip the rest
  /// of the cleanup (wakelock, super.dispose).
  void _saveCurrentPage(int actualIndex) {
    if (actualIndex < 0 || actualIndex >= pages.length) return;
    final index = pages[actualIndex].index;
    if (index != null) {
      _readerController.setPageIndex(index, true, _chapterUrlModel.pageUrls);
    }
  }

  late final _autoScroll = ValueNotifier(
    _readerController.autoScrollValues().$1,
  );
  late final _autoScrollPage = ValueNotifier(_autoScroll.value);
  late GetChapterPagesModel _chapterUrlModel = widget.chapterUrlModel;

  // GLITCH
  late Chapter chapter = widget.chapter;

  final _failedPages = ValueNotifier<Set<UChapDataPreload>>({});
  final _hasCurrentPageImageError = ValueNotifier<bool>(false);

  void _updateHasCurrentError() {
    if (_failedPages.value.isEmpty || _cachedReaderMode.isContinuous) {
      if (_hasCurrentPageImageError.value) {
        _hasCurrentPageImageError.value = false;
      }
      return;
    }
    final bool hasError = _failedPages.value.contains(
      pages.elementAtOrNull(getCurrentPagesActualIndex()),
    );
    if (_hasCurrentPageImageError.value != hasError) {
      _hasCurrentPageImageError.value = hasError;
    }
  }

  void _onFailedToLoadImage(UChapDataPreload page, bool failed) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _failedPages.value.contains(page) == failed) return; // GLITCH
      final current = {..._failedPages.value};
      final bool changed = failed ? current.add(page) : current.remove(page);
      if (changed) {
        _failedPages.value = current;
        _updateHasCurrentError();
      }
    });
  }

  late ReaderMode _cachedReaderMode = _readerController.getReaderMode();
  late PageMode _pageMode = _readerController.getPageMode();
  Orientation? _lastOrientation;
  PageMode? _lastEffectivePageMode;
  late final _currentReaderMode = StateProvider<ReaderMode?>(
    () => _cachedReaderMode,
  );

  /// The saved position within the chapter. It can point past the end when
  /// the source now serves fewer pages than when the chapter was last read.
  late final int _savedPageIndex = min(
    _readerController.getPageIndex(),
    max(0, widget.chapterUrlModel.uChapDataPreload.length - 1),
  );

  late int? _currentIndex = () {
    final saved = _savedPageIndex;
    if (isDoublePageActiveSync) {
      return actualToPageViewIndexSync(saved);
    }
    return saved;
  }();
  late final ValueNotifier<int?> _currentPageViewIndex = ValueNotifier(
    _currentIndex,
  );
  late final _remoteProgressGlitch = _remoteProgressGlitchOf(); // GLITCH

  /// The page the slider is being dragged over, for its preview; null when
  /// the slider is not being dragged.
  final ValueNotifier<int?> _sliderPreviewIndex = ValueNotifier(null);

  late final ValueNotifier<int> _currentPageDisplayIndex = ValueNotifier(
    _savedPageIndex,
  );

  late final ScrollController _continuousScrollController = ScrollController();

  final StreamController<double> _rebuildDetail =
      StreamController<double>.broadcast();
  @override
  void initState() {
    super.initState();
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
      _hintTimer = Timer(const Duration(milliseconds: 1800), () {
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

  Timer? _hintTimer; // GLITCH
  bool _readingBackwardGlitch = false; // GLITCH
  final _upscalePrefetchGlitch = UpscalePrefetchGlitch(); // GLITCH
  final _translatePrefetchGlitch = TranslatePrefetchGlitch(); // GLITCH
  int _prefetchSessionIdGlitch = 0; // GLITCH
  // GLITCH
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

  List<UChapDataPreload> _spreadGlitch(UChapDataPreload? page) =>
      page == null || _sequence.continuous
      ? const []
      : _sequence
                .units(page.chapter?.id)
                .where((unit) => unit.contains(page))
                .firstOrNull ??
            const [];

  @override
  Future<void> prefetchPagesInOrder() async {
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

    var next = 0;
    final backwardFirst = _readingBackwardGlitch;
    final firstCount = backwardFirst
        ? startIdx - backwardLimit
        : forwardLimit - startIdx;
    final step = backwardFirst ? -1 : 1;

    Future<void> worker() async {
      while (next <= forwardLimit - backwardLimit) {
        if (sessionId != _prefetchSessionIdGlitch || !mounted) return;
        final offset = next++;
        final i = offset <= firstCount
            ? startIdx + step * offset
            : startIdx - step * (offset - firstCount);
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

  late bool _isBookmarked = _readerController.getChapterBookmarked();

  final _menuVisible = ValueNotifier(false);
  final _chapterShown = ValueNotifier(0);
  bool get _isView => _menuVisible.value;
  final _keyboardFocusNode = FocusNode();

  /// Whether the reading mode's name is shown, as a chapter opens.
  final _showModeHint = ValueNotifier(true);

  late final _extendedController = ReaderPageController();
  late final _sequence = _MangaSequence(this);

  ssiv.SubsamplingScaleImageViewController _pageControllerFor(
    UChapDataPreload page,
  ) => pageControllers.putIfAbsent(
    page,
    () =>
        ssiv.SubsamplingScaleImageViewController()
          ..addListener(() => updateZoomStateFor(page)),
  );

  void _onWideSinglePageLoaded(int _) => Future.delayed(
    const Duration(milliseconds: 300),
    () {
      if (mounted) _sequence.relist();
    },
  );

  late Axis _scrollDirection = _cachedReaderMode == ReaderMode.vertical
      ? Axis.vertical
      : Axis.horizontal;
  @override
  late bool isReverseHorizontal = _cachedReaderMode.isRTL;

  Color _backgroundColor(BuildContext context) =>
      readerChromeColorGlitch(context); // GLITCH

  /// Toggles fullscreen. [value] is whether it is on now; F11 passes none,
  /// so off desktop the reader's own setting stands in for it.
  void _setFullScreen({bool? value}) async {
    if (isDesktop) {
      value = await windowManager.isFullScreen();
      setFullScreen(value: !value);
    }
    if (!mounted) return;
    final bool isOn = value ?? ref.read(fullScreenReaderStateProvider);
    ref.read(fullScreenReaderStateProvider.notifier).set(!isOn);
  }

  /// Goes to either next or previous chapter
  ///
  /// The [next] parameter determines the navigation direction:
  /// - `true` -> navigate to next chapter
  /// - `false` -> navigate to previous chapter
  ///
  /// If the reader is already at the first or last chapter (depending on
  /// the direction), the method returns without navigating.
  Future<void> _goToChapter(bool next) => _sequence.turnChapter(next);

  @override
  Widget build(BuildContext context) {
    // GLITCH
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

    return ReaderChapterTurnGlitch(
      turn: _goToChapter,
      select: _sequence.select,
      child: _readerSurfaceGlitch(
        context, readerMode, currentEffectivePageMode,
        backgroundColor, fullScreenReader, scrollHideThreshold,
      ),
    );
  }

  int? _pendingPageGlitch; // GLITCH


  /// Handles page changes in PageView mode (discrete pages).

  /// Updates the active chapter when the user scrolls or swipes into a page
  /// belonging to a different chapter.
  void _updateChapterIfNeeded(int actualIndex) {
    final newChapter = pages[actualIndex].chapter!;
    if (_readerController.chapter.id == newChapter.id) return;

    if (!mounted) return;

    final previousController = _readerController;
    previousController.setPageIndex(_currentPageDisplayIndex.value, true, _chapterUrlModel.pageUrls); // GLITCH

    _readerController = ref.read(
      readerControllerProvider(chapter: newChapter).notifier,
    );
    // GLITCH
    _castControllerGlitch.stopOwner(
      'manga/${identityHashCode(this)}/${chapter.id}',
    );
    chapter = newChapter;

    final chapterUrlModel = pages[actualIndex].chapterUrlModel;
    if (chapterUrlModel != null) {
      _chapterUrlModel = chapterUrlModel;
    }

    _isBookmarked = _readerController.getChapterBookmarked();
    _chapterShown.value++;
    _readerController.setHistoryUpdate(); // GLITCH

    // dispose() only closes the last controller, so this releases every chapter crossed during continuous scrolling.
    previousController.keepAliveLink?.close();
    ++_prefetchSessionIdGlitch; // GLITCH
  }

  /// Updates the user-facing page index (e.g., "Page 5 of 32") and syncs
  /// progress to the reader controller + Riverpod state.

  late final _pageOffset = ValueNotifier(
    _readerController.autoScrollValues().$2,
  );

  void _showAutoScrollSheet() { // GLITCH
    showReaderAutoScrollSheet(
      context,
      autoScrollPage: _autoScrollPage,
      autoScroll: _autoScroll,
      pageOffset: _pageOffset,
      onSave: (enabled, offset) =>
          _readerController.setAutoScroll(enabled, offset),
      onAutoPageScroll: _autoPagescroll,
    );
  }

  void _autoPagescroll() {
    onAutoScrollChanged();
  }

  void _setReaderMode(
    ReaderMode value,
    WidgetRef ref, {
    int? forceIndex,
    bool fromUser = false,
  }) async {
    // A new reading mode moves the tap zones; show where they went, for a
    // moment, whether or not the map is set to show on start.
    final showOverlay =
        fromUser || ref.read(showNavigationOverlayOnStartStateProvider);
    if (!value.isVerticalContinuous) {
      _autoScroll.value = false;
    } else if (_autoScrollPage.value) {
      _autoPagescroll();
      _autoScroll.value = true;
    }

    _failedPages.value = {};
    if (fromUser) { // GLITCH
      _readerController.setReaderMode(value);
    }

    // Cache the reader mode for safe access in dispose
    _cachedReaderMode = value;

    var actualIndex = forceIndex ?? getCurrentPagesActualIndex();
    final target = pages.elementAtOrNull(actualIndex);
    ref.read(_currentReaderMode.notifier).state = value;
    if (!mounted) return;
    setState(() {
      isReverseHorizontal = value.isRTL;

      if (value == ReaderMode.vertical) {
        _scrollDirection = Axis.vertical;
      } else if (value.isHorizontalPaged) {
        _scrollDirection = Axis.horizontal;
      }

      if (showOverlay) {
        showNavigationOverlay = true;
      }
    });
    if (fromUser) {
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted && showNavigationOverlay) {
          setState(() => showNavigationOverlay = false);
        }
      });
    }
    // Wait for the next frame so the scroll view rebuilds
    await WidgetsBinding.instance.endOfFrame;
    final moved = target == null ? -1 : pages.indexOf(target);
    if (moved >= 0) actualIndex = moved;

    final isDoubleInNewMode =
        effectivePageMode == PageMode.doublePage &&
        !value.isHorizontalContinuous;
    final int targetIndex = isDoubleInNewMode
        ? actualToPageViewIndex(actualIndex)
        : actualIndex;
    _currentIndex = targetIndex;
    _currentPageViewIndex.value = targetIndex;

    _sequence.show(targetIndex);
  }

  void _goBack(BuildContext context) {
    if (!duoFoldedGlitch(MediaQuery.sizeOf(context))) restoreSystemUI(); // GLITCH
    Navigator.pop(context);
  }

  void _isViewFunction() {
    final fullScreenReader = ref.read(fullScreenReaderStateProvider);
    if (context.mounted) _menuVisible.value = !_isView;
    if (fullScreenReader) {
      if (_isView) {
        restoreSystemUI();
      } else {
        hideSystemBarsGlitch(SystemBarsSurfaceGlitch.manga); // GLITCH
      }
    }
  }

  // GLITCH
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

  Future<void> _onPageChanged(int index) async {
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

  void _updateDisplayIndex(int actualIndex, bool pageView) {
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

  // GLITCH
  Widget _menu(Widget Function(bool menu) build) => ListenableBuilder(
    listenable: Listenable.merge([_menuVisible, _chapterShown]),
    builder: (context, _) => build(_isView),
  );
}
