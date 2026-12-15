part of '../../../modules/novel/novel_reader_view.dart';

class _NovelReaderSessionGlitch extends ConsumerStatefulWidget {
  const _NovelReaderSessionGlitch({required this.chapterId});
  final int chapterId;
  @override
  ConsumerState<_NovelReaderSessionGlitch> createState() =>
      _NovelReaderSessionStateGlitch();
}

class _NovelReaderSessionStateGlitch
    extends ConsumerState<_NovelReaderSessionGlitch> {
  late int current = widget.chapterId;
  @override
  Widget build(BuildContext context) => NovelWebView(
    chapter: chapterRepository.getById(current),
    result: ref.watch(novelChapterContentProviderGlitch(current)),
    onChapterGlitch: (chapter) {
      if (mounted && current != chapter.id) {
        setState(() => current = chapter.id!);
      }
    },
  );
}

class _NovelSequenceEntryGlitch extends ReaderEntry {
  _NovelSequenceEntryGlitch(super.chapter);
  final pagination = NovelPaginationControllerGlitch();
  final index = _NovelTtsIndexGlitch();
  (String, EpubNovel?)? content;
  Object? request;
  List<String>? parts;
  List<double> heights = [];
  NovelPaginationResult? pages;
  int generation = 0;
  bool translationReady = false;
  Object? translationError;
  @override
  void dispose() {
    generation++;
    pagination.dispose();
    releaseReaderImagesGlitch(chapter);
    content = null;
    parts = null;
    pages = null;
    heights = [];
    request = null;
    index._source = null;
    index._indexed = null;
  }
}

