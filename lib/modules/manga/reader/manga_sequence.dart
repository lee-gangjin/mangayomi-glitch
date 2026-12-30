// ignore_for_file: invalid_use_of_protected_member
part of 'reader_view.dart';

/// The manga reader on the reader engine: its paged and its scrolling view.
///
/// A chapter is a view onto the reader's page list: it is laid out once its pages are in the list, and the loaders
/// of old still bring them there.
class _MangaSequence extends ReaderSequence<ReaderEntry> {
  _MangaSequence(this.reader);
  final _MangaChapterPageGalleryState reader;
  int marginGlitch = 0; // GLITCH

  /// The first page of what is on show: its place is found again when the list changes around it.
  UChapDataPreload? shown;
  final _units = <Object, List<List<UChapDataPreload>>>{};

  @override
  BuildContext get context => reader.context;
  @override
  bool get mounted => reader.mounted;
  @override
  bool get dragging => reader.isUserDragging;
  @override
  Chapter get current => reader.chapter;
  @override
  ScrollController get scroll => reader._continuousScrollController;
  @override
  ReaderPageController get pages => reader._extendedController;
  @override
  List<Chapter> readingList() => reader._readerController
      .getManga()
      .getChapterListForReading(current: reader.chapter);
  @override
  bool get skipBoundary => SkipChapterPageGlitch.current;
  @override
  bool get skipEnd => false;
  @override
  bool get reverse =>
      !reader._cachedReaderMode.isContinuous && reader.isReverseHorizontal;
  @override
  Axis get axis => !reader._cachedReaderMode.isContinuous
      ? reader._scrollDirection
      : _horizontal
      ? Axis.horizontal
      : Axis.vertical;
  @override
  bool get turnAnimated => reader.ref.read(readerTransitionGlitch(reader._cachedReaderMode)).animated; // GLITCH
  @override
  bool get zoomed => reader.isCurrentPageZoomed;
  @override
  bool get neighbours => true;
  @override
  bool get byItem => true;
  @override
  ScrollPhysics get scrollPhysics => const WebtoonScrollPhysics();
  // A small, constant built range: the amount to preload only drives the network prefetch.
  @override
  ScrollCacheExtent get cacheExtent =>
      ScrollCacheExtent.viewport(DecodedImageBudget.builtScreens);
  bool get _horizontal => reader._cachedReaderMode.isHorizontalContinuous;
  bool get _singleFirst =>
      reader.ref.read(doublePageSingleFirstPageStateProvider);

  /// The pages of a chapter as the view shows them: one by one, or two to a spread.
  List<List<UChapDataPreload>> units(int? id) =>
      _units.putIfAbsent((id, spread, _singleFirst), () {
        if (!spread) {
          return [
            for (final page in reader.pages)
              if (page.chapter?.id == id) [page],
          ];
        }
        final own = [
          for (final page in reader.pages)
            if (page.chapter?.id == id) page,
        ];
        return [
          for (final s in ReaderPageIndexMath.buildSpreads(
            own,
            singleFirst: _singleFirst,
          ))
            [own[s.firstIndex], if (s.secondIndex != null) own[s.secondIndex!]],
        ];
      });

  int? _viewIndex(UChapDataPreload? page) {
    final index = page == null ? -1 : reader.pages.indexOf(page);
    return index < 0 ? null : reader.actualToPageViewIndex(index);
  }

  /// The item for an index of the reader's page list as the page view of old counted it.
  ReaderItem? _itemAt(int viewIndex) {
    final page = reader.pages.elementAtOrNull(
      reader.pageViewToActualIndex(viewIndex),
    );
    final id = page?.chapter?.id;
    if (page == null || id == null) return null;
    final part = units(id).indexWhere((unit) => unit.contains(page));
    return (chapter: id, kind: ReaderItemKind.page, part: part);
  }

  void show(int viewIndex) {
    final item = _itemAt(viewIndex);
    if (item != null) reveal(item);
  }

  /// The spot under the reader, by the page it is on.
  ReaderAnchor? get _spot {
    final anchor = capture();
    return anchor == null ? null : pin(anchor);
  }

  ReaderItem? get _here {
    final id = shown?.chapter?.id;
    final part = units(id).indexWhere((unit) => unit.contains(shown));
    return part < 0
        ? null
        : (chapter: id!, kind: ReaderItemKind.page, part: part);
  }

  /// The list or the grouping of its pages changed: the index of the page on show is read again.
  void relist() {
    final was = _here;
    final spot = _spot;
    _units.clear();
    final index = _viewIndex(shown);
    if (index != null) {
      reader._currentIndex = index;
      reader._currentPageViewIndex.value = index;
      // A turn still on its way reports this page when it lands: by its place now.
      if (reader._pendingPageGlitch != null) reader._pendingPageGlitch = index;
    }
    notifyListeners();
    // Grouped anew under the reader: the page that was on show is shown again.
    if (was != null && was != _here && spot?.item == was) {
      restoreAfterBuild(spot);
    }
  }

  @override
  ReaderEntry create(Chapter chapter) => ReaderEntry(chapter);

