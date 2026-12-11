import 'dart:convert';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/manga/reader/page_curl_diagnostics_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/page_curl_glitch.dart';

ui.FrameTiming timing(
  int vsync, {
  int build = 4000,
  int raster = 15000,
  int delay = 1000,
}) => ui.FrameTiming(
  vsyncStart: vsync,
  buildStart: vsync + delay,
  buildFinish: vsync + delay + build,
  rasterStart: vsync + delay + build,
  rasterFinish: vsync + delay + build + raster,
  rasterFinishWallTime: 0,
);

Widget reader(
  PageController controller, {
  bool on = true,
  bool rtl = false,
  bool spread = false,
}) => MaterialApp(
  home: PageView.builder(
    controller: controller,
    reverse: rtl,
    itemCount: 5,
    itemBuilder: (_, index) => PageCurlItemGlitch(
      controller: controller,
      index: index,
      on: on,
      spread: spread,
      child: ColoredBox(color: Colors.primaries[index]),
    ),
  ),
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final originalEnabled = PageCurlDiagnosticsGlitch.enabled;
  final originalSink = PageCurlDiagnosticsGlitch.sink;
  late List<Map<String, dynamic>> reports;
  setUp(() {
    reports = [];
    PageCurlDiagnosticsGlitch.enabled = () => true;
    PageCurlDiagnosticsGlitch.sink = (line) => reports.add(
      jsonDecode(line.substring('[PageCurl] '.length)) as Map<String, dynamic>,
    );
  });
  tearDown(() {
    PageCurlDiagnosticsGlitch.enabled = originalEnabled;
    PageCurlDiagnosticsGlitch.sink = originalSink;
  });

  for (final rtl in [false, true]) {
    for (final spread in [false, true]) {
      testWidgets(
        'delayed timings and two captures per direction rtl=$rtl spread=$spread',
        (tester) async {
          await tester.runAsync(PageCurlGlitch.load);
          final controller = PageController(initialPage: 1);
          await tester.pumpWidget(reader(controller, rtl: rtl, spread: spread));
          final initialCallback = binding.platformDispatcher.onReportTimings;
          int now() => binding.currentSystemFrameTimeStamp.inMicroseconds;
          for (final previous in [false, true]) {
            final before = now();
            final from = controller.page!.round();
            final width = controller.position.viewportDimension;
            controller.jumpTo((from + (previous ? -.2 : .2)) * width);
            await tester.pump(const Duration(milliseconds: 16));
            final first = now();
            expect(PageCurlGlitch.of(controller).images.length, 2);
            controller.jumpTo((from + (previous ? -.4 : .4)) * width);
            await tester.pump(const Duration(milliseconds: 16));
            final second = now();
            controller.jumpToPage(from + (previous ? -1 : 1));
            await tester.pump(const Duration(milliseconds: 16));
            final after = now();
            expect(reports.length, previous ? 1 : 0);
            binding.platformDispatcher.onReportTimings!([
              timing(before),
              timing(first),
              timing(second, build: 20000, raster: 1000, delay: 10000),
              timing(after),
            ]);
            await tester.pump(const Duration(milliseconds: 1200));
            final report = reports.last;
            expect(report['direction'], previous ? 'previous' : 'next');
            expect(report['reading'], rtl ? 'rtl' : 'ltr');
            expect(report['view'], spread ? 'spread' : 'single');
            expect(report['frames'], 2);
            expect(report['snapshot_captures'], 2);
            expect(
              report['snapshot_cpu_total_us'],
              greaterThanOrEqualTo(report['snapshot_cpu_max_us']),
            );
            expect(report['build_us'], {
              'max': 20000,
              'over_8_3ms': 1,
              'over_16_7ms': 1,
            });
            expect(report['raster_us'], {
              'max': 15000,
              'over_8_3ms': 1,
              'over_16_7ms': 0,
            });
            expect(report['vsync_delay_us'], {
              'max': 10000,
              'over_8_3ms': 1,
              'over_16_7ms': 0,
            });
            expect(report['total_us'], {
              'max': 31000,
              'over_8_3ms': 2,
              'over_16_7ms': 2,
            });
            expect(report['timing_batch_waited'], true);
            expect(binding.platformDispatcher.onReportTimings, initialCallback);
          }
          expect(reports.length, 2);
          await tester.pumpWidget(const SizedBox());
          controller.dispose();
        },
      );
    }
  }

  testWidgets(
    'off and disabled logging install no timing callback or capture wrapper',
    (tester) async {
      final initialCallback = binding.platformDispatcher.onReportTimings;
      for (final on in [false, true]) {
        PageCurlDiagnosticsGlitch.enabled = () => !on;
        final controller = PageController(initialPage: 1);
        await tester.pumpWidget(reader(controller, on: on));
        controller.jumpTo(controller.position.viewportDimension * 1.4);
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byType(PageCurlCaptureGlitch), findsNothing);
        expect(binding.platformDispatcher.onReportTimings, initialCallback);
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      }
      expect(reports, isEmpty);
    },
  );

  testWidgets(
    'overlapping batches and disposal keep direction summaries separate',
    (tester) async {
      final initialCallback = binding.platformDispatcher.onReportTimings;
      final collector = PageCurlDiagnosticsGlitch();
      for (final previous in [false, true]) {
        collector.start(
          previous,
          previous: previous,
          rtl: false,
          spread: false,
        );
        binding.scheduleFrame();
        await tester.pump(const Duration(milliseconds: 16));
        collector.paintStart(0);
        collector.captured(0);
        collector.paintEnd(0);
        final stamp = binding.currentSystemFrameTimeStamp.inMicroseconds;
        collector.end();
        binding.platformDispatcher.onReportTimings!([timing(stamp)]);
      }
      expect(reports, isEmpty);
      collector.dispose();
      expect(reports.map((r) => r['direction']), ['next', 'previous']);
      expect(reports.map((r) => r['frames']), [1, 1]);
      expect(reports.every((r) => r['timing_batch_waited'] == false), true);
      expect(binding.platformDispatcher.onReportTimings, initialCallback);
      await tester.pump(const Duration(seconds: 2));
      expect(reports.length, 2);
    },
  );
  testWidgets(
    'recapture is counted and disabling during a turn removes diagnostics',
    (tester) async {
      await tester.runAsync(PageCurlGlitch.load);
      final initialCallback = binding.platformDispatcher.onReportTimings;
      final controller = PageController(initialPage: 1);
      await tester.pumpWidget(reader(controller));
      controller.jumpTo(controller.position.viewportDimension * 1.3);
      await tester.pump(const Duration(milliseconds: 16));
      final original = PageCurlGlitch.of(controller).images[2];
      final page = find.byWidgetPredicate(
        (widget) => widget is PageCurlItemGlitch && widget.index == 2,
      );
      tester
          .widget<SnapshotWidget>(
            find.descendant(of: page, matching: find.byType(SnapshotWidget)),
          )
          .controller
          .clear();
      await tester.pump(const Duration(milliseconds: 16));
      expect(PageCurlGlitch.of(controller).images[2], isNot(same(original)));
      await tester.pumpWidget(reader(controller, on: false));
      expect(reports.single['snapshot_captures'], 3);
      expect(reports.single['timing_batch_waited'], false);
      expect(binding.platformDispatcher.onReportTimings, initialCallback);
      expect(find.byType(PageCurlCaptureGlitch), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(reports.length, 1);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
}
