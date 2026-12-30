import 'package:material_ui/material_ui.dart'; // GLITCH

import 'dart:async'; // GLITCH

import 'package:html/parser.dart' as parser; // GLITCH
import 'package:html/dom.dart' as dom; // GLITCH
import 'package:flutter/scheduler.dart'; // GLITCH
import 'package:flutter/foundation.dart'; // GLITCH

import 'dart:math' as math; // GLITCH

import 'package:flutter/widgets.dart'; // GLITCH
import 'package:flutter/rendering.dart'; // GLITCH

/// Result of novel pagination containing pages, spreads, and mapping utilities.
class NovelPaginationResult {
  final List<String> pages;
  final Map<int, int> blockToPageMap;
  final int totalBlocks;

  const NovelPaginationResult({
    required this.pages,
    required this.blockToPageMap,
    required this.totalBlocks,
  });

  int get pageCount => pages.length;
  int get spreadCount => (pageCount / 2).ceil();

  String pageLabelForSpread(int spreadIndex) {
    if (pageCount == 0) return '0 / 0';
    final p1 = spreadIndex * 2 + 1;
    final p2 = p1 + 1;
    if (p2 <= pageCount) {
      return '$p1-$p2 / $pageCount';
    }
    return '$p1 / $pageCount';
  }

  String spreadLabelForSpread(int spreadIndex) {
    if (pageCount == 0) return '0';
    final p1 = spreadIndex * 2 + 1;
    final p2 = p1 + 1;
    if (p2 <= pageCount) {
      return '$p1-$p2';
    }
    return '$p1';
  }

  double progressForSpread(int spreadIndex) {
    if (pageCount <= 1) return 0.0;
    return ((spreadIndex * 2) / pageCount).clamp(0.0, 1.0);
  }

  String pageLabelForIndex(int pageIndex) {
    if (pageCount == 0) return '0 / 0';
    return '${pageIndex + 1} / $pageCount';
  }

  int pageForProgress(double progress) {
    if (pageCount <= 1) return 0;
    final targetPage = (progress * (pageCount - 1)).round();
    return targetPage.clamp(0, pageCount - 1);
  }

  double progressForPage(int pageIndex) {
    if (pageCount <= 1) return 0.0;
    return (pageIndex / (pageCount - 1)).clamp(0.0, 1.0);
  }
}

// GLITCH
class NovelHtmlMeasureGlitch {
  NovelHtmlMeasureGlitch(this.context, this.width)
    : _focus = FocusManager(),
      _root = RenderConstrainedBox(
        additionalConstraints: BoxConstraints.tightFor(width: width),
      ) {
    _owner = BuildOwner(focusManager: _focus);
    _root.layout(BoxConstraints.tightFor(width: width));
    _root.attach(_pipeline);
  }

  final BuildContext context;
  final double width;
  final FocusManager _focus;
  final PipelineOwner _pipeline = PipelineOwner();
  final RenderConstrainedBox _root;
  late final BuildOwner _owner;
  RenderObjectToWidgetElement<RenderBox>? _element;

  double measure(Widget child) {
    final widget = MediaQuery(
      data: MediaQuery.of(context),
      child: Directionality(
        textDirection: Directionality.of(context),
        child: InheritedTheme.captureAll(context, child),
      ),
    );
    _element = RenderObjectToWidgetAdapter<RenderBox>(
      container: _root,
      child: widget,
    ).attachToRenderTree(_owner, _element);
    _owner.buildScope(_element!);
    _pipeline.flushLayout();
    _owner.finalizeTree();
    return _root.size.height;
  }

  void dispose() {
    if (_element != null) {
      _element = RenderObjectToWidgetAdapter<RenderBox>(container: _root)
          .attachToRenderTree(_owner, _element);
      _owner.buildScope(_element!);
      _owner.finalizeTree();
    }
    _root.detach();
    _root.dispose();
    _pipeline.dispose();
    _focus.dispose();
  }
}