/// The text side of the reader sequence: lays chapters out as scroll chunks or pages and finds paragraphs again.
class _NovelSequenceGlitch extends ReaderSequence<_NovelSequenceEntryGlitch>
    with _NovelTtsAwayGlitch, _NovelSequenceTtsGlitch {
  _NovelSequenceGlitch(this.reader, this.update) {
    PaintingBinding.instance.systemFonts.addListener(fontsChanged);
    ttsListen();
  }
  int fontGeneration = 0;
  void fontsChanged() {
    fontGeneration++;
    rebuild();
  }

  @override
  final _NovelWebViewState reader;
  final StateSetter update;
  NovelPreparedChapterGlitch? preparedCache;
  Widget Function(Chapter, EpubNovel?, String, bool)? render;
  Widget Function(ReaderItem?, Widget)? frame;
  late int foreground = active;

  @override
  BuildContext get context => reader.context;
  @override
  bool get mounted => reader.mounted;
  @override
  bool get dragging => reader.isUserDragging;
  @override
  Chapter get current => reader.chapter;
  @override
  ScrollController get scroll => reader.scrollController;
  @override
  ReaderPageController get pages => reader.spreadController;
  @override
  List<Chapter> readingList() => reader.readerController
      .getManga()
      .getChapterListForReading(current: reader.chapter);
  @override
  bool get skipBoundary => NovelDefaultsGlitch.current.skipChapterPage;
  @override
  bool get reverse => reader._readerMode == ReaderMode.rtl;
  // The scrolling view of a novel always runs down the page.
  @override
  Axis get axis =>
      reader._readerMode.isHorizontalPaged ? Axis.horizontal : Axis.vertical;
  @override
  bool get turnAnimated => pageTurnAnimatedGlitch(reader._readerMode);
  @override
  Color get paper => parseNovelColor(
    reader.ref.read(novelReaderThemeStateProvider),
    // shiori: reading background when no valid custom colour is set
    fallback: const Color(0xFF292832),
  );
  @override
  double get openingProgress =>
      double.tryParse(reader._novelInitialProgressGlitch ?? '') ?? 0;

  @override
  _NovelSequenceEntryGlitch create(Chapter chapter) =>
      _NovelSequenceEntryGlitch(chapter);
  @override
  void released(_NovelSequenceEntryGlitch entry) =>
      preparedCache?.discardChapter(entry.chapter.id!);
  // Scroll chunks are not pages: a layout made for the other view counts as not prepared.
  @override
  int? count(_NovelSequenceEntryGlitch entry) {
    final parts = entry.parts;
    if (parts == null || (entry.pages == null) != continuous) return null;
    return !continuous && spread ? (parts.length / 2).ceil() : parts.length;
  }

  @override
  bool missingBefore(_NovelSequenceEntryGlitch entry) =>
      missingNumbersBetween(
        reader.readerController.getMangaName(),
        reader.chapter,
        entry.chapter,
        chapters,
      ).numberCount >
      0;
  @override
  double estimate(_NovelSequenceEntryGlitch entry, int part) =>
      part < entry.heights.length ? entry.heights[part] : height;
  @override
  double progressAt(_NovelSequenceEntryGlitch entry, int part) => spread
      ? entry.pages!.progressForSpread(part)
      : entry.pages!.progressForPage(part);
  @override
  Object layoutKey(BuildContext context) => (
    fontGeneration,
    MediaQuery.textScalerOf(context),
    MediaQuery.devicePixelRatioOf(context),
    Directionality.of(context),
    DefaultTextStyle.of(context).style,
  );

  void layoutEnded() {
    if (!relaying) layoutAnchor = null;
    checkTtsReady();
  }

  @override
  void dispose() {
    ttsContinuation.dispose();
    ttsDispose();
    if (novelTtsCompletedGlitch == ttsCompleted) {
      novelTtsCompletedGlitch = null;
      novelTtsCancelGlitch = null;
    }
    PaintingBinding.instance.systemFonts.removeListener(fontsChanged);
    super.dispose();
  }

  void accept(_NovelSequenceEntryGlitch entry, (String, EpubNovel?) value) {
    if (disposed || !identical(entries[entry.chapter.id], entry)) return;
    if (entry.content?.$1 == value.$1 &&
        identical(entry.content?.$2, value.$2)) {
      return;
    }
    entry.content = value;
    prepare(entry);
  }

  @override
  void prepare(_NovelSequenceEntryGlitch entry) {
    final context = layoutContext ?? reader.context;
    final content = entry.content;
    final renderer = render;
    if (content == null || renderer == null || width <= 0 || height <= 0) {
      return;
    }
    final indexed = entry.index.read(content.$1).$1;
    final request = (indexed, content.$2, revision);
    if (entry.request == request) return;
    entry.request = request;
    entry.error = null;
    entry.pending = true;
    final generation = ++entry.generation;
    bool valid() =>
        !disposed && reader.mounted && generation == entry.generation;
    void complete(
      List<String> parts,
      NovelPaginationResult? pages, [
      List<double> heights = const [],
    ]) {
      if (!valid()) return;
      final reflow = entry.parts != null;
      final anchor = reflow ? layoutAnchor ?? capture(exact: true) : null;
      entry.parts = parts;
      entry.heights = heights;
      entry.pages = pages;
      entry.pending = false;
      if (reflow) relaid(entry);
      notifyListeners();
      if (reflow) restoreAfterBuild(anchor);
      layoutEnded();
    }

    void failed(Object error) {
      entry.error = error;
      entry.pending = false;
      notifyListeners();
      layoutEnded();
    }

    if (continuous) {
      Future<void>(() async {
        NovelHtmlMeasureGlitch? measure;
        try {
          final parts = await compute(novelScrollChunksGlitch, indexed);
          if (!valid() || !context.mounted) return;
          measure = NovelHtmlMeasureGlitch(context, width);
          final heights = <double>[];
          for (final part in parts) {
            if (!valid()) return;
            heights.add(
              RegExp(r'<(?:img|source)\b', caseSensitive: false).hasMatch(part)
                  ? height
                  : max(
                      1.0,
                      measure.measure(
                        renderer(entry.chapter, content.$2, part, false),
                      ),
                    ),
            );
            await Future<void>.delayed(Duration.zero);
          }
          complete(parts, null, heights);
        } catch (error) {
          if (valid()) failed(error);
        } finally {
          measure?.dispose();
        }
      });
    } else {
      final prepared = reader.ref.read(novelPreparedChapterProviderGlitch);
      final key = (entry.chapter.id, indexed, revision);
      void done(NovelPaginationResult result) {
        if (!valid()) return;
        if (entry.pagination.failed) {
          return failed(StateError('Could not prepare chapter'));
        }
        prepared.savePages(key, result, chapterId: entry.chapter.id!);
        complete(result.pages, result);
      }

      final result = entry.pagination.request(
        context: context,
        prepared: prepared.pagesFor(key),
        html: indexed,
        width: spread ? (width - 1) / 2 : width,
        height: height,
        pageBuilder: (html) => renderer(entry.chapter, content.$2, html, true),
        onComplete: done,
        busy: () => turning,
      );
      if (!entry.pagination.pending) done(result);
    }
  }

  @override
  String normalized(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

  @override
  List<RenderParagraph> paragraphs(int id, int part) {
    final result = <RenderParagraph>[];
    void visit(RenderObject object) {
      if (object is RenderParagraph && object.hasSize) result.add(object);
      object.visitChildren(visit);
    }

    final root = keys[(chapter: id, kind: ReaderItemKind.page, part: part)]
        ?.currentContext
        ?.findRenderObject();
    if (root != null && root.attached) visit(root);
    return result;
  }

  // The paragraph at the top of the screen, as (its marker, its text offset, whether it was found on screen).
  @override
  ReaderAnchor pin(ReaderAnchor anchor) {
    final item = anchor.item;
    final parts = entries[item.chapter]?.parts;
    final at = !continuous && spread ? item.part * 2 : item.part;
    if (item.kind != ReaderItemKind.page ||
        parts == null ||
        at >= parts.length) {
      return anchor;
    }
    final html = parts[at];
    final first = dom.Document.html(html).querySelector('[data-tts-index]');
    if (first == null) return anchor;
    var marker = 'data-tts-index="${first.attributes['data-tts-index']}"';
    var textOffset =
        int.tryParse(first.attributes['data-tts-offset'] ?? '') ?? 0;
    var pixel = anchor.pixel;
    // A page starts with its paragraph. shortcut: composite scroll blocks fall back to a chunk pixel anchor; add DOM render keys if finer reflow is needed.
    var exact = !continuous;
    final root = keys[item]?.currentContext?.findRenderObject();
    if (continuous && root is RenderBox && root.hasSize) {
      final top = root.localToGlobal(Offset.zero).dy + pixel;
      double y(RenderParagraph p) => p.localToGlobal(Offset.zero).dy;
      final visible =
          paragraphs(
              item.chapter,
              item.part,
            ).where((p) => y(p) + p.size.height > top).toList()
            ..sort((a, b) => y(a).compareTo(y(b)));
      for (final shown in visible) {
        final text = normalized(shown.text.toPlainText());
        final element = dom.Document.html(html)
            .querySelectorAll('[data-tts-index]')
            .firstWhereOrNull((e) => normalized(e.text) == text);
        if (element != null && text.isNotEmpty) {
          marker = 'data-tts-index="${element.attributes['data-tts-index']}"';
          pixel = top - y(shown);
          // The text at the top edge, so that a paragraph cut by a page break opens on the page that holds this line.
          textOffset =
              (int.tryParse(element.attributes['data-tts-offset'] ?? '') ?? 0) +
              (pixel > 0
                  ? shown.getPositionForOffset(Offset(0, pixel)).offset
                  : 0);
          exact = true;
          break;
        }
      }
    }
    return ReaderAnchor(item, pixel, (marker, textOffset, exact));
  }

  @override
  int? partFor(ReaderAnchor anchor) {
    final inner = anchor.inner as (String, int, bool)?;
    final parts = entries[anchor.item.chapter]?.parts;
    if (inner == null || parts == null) return null;
    var found = -1;
    var closest = -1;
    for (var i = 0; i < parts.length; i++) {
      if (!parts[i].contains(inner.$1)) continue;
      for (final element in dom.Document.html(
        parts[i],
      ).querySelectorAll('[${inner.$1}]')) {
        final start =
            int.tryParse(element.attributes['data-tts-offset'] ?? '') ?? 0;
        if (start <= inner.$2 && start > closest) {
          found = i;
          closest = start;
        }
      }
    }
    if (found < 0) return null;
    return !continuous && spread ? found ~/ 2 : found;
  }

  // The chunk is in place; once it is drawn, the paragraph itself goes back to the top.
  @override
  void align(ReaderAnchor anchor, ReaderItem item) {
    final inner = anchor.inner as (String, int, bool)?;
    final parts = entries[item.chapter]?.parts;
    if (inner == null || !inner.$3 || !continuous || parts == null) return;
    final element = dom.Document.html(parts[item.part])
        .querySelector('[${inner.$1}]');
    final text = normalized(element?.text ?? '');
    final from =
        inner.$2 -
        (int.tryParse(element?.attributes['data-tts-offset'] ?? '') ?? 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (disposed || !mounted || dragging || !scroll.hasClients) return;
      final shown = paragraphs(
        item.chapter,
        item.part,
      ).firstWhereOrNull((p) => normalized(p.text.toPlainText()) == text);
      final viewport = scroll.position.context.notificationContext
          ?.findRenderObject();
      if (shown != null && viewport is RenderBox && viewport.hasSize) {
        // A page that starts inside a paragraph opens on that line. shortcut: the offset counts source text, so it can be a line off where the source has runs of spaces.
        final lead = anchor.pixel != 0 || from <= 0
            ? anchor.pixel
            : shown.getOffsetForCaret(TextPosition(offset: from), Rect.zero).dy;
        final delta =
            shown.localToGlobal(Offset.zero).dy -
            viewport.localToGlobal(Offset.zero).dy +
            lead;
        scroll.jumpTo(
          (scroll.offset + delta).clamp(
            scroll.position.minScrollExtent,
            scroll.position.maxScrollExtent,
          ),
        );
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void cancelNavigation() {
    super.cancelNavigation();
    cancelTts(stop: true);
  }

  @override
  Future<void> go(
    Chapter target, {
    double progress = 0,
    bool fromTts = false,
  }) async {
    if (!fromTts) cancelTts(stop: true);
    return super.go(target, progress: progress);
  }

  @override
  void placed() => reader.scrolled = true;

  @override
  void report(_NovelSequenceEntryGlitch entry, int part, double progress) {
    reader.cachedPagination = entry.pages;
    reader.currentSpreadIndex = part;
    reader.offset = progress;
    reader.maxOffset = 1;
    reader.readerController.setChapterOffset(progress, 1, false);
    reader.rebuildDetail.add(progress);
    checkTtsReady();
  }

  @override
  void activate(_NovelSequenceEntryGlitch entry) {
    reader._saveNovelProgressGlitch();
    entry.translationReady = false;
    if (entry.chapter.id != ttsBackground.chapter?.id &&
        (!ttsContinuation.pending || entry.chapter.id != ttsTarget)) {
      NovelTtsService.instance.stop();
    }
    ttsReturned();
    reader._sequenceSubscriptionGlitch?.close();
    reader._sequenceSubscriptionGlitch = reader.ref.listenManual(
      novelReaderControllerProvider(chapter: entry.chapter),
      (_, _) {},
    );
    reader.readerController = reader.ref.read(
      novelReaderControllerProvider(chapter: entry.chapter).notifier,
    );
    reader.chapter = reader.readerController.chapter;
    reader.widget.onChapterGlitch?.call(reader.chapter);
    reader.currentHtmlContent = entry.content!.$1;
    reader.epubBook = entry.content!.$2;
    reader.chapterMinutes = readingMinutes(entry.content!.$1);
    reader._isBookmarked = reader.readerController.getChapterBookmarked();
    reader.readerController.setHistoryUpdate();
    reader.readingStopwatch.reset();
    if (!reader.sessionSuspended) reader.readingStopwatch.start();
    foreground = active;
    downloadAheadGlitch(reader.context, active);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!disposed && reader.mounted) update(() {});
    });
  }

  Widget view({
    required Object layoutRevision,
    required bool paged,
    required bool spread,
    required bool curl,
    required Widget Function(Chapter, EpubNovel?, String, bool) builder,
    required Widget Function(ReaderItem?, Widget) sheet,
  }) {
    preparedCache = reader.ref.read(novelPreparedChapterProviderGlitch);
    render = builder;
    frame = sheet;
    return build(
      layoutRevision: layoutRevision,
      paged: paged,
      spread: spread,
      curl: curl,
    );
  }

  @override
  Widget sheet(BuildContext context, ReaderItem? item, Widget child) =>
      frame!(item, child);

  @override
  List<Widget> companions(List<_NovelSequenceEntryGlitch> queue) => [
    for (final entry in queue)
      _NovelSequenceSourceGlitch(
        key: ValueKey(entry.chapter.id),
        sequence: this,
        entry: entry,
        active: entry.chapter.id == foreground,
      ),
  ];

  @override
  Widget page(BuildContext context, _NovelSequenceEntryGlitch entry, int part) {
    Widget html(int index) =>
        render!(entry.chapter, entry.content?.$2, entry.parts![index], false);
    if (continuous) return html(part);
    Widget half(int index) => ClipRect(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: html(index),
      ),
    );
    if (!spread) return half(part);
    return Row(
      children: [
        Expanded(child: half(part * 2)),
        const VerticalDivider(width: 1),
        Expanded(
          child: part * 2 + 1 < entry.parts!.length
              ? half(part * 2 + 1)
              : const SizedBox(),
        ),
      ],
    );
  }

  @override
  Widget boundary(
    BuildContext context,
    _NovelSequenceEntryGlitch entry,
    ReaderItemKind kind,
  ) {
    if (kind == ReaderItemKind.end) {
      return NovelChapterBoundaryPageGlitch(
        leading: false,
        chapter: entry.chapter,
        previous: null,
        next: null,
        mangaName: reader.readerController.getMangaName(),
        readerMode: reader._readerMode,
        onProceed: (_) {},
      );
    }
    if (kind != ReaderItemKind.loading) {
      final index = order(entry.chapter.id);
      return NovelChapterBoundaryPageGlitch(
        leading: false,
        chapter: index > 0 ? chapters[index - 1] : reader.chapter,
        previous: null,
        next: entry.chapter,
        mangaName: reader.readerController.getMangaName(),
        readerMode: reader._readerMode,
        onProceed: (_) async {
          if (!await confirmSkippingMissingChapters(
                reader.context,
                reader.readerController,
                entry.chapter,
              ) ||
              disposed) {
            return;
          }
          await go(entry.chapter);
        },
      );
    }
    final page = ShioriReaderBoundary(
      label: entry.chapter.name ?? context.l10n.chapter,
      loading: entry.error == null,
      error: entry.error?.toString(),
      retryLabel: context.l10n.retry,
      onRetry: () {
        entry.error = entry.request = null;
        reader.ref.invalidate(
          novelChapterContentProviderGlitch(entry.chapter.id!),
        );
        if (entry.content != null) prepare(entry);
        rebuild();
      },
    );
    // A failed chapter keeps its taps for Retry; a loading one turns like any page.
    return entry.error == null ? page : ReaderInteractiveRegion(child: page);
  }
}

