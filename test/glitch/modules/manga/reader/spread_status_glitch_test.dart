import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/manga/reader/spread_status_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_status_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_options_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_status_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class _Setting extends MangaUpscaleSettingGlitch {
  @override
  Future<MangaUpscaleModeGlitch> build() async =>
      MangaUpscaleModeGlitch.anime4k;
}

class _Option extends UpscaleOptionSettingGlitch {
  _Option(super.option, this.label);
  final bool label;
  @override
  Future<bool> build() async => label || option == UpscaleOptionGlitch.queue;
}

UChapDataPreload _page(int i) => UChapDataPreload(
  null,
  null,
  null,
  true,
  null,
  i,
  null,
  i,
  localImagePath: '/p$i.png',
);

const _upscaleDots = ValueKey('upscale-current-stages');
const _translateDots = ValueKey('translate-current-stages');
const _owner = Object();

UpscaleReportGlitch _report(UpscaleStageGlitch? stage) =>
    (label: 'Anime4K', downloaded: false, stage: stage);

void main() {
  final pages = [for (var i = 0; i < 4; i++) _page(i)];

  tearDown(() {
    for (final page in pages) {
      spreadUpscaleGlitch.report(_owner, page, null);
      spreadTranslateGlitch.report(_owner, page, null);
    }
    upscaleQueueStatusGlitch.value = const [];
    translateQueueStatusGlitch.value = const [];
  });

  Widget screen(
    List<UChapDataPreload> shown, {
    EdgeInsets padding = EdgeInsets.zero,
    double textScale = 1,
    bool number = true,
    bool label = false,
    bool rtl = false,
    Widget? content,
    Future<String?> Function(String path)? run,
  }) => ProviderScope(
    overrides: [
      if (run != null)
        upscaleRunnerProviderGlitch.overrideWithValue(
          (job, path, mode) => run(path),
        ),
      availableMangaUpscaleModesProviderGlitch.overrideWith(
        (ref) => MangaUpscaleModeGlitch.local,
      ),
      mangaUpscaleProviderGlitch.overrideWith(_Setting.new),
      for (final option in UpscaleOptionGlitch.values)
        upscaleOptionProviderGlitch(option)
            .overrideWith(() => _Option(option, label)),
    ],
    child: MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            viewPadding: padding,
            textScaler: TextScaler.linear(textScale),
          ),
          child: Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: Stack(
              children: [
                ?content,
                Positioned.fill(
                  child: SpreadStatusGlitch(pages: shown, number: '3-4 / 63'),
                ),
                if (number)
                  const Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: EdgeInsets.only(bottom: ShioriSpace.s8),
                      child: ShioriOverlayLabel('3-4 / 63'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
  }

  List<Color> colors(WidgetTester tester, Key key) =>
      tester.widget<ShioriStatusDots>(find.byKey(key)).colors;

  Rect pill(WidgetTester tester, Type status) => tester.getRect(
    find.descendant(
      of: find.byType(status),
      matching: find.byType(ShioriStatusPill),
    ),
  );

  test('a report belongs to the widget that made it', () async {
    final reports = SpreadReportsGlitch<int>();
    var notified = 0;
    reports.addListener(() => notified++);
    final first = Object(), second = Object();
    reports.report(first, pages[0], 1);
    reports.report(first, pages[0], 1);
    reports.report(second, pages[0], 2);
    reports.report(first, pages[0], null);
    expect(reports[pages[0]], 2);
    await Future<void>.delayed(Duration.zero);
    expect(notified, 1);
    reports.report(second, pages[0], null);
    expect(reports[pages[0]], isNull);
    reports.report(second, pages[0], null);
    await Future<void>.delayed(Duration.zero);
    expect(notified, 2);
  });

  testWidgets('one line per feature, a dot per visible page, then the queue', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    spreadUpscaleGlitch.report(
      _owner,
      pages[2],
      _report(UpscaleStageGlitch.ready),
    );
    spreadUpscaleGlitch.report(
      _owner,
      pages[3],
      _report(UpscaleStageGlitch.processing),
    );
    spreadTranslateGlitch.report(
      _owner,
      pages[2],
      TranslateStageGlitch.translating,
    );
    spreadTranslateGlitch.report(_owner, pages[3], TranslateStageGlitch.ready);
    upscaleQueueStatusGlitch.value = const [
      UpscaleStageGlitch.waiting,
      UpscaleStageGlitch.waiting,
    ];
    translateQueueStatusGlitch.value = const [TranslateStageGlitch.waiting];
    var taps = 0;
    await tester.pumpWidget(
      screen(
        [pages[2], pages[3]],
        content: Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
          ),
        ),
      ),
    );
    await settle(tester);
    await tester.tapAt(const Offset(14, 480));
    await tester.tapAt(const Offset(986, 480));
    expect(taps, 2);

    expect(find.byType(UpscaleStatusGlitch), findsOneWidget);
    expect(find.byType(TranslateStatusGlitch), findsOneWidget);
    expect(colors(tester, _upscaleDots), [
      upscaleStageColorGlitch(UpscaleStageGlitch.ready),
      upscaleStageColorGlitch(UpscaleStageGlitch.processing),
    ]);
    expect(colors(tester, _translateDots), [
      translateStageColorGlitch(TranslateStageGlitch.translating),
      translateStageColorGlitch(TranslateStageGlitch.ready),
    ]);
    expect(
      find.descendant(
        of: find.byType(UpscaleStatusGlitch),
        matching: find.byType(ShioriStatusDot),
      ),
      findsNWidgets(4),
    );
    expect(
      find.descendant(
        of: find.byType(TranslateStatusGlitch),
        matching: find.byType(ShioriStatusDot),
      ),
      findsNWidgets(3),
    );

    final number = tester.getRect(find.byType(ShioriOverlayLabel).last);
    final left = pill(tester, TranslateStatusGlitch);
    final right = pill(tester, UpscaleStatusGlitch);
    expect(left.left, ShioriSpace.s12);
    expect(1000 - right.right, ShioriSpace.s12);
    expect(left.center.dy, closeTo(number.center.dy, .01));
    expect(right.center.dy, closeTo(number.center.dy, .01));
    expect(left.right, lessThan(number.left));
    expect(right.left, greaterThan(number.right));

    await tester.pumpWidget(screen([pages[3], pages[2]]));
    await settle(tester);
    expect(colors(tester, _upscaleDots), [
      upscaleStageColorGlitch(UpscaleStageGlitch.processing),
      upscaleStageColorGlitch(UpscaleStageGlitch.ready),
    ]);
    expect(pill(tester, TranslateStatusGlitch), left);
    expect(pill(tester, UpscaleStatusGlitch), right);

    spreadUpscaleGlitch.report(
      _owner,
      pages[3],
      _report(UpscaleStageGlitch.ready),
    );
    await settle(tester);
    expect(colors(tester, _upscaleDots), [
      upscaleStageColorGlitch(UpscaleStageGlitch.ready),
      upscaleStageColorGlitch(UpscaleStageGlitch.ready),
    ]);
    expect(pill(tester, UpscaleStatusGlitch), right);
  });

  testWidgets('two pages report in the order they finish, without a line of '
      'their own or a second request', (tester) async {
    final results = <String, Completer<String?>>{};
    final calls = <String>[];
    Widget spread(List<UChapDataPreload> shown) => screen(
      shown,
      run: (path) {
        calls.add(path);
        return (results[path] = Completer<String?>()).future;
      },
      content: SpreadStatusScopeGlitch(
        child: Row(
          children: [
            for (final page in shown)
              MangaUpscaleGlitch(
                key: ValueKey(page),
                data: page,
                image: const AssetImage('unused'),
                builder: (data, scale, ready) {
                  if (scale == 2) ready();
                  return SizedBox(
                    width: 150,
                    height: 150,
                    child: Text('${data.localImagePath}:$scale'),
                  );
                },
              ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(spread([pages[0], pages[1]]));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }
    await settle(tester);
    expect(calls, unorderedEquals(['/p0.png', '/p1.png']));
    expect(find.byType(UpscaleStatusGlitch), findsOneWidget);
    expect(colors(tester, _upscaleDots), [
      upscaleStageColorGlitch(UpscaleStageGlitch.processing),
      upscaleStageColorGlitch(UpscaleStageGlitch.processing),
    ]);

    results['/p1.png']!.complete('/e1.png');
    await tester.pump();
    await settle(tester);
    expect(colors(tester, _upscaleDots), [
      upscaleStageColorGlitch(UpscaleStageGlitch.processing),
      upscaleStageColorGlitch(UpscaleStageGlitch.ready),
    ]);
    results['/p0.png']!.complete('/e0.png');
    await tester.pump();
    await settle(tester);
    expect(colors(tester, _upscaleDots), [
      upscaleStageColorGlitch(UpscaleStageGlitch.ready),
      upscaleStageColorGlitch(UpscaleStageGlitch.ready),
    ]);
    expect(find.byType(UpscaleStatusGlitch), findsOneWidget);
    expect(calls, hasLength(2));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(spreadUpscaleGlitch[pages[0]], isNull);
    expect(spreadUpscaleGlitch[pages[1]], isNull);
  });

  test('the queues leave out every page on show', () async {
    final upscale = UpscalePrefetchGlitch();
    addTearDown(upscale.reset);
    upscale.prepareQueue(pages, 0, MangaUpscaleModeGlitch.anime4k, shown: 2);
    await Future<void>.delayed(Duration.zero);
    expect(upscaleQueueStatusGlitch.value, hasLength(2));
    upscale.prepareQueue(pages, 0, MangaUpscaleModeGlitch.anime4k);
    await Future<void>.delayed(Duration.zero);
    expect(upscaleQueueStatusGlitch.value, hasLength(3));

    final gate = Completer<List<TranslatedBlockGlitch>>();
    final translated = <String>[];
    final translate = TranslatePrefetchGlitch(
      translate:
          (
            path, {
            required source,
            required target,
            ocr = '',
            translator = '',
            compatible = false,
            consistencySummary = false,
            contextChapter,
            pageCount,
            series,
            chapter,
            cacheOwner,
            page,
            onStage,
            cancellation,
          }) {
            translated.add(path);
            return gate.future;
          },
    );
    addTearDown(translate.reset);
    const setting = PageTranslateSettingGlitch(
      enabled: true,
      source: 'ja',
      target: 'ko',
    );
    for (final shown in [2, 1]) {
      translate.configure(
        amount: 3,
        setting: setting,
        locale: const Locale('ko'),
        start: 0,
        shown: shown,
      );
      for (final i in [1, 2, 3]) {
        translate.maybeAdd(index: i, startIdx: 0, path: '/p$i', page: pages[i]);
      }
      await Future<void>.delayed(Duration.zero);
      expect(translateQueueStatusGlitch.value, hasLength(4 - shown));
    }
    expect(translated, ['/p1'], reason: 'the same pages are still requested');
    gate.complete(const []);
  });
}
