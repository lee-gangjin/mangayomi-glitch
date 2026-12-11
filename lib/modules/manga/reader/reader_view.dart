import 'package:mangayomi/glitch/modules/manga/reader/reader_background_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/utils/widget_wrap_glitch.dart'; // GLITCH
import 'package:mangayomi/utils/extensions/manga_extensions.dart'; // GLITCH
import 'package:mangayomi/modules/manga/reader/managers/chapter_preload_manager.dart'; // GLITCH
import "package:mangayomi/glitch/modules/reader_common/reader_chapter_turn_glitch.dart"; // GLITCH
import 'package:mangayomi/glitch/providers/always_show_bars_glitch.dart'; // GLITCH
import 'package:mangayomi/utils/extensions/others.dart'; // GLITCH
import 'package:mangayomi/modules/widgets/custom_extended_image_provider.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/manga/reader/upscale_prefetch_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/manga/reader/translate_prefetch_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/utils/duo_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/reader_common/widgets/reader_app_bar_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/manga/reader/remote_progress_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/manga/reader/upscale_interaction_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/reader_keys_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/widgets/cast_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/cast/controller_glitch.dart'; // GLITCH
import 'package:mangayomi/modules/manga/reader/u_chap_data_preload.dart'; // GLITCH
import '../../../glitch/modules/manga/reader/previous_chapter_gesture_glitch.dart'; // GLITCH
import '../../../glitch/modules/manga/reader/previous_chapter_motion_glitch.dart'; // GLITCH
import '../../../glitch/modules/manga/reader/reader_page_size_glitch.dart'; // GLITCH
import 'dart:async';
import 'dart:math';

import 'package:mangayomi/modules/reader_common/missing_chapters_warning.dart';
import 'package:mangayomi/modules/reader_common/key_bindings.dart';
import 'package:mangayomi/services/download_manager/delete_after_reading.dart';
import 'package:mangayomi/modules/manga/reader/utils/download_ahead.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/subsampling_scale_image_view.dart'
    as ssiv;
import 'package:mangayomi/services/volume_keys.dart';
import 'package:mangayomi/modules/more/settings/reader/reader_screen.dart'
    show getReaderModeName;