  @override
  void prepare(ReaderEntry entry) {
    final id = entry.chapter.id;
    if (laid(entry) ||
        entry.pending ||
        !reader.mounted ||
        (order(id) - order(active)).abs() != 1) {
      return;
    }
    entry.pending = true;
    entry.error = null;
    Future(() async {
      try {
        final data = await reader.ref.read(
          getChapterPagesProvider(chapter: entry.chapter).future,
        );
        if (disposed || !reader.mounted || entries[id] != entry) return;
        if (data.uChapDataPreload.isEmpty) throw StateError('No pages');
        reader.preloadManager.join(
          data.uChapDataPreload,
          before: order(id) < order(reader.pages.firstOrNull?.chapter?.id),
        );
        reader._prefetchChangedGlitch();
      } catch (error) {
        if (entries[id] == entry) entry.error = error;
      }
    }).whenComplete(() {
      entry.pending = false;
      if (!disposed && reader.mounted) relist();
    });
  }

  @override
  void released(ReaderEntry entry) {
    final reader = this.reader;
    for (final page in reader.preloadManager.remove(entry.chapter.id)) {
      reader.pageControllers.remove(page)?.dispose();
    }
    _units.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (disposed || !reader.mounted) return;
      // Read again when the chapter comes back: what its pages held is gone.
      reader.ref.invalidate(getChapterPagesProvider(chapter: entry.chapter));
      relist();
      reader._prefetchChangedGlitch();
    });
  }

  Future<void> turnChapter(bool next) async {
    final at = order(active) + (next ? 1 : -1);
    if (!reader.mounted ||
        order(active) < 0 ||
        at < 0 ||
        at >= chapters.length) {
      return;
    }
    final target = chapters[at];
    if (next &&
        !await confirmSkippingMissingChapters(
          reader.context,
          reader._readerController,
          target,
        )) {
      return;
    }
    if (reader.mounted) go(target, progress: next ? 0 : 1);
  }

  void select(Chapter target) {
    if (target.id == active) return;
    final saved = reader.ref
        .read(readerControllerProvider(chapter: target).notifier)
        .getPageIndex();
    final part = units(target.id)
        .indexWhere((unit) => unit.any((page) => page.index == saved));
    if (part >= 0) {
      reveal((
        chapter: target.id!,
        kind: ReaderItemKind.page,
        part: part,
      ), animate: true);
    } else {
      ReaderChapterNavigation.markNavigatingToChapter();
      pushReplacementMangaReaderView(context: reader.context, chapter: target);
    }
  }

  @override
  int? count(ReaderEntry entry) {
    final length = units(entry.chapter.id).length;
    return length == 0 ? null : length;
  }

  @override
  bool missingBefore(ReaderEntry entry) => false;
  @override
  double estimate(ReaderEntry entry, int part) {
    if (!continuous) return height;
    final own = units(entry.chapter.id);
    // A page not loaded yet is taken to be as tall as one of its chapter that is.
    final known = readerPageAspectGlitch(own, part); // GLITCH
    if (_horizontal) return height / (known ?? 1 / 0.7);
    return unfoldedPageWidthGlitch(width, marginGlitch) * // GLITCH
        (known ?? (reader._cachedReaderMode == ReaderMode.webtoon ? 2.5 : 1.4));
  }

  double _progress(int? id, int index) =>
      index / max(1, units(id).lastOrNull?.last.index ?? 1);
  @override
  double progressAt(ReaderEntry entry, int part) => _progress(
    entry.chapter.id,
    units(entry.chapter.id)[part].first.index ?? 0,
  );
  @override
  double get openingProgress =>
      _progress(active, reader._currentPageDisplayIndex.value);

  // Pages keep their size: a chapter on its way changes no layout.
  @override
  bool get relaying => false;
  @override
  Object layoutKey(BuildContext context) {
    _units.clear();
    return _singleFirst;
  }

  @override
  ReaderAnchor pin(ReaderAnchor anchor) =>
      ReaderAnchor(anchor.item, anchor.pixel, shown, anchor.extent);
  @override
  int? partFor(ReaderAnchor anchor) {
    if (anchor.item.kind != ReaderItemKind.page) return null;
    final part = units(anchor.item.chapter)
        .indexWhere((unit) => unit.contains(anchor.inner));
    return part < 0 ? null : part;
  }

  @override
  void activate(ReaderEntry entry) {
    final index = reader.pages.indexOf(units(entry.chapter.id).first.first);
    if (index >= 0) reader._updateChapterIfNeeded(index);
  }

  @override
  void report(ReaderEntry entry, int part, double progress) {
    final page = units(entry.chapter.id)[part].first;
    final index = _viewIndex(page);
    final moved = !identical(shown, page) || index != reader._currentIndex;
    shown = page;
    if (index != null && moved) reader._onPageChanged(index);
  }

  @override
  bool printed(ReaderEntry entry, int part, bool left) {
    final unit = units(entry.chapter.id).elementAtOrNull(part);
    return unit != null &&
        unit.length == 2 &&
        unit[left != reverse ? 0 : 1].loadedWidth != null;
  }

  @override
  Widget page(BuildContext context, ReaderEntry entry, int part) =>
      unfoldedPageGlitch(marginGlitch, _page(context, entry, part)); // GLITCH

  Widget _page(BuildContext context, ReaderEntry entry, int part) {
    final unit = units(entry.chapter.id).elementAtOrNull(part);
    if (unit == null) return const SizedBox.shrink();
    final all = reader.pages;
    final index = all.indexOf(unit.first);
    final background = reader.ref.watch(backgroundColorStateProvider);
    if (continuous) {
      return WebtoonItem(
        unit: unit,
        index: index,
        spread: spread,
        horizontal: _horizontal,
        gap:
            reader.ref.watch(showPageGapsStateProvider) &&
            reader._cachedReaderMode != ReaderMode.webtoon &&
            part < units(entry.chapter.id).length - 1,
        backgroundColor: background,
        onLongPressData: (data) => ImageActionsDialog.show(
          context: context,
          data: data,
          manga: reader.chapter.manga.value!,
          chapterName: reader.chapter.name!,
        ),
        onFailedToLoadImage: reader._onFailedToLoadImage,
        onImageLoaded: (index, width, height) {
          final ref = reader.ref;
          if (ref.read(splitWidePagesStateProvider) && width > height * 1.2) {
            reader.splitWidePage(index, width, height);
          } else if (!_horizontal &&
              !spread &&
              ref.read(splitTallImagesStateProvider) &&
              // Cropping borders reads the whole image to find them, and reports the cropped size, which a slice
              // cannot be cut from.
              !ref.read(cropBordersStateProvider)) {
            reader.splitTallPage(index, width, height);
          }
        },
      );
    }
    if (!spread) {
      return SpreadStatusScopeGlitch(child: ValueListenableBuilder<int?>(
        valueListenable: reader._currentPageViewIndex,
        builder: (_, visible, _) => ReaderPagedItem(
          index: index,
          page: unit.first,
          chapter: reader.widget.chapter,
          pageController: pages,
          controller: reader._pageControllerFor(unit.first),
          isVisible: index == visible,
          backgroundColor: background,
          onFailedToLoadImage: reader._onFailedToLoadImage,
          onWidePage: reader.splitWidePage,
          onWideSinglePageLoaded: reader._onWideSinglePageLoaded,
        ),
      )); // GLITCH
    }
    return SpreadStatusScopeGlitch(child: DoublePageView.paged(
      pages: reverse ? unit.reversed.toList() : unit,
      backgroundColor: background,
      scrollDirection: axis,
      onZoomChanged: (zoomed) {
        if (identical(unit.first, reader.currentZoomPage) &&
            reader.mounted &&
            reader.isCurrentPageZoomed != zoomed) {
          reader.setState(() => reader.isCurrentPageZoomed = zoomed);
        }
      },
      onControllerChanged: (controller, attached) {
        if (attached) {
          reader.doublePageControllers[unit.first] = controller;
        } else if (identical(
          reader.doublePageControllers[unit.first],
          controller,
        )) {
          reader.doublePageControllers.remove(unit.first);
        }
      },
      onFailedToLoadImage: (failed) =>
          reader._onFailedToLoadImage(unit.first, failed),
      onImageLoaded: (index, width, height) {
        if (reader.ref.read(splitWidePagesStateProvider) &&
            width > height * 1.2) {
          reader.splitWidePage(index, width, height);
        }
      },
      onWideSinglePageLoaded: reader._onWideSinglePageLoaded,
      onLongPressData: (data) => ImageActionsDialog.show(
        context: context,
        data: data,
        manga: reader.chapter.manga.value!,
        chapterName: reader.chapter.name!,
      ),
    )); // GLITCH
  }

  @override
  Widget boundary(
    BuildContext context,
    ReaderEntry entry,
    ReaderItemKind kind,
  ) {
    final chapter = entry.chapter;
    if (kind == ReaderItemKind.loading) {
      final page = ShioriReaderBoundary(
        label: chapter.name ?? context.l10n.chapter,
        loading: entry.error == null,
        error: entry.error?.toString(),
        retryLabel: context.l10n.retry,
        onRetry: () {
          entry.error = null;
          reader.ref.invalidate(getChapterPagesProvider(chapter: chapter));
          prepare(entry);
          rebuild();
        },
      );
      // A failed chapter keeps its taps for Retry; a loading one turns like any page.
      return entry.error == null ? page : ReaderInteractiveRegion(child: page);
    }
    final at = order(chapter.id);
    final end = kind == ReaderItemKind.end;
    return ChapterTransitionPage(
      onNextGlitch: end
          ? null
          : () async {
              if (await confirmSkippingMissingChapters(
                    reader.context,
                    reader._readerController,
                    chapter,
                  ) &&
                  !disposed) {
                await go(chapter);
              }
            },
      currentChapter: end || at < 1 ? chapter : chapters[at - 1],
      nextChapter: end ? null : chapter,
      mangaName: reader._readerController.getMangaName(),
      readerMode: reader._cachedReaderMode,
    );
  }
}
