import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as parser;

List<String> novelScrollChunksGlitch(String html, {int limit = 6000}) {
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
      final units = node.data.characters.toList();
      final parts = <dom.Node>[];
      var start = 0;
      while (start < units.length) {
        var end = (start + limit).clamp(0, units.length);
        if (end < units.length) {
          for (var i = end - 1; i > start + limit * 3 ~/ 4; i--) {
            if (units[i].trim().isEmpty) {
              end = i + 1;
              break;
            }
          }
        }
        parts.add(dom.Text(units.sublist(start, end).join()));
        start = end;
      }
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
    var textOffset = 0;
    for (var i = 0; i < parts.length; i++) {
      if (node.attributes.containsKey('data-tts-index')) {
        parts[i].attributes['data-tts-offset'] = '$textOffset';
        parts[i].attributes['data-tts-leading'] =
            '${node.text.length - node.text.trimLeft().length}';
      }
      textOffset += parts[i].text.length;
      parts[i].attributes['style'] =
          '${parts[i].attributes['style'] ?? ''};'
          '${i > 0 ? 'margin-top:0;padding-top:0;' : ''}'
          '${i < parts.length - 1 ? 'margin-bottom:0;padding-bottom:0;' : ''}';
    }
    return parts;
  }

  final body = document.body!;
  return [
    for (final part in split(body))
      '<html>${head.outerHtml}${(part as dom.Element).outerHtml}</html>',
  ];
}