import 'package:mangayomi/modules/reader_common/utils/reader_orientation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/services/discord_rpc.dart';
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
import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/window_manager.dart';
import 'package:mangayomi/modules/reader_common/mixins/reader_auto_scroll.dart';
part '../../../glitch/modules/manga/reader/reader_progress_glitch.dart'; // GLITCH
part '../../../glitch/modules/manga/reader/reader_prefetch_glitch.dart'; // GLITCH
part '../../../glitch/modules/manga/reader/previous_chapter_glitch.dart'; // GLITCH
part '../../../glitch/modules/manga/reader/reader_view_glitch.dart'; // GLITCH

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
        ReaderAutoScroll {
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
  bool get isReverseHorizontalForInput => _isReverseHorizontal;

  @override
  Chapter get activeChapterForPrefetch => chapter;
  @override
  ReaderController get activeReaderControllerForPrefetch => _readerController;
  @override
  int? get currentPrefetchPageViewIndex => _currentIndex;
  @override
  bool get isReverseHorizontalForPrefetch => _isReverseHorizontal;
  @override
  bool get isDoublePageActiveForPrefetch => isDoublePageActive;
  @override
  int pageViewToActualIndexSyncForPrefetch(int pageViewIndex) =>
      pageViewToActualIndexSync(pageViewIndex);

  /// The paged view stays where it was, now on the page before the one read:
  /// it is moved on once it has the pages put in.
  @override
  void onPagesInsertedBeforeCurrent(int count) {
    if (_cachedReaderMode.isContinuous || isDoublePageActive) return;
    final index = _currentIndex;
    if (index == null) return;
    final target = index + count;
    _currentIndex = target;
    _currentPageViewIndex.value = target;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _currentIndex != target) return;
      if (_extendedController.hasClients) {
        _extendedController.jumpToPage(target);
      }
    });
  }

  @override
  int? get currentZoomPageViewIndex => _currentIndex;
  @override
  bool get isReverseHorizontalForZoom => _isReverseHorizontal;
  @override
  bool get isDoublePageActiveForZoom => isDoublePageActive;
  @override
  int pageViewToActualIndexForZoom(int pageViewIndex) =>
      pageViewToActualIndex(pageViewIndex);
  @override
  void handlePageNavigationFromZoom({required bool forward}) =>
      handlePageNavigation(forward: forward);

  late ReaderController _readerController = ref.read(
    readerControllerProvider(chapter: chapter).notifier,
  );
  late final CastControllerGlitch _castControllerGlitch; // GLITCH

  final Stopwatch _readingStopwatch = Stopwatch();
  int? _discordReaderSession;

  // Fullscreen is kept when navigating between chapters via pushReplacement:
  // the old widget's dispose runs after the new widget is created, which
  // would clobber the new reader's fullscreen state. See
  // [ReaderChapterNavigation].

  @override
  void dispose() {
    _disposeGlitch(); // GLITCH
    _rebuildDetail.close();
    super.dispose();
  }

  @override
  void didHaveMemoryPressure() {
    DecodedImageBudget.instance.clear();
    super.didHaveMemoryPressure();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _didChangeAppLifecycleStateGlitch(state); // GLITCH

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

  late Chapter chapter = widget.chapter;

  final _failedPageIndexes = ValueNotifier<Set<int>>({});
  final _hasCurrentPageImageError = ValueNotifier<bool>(false);

  void _updateHasCurrentError() {
    final failedPageIndexes = _failedPageIndexes.value;
    if (failedPageIndexes.isEmpty || _cachedReaderMode.isContinuous) {
      if (_hasCurrentPageImageError.value) {
        _hasCurrentPageImageError.value = false;
      }
      return;
    }
    final curPvIndex = _currentPageViewIndex.value ?? 0;
    final curActualIndex = getCurrentPagesActualIndex();
    final bool hasError =
        failedPageIndexes.contains(curPvIndex) ||
        failedPageIndexes.contains(curActualIndex);
    if (_hasCurrentPageImageError.value != hasError) {
      _hasCurrentPageImageError.value = hasError;
    }
  }

  void _onFailedToLoadImage(int index, bool failed) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final current = Set<int>.from(_failedPageIndexes.value);
      final bool changed = failed ? current.add(index) : current.remove(index);
      if (changed) {
        _failedPageIndexes.value = current;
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

  late final ListController _listController = ListController();
  late final ScrollController _continuousScrollController = ScrollController();
  bool _readProgressScheduled = false;
  bool _initialContinuousJumpPending = false;
  int? _initialContinuousTargetIndex;

  void _scheduleReadProgressListener() {
    if (_readProgressScheduled) return;
    _readProgressScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _readProgressScheduled = false;
      if (!mounted) return;
      _readProgressListener();
    });
  }

  List<double> doubleTapScales = <double>[1.0, 2.0];
  final StreamController<double> _rebuildDetail =
      StreamController<double>.broadcast();
  @override
  void initState() {
    super.initState();
    _initStateGlitch(); // GLITCH
  }

  void _initWakelock() {
    final keepOn = ref.read(keepScreenOnReaderStateProvider);
    if (keepOn) {
      WakelockPlus.enable();
    }
  }

  late final _previousChapterGlitch = _PreviousChapterGlitch(
    this,
    setState,
  ); // GLITCH
  final _upscalePrefetchGlitch = UpscalePrefetchGlitch(); // GLITCH
  final _translatePrefetchGlitch = TranslatePrefetchGlitch(); // GLITCH
  int _prefetchSessionIdGlitch = 0; // GLITCH
  @override
  Future<void> prefetchPagesInOrder() => _prefetchPagesInOrderGlitch(); // GLITCH

  late bool _isBookmarked = _readerController.getChapterBookmarked();

  bool _isView = false;
  final _keyboardFocusNode = FocusNode();

  /// Whether the reading mode's name is shown, as a chapter opens.
  bool _showModeHint = true;

  late final _extendedController = PageController(initialPage: _currentIndex!);

  late Axis _scrollDirection = _cachedReaderMode == ReaderMode.vertical
      ? Axis.vertical
      : Axis.horizontal;
  late bool _isReverseHorizontal = _cachedReaderMode.isRTL;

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
  @override
  Future<void> triggerNextChapterPreload() => _previousChapterGlitch.prefetchNext(); // GLITCH

  Future<void> _goToChapter(bool next) => _previousChapterGlitch.turn(next); // GLITCH

  @override
  Widget build(BuildContext context) => ReaderChapterTurnGlitch(turn: _goToChapter, select: _previousChapterGlitch.select, boundary: _previousChapterGlitch.boundary, child: _buildGlitch(context)); // GLITCH

  int? _pendingPageGlitch; // GLITCH

  void _onContinuousPageImageLoaded(int index) => _onContinuousPageImageLoadedGlitch(index); // GLITCH

  /// Handles page changes in PageView mode (discrete pages).
  Future<void> _onPageChanged(int index) => _onPageChangedGlitch(index); // GLITCH

  /// Updates the active chapter when the user scrolls or swipes into a page
  /// belonging to a different chapter.
  void _updateChapterIfNeeded(int actualIndex) {
    if (pages[actualIndex].isTransitionPage) {
      return; // GLITCH
    }
    final newChapter = pages[actualIndex].chapter!;
    if (_readerController.chapter.id == newChapter.id) return;

    if (!mounted) return;

    final previousController = _readerController;
    previousController.setPageIndex(_currentPageDisplayIndex.value, true, _chapterUrlModel.pageUrls); // GLITCH

    setState(() {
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
    });

    // dispose() only closes the last controller, so this releases every chapter crossed during continuous scrolling.
    previousController.keepAliveLink?.close();
    ++_prefetchSessionIdGlitch; // GLITCH
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _releaseDistantChaptersGlitch(); }); // GLITCH
  }

  /// Updates the user-facing page index (e.g., "Page 5 of 32") and syncs
  /// progress to the reader controller + Riverpod state.
  void _updateDisplayIndex(int actualIndex, bool pageView) => _updateDisplayIndexGlitch(actualIndex, pageView); // GLITCH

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

    _failedPageIndexes.value = {};
    if (fromUser) { // GLITCH
      _readerController.setReaderMode(value);
    }

    // Cache the reader mode for safe access in dispose
    _cachedReaderMode = value;

    final int actualIndex = forceIndex ?? getCurrentPagesActualIndex();
    ref.read(_currentReaderMode.notifier).state = value;
    if (!mounted) return;
    setState(() {
      _isReverseHorizontal = value.isRTL;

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

    final isDoubleInNewMode =
        effectivePageMode == PageMode.doublePage &&
        !value.isHorizontalContinuous;
    final int targetIndex = isDoubleInNewMode
        ? actualToPageViewIndex(actualIndex)
        : actualIndex;
    _currentIndex = targetIndex;
    _currentPageViewIndex.value = targetIndex;

    if (value == ReaderMode.vertical || value.isHorizontalPaged) {
      if (_extendedController.hasClients) {
        _extendedController.jumpToPage(targetIndex);
      }
    } else {
      if (_listController.isAttached &&
          _continuousScrollController.hasClients) {
        _listController.jumpToItem(
          index: targetIndex,
          scrollController: _continuousScrollController,
          alignment: 0.0,
        );
      }
    }
  }

  void _goBack(BuildContext context) {
    restoreSystemUI();
    Navigator.pop(context);
  }

  void _isViewFunction() {
    final fullScreenReader = ref.read(fullScreenReaderStateProvider);
    if (context.mounted) {
      setState(() {
        _isView = !_isView;
      });
    }
    if (fullScreenReader) {
      if (_isView) {
        restoreSystemUI();
      } else {
        hideSystemBarsGlitch(SystemBarsSurfaceGlitch.manga); // GLITCH
      }
    }
  }
}
