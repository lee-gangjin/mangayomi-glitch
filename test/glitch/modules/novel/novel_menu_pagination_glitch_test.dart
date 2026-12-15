import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/novel/tts/novel_tts_service.dart';
import 'package:mangayomi/glitch/modules/novel/utils/novel_menu_system_ui_glitch.dart';
import 'package:mangayomi/glitch/modules/novel/utils/novel_pagination_controller_glitch.dart';
import 'package:mangayomi/modules/novel/utils/novel_paginator.dart';
import 'package:mangayomi/glitch/modules/novel/widgets/novel_reader_surface_glitch.dart';
import 'package:mangayomi/glitch/modules/novel/widgets/novel_retained_html_glitch.dart';

void main() {
  for (final doublePage in [false, true]) {
    for (final rtl in [false, true]) {
      testWidgets('menu retains paged content: double=$doublePage rtl=$rtl', (
        tester,
      ) async {
        final key = GlobalKey<_ReaderState>();
        final calls = <MethodCall>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            calls.add(call);
            if (call.method == 'SystemChrome.setEnabledSystemUIOverlays') {
              key.currentState?.change(() => key.currentState!.insets = 24);
            } else if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
              key.currentState?.change(() => key.currentState!.insets = 0);
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });
        await tester.pumpWidget(
          MaterialApp(
            home: _Reader(key: key, doublePage: doublePage, rtl: rtl),
          ),
        );
        final state = key.currentState!;
        await _finish(tester, state);
        expect(state.pagination!.pageCount, greaterThan(2));
        state.pages.jumpToPage(1);
        await tester.pump();
        final elements = tester.elementList(find.byType(Html)).toList();
        final widgets = elements.map((e) => e.widget).toList();
        final pagination = state.pagination;
        final height = state.measuredHeight;
        for (var i = 0; i < 6; i++) {
          state.toggleMenu();
          await tester.pump();
          expect(find.byType(CircularProgressIndicator), findsNothing);
          expect(state.requests, 1);
          expect(state.pagination, same(pagination));
          expect(state.measuredHeight, height);
          expect(state.pages.page, 1);
          expect(
            tester.elementList(find.byType(Html)),
            orderedEquals(elements),
          );
          expect(tester.widgetList(find.byType(Html)), orderedEquals(widgets));
        }
        expect(
          calls
              .map((c) => c.method)
              .where((m) => m.startsWith('SystemChrome.setEnabledSystemUI')),
          List.filled(3, [
            'SystemChrome.setEnabledSystemUIOverlays',
            'SystemChrome.setEnabledSystemUIMode',
          ]).expand((m) => m),
        );
        expect(state.insets, 0);
        state.change(() => state.fontSize = 22);
        await tester.pump();
        await _finish(tester, state);
        expect(state.requests, 2);
        expect(state.pagination, isNot(same(pagination)));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('menus switch the system bars only in full screen', (
    tester,
  ) async {
    final methods = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        methods.add(call.method);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    updateNovelMenuSystemUiGlitch(fullScreenReader: false, menuVisible: true);
    updateNovelMenuSystemUiGlitch(fullScreenReader: false, menuVisible: false);
    await tester.pump();
    expect(methods, isEmpty);
    updateNovelMenuSystemUiGlitch(fullScreenReader: true, menuVisible: true);
    updateNovelMenuSystemUiGlitch(fullScreenReader: true, menuVisible: false);
    await tester.pump();
    expect(methods, [
      'SystemChrome.setEnabledSystemUIOverlays',
      'SystemChrome.setEnabledSystemUIMode',
    ]);
  });
}

Future<void> _finish(WidgetTester tester, _ReaderState state) async {
  for (var i = 0; i < 200 && state.pending; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(state.pending, isFalse);
  await tester.pump();
}

class _Reader extends StatefulWidget {
  const _Reader({super.key, required this.doublePage, required this.rtl});
  final bool doublePage;
  final bool rtl;
  @override
  State<_Reader> createState() => _ReaderState();
}

class _ReaderState extends State<_Reader> {
  final controller = NovelPaginationControllerGlitch();
  final pages = PageController();
  final source = '<p>${'Reading words with page boundaries. ' * 60}</p>';
  late final indexed = NovelTtsService.instance.highlightHtml(source, -1).$1;
  NovelPaginationResult? pagination;
  Object? revision;
  double fontSize = 16;
  double insets = 0;
  double measuredHeight = 0;
  int requests = 0;
  bool pending = false;
  bool menu = false;
  void change(VoidCallback fn) => setState(fn);
  void toggleMenu() {
    setState(() => menu = !menu);
    updateNovelMenuSystemUiGlitch(fullScreenReader: true, menuVisible: menu);
  }

  Widget html(String source) => Html(
    data: source,
    style: {
      'body': Style(
        fontSize: FontSize(fontSize),
        margin: Margins.zero,
        padding: HtmlPaddings.all(12),
      ),
    },
  );
  Widget retained(String source) => NovelRetainedHtmlGlitch(
    revision: (source, fontSize),
    builder: (_) => html(source),
  );

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQueryData(padding: EdgeInsets.symmetric(vertical: insets)),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 360,
        child: NovelReaderSafeAreaGlitch(
          child: NovelReaderInsetGlitch(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = widget.doublePage
                    ? (constraints.maxWidth - 1) / 2
                    : constraints.maxWidth;
                final next = (indexed, width, constraints.maxHeight, fontSize);
                if (next != revision) {
                  revision = next;
                  requests++;
                  pending = true;
                  measuredHeight = constraints.maxHeight;
                  pagination = controller.request(
                    context: context,
                    html: indexed,
                    width: width,
                    height: measuredHeight,
                    pageBuilder: html,
                    onComplete: (result) {
                      if (mounted) {
                        setState(() {
                          pagination = result;
                          pending = false;
                        });
                      }
                    },
                  );
                }
                if (controller.pending) return const SizedBox();
                return Stack(
                  children: [
                    PageView.builder(
                      controller: pages,
                      reverse: widget.rtl,
                      itemCount: widget.doublePage
                          ? pagination!.spreadCount
                          : pagination!.pageCount,
                      itemBuilder: (_, index) {
                        if (!widget.doublePage) {
                          return retained(pagination!.pages[index]);
                        }
                        final left = index * 2;
                        return Row(
                          children: [
                            Expanded(child: retained(pagination!.pages[left])),
                            const SizedBox(width: 1),
                            Expanded(
                              child: left + 1 < pagination!.pageCount
                                  ? retained(pagination!.pages[left + 1])
                                  : const SizedBox(),
                            ),
                          ],
                        );
                      },
                    ),
                    if (menu)
                      const Align(
                        alignment: Alignment.topCenter,
                        child: Text('Menu'),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );

  @override
  void dispose() {
    controller.dispose();
    pages.dispose();
    super.dispose();
  }
}
