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

class _NovelSequenceEntryGlitch {
  _NovelSequenceEntryGlitch(this.chapter);
  final Chapter chapter;
  final pagination = NovelPaginationControllerGlitch();
  final index = _NovelTtsIndexGlitch();
  (String, EpubNovel?)? content;
  Object? request, error;
  List<String>? parts;
  List<double> heights = [];
  NovelPaginationResult? pages;
  int generation = 0;
  bool pending = false, confirmed = false;
  bool translationReady = false;
  Object? translationError;
  bool retired = false;
  VoidCallback? deferred;
  void dispose() {
    generation++;
    pagination.dispose();
    releaseReaderImagesGlitch(chapter);
    content = null;
    parts = null;
    pages = null;
    heights = [];
    request = null;
    deferred = null;
    index._source = null;
    index._indexed = null;
  }

  void retire() {
    final count = parts?.length;
    final extents = heights;
    dispose();
    parts = count == null ? null : List.filled(count, '');
    heights = extents;
    pending = false;
    error = null;
    retired = true;
  }
}

class _NovelSequenceGlitch {
  _NovelSequenceGlitch(this.reader, this.update) {
    PaintingBinding.instance.systemFonts.addListener(fontsChanged);
  }
  int fontGeneration = 0;
  void fontsChanged() {
    fontGeneration++;
    rebuild();
  }

  final _NovelWebViewState reader;
  final StateSetter update;
  final list = ListController();
  final entries = <int, _NovelSequenceEntryGlitch>{};
  NovelPreparedChapterGlitch? preparedCache;
  List<(_NovelSequenceEntryGlitch, int)> items = [];
  List<Chapter> chapters = [];
  final keys = <(int, int), GlobalKey>{};
  bool initialized = false, restoring = false, disposed = false;
  bool _scheduled = false;
  bool _builtBoundaryVisible = false;
  bool _restorePending = false;
  (int, int, double, String?, bool, int)? _pendingRestoreAnchor;
  (int, int, double, String?, bool, int)? _restoringAnchor;
  int? _destination;
  double _destinationProgress = 0;
  bool _destinationAnimate = false;
  double width = 0, height = 0;
  BuildContext? layoutContext;
  Object? revision;
  (int, int, double, String?, bool, int)? _layoutAnchor;
  bool continuous = true, doublePage = false;
  Widget Function(Chapter, EpubNovel?, String, bool)? render;
  int get active => reader.chapter.id!;
  late int foreground = active;
  bool get boundaryVisible => _builtBoundaryVisible =
      _destination != null ||
      entries[active]?.error != null ||
      (capture()?.$2 ?? 0) < 0;
  bool get ready => entries[active]?.parts != null;

  int? ttsTarget;
  late final ttsContinuation = NovelTtsContinuationGlitch(
    advance: () async {
      if (disposed || !NovelDefaultsGlitch.current.ttsAutoNext) return false;
      if (!reader.readerController.hasNextChapter) return false;
      ttsTarget = reader.readerController.getNextChapter().id;
      final moved = await reader._novelGoToChapterGlitch(true, fromTts: true);
      checkTtsReady();
      return moved;
    },
    play: (html) async {
      ttsTarget = null;
      final tts = NovelTtsService.instance;
      if (tts.extractParagraphs(html).isEmpty) {
        await tts.stop();
        return;
      }
      try {
        await tts.speak(html);
      } catch (_) {
        await tts.stop();
      }
    },
    stop: () => NovelTtsService.instance.stop(),
  );

  bool ttsCompleted() => ttsContinuation.completed(
    enabled: NovelDefaultsGlitch.current.ttsAutoNext,
    hasNext: reader.readerController.hasNextChapter,
    delaySeconds: NovelDefaultsGlitch.current.ttsNextDelaySeconds,
  );

  bool cancelTts({bool stop = false}) {
    final pending = ttsContinuation.pending;
    if (_destination == ttsTarget) {
      _destination = null;
    }
    ttsTarget = null;
    ttsContinuation.cancel();
    if (stop && pending) NovelTtsService.instance.stop();
    return pending;
  }

  void checkTtsReady() {
    if (disposed || !ttsContinuation.pending || ttsTarget == null) return;
    final entry = entries[ttsTarget];
    if (!NovelDefaultsGlitch.current.ttsAutoNext ||
        entry?.error != null ||
        entry?.translationError != null) {
      ttsContinuation.failed();
    } else if (active == ttsTarget &&
        entry?.translationReady == true &&
        entry?.pending == false &&
        entry?.parts != null) {
      ttsContinuation.ready(entry!.content!.$1);
    }
  }

