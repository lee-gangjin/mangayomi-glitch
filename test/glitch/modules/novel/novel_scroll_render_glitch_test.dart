import 'package:material_ui/material_ui.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as parser;
import 'package:mangayomi/glitch/modules/novel/utils/novel_scroll_chunks_glitch.dart';
import 'package:mangayomi/glitch/modules/novel/widgets/novel_retained_html_glitch.dart';
import 'package:mangayomi/modules/novel/tts/novel_tts_service.dart';

void main() {
  test('positional CSS retains its original sibling layout', () {
    final html =
        '<style>p:nth-child(2n) { color:red }</style><div>${'<p>본문</p>' * 1000}</div>';
    expect(novelScrollChunksGlitch(html), [html]);
  });

  test('TTS offsets follow the original paragraph across chunks', () {
    final text = '  한글 단어 문장 ' * 1000;
    final indexed = NovelTtsService.instance
        .highlightHtml('<p>$text</p>', -1)
        .$1;
    final parts = novelScrollChunksGlitch(indexed, limit: 500);
    final block = parser.parse(parts[3]).querySelector('[data-tts-index="0"]')!;
    final offset = int.parse(block.attributes['data-tts-offset']!);
    final leading = text.length - text.trimLeft().length;
    final local = block.text.indexOf('단어');
    final highlighted = NovelTtsService.instance.highlightPageGlitch(
      parts[3],
      0,
      offset + local - leading,
      offset + local - leading + 2,
    );
    expect(
      parser.parse(highlighted).querySelector('[data-tts-word]')!.text,
      '단어',
    );
  });
  test('chunks preserve text, nested markup, links, CSS and atomic tables', () {
    final html =
        '<html><head><style>.book em {color:red}</style></head>'
        '<body><div class="book">${List.generate(120, (i) => '<p data-tts-index="$i">문단 $i <em>강조🙂</em> '
            '<a href="https://example.com/$i">링크</a> ${'본문 ' * 40}</p>').join()}'
        '<table><tr><td>표 보존</td></tr></table></div></body></html>';
    final parts = novelScrollChunksGlitch(html, limit: 1200);
    expect(parts.length, greaterThan(10));
    expect(
      parts.map((p) => parser.parse(p).body!.text).join(),
      parser.parse(html).body!.text,
    );
    expect(
      parts.every((p) => p.contains('.book em') && p.contains('class="book"')),
      true,
    );
    expect(
      parts.expand((p) => parser.parse(p).querySelectorAll('a')).length,
      120,
    );
    expect(
      parts.expand((p) => parser.parse(p).querySelectorAll('table')).length,
      1,
    );
    expect(
      parts
          .expand((p) => parser.parse(p).querySelectorAll('[data-tts-index]'))
          .length,
      120,
    );
  });

  test('one giant paragraph is bounded without losing graphemes', () {
    final text = '👨‍👩‍👧‍👦 한글 e\u0301 ' * 5000;
    final parts = novelScrollChunksGlitch('<p>$text</p>', limit: 500);
    expect(parts.length, greaterThan(10));
    expect(parts.map((p) => parser.parse(p).body!.text).join(), text);
    expect(parts.any((p) => p.contains('\uFFFD')), false);
  });

  testWidgets('menu rebuild retains Html element and key; settings update it', (
    tester,
  ) async {
    var builds = 0;
    Widget screen(double size, {bool menu = false, double scale = 1}) =>
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Stack(
              children: [
                NovelRetainedHtmlGlitch(
                  revision: size,
                  builder: (_) {
                    builds++;
                    return Html(
                      data: '<p>본문</p>',
                      style: {'body': Style(fontSize: FontSize(size))},
                    );
                  },
                ),
                if (menu) const Text('메뉴'),
              ],
            ),
          ),
        );
    await tester.pumpWidget(screen(16));
    final html = tester.widget<Html>(find.byType(Html));
    final parserElement = tester.element(find.byType(HtmlParser));
    for (var i = 0; i < 10; i++) {
      await tester.pumpWidget(screen(16, menu: i.isEven));
      expect(identical(tester.widget(find.byType(Html)), html), true);
      expect(
        identical(tester.element(find.byType(HtmlParser)), parserElement),
        true,
      );
    }
    expect(builds, 1);
    await tester.pumpWidget(screen(20));
    expect(builds, 2);
    await tester.pumpWidget(screen(20, scale: 1.5));
    expect(builds, 3);
  });
}
