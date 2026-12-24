import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as parser;
import 'package:mangayomi/glitch/modules/novel/utils/novel_measured_paginator_glitch.dart';
import 'package:mangayomi/glitch/modules/novel/widgets/novel_page_text_scale_glitch.dart';
import 'package:mangayomi/glitch/modules/novel/widgets/novel_remote_image_glitch.dart';
import 'package:html/dom.dart' as dom;
import 'package:mangayomi/glitch/modules/novel/utils/novel_html_measure_glitch.dart';
import 'package:mangayomi/glitch/modules/novel/utils/novel_pagination_controller_glitch.dart';
import 'package:mangayomi/modules/novel/tts/novel_tts_service.dart';

void main() {
  testWidgets('offscreen HTML height matches on-screen mixed type and margins', (
    tester,
  ) async {
    const html =
        '<h1>큰 제목</h1><p>본문 <small>작은 글자</small> <b>굵은 본문</b></p><blockquote>인용문과 여백</blockquote>';
    Widget page() => Html(
      data: html,
      style: {
        'body': Style(
          fontSize: FontSize(36),
          margin: Margins.zero,
          padding: HtmlPaddings.all(24),
          lineHeight: LineHeight(1.6),
        ),
      },
    );
    late double measured;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            final measurer = NovelHtmlMeasureGlitch(context, 250);
            try {
              measured = measurer.measure(page());
            } finally {
              measurer.dispose();
            }
            return Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 250,
                child: SingleChildScrollView(child: page()),
              ),
            );
          },
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(measured, closeTo(tester.getSize(find.byType(Html)).height, 0.01));
  });
  testWidgets(
    '36–72 point mixed typography preserves formatting and fits every page',
    (tester) async {
      final source =
          '<div style="padding: 12px; margin: 7px">'
          '<h1 data-tts-index="0">큰 제목과 혼합 글자</h1>'
          '<p data-tts-index="1">${List.filled(6, '본문 <small>작게</small> <strong>굵은글자</strong> <span style="font-size: 52px">다른크기</span> 👨‍👩‍👧‍👦 한글 é. ').join()}</p>'
          '<blockquote data-tts-index="2" style="margin: 20px; padding: 12px">인용문 안쪽 여백과 바깥쪽 여백을 모두 고려한다.</blockquote>'
          '</div>';
      for (final size in [36.0, 72.0]) {
        for (final width in [size == 36 ? 200.0 : 400.0]) {
          for (final padding in [8.0, 32.0]) {
            late BuildContext context;
            await tester.pumpWidget(
              MaterialApp(
                home: MediaQuery(
                  data: const MediaQueryData(
                    textScaler: TextScaler.linear(1.3),
                  ),
                  child: Builder(
                    builder: (c) {
                      context = c;
                      return const SizedBox();
                    },
                  ),
                ),
              ),
            );
            Widget page(String html, {double? height}) =>
                novelPageTextScaleGlitch(
                  context: context,
                  fontSize: size,
                  paged: true,
                  pageHeight: height,
                  builder: (fontSize) => Html(
                    data: html,
                    style: {
                      'body': Style(
                        fontSize: FontSize(fontSize),
                        margin: Margins.zero,
                        padding: HtmlPaddings.all(padding),
                        lineHeight: LineHeight(1.6),
                      ),
                      'p': Style(
                        fontSize: FontSize(fontSize),
                        margin: Margins.only(bottom: 8),
                        lineHeight: LineHeight(1.6),
                      ),
                      'div': Style(
                        fontSize: FontSize(fontSize),
                        lineHeight: LineHeight(1.6),
                      ),
                      'span': Style(lineHeight: LineHeight(1.6)),
                      'h1, h2': Style(lineHeight: LineHeight(1.6)),
                    },
                  ),
                );
            final watch = Stopwatch()..start();
            final result = await tester.runAsync(
              () => paginateNovelMeasuredGlitch(
                html: source,
                width: width,
                height: 600,
                context: context,
                pageBuilder: page,
              ),
            );
            final pagination = result!;
            debugPrint(
              'measured font=$size width=$width padding=$padding pages=${pagination.pageCount} ms=${watch.elapsedMilliseconds}',
            );
            expect(
              pagination.pages.map((p) => parser.parse(p).body!.text).join(),
              parser.parse(source).body!.text,
            );
            expect(pagination.blockToPageMap.length, 3);
            final paragraph = parser
                .parse(source)
                .querySelector('[data-tts-index="1"]')!
                .text;
            final start = paragraph.indexOf('작게');
            final end = paragraph.lastIndexOf('한글');
            final highlighted = pagination.pages.map(
              (fragment) => NovelTtsService.instance.highlightPageGlitch(
                fragment,
                1,
                start,
                end,
              ),
            );
            expect(
              highlighted
                  .expand(
                    (fragment) => parser
                        .parse(fragment)
                        .querySelectorAll('[data-tts-word]'),
                  )
                  .map((word) => word.text)
                  .join(),
              paragraph.substring(start, end),
            );

            final measurer = NovelHtmlMeasureGlitch(context, width);
            try {
              for (final fragment in pagination.pages) {
                final measured = measurer.measure(page(fragment));
                expect(
                  measurer.measure(
                    page(
                      NovelTtsService.instance.highlightPageGlitch(
                        fragment,
                        1,
                        start,
                        end,
                      ),
                    ),
                  ),
                  closeTo(measured, 0.01),
                );
                if (measured > 600) {
                  expect(
                    parser.parse(fragment).body!.text.characters.length,
                    lessThanOrEqualTo(1),
                  );
                }
                expect(
                  measurer.measure(page(fragment, height: 600)),
                  closeTo(600, 0.01),
                );
              }
            } finally {
              measurer.dispose();
            }
            expect(pagination.pages.join(), contains('<strong>'));
            expect(pagination.pages.join(), contains('<small>'));
            expect(tester.takeException(), isNull);
          }
        }
      }
    },
  );
  testWidgets('height, spacing and font matrix fits actual painted text', (
    tester,
  ) async {
    final loader = FontLoader('NovelTest')
      ..addFont(rootBundle.load('assets/fonts/subfont.ttf'));
    await tester.runAsync(() async {
      await loader.load();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();
    final source = '<p>${'한글 문장과 glyph gjpqy ÁÉ 👨‍👩‍👧‍👦. ' * 10}</p>';
    var cases = 0;
    var pages = 0;
    for (final height in [160.0, 600.0]) {
      for (final size in [14.0, 40.0]) {
        for (final lineHeight in [1.0, 3.0]) {
          for (final spacing in [-1.0, 3.0]) {
            for (final padding in [spacing < 0 ? 0.0 : 32.0]) {
              final fragment = ValueNotifier('');
              late BuildContext context;
              Widget content(String html, {bool visible = false}) =>
                  novelPageTextScaleGlitch(
                    context: context,
                    fontSize: size,
                    paged: true,
                    pageHeight: visible ? height : null,
                    builder: (fontSize) => Html(
                      data: html,
                      style: {
                        'body': Style(
                          fontFamily: 'NovelTest',
                          fontSize: FontSize(fontSize),
                          lineHeight: LineHeight(lineHeight),
                          letterSpacing: spacing,
                          padding: HtmlPaddings.all(padding),
                          margin: Margins.zero,
                        ),
                        'p': Style(margin: Margins.zero),
                      },
                    ),
                  );
              await tester.pumpWidget(
                MaterialApp(
                  home: MediaQuery(
                    data: const MediaQueryData(
                      textScaler: TextScaler.linear(1.3),
                      devicePixelRatio: 2.75,
                    ),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: 240,
                        height: height,
                        child: Builder(
                          builder: (c) {
                            context = c;
                            return ValueListenableBuilder<String>(
                              valueListenable: fragment,
                              builder: (_, html, _) => SingleChildScrollView(
                                physics: const NeverScrollableScrollPhysics(),
                                child: content(html, visible: true),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              );
              final result = (await tester.runAsync(
                () => paginateNovelMeasuredGlitch(
                  context: context,
                  html: source,
                  width: 240,
                  height: height,
                  pageBuilder: content,
                ),
              ))!;
              expect(
                result.pages.map((p) => parser.parse(p).body!.text).join(),
                parser.parse(source).body!.text,
              );
              final measurer = NovelHtmlMeasureGlitch(context, 240);
              for (final page in result.pages) {
                if (measurer.measure(content(page)) > height) {
                  expect(
                    parser.parse(page).body!.text.characters.length,
                    lessThanOrEqualTo(1),
                  );
                }
                fragment.value = page;
                await tester.pump();
                final reason =
                    'h=$height font=$size line=$lineHeight letter=$spacing padding=$padding';
                final top = tester
                    .getTopLeft(find.byType(SingleChildScrollView))
                    .dy;
                for (final paragraph
                    in tester.renderObjectList<RenderParagraph>(
                      find.byType(RichText),
                    )) {
                  final boxes = paragraph.getBoxesForSelection(
                    TextSelection(
                      baseOffset: 0,
                      extentOffset: paragraph.text.toPlainText().length,
                    ),
                  );
                  for (final box in boxes) {
                    expect(
                      paragraph.localToGlobal(Offset(0, box.bottom)).dy,
                      lessThanOrEqualTo(top + height),
                      reason: reason,
                    );
                  }
                }
                pages++;
              }
              measurer.dispose();
              await tester.pumpWidget(const SizedBox());
              fragment.dispose();
              cases++;
            }
          }
        }
      }
    }
    debugPrint('height/spacing/font matrix: $cases cases, $pages pages');
    expect(tester.takeException(), isNull);
  });

  testWidgets('camera and bottom insets constrain paginated text', (
    tester,
  ) async {
    const screenHeight = 600.0, bottomInset = 48.0, footer = 28.0;
    final fragment = ValueNotifier('');
    for (final (topInset, reserveBottom) in [
      (24.0, false),
      (0.0, true),
      (24.0, true),
      (32.0, true),
      (59.0, true),
    ]) {
      late BuildContext context;
      late double pageHeight;
      Widget content(String html) => novelPageTextScaleGlitch(
        context: context,
        fontSize: 24,
        paged: true,
        builder: (size) => Html(
          data: html,
          style: {
            'body': Style(
              fontSize: FontSize(size),
              lineHeight: LineHeight(1.5),
              padding: HtmlPaddings.zero,
              margin: Margins.zero,
            ),
            'p': Style(margin: Margins.zero),
          },
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
            ),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: screenHeight,
                child: SafeArea(
                  bottom: reserveBottom,
                  child: Column(
                    children: [
                      Expanded(
                        child: LayoutBuilder(
                          builder: (c, constraints) {
                            context = c;
                            pageHeight = constraints.maxHeight;
                            return ValueListenableBuilder<String>(
                              valueListenable: fragment,
                              builder: (_, html, _) => Align(
                                alignment: Alignment.topLeft,
                                child: content(html),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: footer),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        pageHeight,
        screenHeight - topInset - footer - (reserveBottom ? bottomInset : 0),
      );
      final result = (await tester.runAsync(
        () => paginateNovelMeasuredGlitch(
          context: context,
          html: '<p>${'Text gjpqy 끝줄 확인. ' * 80}</p>',
          width: 400,
          height: pageHeight,
          pageBuilder: content,
        ),
      ))!;
      fragment.value = result.pages.first;
      await tester.pump();
      var top = double.infinity, bottom = 0.0;
      for (final paragraph in tester.renderObjectList<RenderParagraph>(
        find.byType(RichText),
      )) {
        for (final box in paragraph.getBoxesForSelection(
          TextSelection(
            baseOffset: 0,
            extentOffset: paragraph.text.toPlainText().length,
          ),
        )) {
          final start = paragraph.localToGlobal(Offset(0, box.top)).dy;
          if (start < top) top = start;
          final y = paragraph.localToGlobal(Offset(0, box.bottom)).dy;
          if (y > bottom) bottom = y;
        }
      }
      debugPrint(
        'topInset=$topInset reserveBottom=$reserveBottom pageHeight=$pageHeight textTop=$top textBottom=$bottom safeBottom=${screenHeight - bottomInset}',
      );
      expect(top, greaterThanOrEqualTo(topInset));
      expect(
        bottom,
        reserveBottom
            ? lessThanOrEqualTo(screenHeight - bottomInset - footer)
            : greaterThan(screenHeight - bottomInset),
      );
    }
    await tester.pumpWidget(const SizedBox());
    fragment.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'page viewport has no scroll range, including oversized content',
    (tester) async {
      final scroll = ScrollController();
      for (final contentHeight in [100.0, 900.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox(
                width: 240,
                height: 400,
                child: Builder(
                  builder: (context) => SingleChildScrollView(
                    controller: scroll,
                    physics: const NeverScrollableScrollPhysics(),
                    child: novelPageTextScaleGlitch(
                      context: context,
                      fontSize: 36,
                      paged: true,
                      pageHeight: 400,
                      builder: (_) => SizedBox(
                        key: const ValueKey('content'),
                        height: contentHeight,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(scroll.position.maxScrollExtent, 0);
        final content = tester.renderObject<RenderBox>(
          find.byKey(const ValueKey('content')),
        );
        final viewportTop = tester
            .getTopLeft(find.byType(SingleChildScrollView))
            .dy;
        final bottom = content.localToGlobal(Offset(0, content.size.height)).dy;
        expect(bottom, lessThanOrEqualTo(viewportTop + 400.01));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
    },
  );

  testWidgets(
    '1000 paragraphs paginate with the same TTS indices and boundaries',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      final context = tester.element(find.byType(SizedBox).last);
      final html = List.generate(
        1000,
        (i) => '<p data-tts-index="$i">${'가' * 100}</p>',
      ).join();
      var measured = 0;
      final result = await tester.runAsync(
        () => paginateNovelMeasuredGlitch(
          context: context,
          html: html,
          width: 300,
          height: 501,
          pageBuilder: (page) {
            measured++;
            return SizedBox(height: '가'.allMatches(page).length.toDouble());
          },
        ),
      );
      expect(result!.pages, hasLength(200));
      expect(measured, 2192);
      expect(result.blockToPageMap, {for (var i = 0; i < 1000; i++) i: i ~/ 5});
      expect(result.totalBlocks, 1000);
      for (final page in result.pages) {
        expect('가'.allMatches(page), hasLength(500));
      }
    },
  );

  testWidgets(
    'nested slices preserve zero length styles and split word offsets',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      final context = tester.element(find.byType(SizedBox).last);
      final result = await tester.runAsync(
        () => paginateNovelMeasuredGlitch(
          context: context,
          html: '<section><style>p{}</style><p data-tts-index="0"><b>가나다라</b></p><style>b{}</style><p data-tts-index="1">마바</p><style>i{}</style></section>',
          width: 300,
          height: 3,
          pageBuilder: (page) => SizedBox(
            height: RegExp('[가-힣]').allMatches(page).length.toDouble(),
          ),
        ),
      );
      expect(result!.pages, hasLength(3));
      for (final page in result.pages) {
        expect(
          parser.parse(page).querySelectorAll('style').map((s) => s.text),
          ['p{}', 'b{}', 'i{}'],
        );
      }
      expect(result.pages[1], contains('data-tts-offset="2"'));
      expect(result.blockToPageMap, {0: 0, 1: 2});
    },
  );

  testWidgets('pagination yields and superseded requests cannot publish', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final controller = NovelPaginationControllerGlitch();

    final publications = <String>[];
    await tester.runAsync(() async {
      final completed = Completer<void>();
      controller.request(
        context: context,
        html: '<p>old chapter</p>',
        width: 200,
        height: 300,
        pageBuilder: (html) => Html(data: html),
        onComplete: (_) => publications.add('old'),
      );
      controller.request(
        context: context,
        html: '<p>new chapter</p>',
        width: 200,
        height: 300,
        pageBuilder: (html) => Html(data: html),
        onComplete: (_) {
          publications.add('new');
          completed.complete();
        },
      );
      await completed.future.timeout(const Duration(seconds: 5));
    });
    expect(publications, ['new']);
    var yielded = false;
    var measures = 0;
    await tester.runAsync(() async {
      final task = paginateNovelMeasuredGlitch(
        context: context,
        html: '<p>${'long text ' * 200}</p>',
        width: 200,
        height: 300,
        pageBuilder: (html) {
          measures++;
          return Html(data: html);
        },
        cancelled: () => yielded,
      );
      final firstPageMeasures = measures;
      final failure = expectLater(task, throwsStateError);
      yielded = true;
      await failure;
      expect(measures, firstPageMeasures);
    });
    var turning = true;
    measures = 0;
    await tester.runAsync(() async {
      final task = paginateNovelMeasuredGlitch(
        context: context,
        html: '<p>${'long text ' * 200}</p>',
        width: 200,
        height: 300,
        pageBuilder: (html) {
          measures++;
          return Html(data: html);
        },
        busy: () => turning,
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(measures, 0, reason: 'measuring waits for the page turn');
      turning = false;
      tester.binding
        ..handleBeginFrame(null)
        ..handleDrawFrame();
      expect((await task).pages.length, greaterThan(1));
    });
    controller.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a remote illustration takes a page of its own', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    const source =
        '<h2>제목</h2><p>앞 문단</p><p><img src="https://komga.test/a.jpg"></p><p>뒤 문단</p>';
    final prose =
        '<p>${List.filled(40, 'whole words never split').join(' ')}</p><p>${'가' * 300}</p>';
    const padding = 8.0;
    Widget page(String html) => Html(
      data: html,
      style: {
        'body': Style(
          fontSize: FontSize(20),
          margin: Margins.zero,
          padding: HtmlPaddings.all(padding),
        ),
        'p': Style(margin: Margins.only(bottom: 8)),
      },
      extensions: [
        TagExtension(
          tagsToExtend: const {'img'},
          builder: (extensionContext) =>
              novelRemoteImageGlitch(
                extensionContext.node as dom.Element,
                headers: const {},
                pageHeight: 400 - 2 * padding - novelImagePageInsetGlitch,
                measureOnly: true,
              ) ??
              const SizedBox.shrink(),
        ),
      ],
    );
    final result = await tester.runAsync(
      () => paginateNovelMeasuredGlitch(
        html: source,
        width: 300,
        height: 400,
        context: context,
        pageBuilder: page,
      ),
    );
    final pages = result!.pages;
    expect(pages.length, 3);
    expect(pages[0], contains('앞 문단'));
    expect(pages[0], isNot(contains('<img')));
    expect(pages[1], contains('<img'));
    expect(parser.parse(pages[1]).body!.text.trim(), isEmpty);
    expect(pages[2], contains('뒤 문단'));
    final texts = [
      for (final html in (await tester.runAsync(
        () => paginateNovelMeasuredGlitch(
          html: prose,
          width: 300,
          height: 400,
          context: context,
          pageBuilder: page,
        ),
      ))!.pages)
        parser.parse(html).body!.text,
    ];
    expect(texts.length, greaterThan(3));
    expect(texts.join(), parser.parse(prose).body!.text);
    final letter = RegExp('[a-z]');
    for (var i = 1; i < texts.length; i++) {
      expect(
        letter.hasMatch(texts[i - 1].characters.last) &&
            letter.hasMatch(texts[i].characters.first),
        isFalse,
        reason: 'page $i starts inside a word',
      );
    }
    expect(
      texts.where((t) => t.startsWith('가') && t.endsWith('가')),
      isNotEmpty,
      reason: 'unspaced scripts still fill the page',
    );
  });
}