  void dispose() {
    ttsContinuation.dispose();
    if (novelTtsCompletedGlitch == ttsCompleted) {
      novelTtsCompletedGlitch = null;
      novelTtsCancelGlitch = null;
    }
    disposed = true;
    PaintingBinding.instance.systemFonts.removeListener(fontsChanged);
    for (final entry in entries.values) {
      entry.dispose();
    }
    list.dispose();
  }

  void rebuild() {
    if (_scheduled || disposed) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!disposed && reader.mounted) update(() {});
    });
    WidgetsBinding.instance.ensureVisualUpdate();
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
    final reflowAnchor = entry.chapter.id == active
        ? _layoutAnchor ?? capture(paragraph: true)
        : null;
    final generation = ++entry.generation;
    bool valid() =>
        !disposed && reader.mounted && generation == entry.generation;
    void complete(
      List<String> parts,
      NovelPaginationResult? pages, [
      List<double> heights = const [],
    ]) {
      if (!valid()) return;
      if (reader.isUserDragging) {
        entry.deferred = () => complete(parts, pages, heights);
        return;
      }
      entry.deferred = null;
      final reflow = entry.parts != null;
      final anchor = !reflow
          ? null
          : entry.chapter.id == active
          ? reflowAnchor
          : capture();
      if (reflow && entry.chapter.id == active) _layoutAnchor = null;
      update(() {
        entry.retired = false;
        entry.parts = parts;
        entry.heights = heights;
        entry.pages = pages;
        entry.pending = false;
      });
      if (reflow) restoreAfterBuild(anchor);
      checkTtsReady();
    }

    if (continuous) {
      Future<void>(() async {
        NovelHtmlMeasureGlitch? measure;
        try {
          final parts = await NovelContinuousViewGlitch.chunk(indexed);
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
          if (valid()) {
            update(() {
              entry.error = error;
              entry.pending = false;
            });
            checkTtsReady();
          }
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
          update(() {
            entry.error = StateError('Could not prepare chapter');
            entry.pending = false;
          });
          checkTtsReady();
          return;
        }
        prepared.savePages(key, result, chapterId: entry.chapter.id!);
        complete(result.pages, result);
      }

      final result = entry.pagination.request(
        context: context,
        prepared: prepared.pagesFor(key),
        html: indexed,
        width: doublePage ? (width - 1) / 2 : width,
        height: height,
        pageBuilder: (html) => renderer(entry.chapter, content.$2, html, true),
        onComplete: done,
      );
      if (!entry.pagination.pending) done(result);
    }
  }

  double extentBefore(int index) {
    var extent = 0.0;
    for (var i = 0; i < index; i++) {
      extent += list.extentForIndex(i).$1;
    }
    return extent;
  }

  String normalized(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

  List<RenderParagraph> paragraphs(int id, int part) {
    final result = <RenderParagraph>[];
    void visit(RenderObject object) {
      if (object is RenderParagraph && object.hasSize) result.add(object);
      object.visitChildren(visit);
    }

    final root = keys[(id, part)]?.currentContext?.findRenderObject();
    if (root != null && root.attached) visit(root);
    return result;
  }

  (int, int, double, String?, bool, int)? capture({bool paragraph = false}) {
    if (restoring && _restoringAnchor != null) return _restoringAnchor;
    if (!initialized || items.isEmpty) return null;
    int index;
    double pixel = 0;
    if (continuous) {
      if (!list.isAttached || !reader.scrollController.hasClients) return null;
      index = 0;
      pixel = reader.scrollController.offset;
      while (index < items.length - 1) {
        final extent = list.extentForIndex(index).$1;
        if (pixel < extent) break;
        pixel -= extent;
        index++;
      }
    } else {
      if (!reader.spreadController.hasClients) return null;
      final pages = reader.spreadController as NovelPageControllerGlitch;
      index = ((pages.page ?? 0) + pages.lead).round().clamp(
        0,
        items.length - 1,
      );
    }
    final item = items[index];
    final part = item.$2;
    final htmlIndex = !continuous && doublePage ? part * 2 : part;
    final html = htmlIndex >= 0 && htmlIndex < (item.$1.parts?.length ?? 0)
        ? item.$1.parts![htmlIndex]
        : "";
    final first = paragraph
        ? dom.Document.html(html).querySelector('[data-tts-index]')
        : null;
    var marker = first == null
        ? null
        : 'data-tts-index="${first.attributes['data-tts-index']}"';
    var textOffset =
        int.tryParse(first?.attributes['data-tts-offset'] ?? '') ?? 0;
    // shortcut: composite blocks fall back to a chunk pixel anchor; add DOM render keys if finer reflow is needed.
    var exactParagraph = false;
    if (paragraph && continuous && part >= 0) {
      final root = keys[(item.$1.chapter.id!, part)]?.currentContext
          ?.findRenderObject();
      if (root is RenderBox && root.hasSize) {
        final top = root.localToGlobal(Offset.zero).dy + pixel;
        final visible =
            paragraphs(item.$1.chapter.id!, part)
                .where(
                  (p) => p.localToGlobal(Offset.zero).dy + p.size.height > top,
                )
                .toList()
              ..sort(
                (a, b) => a
                    .localToGlobal(Offset.zero)
                    .dy
                    .compareTo(b.localToGlobal(Offset.zero).dy),
              );
        for (final shown in visible) {
          final text = normalized(shown.text.toPlainText());
          final element = dom.Document.html(html)
              .querySelectorAll('[data-tts-index]')
              .firstWhereOrNull((e) => normalized(e.text) == text);
          if (element != null && text.isNotEmpty) {
            marker = 'data-tts-index="${element.attributes['data-tts-index']}"';
            textOffset =
                int.tryParse(element.attributes['data-tts-offset'] ?? '') ?? 0;
            pixel = top - shown.localToGlobal(Offset.zero).dy;
            exactParagraph = true;
            break;
          }
        }
      }
    }
    return (
      item.$1.chapter.id!,
      part,
      pixel,
      marker,
      exactParagraph,
      textOffset,
    );
  }

  void restoreAfterBuild((int, int, double, String?, bool, int)? anchor) {
    if (restoring) {
      _restorePending = true;
      _pendingRestoreAnchor ??= _restoringAnchor ?? anchor;
      return;
    }
    restoring = true;
    _restoringAnchor = anchor;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (disposed || !reader.mounted) return;
      if (reader.isUserDragging) {
        restoring = false;
        _restorePending = false;
        _pendingRestoreAnchor = null;
        _restoringAnchor = null;
        return;
      }
      int? arrived;
      if (!initialized || _destination != null) {
        final id = _destination ?? active;
        final entry = entries[id];
        if (entry?.parts != null) {
          final progress = _destination == null
              ? double.tryParse(reader._novelInitialProgressGlitch ?? '') ?? 0
              : _destinationProgress;
          _jump(id, progress, animate: _destinationAnimate);
          arrived = id;
          initialized = true;
        }
      } else if (anchor != null) {
        var part = anchor.$2;
        final parts = entries[anchor.$1]?.parts;
        if (part == -2 && parts != null) {
          final previous =
              chapters.indexWhere((c) => c.id == anchor.$1) <
              chapters.indexWhere((c) => c.id == active);
          part = previous
              ? (continuous || !doublePage
                    ? parts.length - 1
                    : (parts.length - 1) ~/ 2)
              : 0;
        }
        if (anchor.$4 != null && parts != null) {
          var found = -1;
          var closest = -1;
          for (var i = 0; i < parts.length; i++) {
            if (!parts[i].contains(anchor.$4!)) continue;
            for (final element in dom.Document.html(
              parts[i],
            ).querySelectorAll('[${anchor.$4}]')) {
              final start =
                  int.tryParse(element.attributes['data-tts-offset'] ?? '') ??
                  0;
              if (start <= anchor.$6 && start > closest) {
                found = i;
                closest = start;
              }
            }
          }
          if (found >= 0) part = !continuous && doublePage ? found ~/ 2 : found;
        }
        final index = items.indexWhere(
          (item) => item.$1.chapter.id == anchor.$1 && item.$2 == part,
        );
        if (index >= 0) {
          reveal(index, pixel: anchor.$5 ? 0 : anchor.$3);
          if (anchor.$5 && continuous && parts != null && anchor.$4 != null) {
            final html = parts[part];
            final text = normalized(
              dom.Document.html(html).querySelector('[${anchor.$4}]')?.text ??
                  '',
            );
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (disposed ||
                  !reader.mounted ||
                  reader.isUserDragging ||
                  !reader.scrollController.hasClients) {
                return;
              }
              final shown = paragraphs(anchor.$1, part).firstWhereOrNull(
                (p) => normalized(p.text.toPlainText()) == text,
              );
              final viewport = reader
                  .scrollController
                  .position
                  .context
                  .notificationContext
                  ?.findRenderObject();
              if (shown != null && viewport is RenderBox && viewport.hasSize) {
                final scroll = reader.scrollController;
                final delta =
                    shown.localToGlobal(Offset.zero).dy -
                    viewport.localToGlobal(Offset.zero).dy +
                    anchor.$3;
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
        }
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (disposed || !reader.mounted) return;
        if (_restorePending) {
          _restorePending = false;
          restoring = false;
          final pending = _pendingRestoreAnchor;
          _pendingRestoreAnchor = null;
          restoreAfterBuild(pending);
          return;
        }
        if (_destination == arrived) {
          _destination = null;
        }
        restoring = false;
        _restoringAnchor = null;
        positionChanged();
        if (initialized) {
          reader.scrolled = reader.scrollRestoreScheduled = true;
          novelChapterReadyGlitch(reader.context, reader.widget.chapter.id!);
        }
        if (_destination != null) rebuild();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });
  }

  void reveal(int index, {double pixel = 0, bool animate = false}) {
    if (continuous) {
      if (!list.isAttached || !reader.scrollController.hasClients) return;
      if (animate && !ShioriMotion.reducedOf(reader.context)) {
        list.animateToItem(
          index: index,
          scrollController: reader.scrollController,
          alignment: 0,
          duration: (_) => ShioriMotion.readerTurn,
          curve: (_) => ShioriMotion.readerCurve,
        );
      } else {
        // Item-index reveal corrections can outlive a chapter prepend or prune.
        reader.scrollController.jumpTo(extentBefore(index) + pixel);
      }
    } else if (reader.spreadController.hasClients) {
      final pages = reader.spreadController as NovelPageControllerGlitch;
      final local = index - pages.lead;
      if (animate && !ShioriMotion.reducedOf(reader.context)) {
        pages.animateToPage(
          local,
          duration: ShioriMotion.readerTurn,
          curve: ShioriMotion.readerCurve,
        );
      } else {
        pages.jumpToPage(local);
      }
    }
  }

  void jump(int id, double progress, {bool animate = false}) {
    if (!reader.isUserDragging && !restoring) {
      _jump(id, progress, animate: animate);
      return;
    }
    _destination = id;
    _destinationProgress = progress;
    _destinationAnimate = animate;
    final scroll = continuous
        ? reader.scrollController
        : reader.spreadController;
    if (reader.isUserDragging && scroll.hasClients) {
      scroll.jumpTo(scroll.offset);
    }
    restoreAfterBuild(null);
  }

  void _jump(int id, double progress, {bool animate = false}) {
    final entry = entries[id];
    final parts = entry?.parts;
    if (entry == null || parts == null) return;
    if (continuous && list.isAttached) {
      final indices = [
        for (var i = 0; i < items.length; i++)
          if (identical(items[i].$1, entry) && items[i].$2 >= 0) i,
      ];
      if (indices.isEmpty) return;
      final extents = [for (final i in indices) list.extentForIndex(i).$1];
      var target =
          max(0.0, extents.fold(0.0, (a, b) => a + b) - height) *
          progress.clamp(0, 1);
      for (var i = 0; i < indices.length; i++) {
        if (target < extents[i] || i == indices.length - 1) {
          reveal(indices[i], pixel: target, animate: animate && target == 0);
          return;
        }
        target -= extents[i];
      }
      return;
    }
    final count = continuous
        ? parts.length
        : doublePage
        ? (parts.length / 2).ceil()
        : parts.length;
    final part = (progress.clamp(0, 1) * max(0, count - 1)).round();
    final index = items.indexWhere(
      (item) => identical(item.$1, entry) && item.$2 == part,
    );
    if (index >= 0) reveal(index, animate: animate);
  }

  List<(dom.Element, RenderParagraph)> ttsBlocks(int part) {
    final shown = paragraphs(active, part);
    if (shown.isEmpty) return [];
    final texts = [for (final p in shown) normalized(p.text.toPlainText())];
    final result = <(dom.Element, RenderParagraph)>[];
    var from = 0;
    for (final block in dom.Document.html(
      entries[active]!.parts![part],
    ).querySelectorAll('[data-tts-index]')) {
      final text = normalized(block.text);
      final at = text.isEmpty ? -1 : texts.indexOf(text, from);
      if (at < 0) continue;
      result.add((block, shown[at]));
      from = at + 1;
    }
    return result;
  }

  Iterable<String> ttsPages() {
    final anchor = capture();
    final parts = entries[active]?.parts;
    if (anchor == null || anchor.$1 != active || anchor.$2 < 0) return [];
    return (parts ?? []).skip(doublePage ? anchor.$2 * 2 : anchor.$2);
  }

  (int, int)? ttsStart(int? paused) {
    final anchor = capture();
    final parts = entries[active]?.parts;
    if (anchor == null ||
        anchor.$1 != active ||
        anchor.$2 < 0 ||
        parts == null) {
      return null;
    }
    dom.Element? first;
    var following = parts.skip(anchor.$2);
    if (continuous) {
      final root = keys[(active, anchor.$2)]?.currentContext
          ?.findRenderObject();
      if (root is! RenderBox || !root.hasSize) return null;
      final top = root.localToGlobal(Offset.zero).dy + anchor.$3;
      double y(RenderParagraph p) => p.localToGlobal(Offset.zero).dy;
      final shown = [
        for (var part = 0; part < parts.length; part++)
          for (final (block, p) in ttsBlocks(part))
            if (y(p) + p.size.height > top && y(p) < top + height) block,
      ];
      if (shown.any((b) => b.attributes['data-tts-index'] == '$paused')) {
        return null;
      }
      first = shown.firstOrNull;
    } else {
      following = ttsPages();
      if (following
          .take(doublePage ? 2 : 1)
          .any((html) => html.contains('data-tts-index="$paused"'))) {
        return null;
      }
    }
    first ??= following
        .map(
          (html) => dom.Document.html(html).querySelector('[data-tts-index]'),
        )
        .nonNulls
        .firstOrNull;
    if (first == null) return null;
    int number(String name) => int.tryParse(first!.attributes[name] ?? '') ?? 0;
    return (
      number('data-tts-index'),
      max(0, number('data-tts-offset') - number('data-tts-leading')),
    );
  }

  void paragraph(int block) {
    final entry = entries[active];
    final marker = 'data-tts-index="$block"';
    final part =
        entry?.parts?.indexWhere((html) => html.contains(marker)) ?? -1;
    if (part < 0) return;
    if (!continuous) {
      if (ttsPages().take(doublePage ? 2 : 1).any((h) => h.contains(marker))) {
        return;
      }
    } else if (reader.scrollController.hasClients) {
      final scroll = reader.scrollController;
      final shown = ttsBlocks(
        part,
      ).firstWhereOrNull((b) => b.$1.attributes['data-tts-index'] == '$block');
      final viewport = scroll.position.context.notificationContext
          ?.findRenderObject();
      if (shown != null && viewport is RenderBox && viewport.hasSize) {
        final target =
            (scroll.offset +
                    shown.$2.localToGlobal(Offset.zero).dy -
                    viewport.localToGlobal(Offset.zero).dy)
                .clamp(
                  scroll.position.minScrollExtent,
                  scroll.position.maxScrollExtent,
                );
        if (ShioriMotion.reducedOf(reader.context)) {
          scroll.jumpTo(target);
        } else {
          scroll.animateTo(
            target,
            duration: ShioriMotion.readerTurn,
            curve: ShioriMotion.readerCurve,
          );
        }
        return;
      }
      if (paragraphs(active, part).isNotEmpty) return;
    }
    final local = !continuous && doublePage ? part ~/ 2 : part;
    final index = items.indexWhere(
      (item) => item.$1.chapter.id == active && item.$2 == local,
    );
    if (index >= 0) reveal(index, animate: true);
  }

  void settled() {
    WidgetsBinding.instance.addPostFrameCallback((_) => positionChanged());
    if (foreground != active) {
      foreground = active;
      downloadAheadGlitch(reader.context, active);
    }
    for (final entry in entries.values.toList()) {
      entry.deferred?.call();
    }
    rebuild();
  }

  void cancelNavigation() {
    cancelTts(stop: true);
    _destination = null;
  }

  Future<void> go(
    Chapter target, {
    double progress = 0,
    bool fromTts = false,
  }) async {
    if (!fromTts) cancelTts(stop: true);
    if (disposed || _destination == target.id) return;
    _destination = null;
    entries
            .putIfAbsent(target.id!, () => _NovelSequenceEntryGlitch(target))
            .confirmed =
        true;
    if (entries[target.id]?.parts != null) {
      final distance =
          chapters.indexWhere((c) => c.id == target.id) -
          chapters.indexWhere((c) => c.id == active);
      jump(target.id!, progress, animate: distance.abs() <= 1);
      return;
    }
    _destination = target.id;
    _destinationProgress = progress;
    _destinationAnimate = false;
    entries.putIfAbsent(target.id!, () => _NovelSequenceEntryGlitch(target));
    rebuild();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (disposed || _destination != target.id) return;
      final index = items.indexWhere(
        (item) => item.$1.chapter.id == target.id && item.$2 == -2,
      );
      if (index >= 0) reveal(index, animate: true);
    });
  }

  void positionChanged([int? raw]) {
    if (disposed ||
        restoring ||
        _destination != null ||
        !initialized ||
        items.isEmpty) {
      return;
    }
    final anchor = raw == null ? capture() : null;
    final index =
        raw ??
        (anchor == null
            ? -1
            : items.indexWhere(
                (item) =>
                    item.$1.chapter.id == anchor.$1 && item.$2 == anchor.$2,
              ));
    if (index < 0 || index >= items.length) return;
    final (entry, part) = items[index];
    if (_builtBoundaryVisible != (part < 0)) rebuild();
    if (part < 0 || entry.parts == null || entry.retired) return;
    if (entry.chapter.id != active) activate(entry);
    final first = items.indexWhere(
      (item) => identical(item.$1, entry) && item.$2 == 0,
    );
    if (reader.spreadController case final NovelPageControllerGlitch pages) {
      pages.lead = first;
    }
    reader.cachedPagination = entry.pages;
    reader.ttsTotalBlocks = entry.index.read(entry.content!.$1).$2;
    reader.currentSpreadIndex = part;
    double progress;
    if (continuous && list.isAttached && reader.scrollController.hasClients) {
      final last = items.lastIndexWhere(
        (item) => identical(item.$1, entry) && item.$2 >= 0,
      );
      final start = extentBefore(first);
      final end = extentBefore(last) + list.extentForIndex(last).$1;
      final extent = max(1.0, end - start - height);
      progress = ((reader.scrollController.offset - start) / extent).clamp(
        0,
        1,
      );
    } else {
      progress = doublePage
          ? entry.pages!.progressForSpread(part)
          : entry.pages!.progressForPage(part);
    }
    reader.offset = progress;
    reader.maxOffset = 1;
    reader.readerController.setChapterOffset(progress, 1, false);
    reader.rebuildDetail.add(progress);
    checkTtsReady();
  }

  void activate(_NovelSequenceEntryGlitch entry) {
    reader._saveNovelProgressGlitch();
    entry.translationReady = false;
    if (!ttsContinuation.pending || entry.chapter.id != ttsTarget) {
      NovelTtsService.instance.stop();
    }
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
    reader._readingStopwatch.reset();
    if (!reader._novelSuspendedGlitch) reader._readingStopwatch.start();
    if (!reader.isUserDragging) {
      foreground = active;
      downloadAheadGlitch(reader.context, active);
    }
    rebuild();
  }

  Widget build({
    required Object layoutRevision,
    required bool paged,
    required bool spread,
    required Widget Function(Chapter, EpubNovel?, String, bool) builder,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      layoutContext = context;
      preparedCache = reader.ref.read(novelPreparedChapterProviderGlitch);
      final nextRevision = (
        layoutRevision,
        fontGeneration,
        constraints.maxWidth,
        constraints.maxHeight,
        paged,
        spread,
        MediaQuery.textScalerOf(context),
        MediaQuery.devicePixelRatioOf(context),
        Directionality.of(context),
        Theme.of(context),
        DefaultTextStyle.of(context).style,
      );
      final changed = revision != nextRevision;
      final anchor = changed ? capture(paragraph: true) : null;
      if (changed && anchor != null) _layoutAnchor = anchor;
      width = constraints.maxWidth;
      height = constraints.maxHeight;
      continuous = !paged;
      doublePage = spread;
      revision = nextRevision;
      render = builder;
      chapters = reader.readerController.getManga().getChapterListForReading(
        current: reader.chapter,
      );
      final current = chapters.indexWhere((chapter) => chapter.id == active);
      final nearby = current < 0
          ? [reader.chapter]
          : chapters.sublist(
              max(0, current - 1),
              min(chapters.length, current + 2),
            );
      for (final chapter in nearby) {
        if (reader.isUserDragging &&
            entries.length >= 3 &&
            !entries.containsKey(chapter.id)) {
          continue;
        }
        entries.putIfAbsent(
          chapter.id!,
          () => _NovelSequenceEntryGlitch(chapter),
        );
      }
      final retained = {
        ...nearby.map((c) => c.id),
        if (_destination != null) _destination,
      };
      for (final id in entries.keys.toList()) {
        if (reader.isUserDragging && !retained.contains(id)) {
          final visible = keys.entries.any((key) {
            if (key.key.$1 != id) return false;
            final box = key.value.currentContext?.findRenderObject();
            if (box is! RenderBox || !box.attached || !box.hasSize) {
              return false;
            }
            final rect = box.localToGlobal(Offset.zero) & box.size;
            final viewport = context.findRenderObject();
            return viewport is RenderBox &&
                viewport.hasSize &&
                rect.overlaps(
                  viewport.localToGlobal(Offset.zero) & viewport.size,
                );
          });
          final entry = entries[id]!;
          if (!visible && !entry.retired) {
            if (continuous && list.isAttached) {
              entry.heights = [
                for (var index = 0; index < items.length; index++)
                  if (identical(items[index].$1, entry) && items[index].$2 >= 0)
                    list.extentForIndex(index).$1,
              ];
            }
            entry.retire();
            preparedCache?.discardChapter(id);
          }
        }
        if (!reader.isUserDragging && !retained.contains(id)) {
          entries.remove(id)!.dispose();
          preparedCache?.discardChapter(id);
          keys.removeWhere((key, _) => key.$1 == id);
        }
      }
      final sources = [
        entries[active]!,
        ...entries.values.where(
          (entry) =>
              entry.chapter.id != active &&
              (!entry.retired || retained.contains(entry.chapter.id)),
        ),
      ];
      if (changed) {
        for (final entry in sources) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!disposed) prepare(entry);
          });
        }
      }
      final ordered = entries.values.toList()
        ..sort(
          (a, b) => chapters
              .indexWhere((c) => c.id == a.chapter.id)
              .compareTo(chapters.indexWhere((c) => c.id == b.chapter.id)),
        );
      final oldAnchor = capture();
      final nextItems = <(_NovelSequenceEntryGlitch, int)>[];
      for (final entry in ordered) {
        final blocked =
            !entry.confirmed &&
            chapters.indexWhere((c) => c.id == entry.chapter.id) > current &&
            missingNumbersBetween(
                  reader.readerController.getMangaName(),
                  reader.chapter,
                  entry.chapter,
                  chapters,
                ).numberCount >
                0;
        if (blocked) {
          nextItems.add((entry, -3));
          continue;
        }

        if (nextItems.isNotEmpty &&
            !NovelDefaultsGlitch.current.skipChapterPage) {
          nextItems.add((entry, -1));
        }
        final parts = entry.parts;
        if (parts == null) {
          nextItems.add((entry, -2));
        } else {
          final count = paged && spread
              ? (parts.length / 2).ceil()
              : parts.length;
          for (var i = 0; i < count; i++) {
            nextItems.add((entry, i));
          }
          if (entry.error != null) nextItems.add((entry, -2));
        }
      }
      if (ordered.isNotEmpty &&
          ordered.last.chapter.id == chapters.lastOrNull?.id &&
          !NovelDefaultsGlitch.current.skipChapterPage) {
        nextItems.add((ordered.last, -4));
      }
      final structureChanged = !const ListEquality<Object>().equals(
        items,
        nextItems,
      );
      final oldIndex = oldAnchor == null
          ? -1
          : items.indexWhere(
              (item) =>
                  item.$1.chapter.id == oldAnchor.$1 && item.$2 == oldAnchor.$2,
            );
      final oldItems = items;
      items = nextItems;
      if (continuous && structureChanged && list.isAttached) {
        var prefix = 0;
        while (prefix < oldItems.length &&
            prefix < items.length &&
            oldItems[prefix] == items[prefix]) {
          prefix++;
        }
        var suffix = 0;
        while (suffix < oldItems.length - prefix &&
            suffix < items.length - prefix &&
            oldItems[oldItems.length - 1 - suffix] ==
                items[items.length - 1 - suffix]) {
          suffix++;
        }
        for (var i = oldItems.length - suffix - 1; i >= prefix; i--) {
          list.removeItem(i);
        }
        for (var i = prefix; i < items.length - suffix; i++) {
          list.addItem(i);
        }
      }
      final newIndex = oldAnchor == null
          ? -1
          : items.indexWhere(
              (item) =>
                  item.$1.chapter.id == oldAnchor.$1 && item.$2 == oldAnchor.$2,
            );
      if (changed ||
          !initialized ||
          (_destination != null && entries[_destination]?.parts != null) ||
          (structureChanged && (continuous || oldIndex != newIndex))) {
        restoreAfterBuild(anchor ?? oldAnchor);
      }
      Widget item(BuildContext context, int index) {
        final (entry, part) = items[index];
        final child = entry.retired && part >= 0
            ? SizedBox(
                height: part < entry.heights.length
                    ? entry.heights[part]
                    : height,
                child: const Center(child: ShioriLoading()),
              )
            : part < 0
            ? part == -4
                  ? NovelChapterBoundaryPageGlitch(
                      leading: false,
                      chapter: entry.chapter,
                      previous: null,
                      next: null,
                      mangaName: reader.readerController.getMangaName(),
                      readerMode: reader._readerMode,
                      onProceed: (_) {},
                    )
                  : boundary(entry, part == -1 || part == -3)
            : paged && spread
            ? Row(
                children: [
                  Expanded(
                    child: ClipRect(
                      child: SingleChildScrollView(
                        physics: const NeverScrollableScrollPhysics(),
                        child: builder(
                          entry.chapter,
                          entry.content?.$2,
                          entry.parts![part * 2],
                          false,
                        ),
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: part * 2 + 1 < entry.parts!.length
                        ? ClipRect(
                            child: SingleChildScrollView(
                              physics: const NeverScrollableScrollPhysics(),
                              child: builder(
                                entry.chapter,
                                entry.content?.$2,
                                entry.parts![part * 2 + 1],
                                false,
                              ),
                            ),
                          )
                        : const SizedBox(),
                  ),
                ],
              )
            : builder(
                entry.chapter,
                entry.content?.$2,
                entry.parts![part],
                false,
              );
        return KeyedSubtree(
          key: keys.putIfAbsent((entry.chapter.id!, part), GlobalKey.new),
          child: part < 0
              ? SizedBox(height: height, child: child)
              : paged
              ? ClipRect(
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    child: child,
                  ),
                )
              : child,
        );
      }

      return Stack(
        fit: StackFit.expand,
        children: [
          if (!ready && !initialized)
            boundary(entries[active]!, false)
          else if (paged)
            PageView.builder(
              controller: reader.spreadController,
              reverse: reader._readerMode.isRTL,
              scrollDirection: reader._readerMode.isVertical
                  ? Axis.vertical
                  : Axis.horizontal,
              physics: novelPagePhysicsGlitch(reader._readerMode),
              itemCount: items.length,
              onPageChanged: positionChanged,
              findChildIndexCallback: (key) {
                final index = items.indexWhere(
                  (item) => keys[(item.$1.chapter.id!, item.$2)] == key,
                );
                return index < 0 ? null : index;
              },
              itemBuilder: item,
            )
          else
            NotificationListener<ScrollMetricsNotification>(
              onNotification: (notification) {
                if (notification.depth == 0) positionChanged();
                return false;
              },
              child: SuperListView.builder(
                listController: list,
                padding: EdgeInsets.zero,
                addAutomaticKeepAlives: false,
                findChildIndexCallback: (key) {
                  final index = items.indexWhere(
                    (item) => keys[(item.$1.chapter.id!, item.$2)] == key,
                  );
                  return index < 0 ? null : index;
                },
                extentEstimation: (index, _) {
                  if (index == null) return 0;
                  final (entry, part) = items[index];
                  return part >= 0 && part < entry.heights.length
                      ? entry.heights[part]
                      : height;
                },
                controller: reader.scrollController,
                physics: const BouncingScrollPhysics(),
                itemCount: items.length,
                itemBuilder: item,
              ),
            ),
          for (final entry in sources)
            _NovelSequenceSourceGlitch(
              key: ValueKey(entry.chapter.id),
              sequence: this,
              entry: entry,
              active: entry.chapter.id == foreground,
            ),
        ],
      );
    },
  );

  Widget boundary(_NovelSequenceEntryGlitch entry, bool separator) {
    final context = reader.context;
    void retry() {
      entry.error = entry.request = null;
      reader.ref.invalidate(
        novelChapterContentProviderGlitch(entry.chapter.id!),
      );
      if (entry.content != null) prepare(entry);
      rebuild();
    }

    if (separator) {
      final index = chapters.indexWhere(
        (chapter) => chapter.id == entry.chapter.id,
      );
      final previous = index > 0 ? chapters[index - 1] : reader.chapter;
      return NovelChapterBoundaryPageGlitch(
        leading: false,
        chapter: previous,
        previous: null,
        next: entry.chapter,
        mangaName: reader.readerController.getMangaName(),
        readerMode: reader._readerMode,
        onProceed: (_) async {
          if (!await confirmSkippingMissingChapters(
                context,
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
    return ShioriReaderBoundary(
      label: entry.chapter.name ?? context.l10n.chapter,
      loading: !separator && entry.error == null,
      error: entry.error?.toString(),
      retryLabel: context.l10n.retry,
      onRetry: retry,
    );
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