// GLITCH
Future<NovelPaginationResult> paginateNovelMeasuredGlitch({
  required BuildContext context,
  required String html,
  required double width,
  required double height,
  required Widget Function(String) pageBuilder,
  bool Function()? cancelled,
  bool Function()? busy,
}) async {
  final (document, ranges, emptyChildren, textOffsets, joined, length) =
      await compute(_prepareNovelGlitch, html);
  if (cancelled?.call() ?? false) throw StateError('Pagination cancelled');
  final body = document.body!;
  if (length == 0) {
    return NovelPaginationResult(
      pages: [html],
      blockToPageMap: {},
      totalBlocks: 0,
    );
  }

  final headHtml = document.head?.outerHtml ?? '';
  final leading = <dom.Element, int>{};
  final cursors = <dom.Node, int>{};
  dom.Node? slice(dom.Node node, int start, int end) {
    final (from, to) = ranges[node]!;
    if (from == to) return node.clone(true);
    if (to <= start || from >= end) return null;
    if (node is dom.Text) {
      return dom.Text(
        node.data.substring(
          textOffsets[math.max(start, from)] - textOffsets[from],
          textOffsets[math.min(to, end)] - textOffsets[from],
        ),
      );
    }
    final copy = node.clone(false);
    if (node is dom.Element &&
        copy is dom.Element &&
        node.attributes.containsKey('data-tts-index')) {
      copy.attributes['data-tts-offset'] =
          '${textOffsets[start.clamp(from, to)] - textOffsets[from]}';
      final spaces = leading.putIfAbsent(node, () {
        final text = node.text;
        return text.length - text.trimLeft().length;
      });
      copy.attributes['data-tts-leading'] = '$spaces';
    }
    final children = node.nodes;
    final empty = emptyChildren[node] ?? const <dom.Node>[];
    for (final child in empty) {
      if (ranges[child]!.$1 > start) break;
      copy.append(child.clone(true));
    }
    var i = cursors[node] ?? 0;
    while (i < children.length && ranges[children[i]]!.$2 <= start) {
      i++;
    }
    cursors[node] = i;
    for (; i < children.length; i++) {
      final child = children[i];
      if (ranges[child]!.$1 >= end) break;
      copy.append(slice(child, start, end)!);
    }
    for (final child in empty) {
      if (ranges[child]!.$1 >= end) copy.append(child.clone(true));
    }
    return copy;
  }

  final pages = <String>[];
  final blockMap = <int, int>{};
  var totalBlocks = 0;
  final measurer = NovelHtmlMeasureGlitch(context, width);
  final limit = height - 1 / MediaQuery.devicePixelRatioOf(context);
  final budget = Stopwatch()..start();
  try {
    var start = 0;
    while (start < length) {
      if (cancelled?.call() ?? false) throw StateError('Pagination cancelled');
      (int, String, dom.Element)? best;
      (int, String, dom.Element) fragment(int end) {
        final pageBody = slice(body, start, end) as dom.Element;
        return (end, '<html>$headHtml${pageBody.outerHtml}</html>', pageBody);
      }

      Future<bool> fits(int end) async {
        // A page turn in progress keeps its frames: measuring waits for it.
        while (busy?.call() ?? false) {
          if (cancelled?.call() ?? false) {
            throw StateError('Pagination cancelled');
          }
          await SchedulerBinding.instance.endOfFrame;
          budget.reset();
        }
        if (budget.elapsedMilliseconds >= 4) {
          await Future<void>.delayed(Duration.zero);
          budget.reset();
        }
        if (cancelled?.call() ?? false) {
          throw StateError('Pagination cancelled');
        }
        final candidate = fragment(end);
        if (measurer.measure(pageBuilder(candidate.$2)) > limit) return false;
        best = candidate;
        return true;
      }

      var low = start;
      var high = math.min(length, start + 128);
      while (await fits(high)) {
        low = high;
        if (high == length) break;
        high = math.min(length, start + (high - start) * 2);
      }
      while (high - low > 1) {
        final mid = low + (high - low) ~/ 2;
        if (await fits(mid)) {
          low = mid;
        } else {
          high = mid;
        }
      }
      var end = math.max(start + 1, low);
      // A page ends between words; a word longer than the page still splits.
      var gap = end;
      while (gap > start && gap < length && joined[gap]) {
        gap--;
      }
      if (gap > start) end = gap;
      final (_, page, pageBody) = best?.$1 == end ? best! : fragment(end);
      for (final element in pageBody.querySelectorAll('[data-tts-index]')) {
        final block = int.tryParse(element.attributes['data-tts-index'] ?? '');
        if (block != null) {
          blockMap.putIfAbsent(block, () => pages.length);
          totalBlocks = math.max(totalBlocks, block + 1);
        }
      }
      pages.add(page);
      start = end;
      await Future<void>.delayed(Duration.zero);
    }
  } finally {
    measurer.dispose();
  }
  return NovelPaginationResult(
    pages: pages,
    blockToPageMap: blockMap,
    totalBlocks: totalBlocks,
  );
}

