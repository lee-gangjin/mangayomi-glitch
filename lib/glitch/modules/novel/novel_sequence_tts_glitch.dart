part of '../../../modules/novel/novel_reader_view.dart';

/// Reading aloud on the reader sequence: where it starts, the page it follows, and the chapter it moves on to.
mixin _NovelSequenceTtsGlitch
    on ReaderSequence<_NovelSequenceEntryGlitch>, _NovelTtsAwayGlitch {
  List<RenderParagraph> paragraphs(int id, int part);
  String normalized(String text);

  int? ttsTarget;
  late final NovelTtsContinuationGlitch
  ttsContinuation = NovelTtsContinuationGlitch(
    advance: () async {
      if (disposed || !NovelDefaultsGlitch.current.ttsAutoNext) return false;
      if (ttsAway) {
        final html = await ttsBackground.advance(reader.chapter);
        if (html == null || disposed) return false;
        ttsContinuation.ready(html);
        if (WidgetsBinding.instance.framesEnabled) ttsForeground();
        return true;
      }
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

  bool ttsCompleted() {
    final pending = ttsContinuation.completed(
      enabled: NovelDefaultsGlitch.current.ttsAutoNext,
      hasNext: ttsController.hasNextChapter,
      delaySeconds: NovelDefaultsGlitch.current.ttsNextDelaySeconds,
    );
    if (pending && NovelDefaultsGlitch.current.ttsBackground) {
      NovelTtsSessionGlitch.hold();
    }
    return pending;
  }

  bool cancelTts({bool stop = false}) {
    final pending = ttsContinuation.pending;
    if (destination == ttsTarget) {
      destination = null;
    }
    ttsTarget = null;
    ttsContinuation.cancel();
    ttsBackground.cancel();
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
    if (anchor == null ||
        anchor.item.chapter != active ||
        anchor.item.kind != ReaderItemKind.page) {
      return [];
    }
    return (parts ?? []).skip(spread ? anchor.item.part * 2 : anchor.item.part);
  }

  (int, int)? ttsStart(int? paused) {
    final anchor = capture();
    final parts = entries[active]?.parts;
    if (anchor == null ||
        anchor.item.chapter != active ||
        anchor.item.kind != ReaderItemKind.page ||
        parts == null) {
      return null;
    }
    dom.Element? first;
    var following = parts.skip(anchor.item.part);
    if (continuous) {
      final root = keys[anchor.item]?.currentContext?.findRenderObject();
      if (root is! RenderBox || !root.hasSize) return null;
      final top = root.localToGlobal(Offset.zero).dy + anchor.pixel;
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
          .take(spread ? 2 : 1)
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
      if (ttsPages().take(spread ? 2 : 1).any((h) => h.contains(marker))) {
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
    final local = !continuous && spread ? part ~/ 2 : part;
    reveal((
      chapter: active,
      kind: ReaderItemKind.page,
      part: local,
    ), animate: true);
  }
}