class _NovelSequenceSourceGlitch extends ConsumerWidget {
  const _NovelSequenceSourceGlitch({
    super.key,
    required this.sequence,
    required this.entry,
    required this.active,
  });
  final _NovelSequenceGlitch sequence;
  final _NovelSequenceEntryGlitch entry;
  final bool active;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = entry.chapter.id == sequence.reader.widget.chapter.id
        ? sequence.reader.widget.result
        : ref.watch(novelChapterContentProviderGlitch(entry.chapter.id!));
    if (value.hasError) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (sequence.disposed || entry.error == value.error) return;
        entry.error = value.error;
        sequence.checkTtsReady();
        sequence.rebuild();
      });
    }
    final data = value.asData?.value;
    if (data == null) return const SizedBox.shrink();
    return NovelTranslateViewGlitch(
      chapter: entry.chapter,
      html: data.$1,
      background:
          !active ||
          (sequence.ttsContinuation.pending &&
              sequence.ttsTarget == entry.chapter.id),
      cacheOnly: !active,
      onReady: (ready, error) {
        entry.translationReady = ready;
        entry.translationError = error;
      },
      builder: (html) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          sequence.accept(entry, (html ?? data.$1, data.$2));
          sequence.checkTtsReady();
        });
        return const SizedBox.shrink();
      },
    );
  }
}