(
  dom.Document,
  Map<dom.Node, (int, int)>,
  Map<dom.Node, List<dom.Node>>,
  List<int>,
  List<bool>,
  int,
)
_prepareNovelGlitch(String html) {
  final document = parser.parse(html);
  final body = document.body!;
  final ranges = <dom.Node, (int, int)>{};
  final emptyChildren = <dom.Node, List<dom.Node>>{};
  var length = 0;
  final textOffsets = <int>[0];
  final joined = <bool>[];
  final word = RegExp(r"[\p{L}\p{N}\p{M}'’]", unicode: true);
  final breakable = RegExp(
    r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]',
    unicode: true,
  );
  bool inWord(String unit) => word.hasMatch(unit) && !breakable.hasMatch(unit);
  void index(dom.Node node) {
    final start = length;
    if (node is dom.Text) {
      var previousWord = false;
      for (final unit in node.data.characters) {
        final currentWord = inWord(unit);
        textOffsets.add(textOffsets.last + unit.length);
        joined.add(previousWord && currentWord);
        previousWord = currentWord;
        length++;
      }
    } else if (node is dom.Element &&
        const {'style', 'script', 'link', 'meta'}.contains(node.localName)) {
    } else if (node.nodes.isEmpty) {
      if (node is dom.Element) {
        length++;
        textOffsets.add(textOffsets.last);
        joined.add(false);
      }
    } else {
      for (final child in node.nodes) {
        final before = length;
        index(child);
        if (before == length) (emptyChildren[node] ??= []).add(child);
      }
    }
    ranges[node] = (start, length);
  }

  index(body);
  return (document, ranges, emptyChildren, textOffsets, joined, length);
}

// GLITCH
class NovelPaginationControllerGlitch {
  static const _empty = NovelPaginationResult(
    pages: [''],
    blockToPageMap: {},
    totalBlocks: 0,
  );
  static Future<void> _turn = Future.value();
  VoidCallback? _release;
  int _generation = 0;
  bool _pending = false;
  bool _failed = false;

  bool get pending => _pending;
  bool get failed => _failed;

  NovelPaginationResult request({
    required BuildContext context,
    NovelPaginationResult? prepared,
    required String html,
    required double width,
    required double height,
    required Widget Function(String) pageBuilder,
    required ValueChanged<NovelPaginationResult> onComplete,
    bool Function()? busy,
  }) {
    final generation = ++_generation;
    _release?.call();
    _pending = prepared == null;
    _failed = false;
    if (prepared != null) return prepared;
    final previous = _turn;
    final turn = Zone.root.run(Completer<void>.new);
    _turn = turn.future;
    _release = () {
      if (!turn.isCompleted) turn.complete();
    };
    Future<NovelPaginationResult>(() async {
          await previous;
          if (generation != _generation || !context.mounted) return _empty;
          return paginateNovelMeasuredGlitch(
            context: context,
            html: html,
            width: width,
            height: height,
            pageBuilder: pageBuilder,
            cancelled: () => generation != _generation || !context.mounted,
            busy: busy,
          );
        })
        .whenComplete(_release!)
        .then(
          (result) {
            if (generation != _generation || !context.mounted) return;
            _pending = false;
            onComplete(result);
          },
          onError: (Object error, StackTrace stack) {
            if (generation != _generation || !context.mounted) return;
            _pending = false;
            _failed = true;
            FlutterError.reportError(
              FlutterErrorDetails(exception: error, stack: stack),
            );
            onComplete(_empty);
          },
        );
    return _empty;
  }

