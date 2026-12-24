import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as parser;
import 'package:mangayomi/glitch/modules/novel/utils/novel_html_measure_glitch.dart';
import 'package:mangayomi/modules/novel/utils/novel_paginator.dart';

Future<NovelPaginationResult> paginateNovelMeasuredGlitch({
  required BuildContext context,
  required String html,
  required double width,
  required double height,
  required Widget Function(String) pageBuilder,
  bool Function()? cancelled,
  bool Function()? busy,
}) async {
  final (document, ranges, emptyChildren, text, textOffsets, joined, length) =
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

  final cursors = <dom.Node, int>{};
  dom.Node? slice(dom.Node node, int start, int end) {
    final (from, to) = ranges[node]!;
    if (from == to) return node.clone(true);
    if (to <= start || from >= end) return null;
    if (node is dom.Text) {
      return dom.Text(
        text[node]!
            .sublist(math.max(0, start - from), math.min(to, end) - from)
            .join(),
      );
    }
    final copy = node.clone(false);
    if (node is dom.Element &&
        copy is dom.Element &&
        node.attributes.containsKey('data-tts-index')) {
      copy.attributes['data-tts-offset'] =
          '${textOffsets[start.clamp(from, to)] - textOffsets[from]}';
      copy.attributes['data-tts-leading'] =
          '${node.text.length - node.text.trimLeft().length}';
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
        return (
          end,
          '<html>${document.head?.outerHtml ?? ''}${pageBody.outerHtml}</html>',
          pageBody,
        );
      }

      Future<bool> fits(int end) async {
        // A page turn in progress keeps its frames: measuring waits for it.
        while (busy?.call() ?? false) {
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
  Map<dom.Text, List<String>>,
  List<int>,
  List<bool>,
  int,
)
_prepareNovelGlitch(String html) {
  final document = parser.parse(html);
  final body = document.body!;
  final ranges = <dom.Node, (int, int)>{};
  final emptyChildren = <dom.Node, List<dom.Node>>{};
  final text = <dom.Text, List<String>>{};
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
      final units = node.data.characters.toList();
      text[node] = units;
      length += units.length;
      for (final (i, unit) in units.indexed) {
        textOffsets.add(textOffsets.last + unit.length);
        joined.add(i > 0 && inWord(units[i - 1]) && inWord(unit));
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
  return (document, ranges, emptyChildren, text, textOffsets, joined, length);
}
