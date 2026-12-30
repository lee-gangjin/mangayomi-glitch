import 'package:mangayomi/models/chapter.dart';

import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:mangayomi/utils/extension_request.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_status_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'translate ahead defaults to ten and preserves saved quantities',
    () async {
      final root = Directory.systemTemp.createTempSync('translate-amount');
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(root.path);
      addTearDown(() {
        PathProviderPlatform.instance = previous;
        root.deleteSync(recursive: true);
      });
      final file = File('${root.path}/glitch_translate_prefetch');
      for (final value in [null, '0', '2', '5', '10', 'invalid', '11']) {
        if (value != null) file.writeAsStringSync(value);
        final container = ProviderContainer();
        try {
          expect(
            await container.read(translatePrefetchAmountProviderGlitch.future),
            {'0': 0, '2': 2, '5': 5, '10': 10}[value] ?? 10,
          );
          if (value == null) expect(file.existsSync(), isFalse);
          if (value != null) expect(file.readAsStringSync(), value);
        } finally {
          container.dispose();
        }
      }
    },
  );
  UChapDataPreload page(int i) =>
      UChapDataPreload(null, null, null, false, null, i, null, i);
  const setting = PageTranslateSettingGlitch(
    enabled: true,
    source: 'ja',
    target: 'ko',
    ocr: 'assistant:nova',
  );

  test('ahead pages translate in page order, one at a time', () async {
    final calls = <String>[];
    final gates = <String, Completer<void>>{};
    final queue = TranslatePrefetchGlitch(
      translate:
          (
            path, {
            required source,
            required target,
            String ocr = '',
            String translator = '',
            bool compatible = false,
            bool consistencySummary = false,
            Chapter? contextChapter,
            int? pageCount,
            String? series,
            String? chapter,
            String? cacheOwner,
            int? page,
            ValueChanged<String>? onStage,
            GlitchRequestCancellation? cancellation,
          }) async {
            calls.add('$path|$source|$target|$ocr');
            await (gates[path] = Completer<void>()).future;
            return const [];
          },
    );
    queue.configure(
      amount: 2,
      setting: setting,
      locale: const Locale('ko'),
      start: 0,
    );
    expect(queue.aheadFor(1), 2);
    for (final i in [3, 2, 0]) {
      queue.maybeAdd(index: i, startIdx: 0, path: '/p$i', page: page(i));
    }
    await Future<void>.delayed(Duration.zero);
    expect(calls, isEmpty, reason: 'page 2 waits until page 1 is known');
    queue.maybeAdd(index: 1, startIdx: 0, path: '/p1', page: page(1));
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['/p1|ja|ko|assistant:nova']);
    gates['/p1']!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(calls, hasLength(2));
    expect(calls.last, startsWith('/p2|'));
    queue.maybeAdd(index: 2, startIdx: 0, path: '/p2', page: page(2));
    gates['/p2']!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(calls, hasLength(2));
    await Future<void>.delayed(Duration.zero);
    expect(translateQueueStatusGlitch.value, [
      TranslateStageGlitch.ready,
      TranslateStageGlitch.ready,
    ]);
    queue.reset();
    await Future<void>.delayed(Duration.zero);
    expect(translateQueueStatusGlitch.value, isEmpty);
  });

  test(
    'turning the page keeps the stages of pages still in the window',
    () async {
      final calls = <String>[];
      final queue = TranslatePrefetchGlitch(
        translate:
            (
              path, {
              required source,
              required target,
              String ocr = '',
              String translator = '',
              bool compatible = false,
              bool consistencySummary = false,
              Chapter? contextChapter,
              int? pageCount,
              String? series,
              String? chapter,
              String? cacheOwner,
              int? page,
              ValueChanged<String>? onStage,
              GlitchRequestCancellation? cancellation,
            }) async {
              calls.add(path);
              return const [];
            },
      );
      addTearDown(queue.reset);
      final seen = <List<TranslateStageGlitch>>[];
      void record() => seen.add(translateQueueStatusGlitch.value);
      translateQueueStatusGlitch.addListener(record);
      addTearDown(() => translateQueueStatusGlitch.removeListener(record));
      Future<void> settle() async {
        for (var i = 0; i < 4; i++) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      queue.configure(
        amount: 2,
        setting: setting,
        locale: const Locale('ko'),
        start: 0,
      );
      for (final i in [1, 2]) {
        queue.maybeAdd(index: i, startIdx: 0, path: '/p$i', page: page(i));
      }
      await settle();
      expect(calls, ['/p1', '/p2']);
      expect(translateQueueStatusGlitch.value, [
        TranslateStageGlitch.ready,
        TranslateStageGlitch.ready,
      ]);

      seen.clear();
      queue.configure(
        amount: 2,
        setting: setting,
        locale: const Locale('ko'),
        start: 1,
      );
      await Future<void>.delayed(Duration.zero);
      expect(seen, [
        [TranslateStageGlitch.ready],
      ], reason: 'page 2 stays done before its path is resolved again');
      for (final i in [2, 3]) {
        queue.maybeAdd(index: i, startIdx: 1, path: '/p$i', page: page(i));
      }
      await settle();
      expect(calls, ['/p1', '/p2', '/p3'], reason: 'page 2 is not redone');
      expect(translateQueueStatusGlitch.value, [
        TranslateStageGlitch.ready,
        TranslateStageGlitch.ready,
      ]);
      expect(
        seen.where((s) => s.isNotEmpty).map((s) => s.first),
        everyElement(TranslateStageGlitch.ready),
        reason: 'the done dot never shows waiting',
      );

      queue.configure(
        amount: 2,
        setting: setting,
        locale: const Locale('ko'),
        start: 0,
      );
      queue.maybeAdd(index: 1, startIdx: 0, path: '/p1', page: page(1));
      await settle();
      expect(calls, [
        '/p1',
        '/p2',
        '/p3',
        '/p1',
      ], reason: 'going back redoes 1');
      expect(translateQueueStatusGlitch.value, [
        TranslateStageGlitch.ready,
        TranslateStageGlitch.ready,
      ]);

      queue.configure(
        amount: 2,
        setting: setting,
        locale: const Locale('en'),
        start: 0,
      );
      await Future<void>.delayed(Duration.zero);
      expect(translateQueueStatusGlitch.value, isEmpty);
    },
  );

  test('disposing queued translation releases the foreground wait and clears status', () async {
    final queue = TranslatePrefetchGlitch();
    addTearDown(() => translateForegroundGlitch.value = 0);
    translateForegroundGlitch.value = 1;
    var notifications = 0;
    void count() => notifications++;
    translateQueueStatusGlitch.addListener(count);
    addTearDown(() => translateQueueStatusGlitch.removeListener(count));
    queue.configure(
      amount: 2,
      setting: setting,
      locale: const Locale('ko'),
      start: 0,
    );
    queue.maybeAdd(index: 1, startIdx: 0, path: '/p1', page: page(1));
    queue.maybeAdd(index: 2, startIdx: 0, path: '/p2', page: page(2));
    await Future<void>.delayed(Duration.zero);
    expect(notifications, 1);
    queue.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(translateQueueStatusGlitch.value, isEmpty);
    expect(notifications, 2);
  });

  test('ahead pages wait while a visible page is being translated', () async {
    final calls = <String>[];
    final gates = <String, Completer<void>>{};
    final queue = TranslatePrefetchGlitch(
      translate:
          (
            path, {
            required source,
            required target,
            String ocr = '',
            String translator = '',
            bool compatible = false,
            bool consistencySummary = false,
            Chapter? contextChapter,
            int? pageCount,
            String? series,
            String? chapter,
            String? cacheOwner,
            int? page,
            ValueChanged<String>? onStage,
            GlitchRequestCancellation? cancellation,
          }) async {
            calls.add(path);
            await (gates[path] = Completer<void>()).future;
            return const [];
          },
    );
    addTearDown(() => translateForegroundGlitch.value = 0);
    translateForegroundGlitch.value = 1;
    queue.configure(
      amount: 2,
      setting: setting,
      locale: const Locale('ko'),
      start: 0,
    );
    queue.maybeAdd(index: 1, startIdx: 0, path: '/p1', page: page(1));
    queue.maybeAdd(index: 2, startIdx: 0, path: '/p2', page: page(2));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(calls, isEmpty, reason: 'the visible page goes first');
    expect(translateQueueStatusGlitch.value, [
      TranslateStageGlitch.waiting,
      TranslateStageGlitch.waiting,
    ]);
    translateForegroundGlitch.value = 0;
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['/p1']);
    translateForegroundGlitch.value = 1;
    gates['/p1']!.complete();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['/p1'], reason: 'a new visible page holds page 2 back');
    translateForegroundGlitch.value = 2;
    translateForegroundGlitch.value = 1;
    translateForegroundGlitch.value = 0;
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['/p1', '/p2']);
    gates['/p2']!.complete();
  });

  test('a new session drains once the previous translation finishes', () async {
    final calls = <String>[];
    final gates = <String, Completer<void>>{};
    final queue = TranslatePrefetchGlitch(
      translate:
          (
            path, {
            required source,
            required target,
            String ocr = '',
            String translator = '',
            bool compatible = false,
            bool consistencySummary = false,
            Chapter? contextChapter,
            int? pageCount,
            String? series,
            String? chapter,
            String? cacheOwner,
            int? page,
            ValueChanged<String>? onStage,
            GlitchRequestCancellation? cancellation,
          }) async {
            calls.add(path);
            await (gates[path] = Completer<void>()).future;
            return const [];
          },
    );
    queue.configure(
      amount: 2,
      setting: setting,
      locale: const Locale('ko'),
      start: 0,
    );
    queue.maybeAdd(index: 1, startIdx: 0, path: '/p1', page: page(1));
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['/p1']);
    queue.configure(
      amount: 2,
      setting: setting,
      locale: const Locale('ko'),
      start: 2,
    );
    queue.skip(3, startIdx: 2);
    queue.maybeAdd(index: 4, startIdx: 2, path: '/p4', page: page(4));
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['/p1'], reason: 'one translation at a time');
    gates['/p1']!.complete();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['/p1', '/p4']);
    gates['/p4']!.complete();
  });

  test(
    'reset cancels active work and starts the new queue without waiting',
    () async {
      final started = <String>[];
      final canceled = <String>[];
      final queue = TranslatePrefetchGlitch(
        translate:
            (
              path, {
              required source,
              required target,
              String ocr = '',
              String translator = '',
              bool compatible = false,
              bool consistencySummary = false,
              Chapter? contextChapter,
              int? pageCount,
              String? series,
              String? chapter,
              String? cacheOwner,
              int? page,
              ValueChanged<String>? onStage,
              GlitchRequestCancellation? cancellation,
            }) async {
              started.add(path);
              final done = Completer<List<TranslatedBlockGlitch>>();
              final detach = cancellation!.listen(() {
                canceled.add(path);
                done.completeError(const GlitchRequestCancelled());
              });
              try {
                return await done.future;
              } finally {
                detach();
              }
            },
      );
      queue.configure(
        amount: 2,
        setting: setting,
        locale: const Locale('ko'),
        start: 0,
      );
      queue.maybeAdd(index: 1, startIdx: 0, path: '/old', page: page(1));
      await Future<void>.delayed(Duration.zero);
      queue.configure(
        amount: 2,
        setting: setting,
        locale: const Locale('ko'),
        start: 5,
      );
      queue.maybeAdd(index: 6, startIdx: 5, path: '/new', page: page(6));
      await Future<void>.delayed(Duration.zero);
      expect(started, ['/old', '/new']);
      expect(canceled, ['/old']);
      queue.reset();
      await Future<void>.delayed(Duration.zero);
      expect(canceled, ['/old', '/new']);
    },
  );

  test(
    'a failed ahead page is not requested again while it stays ahead',
    () async {
      final calls = <String>[];
      final queue = TranslatePrefetchGlitch(
        translate:
            (
              path, {
              required source,
              required target,
              String ocr = '',
              String translator = '',
              bool compatible = false,
              bool consistencySummary = false,
              Chapter? contextChapter,
              int? pageCount,
              String? series,
              String? chapter,
              String? cacheOwner,
              int? page,
              ValueChanged<String>? onStage,
              GlitchRequestCancellation? cancellation,
            }) async {
              calls.add(path);
              if (path == '/p3') throw const HttpException('ai_api_http_400');
              return const [];
            },
      );
      Future<void> turn(int start) async {
        queue.configure(
          amount: 3,
          setting: setting,
          locale: const Locale('ko'),
          start: start,
        );
        for (var i = start + 1; i <= start + 3; i++) {
          queue.maybeAdd(
            index: i,
            startIdx: start,
            path: '/p$i',
            page: page(i),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }

      await turn(0);
      await turn(1);
      await turn(2);
      expect(calls.where((path) => path == '/p3'), hasLength(1));
      await turn(3);
      await turn(0);
      expect(calls.where((path) => path == '/p3'), hasLength(2));
      queue.reset();
    },
  );

  test('turning onto the page being translated keeps that request', () async {
    final canceled = <String>[];
    final queue = TranslatePrefetchGlitch(
      translate:
          (
            path, {
            required source,
            required target,
            String ocr = '',
            String translator = '',
            bool compatible = false,
            bool consistencySummary = false,
            Chapter? contextChapter,
            int? pageCount,
            String? series,
            String? chapter,
            String? cacheOwner,
            int? page,
            ValueChanged<String>? onStage,
            GlitchRequestCancellation? cancellation,
          }) async {
            final done = Completer<List<TranslatedBlockGlitch>>();
            final detach = cancellation!.listen(() {
              canceled.add(path);
              done.completeError(const GlitchRequestCancelled());
            });
            try {
              return await done.future;
            } finally {
              detach();
            }
          },
    );
    queue.configure(
      amount: 2,
      setting: setting,
      locale: const Locale('ko'),
      start: 0,
    );
    queue.maybeAdd(index: 1, startIdx: 0, path: '/p1', page: page(1));
    await Future<void>.delayed(Duration.zero);
    queue.configure(
      amount: 2,
      setting: setting,
      locale: const Locale('ko'),
      start: 1,
    );
    await Future<void>.delayed(Duration.zero);
    expect(canceled, isEmpty);
    queue.configure(
      amount: 2,
      setting: setting,
      locale: const Locale('ko'),
      start: 7,
    );
    await Future<void>.delayed(Duration.zero);
    expect(canceled, ['/p1']);
  });

  test(
    'inactive when disabled, after reset, or when languages match',
    () async {
      final calls = <String>[];
      final queue = TranslatePrefetchGlitch(
        translate:
            (
              path, {
              required source,
              required target,
              String ocr = '',
              String translator = '',
              bool compatible = false,
              bool consistencySummary = false,
              Chapter? contextChapter,
              int? pageCount,
              String? series,
              String? chapter,
              String? cacheOwner,
              int? page,
              ValueChanged<String>? onStage,
              GlitchRequestCancellation? cancellation,
            }) async {
              calls.add(path);
              throw StateError('offline');
            },
      );
      queue.configure(
        amount: 2,
        setting: const PageTranslateSettingGlitch(enabled: false),
        locale: const Locale('ko'),
        start: 0,
      );
      expect(queue.active, isFalse);
      expect(queue.aheadFor(3), 3);
      queue.maybeAdd(index: 1, startIdx: 0, path: '/p1', page: page(1));
      queue.configure(
        amount: 2,
        setting: const PageTranslateSettingGlitch(
          enabled: true,
          source: 'ja',
          ocr: 'assistant:nova',
        ),
        locale: const Locale('ja'),
        start: 0,
      );
      queue.maybeAdd(index: 1, startIdx: 0, path: '/p1', page: page(1));
      await Future<void>.delayed(Duration.zero);
      expect(calls, isEmpty);
      queue.configure(
        amount: 2,
        setting: setting,
        locale: const Locale('ko'),
        start: 0,
      );
      queue.maybeAdd(index: 1, startIdx: 0, path: '/p1', page: page(1));
      queue.maybeAdd(index: 2, startIdx: 0, path: '/p2', page: page(2));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(calls, ['/p1', '/p2']);
      for (var i = 0; i < 3; i++) {
        queue.configure(
          amount: 2,
          setting: setting,
          locale: const Locale('ko'),
          start: 0,
        );
        queue.maybeAdd(index: 1, startIdx: 0, path: '/p1', page: page(1));
        await Future<void>.delayed(Duration.zero);
      }
      expect(calls, ['/p1', '/p2']);
      queue.configure(
        amount: 2,
        setting: setting,
        locale: const Locale('ko'),
        start: 1,
      );
      queue.configure(
        amount: 2,
        setting: setting,
        locale: const Locale('ko'),
        start: 0,
      );
      queue.maybeAdd(index: 1, startIdx: 0, path: '/p1', page: page(1));
      await Future<void>.delayed(Duration.zero);
      expect(calls, ['/p1', '/p2', '/p1']);
      queue.reset();
      queue.maybeAdd(index: 1, startIdx: 0, path: '/p1', page: page(1));
      await Future<void>.delayed(Duration.zero);
      expect(calls, hasLength(3));
    },
  );
}