  void dispose() {
    _generation++;
    _release?.call();
  }
}

// GLITCH
List<String> novelScrollChunksGlitch(String html, {int limit = 6000}) {
  if (limit <= 0) throw ArgumentError.value(limit, 'limit');
  final document = parser.parse(html);
  final css = document.querySelectorAll('style').map((e) => e.text).join('\n');
  if (RegExp(
    r':(?:nth|first|last|only)-|[+~]|column-count|display\s*:\s*(?:flex|grid)',
    caseSensitive: false,
  ).hasMatch(css)) {
    return [html];
  }
  final head = document.head?.clone(true) ?? dom.Element.tag('head');
  for (final style in document.body!.querySelectorAll('style')) {
    head.append(style.clone(true));
  }
  List<dom.Node> split(dom.Node node) {
    if (node is dom.Text) {
      if (node.data.length <= limit) return [node.clone(true)];
      final parts = <dom.Node>[];
      var start = 0, offset = 0, count = 0;
      var lastSpace = 0, spaceOffset = 0;
      for (final unit in node.data.characters) {
        if (count == limit) {
          final wrap = lastSpace > limit * 3 ~/ 4 + 1;
          final end = wrap ? spaceOffset : offset;
          parts.add(dom.Text(node.data.substring(start, end)));
          start = end;
          count = wrap ? count - lastSpace : 0;
          lastSpace = 0;
        }
        offset += unit.length;
        count++;
        if (count > limit * 3 ~/ 4 + 1 && unit.trim().isEmpty) {
          lastSpace = count;
          spaceOffset = offset;
        }
      }
      parts.add(dom.Text(node.data.substring(start)));
      return parts;
    }
    if (node is! dom.Element ||
        const {
          'table',
          'ul',
          'ol',
          'pre',
          'svg',
          'style',
          'script',
        }.contains(node.localName) ||
        (node.text.length <= limit && node.nodes.length <= 48)) {
      return [node.clone(true)];
    }
    final parts = <dom.Element>[];
    var copy = node.clone(false);
    var size = 0;
    void flush() {
      if (copy.nodes.isEmpty) return;
      parts.add(copy);
      copy = node.clone(false);
      size = 0;
    }

    for (final child in node.nodes) {
      for (final fragment in split(child)) {
        final cost = fragment.text?.length ?? 0;
        if (size + cost > limit || copy.nodes.length >= 48) flush();
        copy.append(fragment);
        size += cost;
      }
    }
    flush();
    final indexed = node.attributes.containsKey('data-tts-index');
    final text = indexed ? node.text : '';
    final spaces = text.length - text.trimLeft().length;
    var textOffset = 0;
    for (var i = 0; i < parts.length; i++) {
      if (indexed) {
        parts[i].attributes['data-tts-offset'] = '$textOffset';
        parts[i].attributes['data-tts-leading'] = '$spaces';
        textOffset += parts[i].text.length;
      }
      parts[i].attributes['style'] =
          '${parts[i].attributes['style'] ?? ''};'
          '${i > 0 ? 'margin-top:0;padding-top:0;' : ''}'
          '${i < parts.length - 1 ? 'margin-bottom:0;padding-bottom:0;' : ''}';
    }
    return parts;
  }

  final body = document.body!;
  final headHtml = head.outerHtml;
  return [
    for (final part in split(body))
      '<html>$headHtml${(part as dom.Element).outerHtml}</html>',
  ];
}
